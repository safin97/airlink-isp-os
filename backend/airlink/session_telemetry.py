"""Retain the latest measured device readings for an exact SAS4 session."""
import hashlib
import json
from datetime import datetime
from sqlalchemy import select
from .client_telemetry import number
from .models import SAS4SessionTelemetry, SAS4UserConnection, now
from .online_sessions import connection_key
from .security import aware


def session_key(row):
    fields = ('accounting_id', 'username', 'started_at', 'ip_address')
    if any(row.get(field) is None or not str(row[field]).strip() for field in fields):
        return None
    identity = [str(row[field]).strip() for field in fields]
    identity.append(''.join(c for c in str(row.get('mac_address') or '').lower() if c.isalnum()))
    return hashlib.sha256(json.dumps(identity, ensure_ascii=True).encode()).hexdigest()


def scope_key(db, user):
    connection = db.get(SAS4UserConnection, user.id)
    return connection_key(user, connection)[1] if connection else None


def readings(row):
    stale = row.get('telemetry_stale_fields') or []
    signal = row.get('signal_dbm')
    ssid = row.get('ssid')
    links = row.get('ethernet_links')
    return {
        'signal_dbm': signal if 'signal_dbm' not in stale and number(signal, -150, -.001) else None,
        'ssid': ssid[:120] if 'ssid' not in stale and isinstance(ssid, str) and ssid.strip() else None,
        'ethernet_links': [
            {'name': str(link.get('name', ''))[:120], 'speed_mbps': link['speed_mbps']}
            for link in (links[:32] if isinstance(links, list) else [])
            if isinstance(link, dict) and number(link.get('speed_mbps'), .001, 1e9)
        ] if 'ethernet_links' not in stale else [],
    }


def record_readings(db, user, rows):
    scope = scope_key(db, user)
    if not scope:
        return
    for row in rows:
        key = session_key(row)
        if not key or row.get('telemetry_status') not in ('available', 'connecting'):
            continue
        try:
            collected = aware(datetime.fromisoformat(row['telemetry_collected_at']))
        except (KeyError, TypeError, ValueError):
            continue
        if not 0 <= (now() - collected).total_seconds() <= 90:
            continue
        values = readings(row)
        if not any(values.values()):
            continue
        identity = (user.id, scope, key)
        saved = db.get(SAS4SessionTelemetry, identity)
        if saved is not None and aware(saved.collected_at) >= collected:
            continue
        if saved is None:
            saved = SAS4SessionTelemetry(user_id=user.id, connection_scope=scope, session_key=key)
            db.add(saved)
        saved.readings = values
        saved.collected_at = collected
    db.commit()


def attach_history(db, user, result):
    rows = result.get('sessions', [])
    scope = scope_key(db, user)
    keys = {key for row in rows if (key := session_key(row))}
    saved = {item.session_key: item for item in db.scalars(select(SAS4SessionTelemetry).where(
        SAS4SessionTelemetry.user_id == user.id,
        SAS4SessionTelemetry.connection_scope == scope,
        SAS4SessionTelemetry.session_key.in_(keys),
    ))} if scope and keys else {}
    for row in rows:
        item = saved.get(session_key(row))
        row.update(signal_dbm=None, ssid=None, ethernet_links=[], telemetry_collected_at=None)
        if item:
            row.update(readings(item.readings))
            row['telemetry_collected_at'] = aware(item.collected_at).isoformat()
    return result
