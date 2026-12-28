import json

import httpx
import pytest
from redis.exceptions import RedisError

from airlink import api, sas4, sas4_manager_actions as actions
from airlink.db import SessionLocal
from airlink.models import AuditLog
from test_api import user

BASE = '/api/integrations/sas4/managers'


@pytest.fixture()
def upstream(monkeypatch, client, owner):
    state = {'permissions': set(actions.PERMISSIONS.values()), 'writes': [], 'fail': False,
             'record': {'id': 7, 'username': 'branch', 'firstname': 'Branch', 'lastname': 'Manager',
                        'enabled': 1, 'acl_group_id': 2, 'parent_id': 1, 'notes': 'keep these notes',
                        'balance': 100, 'mobile_auth_secret': 'PRIVATE-SECRET'}}
    monkeypatch.setattr(sas4, 'wire_payload', lambda data: data)

    def handle(request):
        path = request.url.path.removeprefix(sas4.API_PATH)
        if path == 'login':
            return httpx.Response(200, json={'token': 'test-token'})
        if path == 'auth':
            return httpx.Response(200, json={'permissions': sorted(state['permissions'])})
        if request.method == 'GET':
            data = {'manager/7': state['record'], 'index/acl': [{'id': 2, 'name': 'Reseller'}],
                    'index/manager': [{'id': 1, 'username': 'parent'}, {'id': 7, 'username': 'branch'}],
                    'group': [{'id': 3, 'name': 'North'}], 'site': [{'id': 4, 'name': 'Main'}],
                    'manager/debt/7': {'total': -50, 'debt_for_me': -25}}
            assert path in data, path
            return httpx.Response(200, json={'status': 200, 'data': data[path]})
        if path == 'index/manager':
            return httpx.Response(200, json={'data': [state['record']], 'total': 1, 'current_page': 1, 'per_page': 25})
        state['writes'].append((request.method, path, json.loads(request.content) if request.content else None))
        if state['fail']:
            raise httpx.ReadTimeout('private upstream content', request=request)
        return httpx.Response(200, json={'status': 200})

    transport = httpx.MockTransport(handle)
    original = sas4.sas4_session
    monkeypatch.setattr(sas4, 'sas4_session', lambda connection, password, transport_=None: original(connection, password, transport))
    assert client.put('/api/integrations/sas4', headers=owner, json={'username': 'operator', 'password': 'private'}).status_code == 200
    return state


def prepare(client, headers, action):
    path = BASE + ('/new' if action == 'create' else '/7/actions/' + action)
    response = client.get(path, headers=headers)
    assert response.status_code == 200, response.text
    assert 'PRIVATE-SECRET' not in response.text
    return response.json()


def submit(client, headers, action, form, values):
    body = {'request_id': form['request_id'], 'confirmed': True, 'values': values}
    path = BASE + ('/new' if action == 'create' else '/7' if action == 'delete' else '/7/actions/' + action)
    return client.request('DELETE' if action == 'delete' else 'POST', path, headers=headers, json=body)


@pytest.mark.parametrize('action,values,method,path,expected', [
    ('create', {'username': 'new.branch', 'password': 'ExamplePass!', 'confirm_password': 'ExamplePass!', 'firstname': 'New', 'lastname': 'Branch', 'acl_group_id': 2, 'parent_id': 1}, 'POST', 'manager', {'username': 'new.branch', 'enabled': 1}),
    ('edit', {'firstname': 'Updated'}, 'PUT', 'manager/7', {'firstname': 'Updated', 'notes': 'keep these notes', 'parent_id': 1}),
    ('rename', {'username': 'new.name'}, 'PUT', 'manager/7', {'username': 'new.name'}),
    ('enable', {}, 'PUT', 'manager/7', {'enabled': 1}),
    ('disable', {}, 'PUT', 'manager/7', {'enabled': 0}),
    ('deposit', {'amount': '12.50', 'is_loan': True}, 'POST', 'manager/deposit', {'amount': '12.50', 'is_loan': True, 'manager_id': 7}),
    ('withdraw', {'amount': '5'}, 'POST', 'manager/withdraw', {'amount': '5', 'is_loan': False, 'manager_id': 7}),
    ('pay_debt', {'amount': '10'}, 'POST', 'manager/payDebt', {'amount': '10', 'manager_id': 7}),
    ('add_reward_points', {'amount': '4'}, 'POST', 'manager/addRewardPoints', {'amount': 4}),
    ('deduct_reward_points', {'amount': '3'}, 'POST', 'manager/deductRewardPoints', {'amount': 3}),
    ('assign_group', {'group_id': 3}, 'POST', 'manager/group', {'group_id': 3, 'propagate_managers': False, 'propagate_users': False}),
    ('assign_site', {'site_id': -1, 'propagate_users': True}, 'POST', 'manager/site', {'site_id': -1, 'propagate_users': True}),
    ('delete', {'confirm_username': 'branch'}, 'DELETE', 'manager/7', None),
])
def test_actions_match_vendor_routes_and_payloads(client, owner, upstream, action, values, method, path, expected):
    form = prepare(client, owner, action)
    if action == 'pay_debt':
        assert form['summary']['debt'] == '50' and form['summary']['debt_for_me'] == '25'
    response = submit(client, owner, action, form, values)
    assert response.status_code == 200, response.text
    assert len(upstream['writes']) == 1
    actual_method, actual_path, payload = upstream['writes'][0]
    assert (actual_method, actual_path) == (method, path)
    if expected is not None:
        for key, value in expected.items():
            assert payload[key] == value
        assert 'mobile_auth_secret' not in payload
    else:
        assert payload is None
    if action in actions.FINANCIAL:
        assert payload['transaction_id'] == form['request_id']
    with SessionLocal() as db:
        audit = db.query(AuditLog).filter(AuditLog.action.like('sas4.manager.%')).all()
        assert [row.action for row in audit] == [f'sas4.manager.{action}.requested', f'sas4.manager.{action}.completed']
        assert all('ExamplePass!' not in str(row.target) for row in audit)


@pytest.mark.parametrize('action,values', [
    ('deposit', {'amount': '0'}), ('deposit', {'amount': '-1'}), ('deposit', {'amount': 'NaN'}),
    ('deposit', {'amount': '1.234'}), ('deposit', {'amount': True}), ('add_reward_points', {'amount': '1.5'}),
    ('edit', {'balance': 999}), ('edit', {'password': 'private'}), ('edit', {'acl_group_id': 999}),
    ('edit', {'parent_id': 7}), ('delete', {'confirm_username': 'another'}), ('rename', {'username': '../invalid'}),
])
def test_invalid_values_cannot_write(client, owner, upstream, action, values):
    form = prepare(client, owner, action)
    assert submit(client, owner, action, form, values).status_code == 422
    assert upstream['writes'] == []


def test_remote_permissions_rechecked_on_submit(client, owner, upstream):
    form = prepare(client, owner, 'deposit')
    upstream['permissions'].remove('prm_managers_deposit')
    assert submit(client, owner, 'deposit', form, {'amount': '5'}).status_code == 403
    assert client.get(BASE + '/7/actions/pay_debt', headers=owner).status_code == 403
    listing = client.get(BASE, headers=owner).json()
    assert listing['actions']['deposit'] is False
    assert upstream['writes'] == []


def test_repeated_and_conflicting_requests_do_not_double_charge(client, owner, upstream):
    form = prepare(client, owner, 'deposit')
    for _ in range(2):
        assert submit(client, owner, 'deposit', form, {'amount': '5'}).status_code == 200
    assert submit(client, owner, 'deposit', form, {'amount': '6'}).status_code == 409
    assert len(upstream['writes']) == 1


def test_uncertain_write_is_not_replayed(client, owner, upstream):
    form = prepare(client, owner, 'withdraw')
    upstream['fail'] = True
    result = submit(client, owner, 'withdraw', form, {'amount': '5'})
    assert result.status_code == 502 and 'not confirmed' in result.text
    assert 'private upstream content' not in result.text
    upstream['fail'] = False
    assert submit(client, owner, 'withdraw', form, {'amount': '5'}).status_code == 409
    assert len(upstream['writes']) == 1


def test_local_read_only_and_delete_grants_are_enforced(client, owner, upstream):
    mid, manager = user(client, owner, 'manager', 'isp-operator')
    client.put('/api/integrations/sas4', headers=manager, json={'username': 'branch-operator', 'password': 'private'})
    assert client.put('/api/users/' + mid + '/sections', headers=owner, json={
        'sections': ['isp_card'], 'editable_sections': [], 'deletable_sections': []}).status_code == 200
    form = prepare(client, owner, 'deposit')
    assert submit(client, manager, 'deposit', form, {'amount': '5'}).status_code == 403
    assert client.get(BASE + '/7/actions/edit', headers=manager).status_code == 403
    assert not any(client.get(BASE, headers=manager).json()['actions'].values())
    deletion = prepare(client, owner, 'delete')
    assert submit(client, manager, 'delete', deletion, {'confirm_username': 'branch'}).status_code == 403
    assert client.post(BASE + '/7/actions/delete', headers=owner, json={'request_id': deletion['request_id'], 'confirmed': True}).status_code == 405
    assert upstream['writes'] == []


def test_confirmation_and_validation_do_not_echo_passwords(client, owner, upstream):
    response = client.post(BASE + '/new', headers=owner, json={'request_id': 'bad', 'confirmed': False, 'values': {'password': 'PRIVATE-PASSWORD'}})
    assert response.status_code == 422 and 'PRIVATE-PASSWORD' not in response.text
    assert upstream['writes'] == []


def test_cache_failure_prevents_write(client, owner, upstream, monkeypatch):
    form = prepare(client, owner, 'deposit')
    def unavailable(*args, **kwargs):
        raise RedisError('unavailable')
    monkeypatch.setattr(api.cache, 'set', unavailable)
    assert submit(client, owner, 'deposit', form, {'amount': '5'}).status_code == 503
    assert upstream['writes'] == []
