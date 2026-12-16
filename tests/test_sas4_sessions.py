import json
import time
from contextlib import contextmanager
from types import SimpleNamespace
import httpx
import pytest
from airlink import sas4, sas4_sessions as sessions, online_sessions
from airlink.db import SessionLocal
from airlink.models import User, SAS4UserConnection
from test_api import user

ROW = {'radacctid': 91, 'acctsessionid': 'session-91', 'username': 'subscriber',
       'acctstarttime': '2026-12-16 10:00:00', 'acctstoptime': '2026-12-16 11:00:00',
       'acctsessiontime': '3600', 'acctoutputoctets': '1048576', 'acctinputoctets': 0,
       'framedipaddress': '192.0.2.9', 'callingstationid': '00:11:22:33:44:55',
       'nasipaddress': '192.0.2.1', 'nasportid': 'pppoe-1', 'calledstationid': 'ISP',
       'acctterminatecause': 'User-Request', 'profile_details': {'name': '20 Mbps', 'secret': 'PRIVATE'},
       'password': 'PRIVATE', 'nas_details': {'shortname': 'Tower', 'secret': 'PRIVATE'}}


def transport(monkeypatch, rows=None, permissions=None, overrides=None, identity=7):
    monkeypatch.setattr(sas4, 'wire_payload', lambda data: data)
    calls = []
    def handle(request):
        calls.append(request)
        path = request.url.path
        if path.endswith('/login'):
            return httpx.Response(200, json={'token': 'token'})
        if path.endswith('/auth'):
            return httpx.Response(200, json={'permissions': permissions if permissions is not None else ['prm_users_sessions_index']})
        if path.endswith('/user/7'):
            return httpx.Response(200, json={'status': 200, 'data': {'id': identity, 'username': 'subscriber'}})
        assert path.endswith('/index/UserSessions/7') and request.method == 'POST'
        assert json.loads(request.content) == {'page': 2, 'count': 10, 'sortBy': 'acctstarttime', 'direction': 'desc', 'search': ''}
        return httpx.Response(200, json={'data': [ROW] if rows is None else rows, 'total': 11,
            'per_page': 10, 'current_page': 2, 'next_page_url': 'https://untrusted.invalid', **(overrides or {})})
    return httpx.MockTransport(handle), calls


def fetch(mock):
    return sessions.fetch_history(SimpleNamespace(username='reader'), 'secret', 7, page=2, count=10, transport=mock)


def test_history_uses_verified_vendor_route_and_only_accounting_fields(monkeypatch):
    mock, calls = transport(monkeypatch)
    result = fetch(mock)
    row = result['sessions'][0]
    assert row['session_state'] == 'ended'
    assert row['download_bytes'] == 1048576 and row['upload_bytes'] == 0
    assert row['duration_seconds'] == 3600 and row['nas_port'] == 'pppoe-1'
    assert row['termination_cause'] == 'User-Request' and row['profile'] == '20 Mbps'
    assert row['radius_session_id'] == 'session-91' and result['last_page'] == 2
    assert 'PRIVATE' not in json.dumps(result) and 'next_page_url' not in result
    assert len(calls) == 4


@pytest.mark.parametrize('permissions', [[], ['prm_users_update']])
def test_missing_session_permission_rejects_before_user_or_history_request(monkeypatch, permissions):
    mock, calls = transport(monkeypatch, permissions=permissions)
    with pytest.raises(Exception) as exc:
        fetch(mock)
    assert exc.value.status_code == 403
    assert len(calls) == 2


def test_sysadmin_can_read_but_inaccessible_identity_is_never_followed(monkeypatch):
    mock, _ = transport(monkeypatch, permissions=['prm_managers_sysadmin'])
    assert fetch(mock)['total'] == 11
    mock, calls = transport(monkeypatch, identity=8)
    with pytest.raises(sas4.SAS4Error, match='unavailable'):
        fetch(mock)
    assert len(calls) == 3


@pytest.mark.parametrize('overrides', [{'current_page': 1}, {'per_page': 100}, {'total': None},
                                      {'data': None}, {'data': [ROW] * 11}, {'total': 0}])
def test_bad_or_unbounded_pagination_rejected(monkeypatch, overrides):
    mock, _ = transport(monkeypatch, overrides=overrides)
    with pytest.raises(sas4.SAS4Error, match='pagination'):
        fetch(mock)


def test_foreign_username_in_user_scoped_response_is_rejected(monkeypatch):
    mock, _ = transport(monkeypatch, rows=[{**ROW, 'username': 'someone-else'}])
    with pytest.raises(sas4.SAS4Error, match='outside'):
        fetch(mock)


def test_missing_counters_are_not_zero_and_open_sessions_remain_distinct():
    row = sessions.history_record({'acctstoptime': None, 'acctoutputoctets': '0'}, 'subscriber')
    assert row['session_state'] == 'active' and row['ended_at'] is None
    assert row['download_bytes'] == 0 and row['upload_bytes'] is None and row['duration_seconds'] is None
    assert sessions.history_record({}, 'subscriber')['session_state'] == 'unknown'
    for invalid in [True, -1, '-1', 1.5, float('inf'), 'NaN', str(2**64)]:
        assert sessions.integer(invalid) is None
    online = sas4.online_record({**ROW, 'acctstoptime': None, 'user_details': {'id': 7}})
    assert online['session_state'] == 'active' and online['id'] == 7
    assert online['accounting_id'] == '91' and online['session_id'] == 91


def test_current_page_filters_exact_identity_and_preserves_staleness():
    row = {**sas4.online_record({**ROW, 'acctstoptime': None}), 'id': 7, 'secret': 'PRIVATE'}
    snapshot = {'clients': [row, {**row, 'id': 8}, {**row, 'username': 'subscriber-extra'}],
                'collection_status': 'stale', 'fetched_at': 'now'}
    result = sessions.current_page(snapshot, 'subscriber', 7, 1, 10)
    assert result['total'] == 1 and result['collection_status'] == 'stale'
    assert 'PRIVATE' not in json.dumps(result)
    assert sessions.current_page(None, 'subscriber', 7, 1, 10)['total'] is None
    snapshot['clients'] = []
    snapshot['collection_status'] = 'available'
    assert sessions.current_page(snapshot, 'subscriber', 7, 1, 10)['total'] == 0


def test_endpoint_connection_and_permissions(client, owner, monkeypatch):
    route = '/api/integrations/sas4/users/7/sessions?view=history'
    assert client.get(route).status_code == 401
    assert client.get(route, headers=owner).status_code == 409
    for role in ['technician', 'viewer']:
        _, headers = user(client, owner, role)
        assert client.get(route, headers=headers).status_code == 403
    for suffix in ['?view=bad', '?page=0', '?count=101']:
        assert client.get(route.split('?')[0] + suffix, headers=owner).status_code == 422
    _, manager = user(client, owner, 'manager')
    for headers, username in [(owner, 'owner-radius'), (manager, 'manager-radius')]:
        client.put('/api/integrations/sas4', headers=headers, json={'username': username, 'password': 'secret'}).raise_for_status()
    seen = []
    def history(connection, password, *args):
        seen.append(connection.username)
        return {'sessions': [], 'total': 0}
    monkeypatch.setattr(sessions, 'fetch_history', history)
    assert client.get(route, headers=owner).status_code == 200
    assert client.get(route, headers=manager).status_code == 200
    assert seen == ['owner-radius', 'manager-radius']


def test_current_endpoint_uses_only_callers_snapshot(client, owner, monkeypatch):
    uid = client.get('/api/auth/me', headers=owner).json()['id']
    client.put('/api/integrations/sas4', headers=owner, json={'username': 'reader', 'password': 'secret'})
    service = online_sessions.OnlineSessions()
    monkeypatch.setattr(online_sessions, 'service', service)
    @contextmanager
    def session(*args):
        yield None, {}
    monkeypatch.setattr(sas4, 'sas4_session', session)
    monkeypatch.setattr(sessions, 'authorize', lambda *args: 'subscriber')
    row = sas4.online_record({**ROW, 'acctstoptime': None, 'user_details': {'id': 7}})
    with SessionLocal() as db:
        key = online_sessions.connection_key(db.get(User, uid), db.get(SAS4UserConnection, uid))
    service.entries[('other-account', key[1])] = {'clients': [{**row, 'ip_address': 'PRIVATE'}], 'collected': time.monotonic(), 'fetched_at': 'now'}
    route = '/api/integrations/sas4/users/7/sessions'
    result = client.get(route, headers=owner).json()
    assert result['total'] is None and result['collection_status'] == 'unavailable'
    service.entries[key] = {'clients': [row], 'collected': time.monotonic(), 'fetched_at': 'now'}
    result = client.get(route, headers=owner).json()
    assert result['total'] == 1 and 'PRIVATE' not in json.dumps(result)
