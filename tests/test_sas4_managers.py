import json
from types import SimpleNamespace

import httpx
import pytest

from airlink import sas4, sas4_managers as managers
from airlink.db import SessionLocal
from airlink.models import SAS4UserConnection
from test_api import user


def transport_for(monkeypatch, response, calls, status=200):
    monkeypatch.setattr(sas4, 'wire_payload', lambda data: data)

    def handle(request):
        if request.url.path.endswith('/login'):
            return httpx.Response(200, json={'token': 'test-token'})
        if request.url.path.endswith('/auth'):
            return httpx.Response(200, json={'permissions': ['prm_managers_update']})
        assert request.headers['Authorization'] == 'Bearer test-token'
        calls.append((request.method, request.url.path, json.loads(request.content)))
        return httpx.Response(status, json=response)

    return httpx.MockTransport(handle)


def test_paginated_directory_uses_vendor_api_and_filters_private_fields(monkeypatch):
    calls = []
    transport = transport_for(monkeypatch, {'data': [{
        'id': 7, 'username': 'branch', 'firstname': 'Branch', 'lastname': 'Manager',
        'enabled': 0, 'balance': '1200.50', 'loan_balance': 0, 'users_count': '32',
        'parent_details': {'username': 'regional', 'password': 'NEVER-EXPOSE'},
        'acl_group_details': {'name': 'Reseller'}, 'group_details': {'group_name': 'North'},
        'site_details': {'site_name': 'Main'}, 'password': 'NEVER-EXPOSE', 'token': 'NEVER-EXPOSE',
        'notes': 'NEVER-EXPOSE',
    }], 'total': '29', 'current_page': 2, 'per_page': '25'}, calls)
    result = managers.fetch_managers(SimpleNamespace(username='account'), 'private', 2, 'branch', transport=transport)
    assert calls == [('POST', sas4.API_PATH + 'index/manager', {
        'page': 2, 'count': 25, 'sortBy': 'username', 'direction': 'asc', 'search': 'branch'})]
    assert (result['total'], result['page'], result['last_page']) == (29, 2, 2)
    row = result['managers'][0]
    assert (row['name'], row['parent'], row['role'], row['group'], row['site']) == ('Branch Manager', 'regional', 'Reseller', 'North', 'Main')
    assert (row['enabled'], row['balance'], row['loan_balance'], row['users_count']) == (False, '1200.50', '0', 32)
    assert 'NEVER-EXPOSE' not in json.dumps(result)


def test_missing_values_do_not_become_zero_or_enabled():
    row = managers.manager_record({'id': 1, 'username': 'branch', 'balance': 'NaN', 'loan_balance': True})
    for key in ('enabled', 'balance', 'loan_balance', 'users_count', 'parent', 'role'):
        assert row[key] is None


@pytest.mark.parametrize('body', [
    {'data': {}, 'total': 0},
    {'data': [], 'total': -1},
    {'data': [], 'total': 0, 'per_page': 0},
    {'data': [], 'total': True},
    {'data': [{'id': False, 'username': 'invalid'}], 'total': 1},
    {'data': [{'id': 1, 'username': {}}], 'total': 1},
    {'error': 'permission denied'},
])
def test_invalid_or_denied_data_is_not_reported_as_empty(monkeypatch, body):
    transport = transport_for(monkeypatch, body, [])
    with pytest.raises(sas4.SAS4Error):
        managers.fetch_managers(SimpleNamespace(username='account'), 'private', transport=transport)


def test_valid_empty_result(monkeypatch):
    transport = transport_for(monkeypatch, {'data': [], 'total': 0, 'current_page': 1, 'per_page': 25}, [])
    result = managers.fetch_managers(SimpleNamespace(username='account'), 'private', transport=transport)
    assert result['managers'] == [] and result['last_page'] == 1


def test_directory_uses_own_connection_and_isp_card_permission(client, owner, monkeypatch):
    path = '/api/integrations/sas4/managers'
    first_id, first = user(client, owner, 'manager', 'first-radius-manager')
    _, second = user(client, owner, 'manager', 'second-radius-manager')
    assert client.get(path).status_code == 401
    assert client.get(path, headers=first).status_code == 409
    assert client.put('/api/integrations/sas4', headers=first, json={
        'username': 'first-sas4', 'password': 'first-private'}).status_code == 200
    calls = []

    def fetch(connection, password, page, search, count):
        assert connection.user_id == first_id and connection.username == 'first-sas4'
        assert password == 'first-private'
        calls.append((page, search, count))
        return {'managers': [], 'total': 0, 'page': page, 'last_page': 1}

    monkeypatch.setattr(managers, 'fetch_managers', fetch)
    assert client.get(path + '?page=2&search=%20branch%20&count=10', headers=first).status_code == 200
    assert calls == [(2, 'branch', 10)]
    assert client.get(path, headers=second).status_code == 409
    assert client.get(path, headers=owner).status_code == 409
    for query in ('page=0', 'count=101', 'search=' + 'x' * 201):
        assert client.get(path + '?' + query, headers=first).status_code == 422
    assert client.put('/api/users/' + first_id + '/sections', headers=owner, json={'sections': ['isp_card']}).status_code == 200
    assert client.get(path, headers=first).status_code == 200
    assert client.put('/api/users/' + first_id + '/sections', headers=owner, json={'sections': ['managers']}).status_code == 200
    assert client.get(path, headers=first).status_code == 403
    _, viewer = user(client, owner, 'viewer', 'radius-viewer')
    assert client.get(path, headers=viewer).status_code == 403


def test_credentials_and_upstream_failures_are_actionable(client, owner, monkeypatch):
    path = '/api/integrations/sas4/managers'
    client.put('/api/integrations/sas4', headers=owner, json={'username': 'account', 'password': 'private'})

    def fail(*args):
        raise sas4.SAS4Error('AirLink timed out.')

    monkeypatch.setattr(managers, 'fetch_managers', fail)
    response = client.get(path, headers=owner)
    assert response.status_code == 502 and response.json()['detail'] == 'AirLink timed out.'
    owner_id = client.get('/api/auth/me', headers=owner).json()['id']
    with SessionLocal() as db:
        db.get(SAS4UserConnection, owner_id).encrypted_password = 'broken'
        db.commit()
    response = client.get(path, headers=owner)
    assert response.status_code == 503 and 'password again' in response.json()['detail']
    assert 'private' not in response.text
