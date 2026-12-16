import pytest
from sqlalchemy import select
from airlink.db import SessionLocal
from airlink.models import User, SAS4UserConnection, AuditLog
from airlink.security import cipher
from conftest import PASSWORD
from test_api import user
from test_access_roles import group

CONNECTION = {'username': 'remote-manager', 'password': 'Remote-only-Secret!'}


def test_create_manager_saves_private_encrypted_connection_atomically(client, owner):
    response = client.post('/api/users', headers=owner, json={
        'username': 'new-manager', 'password': PASSWORD, 'role': 'manager',
        'airlink_connection': CONNECTION})
    assert response.status_code == 201, response.text
    mid = response.json()['id']
    assert response.json()['airlink_connection']['configured'] is True
    with SessionLocal() as db:
        record = db.get(SAS4UserConnection, mid)
        assert record.username == CONNECTION['username']
        assert record.encrypted_password != CONNECTION['password']
        assert cipher().decrypt(record.encrypted_password.encode()).decode() == CONNECTION['password']
        assert CONNECTION['password'] not in str([(x.action, x.target) for x in db.scalars(select(AuditLog))])
    listing = client.get('/api/users', headers=owner)
    assert CONNECTION['password'] not in listing.text + response.text
    assert 'encrypted_password' not in listing.text + response.text
    login = client.post('/api/auth/login', json={'username': 'new-manager', 'password': PASSWORD})
    headers = {'Authorization': 'Bearer ' + login.json()['access_token']}
    assert client.get('/api/integrations/sas4', headers=headers).json()['username'] == CONNECTION['username']
    assert client.get('/api/integrations/sas4', headers=owner).json()['configured'] is False


def test_edit_manager_preserves_blank_password_and_rejects_rebinding(client, owner):
    mid, manager = user(client, owner, 'manager')
    url = '/api/users/' + mid
    assert client.put(url, headers=owner, json={'username': 'manager', 'airlink_connection': CONNECTION}).status_code == 200
    with SessionLocal() as db:
        encrypted = db.get(SAS4UserConnection, mid).encrypted_password
    for extra in [{}, {'airlink_connection': None}, {'airlink_connection': {**CONNECTION, 'password': ''}}]:
        assert client.put(url, headers=owner, json={'username': 'manager', **extra}).status_code == 200
        with SessionLocal() as db:
            assert db.get(SAS4UserConnection, mid).encrypted_password == encrypted
    response = client.put(url, headers=owner, json={'username': 'should-not-change',
        'airlink_connection': {'username': 'different', 'password': ''}})
    assert response.status_code == 422
    with SessionLocal() as db:
        assert db.get(User, mid).username == 'manager'
        assert db.get(SAS4UserConnection, mid).username == CONNECTION['username']
        assert db.get(SAS4UserConnection, mid).encrypted_password == encrypted
    assert client.get('/api/auth/me', headers=manager).status_code == 200
    replacement = {'username': 'different', 'password': 'Replacement-secret!'}
    assert client.put(url, headers=owner, json={'username': 'manager', 'airlink_connection': replacement}).status_code == 200
    with SessionLocal() as db:
        assert cipher().decrypt(db.get(SAS4UserConnection, mid).encrypted_password.encode()).decode() == replacement['password']


@pytest.mark.parametrize('connection', [
    {'username': 'remote'}, {'username': '  ', 'password': 'secret'},
    {**CONNECTION, 'server_url': 'http://other.invalid'},
])
def test_invalid_connection_never_creates_partial_account(client, owner, connection):
    response = client.post('/api/users', headers=owner, json={'username': 'invalid-manager',
        'password': PASSWORD, 'role': 'manager', 'airlink_connection': connection})
    assert response.status_code == 422, response.text
    assert CONNECTION['password'] not in response.text
    with SessionLocal() as db:
        assert db.scalar(select(User).where(User.username == 'invalid-manager')) is None
        assert db.scalar(select(SAS4UserConnection)) is None


def test_connection_requires_manageable_manager_and_not_other_account_types(client, owner):
    mid, manager = user(client, owner, 'manager')
    for role in ['owner', 'technician', 'viewer']:
        response = client.post('/api/users', headers=owner, json={'username': 'invalid-'+role,
            'password': PASSWORD, 'role': role, 'airlink_connection': CONNECTION})
        assert response.status_code == 422
    assert client.put('/api/users/'+mid, headers=manager,
        json={'username': 'manager', 'airlink_connection': CONNECTION}).status_code == 403
    assert client.put('/api/users/'+mid,
        json={'username': 'manager', 'airlink_connection': CONNECTION}).status_code == 401
    assert client.put('/api/users/'+mid, headers=owner,
        json={'username': 'manager', 'role': 'viewer', 'airlink_connection': CONNECTION}).status_code == 422
    with SessionLocal() as db:
        assert db.get(User, mid).role == 'manager'
        assert db.get(SAS4UserConnection, mid) is None


def test_validation_never_echoes_remote_or_account_password(client, owner):
    response = client.post('/api/users', headers=owner, json={'username': 'invalid',
        'password': PASSWORD, 'role': 'manager',
        'airlink_connection': {'username': 'remote', 'password': 'Sensitive!' * 200}})
    assert response.status_code == 422
    assert 'Sensitive!' not in response.text and PASSWORD not in response.text
    assert response.headers['cache-control'] == 'no-store'


def test_delegated_account_admin_can_configure_only_managed_accounts(client, owner):
    admin_role = group(client, owner, 'Account admin', read=('managers', 'isp_card'), edit=('managers',))
    child_role = group(client, owner, 'Client reader', read=('isp_card',), edit=())
    admin_id, _ = user(client, owner, 'manager')
    assert client.put('/api/users/'+admin_id, headers=owner,
        json={'username': 'manager', 'access_role_id': admin_role}).status_code == 200
    auth = client.post('/api/auth/login', json={'username': 'manager', 'password': PASSWORD})
    admin = {'Authorization': 'Bearer '+auth.json()['access_token']}
    response = client.post('/api/users', headers=admin, json={'username': 'child', 'password': PASSWORD,
        'role': 'manager', 'access_role_id': child_role, 'airlink_connection': CONNECTION})
    assert response.status_code == 201, response.text
    child_id = response.json()['id']
    assert client.put('/api/users/'+child_id, headers=admin,
        json={'username': 'child', 'airlink_connection': {**CONNECTION, 'password': 'Changed!'}}).status_code == 200
    owner_id = client.get('/api/auth/me', headers=owner).json()['id']
    assert client.put('/api/users/'+owner_id, headers=admin,
        json={'username': 'owner', 'airlink_connection': CONNECTION}).status_code == 403
    assert client.put('/api/users/'+admin_id, headers=admin,
        json={'username': 'manager', 'airlink_connection': CONNECTION}).status_code == 403
