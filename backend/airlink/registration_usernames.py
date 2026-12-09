"""Account-scoped active-session MAC lookup; bounded and off the request thread."""
import hashlib
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from types import SimpleNamespace

from fastapi import HTTPException
from sqlalchemy import select
from . import sas4, section_access
from .sas4 import fetch_clients
from .models import SAS4UserConnection, Device, RegistrationUsernameSnapshot
from .security import cipher
from .wireless_clients import HISTORY_LIMIT, username, username_map


def enrich(db, user, device, clients, timestamp, lookup):
    """Keep AirLink matches private to their account and connection, across restarts."""
    candidates = [row for row in clients if not (
        row.get('pppoe_username') and row.get('pppoe_username_status') == 'matched')
        and row.get('pppoe_username_status') != 'ambiguous']
    if not candidates:
        return 'not_needed'
    try:
        sas4.sas4_access(user)
        section_access.require_any(user, ('isp_card',), db)
        connection = db.get(SAS4UserConnection, user.id)
    except HTTPException:
        return 'not_configured'
    if connection is None:
        return 'not_configured'
    matches, status = lookup(db, user)
    saved, snapshot, scope = {}, None, None
    if connection is not None and status != 'not_configured':
        scope = hashlib.sha256((connection.username + '\0' + connection.encrypted_password).encode()).hexdigest()
        # Lock the device even for the first insert, so overlapping dialog reads
        # cannot create duplicate history or overwrite newer saved matches.
        db.execute(select(Device.id).where(Device.id == device.id).with_for_update()).scalar_one()
        snapshot = db.scalar(select(RegistrationUsernameSnapshot).where(
            RegistrationUsernameSnapshot.device_id == device.id,
            RegistrationUsernameSnapshot.user_id == user.id).with_for_update().execution_options(populate_existing=True))
        if snapshot and snapshot.connection_key == scope and snapshot.address == device.ip_address:
            saved = dict(snapshot.clients)
    stamp = timestamp.isoformat()
    for row in candidates:
        mac = row['mac_address']
        if status == 'available' and mac in matches and not username(matches[mac]):
            saved.pop(mac, None)
            row.update(pppoe_username=None, pppoe_username_status='ambiguous')
            row.pop('pppoe_username_observed_at', None)
            continue
        name = username(matches.get(mac)) if status == 'available' else None
        # An old device address must never acquire a new account association.
        if row.get('address', device.ip_address) != device.ip_address:
            continue
        if name:
            saved[mac] = {'username': name, 'observed_at': stamp}
            row.update(pppoe_username=name,
                       pppoe_username_status='matched' if row.get('status') == 'up' else 'last_known',
                       pppoe_username_observed_at=stamp)
        elif not row.get('pppoe_username'):
            previous = saved.get(mac)
            if previous:
                row.update(pppoe_username=previous['username'], pppoe_username_status='last_known',
                           pppoe_username_observed_at=previous['observed_at'])
            else:
                row.update(pppoe_username=None, pppoe_username_status='pending' if status == 'pending' else 'unavailable')
    if scope is not None:
        saved = dict(sorted(saved.items(), key=lambda item: item[1]['observed_at'])[-HISTORY_LIMIT:])
        if snapshot:
            snapshot.connection_key, snapshot.address, snapshot.clients = scope, device.ip_address, saved
        elif saved:
            db.add(RegistrationUsernameSnapshot(device_id=device.id, user_id=user.id,
                connection_key=scope, address=device.ip_address, clients=saved))
        db.commit()
    return status


def fetch(connection, password):
    rows = []
    deadline = time.monotonic() + 20
    for page in range(1, 21):
        if time.monotonic() > deadline:
            return {}, 'unavailable', time.monotonic()
        result = fetch_clients(connection, password, page=page, count=500, online=True)
        if result['page'] != page:
            return {}, 'unavailable', time.monotonic()
        rows.extend(result['clients'])
        if page >= result['last_page']:
            return username_map(rows), 'available', time.monotonic()
    # Never declare a unique match from a truncated session list.
    return {}, 'unavailable', time.monotonic()


class UsernameLookup:
    def __init__(self):
        self.lock = threading.Lock()
        self.pool = None
        self.entries = {}

    def stop(self):
        with self.lock:
            if self.pool:
                self.pool.shutdown(wait=False, cancel_futures=True)
            self.pool = None
            self.entries.clear()

    def lookup(self, db, user):
        try:
            sas4.sas4_access(user)
            section_access.require_any(user, ('isp_card',), db)
        except HTTPException:
            return {}, 'not_configured'
        connection = db.get(SAS4UserConnection, user.id)
        if not connection:
            return {}, 'not_configured'
        from .online_sessions import service as sessions
        if sessions.running:
            snapshot = sessions.snapshot(db, user)
            if snapshot is None:
                status = sessions.page(db, user)['collection_status']
                return {}, 'unavailable' if status == 'unavailable' else 'pending'
            # Never present an expired session-to-MAC association as a current username.
            if snapshot['collection_status'] != 'available':
                return {}, 'unavailable'
            return snapshot['matches'], 'available'
        key = (user.id, hashlib.sha256((connection.username + '\0' + connection.encrypted_password).encode()).hexdigest())
        with self.lock:
            clock = time.monotonic()
            for old in list(self.entries):
                entry = self.entries[old]
                if entry[0].done() and clock - entry[1] > 60:
                    del self.entries[old]
            entry = self.entries.get(key)
            if entry and not entry[0].done():
                return {}, 'pending'
            if entry:
                try:
                    matches, status, fetched = entry[0].result()
                except Exception:
                    matches, status, fetched = {}, 'unavailable', entry[1]
                if clock - fetched < 30:
                    return matches, status
                del self.entries[key]
            if len(self.entries) >= 64 or sum(not e[0].done() for e in self.entries.values()) >= 2:
                return {}, 'pending'
            try:
                password = cipher().decrypt(connection.encrypted_password.encode()).decode()
            except Exception:
                return {}, 'unavailable'
            if self.pool is None:
                self.pool = ThreadPoolExecutor(max_workers=2, thread_name_prefix='registration-usernames')
            task = self.pool.submit(fetch, SimpleNamespace(username=connection.username), password)
            self.entries[key] = (task, clock)
            return {}, 'pending'


service = UsernameLookup()
