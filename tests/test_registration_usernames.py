import asyncio
from concurrent.futures import Future
from types import SimpleNamespace

import httpx
import pytest
from airlink import device_api, registration_usernames as lookup
from airlink.db import SessionLocal
from airlink.models import SAS4UserConnection, User, Device, Metric, now
from airlink.security import cipher
from airlink.wireless_clients import username_map
from test_api import user, tower, device

MAC = 'AA:BB:CC:DD:EE:01'


def test_matching_requires_exact_mac_and_one_distinct_username():
    assert username_map([
        {'mac_address': 'aa-bb-cc-dd-ee-01', 'username': 'customer1'},
        {'mac_address': MAC, 'username': 'customer1'},
        {'mac_address': 'AA:BB:CC:DD:EE:02', 'username': 'customer2'},
        {'mac_address': 'AA:BB:CC:DD:EE:02', 'username': 'customer3'},
        {'mac_address': 'bad', 'username': 'ignored'},
        {'mac_address': 'AA:BB:CC:DD:EE:03', 'username': 'bad\nname'},
    ]) == {MAC: 'customer1', 'AA:BB:CC:DD:EE:02': None}


def test_complete_pagination_and_no_partial_matches(monkeypatch):
    def fetch(*args, page, **kwargs):
        return {'page': page, 'last_page': 2, 'clients': [
            {'mac_address': MAC, 'username': 'one' if page == 1 else 'two'}]}
    monkeypatch.setattr(lookup, 'fetch_clients', fetch)
    matches, status, _ = lookup.fetch(SimpleNamespace(username='account'), 'secret')
    assert matches == {MAC: None} and status == 'available'
    monkeypatch.setattr(lookup, 'fetch_clients', lambda *a, **kw: {
        'page': kw['page'], 'last_page': 21, 'clients': [{'mac_address': MAC, 'username': 'one'}]})
    assert lookup.fetch(SimpleNamespace(username='account'), 'secret')[:2] == ({}, 'unavailable')


class ImmediatePool:
    def submit(self, function, *args):
        result = Future()
        try:
            result.set_result(function(*args))
        except Exception as error:
            result.set_exception(error)
        return result


def test_lookup_is_cached_account_scoped_and_permission_checked(client, owner, monkeypatch):
    uid = client.get('/api/auth/me', headers=owner).json()['id']
    mid, manager = user(client, owner, 'manager')
    service = lookup.UsernameLookup()
    service.pool = ImmediatePool()
    calls = []
    def fetch(connection, password, **kwargs):
        calls.append(connection.username)
        return {'page': 1, 'last_page': 1, 'clients': [{'mac_address': MAC, 'username': connection.username}]}
    monkeypatch.setattr(lookup, 'fetch_clients', fetch)
    with SessionLocal() as db:
        for user_id, name in ((uid, 'owner-customer'), (mid, 'manager-customer')):
            db.add(SAS4UserConnection(user_id=user_id, username=name,
                encrypted_password=cipher().encrypt(b'test-secret').decode()))
        db.commit()
        account = db.get(User, uid)
        assert service.lookup(db, account)[1] == 'pending'
        assert service.lookup(db, account) == ({MAC: 'owner-customer'}, 'available')
        assert service.lookup(db, account) == ({MAC: 'owner-customer'}, 'available')
        assert calls == ['owner-customer']
        # Expired data is not reused while a new lookup is pending.
        key = next(iter(service.entries))
        expired = Future()
        stamp = lookup.time.monotonic() - 61
        expired.set_result(({MAC: 'old-customer'}, 'available', stamp))
        service.entries[key] = (expired, stamp)
        assert service.lookup(db, account) == ({}, 'pending')
        assert service.lookup(db, account)[0] == {MAC: 'owner-customer'}
        managed = db.get(User, mid)
        service.lookup(db, managed)
        assert service.lookup(db, managed) == ({MAC: 'manager-customer'}, 'available')
        db.get(SAS4UserConnection, uid).username = 'changed'
        db.commit()
        assert service.lookup(db, account)[1] == 'pending'
        assert service.lookup(db, account)[0] == {MAC: 'changed'}
    client.put('/api/users/'+mid+'/sections', headers=owner, json={'sections': ['towers']}).raise_for_status()
    with SessionLocal() as db:
        assert service.lookup(db, db.get(User, mid)) == ({}, 'not_configured')
    assert calls == ['owner-customer', 'owner-customer', 'manager-customer', 'changed']


@pytest.mark.parametrize('denied', [False, True])
def test_routeros_active_pppoe_matching_is_optional_and_excludes_other_services(denied):
    def transport(request):
        path = request.url.path
        if path == '/rest/interface/ethernet': return httpx.Response(200, json=[])
        if path == '/rest/interface/wireless/registration-table':
            return httpx.Response(200, json=[{'mac-address': MAC, 'interface': 'wlan1', 'signal-strength': '-60'}])
        if path == '/rest/ppp/active':
            assert request.url.params['.proplist'] == 'name,caller-id,service'
            if denied: return httpx.Response(403)
            return httpx.Response(200, json=[
                {'caller-id': MAC, 'name': 'subscriber1', 'service': 'pppoe', 'password': 'never-return'},
                {'caller-id': MAC, 'name': 'vpn-user', 'service': 'pptp'},
            ])
        return httpx.Response(404)
    async def collect():
        async with httpx.AsyncClient(transport=httpx.MockTransport(transport)) as c:
            return await device_api.routeros(c, 'https://192.0.2.1', {'api_username': 'reader', 'api_password': 'secret'}, inventory=True)
    result = asyncio.run(collect())
    assert result['wireless_registrations'][0].get('pppoe_username') == (None if denied else 'subscriber1')
    assert 'never-return' not in str(result)
    assert result['wireless_registrations'][0]['signal_dbm'] == -60


def test_endpoint_enriches_only_visible_fresh_registration_macs(client, owner, monkeypatch):
    from airlink import api
    did = device(client, owner, tower(client, owner))
    uid = client.get('/api/auth/me', headers=owner).json()['id']
    with SessionLocal() as db:
        db.add(SAS4UserConnection(user_id=uid, username='owner-account',
            encrypted_password=cipher().encrypt(b'test').decode()))
        db.get(Device, did).last_poll = now()
        db.add(Metric(device_id=did, values={'wireless_clients': 1, 'wireless_registrations': [
            {'mac_address': MAC, 'interface': 'wlan1', 'ssid': 'North', 'signal_dbm': -60}]}))
        db.commit()
    monkeypatch.setattr(api.registration_username_service, 'lookup', lambda *args: (
        {MAC: 'subscriber1', 'AA:BB:CC:DD:EE:99': 'other-tower-user'}, 'available'))
    result = client.get('/api/devices/'+did+'/wireless-clients', headers=owner)
    assert result.status_code == 200
    assert result.json()['clients'][0]['pppoe_username'] == 'subscriber1'
    assert 'other-tower-user' not in result.text


def test_retained_sas4_usernames_survive_disconnect_and_remain_account_scoped(client, owner, monkeypatch):
    from datetime import timedelta
    from airlink import api, device_telemetry
    from airlink.models import DeviceTelemetrySnapshot, RegistrationUsernameSnapshot
    uid = client.get('/api/auth/me', headers=owner).json()['id']
    mid, manager = user(client, owner, 'manager')
    did = device(client, owner, tower(client, owner, manager=mid))
    with SessionLocal() as db:
        for account, name in [(uid, 'owner-account'), (mid, 'manager-account')]:
            db.add(SAS4UserConnection(user_id=account, username=name,
                encrypted_password=cipher().encrypt(b'test').decode()))
        db.commit()
    clock = now()
    monkeypatch.setattr(api, 'now', lambda: clock)
    matches, status = {MAC: 'subscriber1'}, 'available'
    monkeypatch.setattr(api.registration_username_service, 'lookup', lambda db, user: (
        (matches, status) if user.id == uid else ({}, 'available')))
    path = '/api/devices/' + did + '/wireless-clients'

    def sample(present=True, name=None):
        nonlocal clock
        clock += timedelta(seconds=1)
        row = {'mac_address': MAC, 'ssid': 'North', 'signal_dbm': -60}
        if name:
            row['pppoe_username'] = name
        values = {'api_up': True, 'wireless_registration_source': 'RouterOS API',
                  'wireless_registrations_complete': True, 'wireless_clients': int(present),
                  'wireless_registrations': [row] if present else []}
        with SessionLocal() as db:
            d = db.get(Device, did)
            d.last_poll, d.status = clock, 'online'
            device_telemetry.remember(db, d, values, clock)
            db.add(Metric(device_id=did, collected_at=clock, values=values))
            db.commit()

    sample()
    first = client.get(path, headers=owner).json()['clients'][0]
    assert first['pppoe_username'] == 'subscriber1' and first['pppoe_username_status'] == 'matched'
    observed_at = first['pppoe_username_observed_at']
    sample(False)
    matches = {}
    for status in ['available', 'pending', 'unavailable']:
        row = client.get(path, headers=owner).json()['clients'][0]
        assert row['status'] == 'down'
        assert row['pppoe_username'] == 'subscriber1' and row['pppoe_username_status'] == 'last_known'
        assert row['pppoe_username_observed_at'] == observed_at
        assert row['ssid'] == 'North' and row['signal_dbm'] == -60
    # A new request/DB session uses persisted history, not a dialog's memory.
    with SessionLocal() as db:
        saved = db.get(RegistrationUsernameSnapshot, (did, uid))
        assert saved.clients[MAC]['username'] == 'subscriber1'
        assert 'subscriber1' not in str(db.get(DeviceTelemetrySnapshot, did).fields)
        db.query(Metric).filter(Metric.device_id == did).delete()
        db.commit()
    assert client.get(path, headers=owner).json()['clients'][0]['pppoe_username'] == 'subscriber1'
    assert 'subscriber1' not in client.get(path, headers=manager).text
    assert 'subscriber1' not in client.get('/api/devices', headers=manager).text
    # Revoking ISP Card access suppresses account history immediately.
    client.put('/api/users/'+mid+'/sections', headers=owner, json={'sections': ['towers']}).raise_for_status()
    with SessionLocal() as db:
        db.add(RegistrationUsernameSnapshot(device_id=did, user_id=mid, address='192.0.2.1',
            connection_key='irrelevant', clients={MAC: {'username': 'private-manager', 'observed_at': observed_at}}))
        db.commit()
    assert 'private-manager' not in client.get(path, headers=manager).text
    # Fresh unique matches replace the retained association; ambiguity does not reuse it.
    sample()
    matches, status = {MAC: 'subscriber2'}, 'available'
    assert client.get(path, headers=owner).json()['clients'][0]['pppoe_username'] == 'subscriber2'
    matches = {MAC: None}
    row = client.get(path, headers=owner).json()['clients'][0]
    assert row['pppoe_username'] is None and row['pppoe_username_status'] == 'ambiguous'
    matches = {}
    assert client.get(path, headers=owner).json()['clients'][0]['pppoe_username'] is None
    # Changed credentials invalidate saved associations, including after a restart.
    matches = {MAC: 'subscriber3'}
    client.get(path, headers=owner).raise_for_status()
    matches = {}
    with SessionLocal() as db:
        db.get(SAS4UserConnection, uid).username = 'another-account'
        db.commit()
    assert client.get(path, headers=owner).json()['clients'][0]['pppoe_username'] is None

    matches = {MAC: 'subscriber4'}
    client.get(path, headers=owner).raise_for_status()
    with SessionLocal() as db:
        db.get(Device, did).ip_address = '192.0.2.200'
        db.commit()
    # Even an active lookup cannot attribute an old-address client to a new AP.
    assert client.get(path, headers=owner).json()['clients'][0].get('pppoe_username') is None


def test_direct_pppoe_history_marks_old_values_and_recovers():
    from datetime import timedelta
    from airlink.wireless_clients import remember_clients, client_history_view
    stamp = now()
    device = SimpleNamespace(enabled=True, last_poll=stamp, status='online',
                             ip_address='192.0.2.1', poll_interval=60)
    def readings(rows):
        return {'api_up': True, 'wireless_registration_source': 'RouterOS API',
                'wireless_registrations_complete': True, 'wireless_clients': len(rows),
                'wireless_registrations': rows}
    row = {'mac_address': MAC, 'pppoe_username': 'radio-user', 'signal_dbm': -61}
    first = remember_clients({}, readings([row]), stamp, device.ip_address)
    assert client_history_view(first, device, stamp, stamp)[0]['pppoe_username_status'] == 'matched'
    later = stamp + timedelta(seconds=1)
    missing = remember_clients(first, readings([{'mac_address': MAC}]), later, device.ip_address)
    saved = client_history_view(missing, device, later, later)[0]
    assert saved['pppoe_username'] == 'radio-user' and saved['pppoe_username_status'] == 'last_known'
    assert saved['pppoe_username_observed_at'] == stamp.isoformat()
    down = remember_clients(missing, readings([]), later, device.ip_address)
    assert client_history_view(down, device, later, later)[0]['pppoe_username_status'] == 'last_known'
    recovered = remember_clients(down, readings([{**row, 'pppoe_username': 'updated-user'}]), later, device.ip_address)
    assert client_history_view(recovered, device, later, later)[0]['pppoe_username_status'] == 'matched'
    assert client_history_view(recovered, device, later, None)[0]['pppoe_username_status'] == 'last_known'
