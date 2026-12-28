import json

import httpx
import pytest
from redis.exceptions import RedisError

from airlink import api, sas4, sas4_user_actions as actions
from airlink.db import SessionLocal
from airlink.models import AuditLog
from test_api import user

BASE = '/api/integrations/sas4/user-actions'


@pytest.fixture()
def upstream(monkeypatch, client, owner):
    state = {'permissions': set(actions.PERMISSIONS.values()) | {'prm_users_activate_credit', 'prm_users_change_parent'},
             'writes': [], 'fail_at': None, 'reject_at': None, 'cost': '10', 'refund': '3', 'accessible': {7, 8},
             'record': {'id': 7, 'username': 'subscriber', 'profile_id': 3, 'profile_name': 'Basic',
                        'expiration': '2026-01-01 00:00:00', 'status': {'expiration': False},
                        'enabled': 1, 'balance': 20, 'password': 'PRIVATE-SECRET'}}
    monkeypatch.setattr(sas4, 'wire_payload', lambda data: data)

    def handle(request):
        path = request.url.path.removeprefix(sas4.API_PATH)
        if path == 'login':
            return httpx.Response(200, json={'token': 'private-token'})
        if path == 'auth':
            return httpx.Response(200, json={'status': 200, 'permissions': sorted(state['permissions']), 'client': {'id': 1}})
        if request.method == 'GET':
            data = {'index/manager': [{'id': 1, 'username': 'parent'}],
                    'list/profile/0': [{'id': 3, 'name': 'Basic'}, {'id': 4, 'name': 'Fast'}],
                    'resources/login': {'site_currency': 'IQD'},
                    'group': [{'id': 2, 'name': 'North'}], 'site': [{'id': 5, 'name': 'Main'}],
                    'Addon': [{'id': 9, 'name': 'Extra', 'price': '0.5', 'pricing_type': 0}]}
            for i in state['accessible']:
                data[f'user/{i}'] = {**state['record'], 'id': i, 'username': 'subscriber' if i == 7 else 'second'}
                data[f'user/activationData/{i}'] = {'n_required_amount': state['cost'], 'units': 1, 'user_price': '15'}
                data[f'user/debt/{i}'] = {'total': -50, 'debt_for_me': -25}
                data[f'user/refundData/{i}'] = {'refund_amount': state['refund'], 'price': '10', 'remaining_days': 3, 'created_at': '2025-12-01'}
            if path not in data:
                return httpx.Response(200, json={'status': 404})
            return httpx.Response(200, json={'status': 200, 'data': data[path]})
        state['writes'].append((request.method, path, json.loads(request.content) if request.content else None))
        if len(state['writes']) == state['fail_at']:
            raise httpx.ReadTimeout('private upstream content', request=request)
        return httpx.Response(200, json={'status': 400 if len(state['writes']) == state['reject_at'] else 200})

    transport = httpx.MockTransport(handle)
    original = sas4.sas4_session
    monkeypatch.setattr(sas4, 'sas4_session', lambda connection, password, transport_=None: original(connection, password, transport))
    assert client.put('/api/integrations/sas4', headers=owner, json={'username': 'operator', 'password': 'private'}).status_code == 200
    return state


def prepare(client, headers, action, ids=None):
    ids = ([] if action == 'create' else [7]) if ids is None else ids
    response = client.get(BASE + '/' + action, params={'ids': ','.join(map(str, ids))}, headers=headers)
    assert response.status_code == 200, response.text
    assert 'PRIVATE-SECRET' not in response.text
    return response.json()


def submit(client, headers, action, form, values=None):
    return client.request('DELETE' if action == 'delete' else 'POST', BASE + '/' + action, headers=headers,
                          json={'request_id': form['request_id'], 'confirmed': True,
                                'user_ids': form['user_ids'], 'values': values or {}})


@pytest.mark.parametrize('action,values,method,path,expected', [
    ('create', {'username': 'new:sub-1', 'password': 'ExamplePass!', 'confirm_password': 'ExamplePass!', 'profile_id': 3, 'parent_id': 1}, 'POST', 'user', {'username': 'new:sub-1', 'enabled': 1, 'profile_id': 3}),
    ('rename', {'username': 'new.name'}, 'POST', 'user/rename/7', {'new_username': 'new.name'}),
    ('change_password', {'password': 'ExamplePass!', 'confirm_password': 'ExamplePass!'}, 'POST', 'user/password', {'user_id': 7, 'new_password': 'ExamplePass!'}),
    ('enable', {}, 'POST', 'user/enable', {'user_ids': [7]}),
    ('disable', {}, 'POST', 'user/disable', {'user_ids': [7]}),
    ('deposit', {'amount': '12.50'}, 'POST', 'user/deposit', {'amount': '12.50', 'user_username': 'subscriber', 'user_id': 7}),
    ('withdraw', {'amount': '5'}, 'POST', 'user/withdraw', {'amount': '5', 'user_username': 'subscriber'}),
    ('pay_debt', {'amount': '10'}, 'POST', 'user/payDebt', {'amount': '10', 'username': 'subscriber', 'is_loan': False}),
    ('add_traffic', {'amount': '10', 'target': 'rx_mbytes'}, 'POST', 'user/addTraffic', {'amount': 10, 'target': 'rx_mbytes', 'username': 'subscriber'}),
    ('compensate', {'amount': '2', 'target': 'days'}, 'POST', 'compensation', {'amount': 2, 'target': 'days', 'days': 2, 'traffic': 0, 'uptime': 0, 'user_ids': [7]}),
    ('profile', {'profile_id': 4, 'change_type': 'immediate'}, 'POST', 'user/changeProfile', {'profile_id': 4, 'change_type': 'immediate', 'user_id': 7}),
    ('addon', {'addon_id': 9}, 'POST', 'user/addon', {'addon_id': 9, 'user_id': 7}),
    ('cancel', {'refund_comment': 'Requested'}, 'POST', 'user/refund', {'refund_comment': 'Requested', 'user_id': 7}),
    ('delete', {'confirmation': 'subscriber'}, 'DELETE', 'user/7', None),
])
def test_actions_match_vendor_api(client, owner, upstream, action, values, method, path, expected):
    form = prepare(client, owner, action)
    response = submit(client, owner, action, form, values)
    assert response.status_code == 200 and response.json()['ok'], response.text
    assert len(upstream['writes']) == 1
    actual_method, actual_path, payload = upstream['writes'][0]
    assert (actual_method, actual_path) == (method, path)
    if expected is not None:
        for key, value in expected.items():
            assert payload[key] == value
        assert 'PRIVATE-SECRET' not in json.dumps(payload)
    else:
        assert payload is None
    if action in actions.FINANCIAL | {'add_traffic'}:
        assert payload['transaction_id'] == form['request_id']
    with SessionLocal() as db:
        rows = db.query(AuditLog).filter(AuditLog.action.like('sas4.user.%')).all()
        assert [row.action for row in rows] == [f'sas4.user.{action}.requested', f'sas4.user.{action}.completed']
        assert all('ExamplePass!' not in str(row.target) for row in rows)


@pytest.mark.parametrize('action,values', [
    ('deposit', {'amount': '0'}), ('deposit', {'amount': '-1'}), ('deposit', {'amount': 'NaN'}),
    ('deposit', {'amount': '1.234'}), ('deposit', {'amount': True}), ('pay_debt', {'amount': '26'}),
    ('compensate', {'amount': '1.5', 'target': 'days'}), ('compensate', {'amount': '1', 'target': 'invalid'}),
    ('add_traffic', {'amount': '1', 'target': 'invalid'}), ('enable', {'balance': 999}),
    ('profile', {'profile_id': 99, 'change_type': 'immediate'}), ('profile', {'profile_id': 4, 'change_type': 'schedule'}),
    ('addon', {'addon_id': 99}), ('delete', {'confirmation': 'another'}), ('rename', {'username': '../invalid'}),
    ('change_password', {'password': 'a', 'confirm_password': 'b'}),
])
def test_invalid_values_cannot_write(client, owner, upstream, action, values):
    form = prepare(client, owner, action)
    assert submit(client, owner, action, form, values).status_code == 422
    assert not upstream['writes']


def test_permissions_and_account_isolation(client, owner, upstream):
    form = prepare(client, owner, 'deposit')
    upstream['permissions'].remove('prm_users_deposit')
    assert submit(client, owner, 'deposit', form, {'amount': '5'}).status_code == 403
    catalog = client.get(BASE, headers=owner).json()
    assert catalog['actions']['deposit'] is False
    assert catalog['actions']['pay_debt'] is True  # Vendor prm_any semantics.
    mid, manager = user(client, owner, 'manager', 'isp-operator')
    assert client.get(BASE, headers=manager).status_code != 200  # Never inherits owner credentials.
    client.put('/api/integrations/sas4', headers=manager, json={'username': 'branch', 'password': 'private'})
    client.put('/api/users/' + mid + '/sections', headers=owner, json={'sections': ['isp_card'], 'editable_sections': [], 'deletable_sections': []})
    assert not any(client.get(BASE, headers=manager).json()['actions'].values())
    assert submit(client, manager, 'enable', prepare(client, owner, 'enable')).status_code == 403
    deletion = prepare(client, owner, 'delete')
    assert submit(client, manager, 'delete', deletion, {'confirmation': 'subscriber'}).status_code == 403
    client.put('/api/users/' + mid + '/sections', headers=owner, json={'sections': ['isp_card'], 'editable_sections': ['isp_card'], 'deletable_sections': []})
    assert submit(client, manager, 'delete', deletion, {'confirmation': 'subscriber'}).status_code == 403
    assert submit(client, manager, 'enable', prepare(client, owner, 'enable')).status_code == 409  # Review bound to local operator.
    assert not upstream['writes']


def test_deletion_cannot_use_edit_only_post(client, owner, upstream):
    form = prepare(client, owner, 'delete')
    assert client.post(BASE + '/delete', headers=owner, json={'request_id': form['request_id'], 'confirmed': True, 'user_ids': [7], 'values': {'confirmation': 'subscriber'}}).status_code == 405
    assert not upstream['writes']


def test_repeated_and_conflicting_requests(client, owner, upstream):
    form = prepare(client, owner, 'deposit')
    for _ in range(2):
        assert submit(client, owner, 'deposit', form, {'amount': '5'}).json()['ok']
    assert submit(client, owner, 'deposit', form, {'amount': '6'}).status_code == 409
    assert len(upstream['writes']) == 1


@pytest.mark.parametrize('action,change,values', [
    ('addon', 'cost', {'addon_id': 9}), ('cancel', 'refund', {}), ('activate', 'cost', {}),
])
def test_price_and_refund_changes_require_review(client, owner, upstream, action, change, values):
    form = prepare(client, owner, action)
    upstream[change] = '99'
    assert submit(client, owner, action, form, values).status_code == 409
    assert not upstream['writes']


def test_target_changes_and_scope_are_revalidated(client, owner, upstream):
    form = prepare(client, owner, 'enable', [7, 8])
    upstream['record']['username'] = 'renamed'
    # Mock retains a fixed target username: change expiry instead.
    upstream['record']['expiration'] = '2027-01-01 00:00:00'
    assert submit(client, owner, 'enable', form).status_code == 409
    form = prepare(client, owner, 'enable', [7, 8])
    upstream['accessible'].remove(8)
    assert submit(client, owner, 'enable', form).status_code == 502
    assert not upstream['writes']


def test_bulk_activation_partial_result_and_no_replay(client, owner, upstream):
    form = prepare(client, owner, 'activate', [7, 8])
    assert form['summary']['Total activation cost'] == '20'
    upstream['fail_at'] = 2
    response = submit(client, owner, 'activate', form)
    assert response.status_code == 200 and response.json()['ok'] is False
    assert [row['status'] for row in response.json()['results']] == ['completed', 'unconfirmed']
    assert 'private upstream' not in response.text
    replay = submit(client, owner, 'activate', form)
    assert replay.json() == response.json()
    assert len(upstream['writes']) == 2
    assert all(row[2]['units'] == 1 and row[2]['issue_invoice'] is True for row in upstream['writes'])
    transactions = [row[2]['transaction_id'] for row in upstream['writes']]
    assert len(set(transactions)) == 2


def test_bulk_activation_stops_after_first_unconfirmed_write(client, owner, upstream):
    form = prepare(client, owner, 'activate', [7, 8])
    upstream['reject_at'] = 1
    result = submit(client, owner, 'activate', form).json()
    assert [row['status'] for row in result['results']] == ['unconfirmed', 'not_started']
    assert len(upstream['writes']) == 1


@pytest.mark.parametrize('action,values,path,payload', [
    ('enable', {}, 'user/enable', {'user_ids': [7, 8]}),
    ('disable', {}, 'user/disable', {'user_ids': [7, 8]}),
    ('delete', {'confirmation': 'DELETE 2 USERS'}, 'user/bulkDelete', [7, 8]),
    ('compensate', {'target': 'uptime', 'amount': '2'}, 'compensation', {'user_ids': [7, 8], 'uptime': 2}),
])
def test_bulk_vendor_commands(client, owner, upstream, action, values, path, payload):
    result = submit(client, owner, action, prepare(client, owner, action, [7, 8]), values)
    assert result.json()['ok'], result.text
    method, actual_path, actual_payload = upstream['writes'][0]
    assert method == 'POST' and actual_path == path
    if isinstance(payload, list):
        assert actual_payload == payload
    else:
        assert all(actual_payload[key] == value for key, value in payload.items())


def test_active_profile_permissions_and_schedule(client, owner, upstream):
    upstream['record']['status']['expiration'] = True
    assert client.get(BASE + '/profile?ids=7', headers=owner).status_code == 403
    upstream['permissions'].add('prm_users_change_profile_active')
    form = prepare(client, owner, 'profile')
    assert submit(client, owner, 'profile', form, {'profile_id': 4, 'change_type': 'schedule'}).json()['ok']


def test_invalid_confirmation_and_secret_redaction(client, owner, upstream):
    response = client.post(BASE + '/create', headers=owner, json={'request_id': 'bad', 'confirmed': False, 'values': {'password': 'PRIVATE-PASSWORD'}})
    assert response.status_code == 422 and 'PRIVATE-PASSWORD' not in response.text
    assert not upstream['writes']


def test_review_expiration_and_cache_failure_prevent_mutations(client, owner, upstream, monkeypatch):
    form = prepare(client, owner, 'enable')
    api.cache.flushall()
    assert submit(client, owner, 'enable', form).status_code == 409
    form = prepare(client, owner, 'enable')
    def unavailable(*args, **kwargs):
        raise RedisError('private cache info')
    monkeypatch.setattr(api.cache, 'set', unavailable)
    assert submit(client, owner, 'enable', form).status_code == 503
    assert not upstream['writes']


@pytest.mark.parametrize('ids', ['7,7', '0', '-1', 'true', '7,8,9'])
def test_invalid_or_inaccessible_selections(client, owner, upstream, ids):
    assert client.get(BASE + '/enable', params={'ids': ids}, headers=owner).status_code in (422, 502)
    assert not upstream['writes']
