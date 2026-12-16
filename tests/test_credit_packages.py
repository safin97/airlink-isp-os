import json
from types import SimpleNamespace

import httpx
import pytest

from airlink import sas4
from test_sas4 import SETTINGS
from test_api import user as make_user


@pytest.mark.parametrize('can_change', [False, True])
def test_manager_packages_use_credit_permissions_and_do_not_mutate(can_change):
    calls = []
    def handle(request):
        calls.append((request.method, request.url.path))
        path = request.url.path
        if path.endswith('/login'):
            return httpx.Response(200, json={'token': 'test-token'})
        assert request.method == 'GET'
        if path.endswith('/auth'):
            permissions = ['prm_users_activate', 'prm_users_activate_credit']
            if can_change: permissions += ['prm_users_change_profile', 'prm_users_change_profile_active']
            return httpx.Response(200, json={'permissions': permissions})
        if path.endswith('/user/7'):
            return httpx.Response(200, json={'status': 200, 'data': {'id': 7, 'profile_id': 3, 'profile_name': 'Basic'}})
        assert path.endswith('/list/profile/0') and can_change
        return httpx.Response(200, json={'data': [{'id': 3, 'name': 'Basic'}, {'id': 4, 'name': 'Plus'}, {'id': -1, 'name': 'Invalid'}]})
    result = sas4.fetch_credit_packages(SimpleNamespace(**SETTINGS), SETTINGS['password'], 7, transport=httpx.MockTransport(handle))
    assert result['can_change'] is can_change
    assert result['items'] == ([{'profile_id': 3, 'name': 'Basic'}, {'profile_id': 4, 'name': 'Plus'}] if can_change else [{'profile_id': 3, 'name': 'Basic'}])
    assert all(method == 'GET' or path.endswith('/login') for method, path in calls)
    assert 'price' not in json.dumps(result)  # No guessed card-retail or manager charge.


def test_card_permission_alone_cannot_read_credit_packages():
    def handle(request):
        if request.url.path.endswith('/login'):
            return httpx.Response(200, json={'token': 'test-token'})
        assert request.url.path.endswith('/auth')
        return httpx.Response(200, json={'permissions': ['prm_users_activate', 'prm_users_activate_card']})
    with pytest.raises(sas4.HTTPException) as error:
        sas4.fetch_credit_packages(SimpleNamespace(**SETTINGS), SETTINGS['password'], 7, transport=httpx.MockTransport(handle))
    assert error.value.status_code == 403


def test_package_endpoint_uses_current_actors_connection(client, owner, monkeypatch):
    actor = client.get('/api/auth/me', headers=owner).json()['id']
    assert client.put('/api/integrations/sas4', headers=owner, json=SETTINGS).status_code == 200
    def choices(connection, password, user_id):
        assert connection.user_id == actor and user_id == 7
        return {'items': [{'profile_id': 3, 'name': 'Basic'}], 'can_change': False, 'profile_id': 3}
    monkeypatch.setattr(sas4, 'fetch_credit_packages', choices)
    path = '/api/integrations/sas4/users/7/recharge/packages'
    assert client.get(path, headers=owner).status_code == 200
    _, viewer = make_user(client, owner, 'viewer', 'package-viewer')
    assert client.get(path, headers=viewer).status_code == 403
