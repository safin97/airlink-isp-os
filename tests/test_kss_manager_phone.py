import importlib.util
from pathlib import Path
from datetime import timedelta

import pytest
from alembic.migration import MigrationContext
from alembic.operations import Operations
from sqlalchemy import inspect, select

from airlink import kss_whatsapp as wa
from airlink.db import SessionLocal, engine
from airlink.models import KssManagerPhoneChallenge, ZosStaff, now
from test_zos import boss, office_account
from test_kss_whatsapp import provider, enable, enable_sms, PHONE

BASE = '/api/zos/manager/phone'


def create(client, boss, username='phone-manager', required=True):
    made = client.post('/api/zos/staff', headers=boss, json={
        'name': 'Shop manager', 'username': username, 'password': 'manager-first-pass',
        'role': 'manager', 'phone': '07501234567', 'require_phone_verification': required})
    assert made.status_code == 201, made.text
    signed = client.post('/api/zos/login', json={'username': username, 'password': 'manager-first-pass'})
    assert signed.status_code == 200, signed.text
    return made.json(), {'Authorization': 'Bearer ' + signed.json()['token']}


def start(client, headers, channel='whatsapp'):
    result = client.post(BASE + '/start', headers=headers, json={'channel': channel, 'consent': True})
    assert result.status_code == 202, result.text
    return result.json()['challenge']


def confirm(client, headers, challenge, code='123456'):
    return client.post(BASE + '/confirm', headers=headers, json={'challenge': challenge, 'code': code})


@pytest.mark.parametrize('channel', ['sms', 'whatsapp'])
def test_manager_activation_requires_phone_possession_and_rotates_session(client, boss, provider, channel):
    enable_sms(client, boss, enable(client, boss))
    account, manager = create(client, boss)
    assert account['phone'] == PHONE and account['needs_phone_verification']
    assert not account['phone_verified'] and account['must_change_password']
    assert client.get(BASE + '/status', headers=manager).json() == {
        'phone': PHONE, 'required': True, 'channels': ['sms', 'whatsapp']}
    assert client.get(BASE + '/status').status_code == 401
    assert client.get(BASE + '/status', headers=boss).status_code == 403
    for path in ['/api/zos/kss/apps/mine', '/api/zos/kss/orders/manage', '/api/zos/staff']:
        assert client.get(path, headers=manager).status_code == 403
    # Changing the temporary password cannot bypass phone activation.
    changed = client.post('/api/zos/password', headers=manager,
        json={'current': 'manager-first-pass', 'password': 'manager-second-pass'})
    assert changed.status_code == 200 and changed.json()['needs_phone_verification']
    assert client.get('/api/zos/kss/apps/mine', headers=manager).status_code == 403
    for body in [{'channel': 'sms', 'consent': False}, {'channel': 'call', 'consent': True},
                 {'channel': channel, 'consent': True, 'phone': '+9647500000000'}]:
        assert client.post(BASE + '/start', headers=manager, json=body).status_code == 422
    challenge = start(client, manager, channel)
    assert provider[-1][2] == {'To': PHONE, 'Channel': channel, 'Locale': 'en'}
    assert client.post(BASE + '/start', headers=manager,
                       json={'channel': channel, 'consent': True}).status_code == 429
    assert confirm(client, manager, challenge, '000000').status_code == 400
    result = confirm(client, manager, challenge)
    assert result.status_code == 200, result.text
    assert result.json()['staff']['phone_verified'] and not result.json()['staff']['needs_phone_verification']
    assert 'Bearer ' + result.json()['token'] != manager['Authorization']
    activated = {'Authorization': 'Bearer ' + result.json()['token']}
    assert client.get('/api/zos/kss/apps/mine', headers=activated).status_code == 200
    assert client.get('/api/zos/staff', headers=activated).status_code == 403
    assert client.get('/api/zos/me', headers=manager).status_code == 401
    assert confirm(client, activated, challenge).status_code == 409
    with SessionLocal() as db:
        assert db.get(KssManagerPhoneChallenge, account['id']) is None
        assert db.get(ZosStaff, account['id']).phone_verified_at is not None


def test_challenge_is_bound_to_staff_and_login_session(client, boss, provider):
    enable(client, boss)
    account, manager = create(client, boss)
    _, other = create(client, boss, 'second-manager')
    challenge = start(client, manager)
    calls = len(provider)
    assert confirm(client, other, challenge).status_code == 410
    login = client.post('/api/zos/login', json={'username': 'phone-manager', 'password': 'manager-first-pass'}).json()
    another_session = {'Authorization': 'Bearer ' + login['token']}
    assert confirm(client, another_session, challenge).status_code == 410
    assert len(provider) == calls
    result = confirm(client, manager, challenge)
    assert result.status_code == 200
    assert result.json()['staff']['must_change_password']
    assert client.get('/api/zos/me', headers=another_session).status_code == 401


def test_owner_controls_phone_and_existing_accounts_remain_usable(client, boss, provider):
    old_id, old = office_account(client, boss, 'manager', 'existing-manager')
    assert client.get('/api/zos/me', headers=old).json()['needs_phone_verification'] is False
    assert client.get('/api/zos/kss/apps/mine', headers=old).status_code == 200
    path = '/api/zos/staff/' + old_id + '/phone'
    assert client.put(path, headers=old, json={'phone': PHONE}).status_code == 403
    assert client.put(path, headers=boss, json={'phone': PHONE}).status_code == 409  # service not enabled
    enable(client, boss)
    assert client.put(path, headers=boss, json={'phone': 'bad'}).status_code == 422
    enabled = client.put(path, headers=boss, json={'phone': '07501234567'})
    assert enabled.status_code == 200 and enabled.json()['needs_phone_verification']
    assert client.get('/api/zos/me', headers=old).status_code == 401
    active = client.post('/api/zos/login', json={'username': 'existing-manager', 'password': 'second-pass-2'}).json()
    token = {'Authorization': 'Bearer ' + active['token']}
    assert client.put('/api/zos/staff/' + old_id, headers=boss, json={'status': 'active'}).json()['needs_phone_verification']
    assert client.get('/api/zos/kss/apps/mine', headers=token).status_code == 403
    result = client.put(path, headers=boss, json={'phone': '', 'required': False})
    assert result.status_code == 200 and not result.json()['needs_phone_verification']


@pytest.mark.parametrize('field,value', [('to', '+9647500000000'), ('channel', 'sms'), ('sid', 'VE' + 'f' * 32),
                                      ('service_sid', 'VA' + 'f' * 32), ('account_sid', 'AC' + 'f' * 32)])
def test_provider_mismatch_never_activates(client, boss, provider, monkeypatch, field, value):
    enable(client, boss)
    account, manager = create(client, boss)
    challenge = start(client, manager)
    cloud = wa.cloud
    monkeypatch.setattr(wa, 'cloud', lambda *args, **kwargs: {**cloud(*args, **kwargs), field: value})
    assert confirm(client, manager, challenge).status_code == 503
    with SessionLocal() as db:
        assert db.get(ZosStaff, account['id']).phone_verified_at is None


@pytest.mark.parametrize('change', ['stopped', 'phone', 'role', 'logout'])
def test_changes_during_provider_check_cannot_activate(client, boss, provider, monkeypatch, change):
    enable(client, boss)
    account, manager = create(client, boss)
    challenge = start(client, manager)
    cloud = wa.cloud
    def changed(*args, **kwargs):
        result = cloud(*args, **kwargs)
        if change == 'stopped':
            response = client.put('/api/zos/staff/' + account['id'], headers=boss, json={'status': 'stopped'})
        elif change == 'role':
            response = client.put('/api/zos/staff/' + account['id'], headers=boss, json={'role': 'viewer'})
        elif change == 'logout':
            response = client.post('/api/zos/logout', headers=manager)
        else:
            response = client.put('/api/zos/staff/' + account['id'] + '/phone', headers=boss,
                                  json={'phone': '+9647500000000'})
        assert response.status_code == 200
        return result
    monkeypatch.setattr(wa, 'cloud', changed)
    assert confirm(client, manager, challenge).status_code == 403
    with SessionLocal() as db:
        assert db.get(ZosStaff, account['id']).phone_verified_at is None


@pytest.mark.parametrize('reason', ['expired', 'tries', 'config', 'channel'])
def test_expired_or_disabled_verification_cannot_activate(client, boss, provider, reason):
    cfg = enable(client, boss)
    account, manager = create(client, boss)
    challenge = start(client, manager)
    if reason in ('expired', 'tries'):
        with SessionLocal() as db:
            row = db.get(KssManagerPhoneChallenge, account['id'])
            if reason == 'expired': row.expires_at = now() - timedelta(seconds=1)
            else: row.tries = 5
            db.commit()
    else:
        values = {k: v for k, v in cfg.items() if k not in ('checked', 'whatsapp_checked', 'token_saved')}
        values['daily_limit'] = 101
        if reason == 'channel': values['enabled'] = False
        assert client.put('/api/zos/kss/whatsapp/manage', headers=boss, json=values).status_code == 200
    calls = len(provider)
    assert confirm(client, manager, challenge).status_code == 410
    assert len(provider) == calls


def test_migration_preserves_existing_staff_and_credentials(client, boss):
    staff_id, _ = office_account(client, boss, 'manager', 'migration-manager')
    with SessionLocal() as db:
        row = db.get(ZosStaff, staff_id)
        before = (row.username, row.password_hash, row.status, row.role, row.permissions)
    path = Path(__file__).resolve().parents[1] / 'database/versions/d3f5a7b9c1e4_kss_manager_phone.py'
    spec = importlib.util.spec_from_file_location('manager_phone_migration', path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    with engine.begin() as connection:
        module.op = Operations(MigrationContext.configure(connection))
        module.downgrade()
        module.upgrade()
        assert {c['name'] for c in inspect(connection).get_columns('kss_manager_phone_challenge')} == set(KssManagerPhoneChallenge.__table__.columns.keys())
    with SessionLocal() as db:
        row = db.get(ZosStaff, staff_id)
        assert (row.username, row.password_hash, row.status, row.role, row.permissions) == before
        assert row.phone == '' and not row.phone_verification_required and row.phone_verified_at is None
