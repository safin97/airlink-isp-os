from datetime import timedelta
import pytest
from airlink import client_portal as portal, sas4
from airlink.db import SessionLocal
from airlink.models import KssInternetLink, now
from airlink.security import cipher
from test_client_portal import configured as isp_configured, HEADERS, login, phone_directory
from test_zos import boss
from test_kss_apps import app_list, APPS
from test_zos import customer

PHONE = '07500000000'


@pytest.fixture
def configured(client, boss, isp_configured, monkeypatch):
    response=client.put(APPS+'/manage',headers=boss,json=app_list())
    assert response.status_code==200,response.text
    phone_directory(monkeypatch, [{'id': 7, 'username': 'subscriber', 'phone': PHONE}])
    return isp_configured


P = '/api/zos/kss/internet'


def link(client, headers, **overrides):
    options = client.get(P + '/login-options', headers=headers)
    assert options.status_code == 200, options.text
    return client.post(P + '/login', headers={**headers, **HEADERS}, json={
        'phone': PHONE, 'password': '123',
        'challenge_id': options.json()['challenge_id'], **overrides})


def test_login_options_ask_only_for_the_phone_number(client, owner, configured):
    options = client.get(P + '/login-options', headers=customer(client)).json()
    assert options['phone_only'] is True and options['shared_phone_password'] is True
    assert options['prefill_phone_password'] is True
    assert options['captcha_image'] is None and options['auto_login'] is False


@pytest.mark.parametrize('phone', [PHONE, '+9647500000000', '0750 000 0000'])
def test_phone_and_fixed_password_link_without_exposing_tokens(client, owner, configured, phone):
    me = customer(client)
    assert client.get(P + '/account', headers=me).status_code == 401
    result = link(client, me, phone=phone)
    assert result.status_code == 200, result.text
    assert result.json()['username'] == 'subscriber' and result.json()['linked']
    assert 'set-cookie' not in result.headers and 'PRIVATE' not in result.text
    data = client.get(P + '/account', headers=me)
    assert data.status_code == 200 and data.json()['username'] == 'subscriber'
    assert data.json()['can_recharge'] is True and 'PRIVATE' not in data.text
    assert client.get('/api/client/account').status_code == 401
    with SessionLocal() as db:
        row = db.query(KssInternetLink).one()
        assert PHONE not in row.encrypted_token and portal.PHONE_SESSION_PREFIX not in row.encrypted_token


@pytest.mark.parametrize('body', [
    {'password': '124'}, {'password': 'PPPOE-PASSWORD'}, {'phone': '07500000001'}, {'phone': 'bad'}])
def test_wrong_password_or_unknown_phone_is_refused(client, owner, configured, body):
    result = link(client, customer(client), **body)
    assert result.status_code == 401
    with SessionLocal() as db:
        assert db.query(KssInternetLink).count() == 0


def test_username_login_is_no_longer_accepted(client, owner, configured):
    assert link(client, customer(client), username='subscriber').status_code == 422


def test_shared_or_changed_phone_cannot_link(client, owner, configured, monkeypatch):
    phone_directory(monkeypatch, [{'id': 7, 'username': 'subscriber', 'phone': PHONE},
                                  {'id': 8, 'username': 'other', 'phone': '+9647500000000'}])
    assert link(client, customer(client)).status_code == 401
    phone_directory(monkeypatch, [{'id': 7, 'username': 'subscriber', 'phone': PHONE}])
    monkeypatch.setattr(portal, 'validate_customer', lambda *a: {'username': 'subscriber', 'phone': '07500000001'})
    assert link(client, customer(client, '07701230001')).status_code == 401


def test_kss_link_never_uses_another_customer_cookie_or_caller_subscriber_id(client, owner, configured):
    me = customer(client); other = customer(client, '07701230001')
    login(client)  # Separate portal cookie is not KSS proof.
    assert client.get(P + '/account').status_code == 401
    assert client.get(P + '/login-options', headers=owner).status_code == 401
    assert link(client, me, subscriber_id=8).status_code == 422
    assert link(client, me).status_code == 200
    assert client.get(P + '/account', headers=other).status_code == 401
    assert client.get(P + '/link', headers=other).json()['linked'] is False
    assert link(client, other).status_code == 200
    assert client.get(P + '/account', headers=other).json()['username'] == 'subscriber'
    assert client.get(P + '/account', headers=me).status_code == 200
    assert client.get('/api/client/account').status_code == 200


def test_shared_subscription_links_and_disconnects_are_independent(client, owner, configured):
    accounts = [customer(client, phone) for phone in ('07701230000', '07701230001', '07701230002')]
    for headers in accounts:
        assert client.get(P+'/account', headers=headers).status_code == 401
        assert link(client, headers).status_code == 200
    with SessionLocal() as db:
        links = db.query(KssInternetLink).all()
        assert len(links) == 3
        assert len({row.customer_id for row in links}) == 3
        assert {row.subscriber_id for row in links} == {7}
        existing = {row.customer_id: row.encrypted_token for row in links}
    # Reconnecting one account changes only its own proof, never another account's link.
    assert link(client, accounts[0]).status_code == 200
    with SessionLocal() as db:
        links = db.query(KssInternetLink).all()
        assert len(links) == 3
        assert sum(row.encrypted_token == existing[row.customer_id] for row in links) == 2
    assert client.post(P+'/logout', headers={**accounts[0], **HEADERS}).status_code == 200
    assert client.get(P+'/account', headers=accounts[0]).status_code == 401
    for headers in accounts[1:]:
        assert client.get(P+'/link', headers=headers).json()['linked'] is True
        account = client.get(P+'/account', headers=headers)
        assert account.status_code == 200 and account.json()['username'] == 'subscriber'
    assert client.post('/api/zos/customer/logout', headers=accounts[1]).status_code == 200
    assert client.get(P+'/account', headers=accounts[1]).status_code == 401
    assert client.get(P+'/account', headers=accounts[2]).status_code == 200
    with SessionLocal() as db:
        assert db.query(KssInternetLink).count() == 2


def test_shared_subscription_migration_preserves_links_and_refuses_lossy_downgrade(client, owner, configured):
    import importlib.util
    from pathlib import Path
    from alembic.migration import MigrationContext
    from alembic.operations import Operations
    from sqlalchemy import inspect, select
    from airlink.db import engine
    first = customer(client)
    second = customer(client, '07701230001')
    assert link(client, first).status_code == 200
    path = Path(__file__).resolve().parents[1] / 'database/versions/e9a1b3c5d7f0_kss_shared_internet.py'
    spec = importlib.util.spec_from_file_location('shared_internet_migration', path)
    migration = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(migration)
    with engine.begin() as connection:
        migration.op = Operations(MigrationContext.configure(connection))
        before = connection.execute(select(KssInternetLink.__table__)).all()
        migration.downgrade()
        assert any(c['name'] == 'uq_kss_internet_subscriber'
                   for c in inspect(connection).get_unique_constraints('kss_internet_link'))
        migration.upgrade()
        assert connection.execute(select(KssInternetLink.__table__)).all() == before
        schema = inspect(connection)
        assert schema.get_pk_constraint('kss_internet_link')['constrained_columns'] == ['customer_id']
        assert {(f['referred_table'], f['options'].get('ondelete')) for f in schema.get_foreign_keys('kss_internet_link')} == {
            ('zos_customer', 'CASCADE'), ('users', 'CASCADE')}
        indexes = schema.get_indexes('kss_internet_link')
        assert any(i['name'] == 'ix_kss_internet_subscriber' and not i['unique'] for i in indexes)
    assert link(client, second).status_code == 200
    with engine.begin() as connection:
        migration.op = Operations(MigrationContext.configure(connection))
        before = connection.execute(select(KssInternetLink.__table__)).all()
        with pytest.raises(RuntimeError, match='Multiple KSS accounts'):
            migration.downgrade()
        assert connection.execute(select(KssInternetLink.__table__)).all() == before
    for headers in (first, second):
        assert client.get(P+'/account', headers=headers).status_code == 200


def test_shared_accounts_see_one_existing_fib_checkout_without_duplicate_charges(client, owner, configured, monkeypatch):
    from airlink import payments
    from airlink.models import ClientPortalSettings, RechargePayment
    from test_payments import encrypted
    accounts = [customer(client), customer(client, '07701230001')]
    unrelated = customer(client, '07701230002')
    for headers in accounts:
        assert link(client, headers).status_code == 200
    monkeypatch.setattr(portal, 'bank_payments_enabled', True)
    def unexpected_charge(*args, **kwargs):
        raise AssertionError('Shared subscribers must reuse the existing checkout')
    monkeypatch.setattr(payments, 'create_provider_payment', unexpected_charge)
    payment_id = 'c'*32
    with SessionLocal() as db:
        config = db.get(ClientPortalSettings, 1)
        db.add(RechargePayment(id=payment_id, user_id=config.owner_id,
            sas4_user_id=7, sas4_username=config.sas4_username, provider='fib',
            environment='sandbox', encrypted_credentials=encrypted(), status='pending',
            amount='25000', currency='IQD', quote={'fulfillment': 'radius_pin'},
            checkout={'code': 'SIMULATED-PAYMENT'}))
        db.commit()
    for index, headers in enumerate(accounts):
        result = client.post(P+'/payments', headers={**headers, **HEADERS}, json={
            'transaction_id': ('a' if index == 0 else 'b')*32, 'expected_amount': '25000',
            'expected_profile_id': 3, 'radius_card_id': 42, 'radius_series': 'SERIES-1'})
        assert result.status_code == 200, result.text
        assert result.json()['id'] == payment_id and result.json()['status'] == 'pending'
        assert client.get(P+'/payments', headers=headers).json()[0]['id'] == payment_id
        assert client.get(P+'/payments/'+payment_id, headers=headers).status_code == 200
    assert client.get(P+'/payments/'+payment_id, headers=unrelated).status_code == 401
    assert client.post(P+'/logout', headers={**accounts[0], **HEADERS}).status_code == 200
    assert client.get(P+'/payments/'+payment_id, headers=accounts[0]).status_code == 401
    assert client.get(P+'/payments/'+payment_id, headers=accounts[1]).status_code == 200
    with SessionLocal() as db:
        assert db.query(RechargePayment).count() == 1


def test_isp_link_challenge_is_bound_to_customer_one_use_and_same_origin(client, owner, configured):
    me = customer(client); other = customer(client, '07701230001')
    options = client.get(P + '/login-options', headers=me).json()
    body = {'phone': PHONE, 'password': '123', 'challenge_id': options['challenge_id']}
    assert client.post(P+'/login',headers=me,json=body).status_code==403
    assert client.post(P+'/login',headers={**me,**HEADERS,'Origin':'https://other.example'},json=body).status_code==403
    assert client.post(P+'/login',headers={**other,**HEADERS},json=body).status_code==401
    assert client.post(P+'/login',headers={**me,**HEADERS},json=body).status_code==401
    assert link(client,me).status_code==200


def test_phone_links_stay_until_manual_disconnect(client, owner, configured, monkeypatch):
    me=customer(client);assert link(client,me).status_code==200
    assert client.get(P+'/link',headers=me).json()['expires_at'] is None
    # Time passing and portal settings changes never sign the customer out.
    with SessionLocal() as db:
        row=db.query(KssInternetLink).one();row.expires_at=now()-timedelta(days=400);db.commit()
    assert client.put('/api/client-portal',headers=owner,json={'enabled':True,'subscriber_networks':[]}).status_code==200
    assert client.get(P+'/link',headers=me).json()['verification_required'] is False
    assert client.get(P+'/account',headers=me).status_code==200
    # An AirLink outage is reported as temporary and keeps the link.
    with monkeypatch.context() as m:
        def down(*a):
            raise sas4.httpx.ConnectError('down')
        m.setattr(portal, 'validate_customer', down)
        assert client.get(P+'/account',headers=me).status_code==503
    assert client.get(P+'/account',headers=me).status_code==200
    assert client.post(P+'/logout',headers={**me,**HEADERS}).status_code==200
    assert client.get(P+'/link',headers=me).json()['linked'] is False
    assert client.get(P+'/account',headers=me).status_code==401


def test_subscriber_phone_and_provider_access_are_rechecked(client, owner, configured, monkeypatch):
    me=customer(client);assert link(client,me).status_code==200
    configured['enabled']=False
    assert client.get(P+'/account',headers=me).status_code==401
    configured['enabled']=True
    with monkeypatch.context() as m:
        m.setattr(portal, 'validate_customer', lambda *a: {'username': 'subscriber', 'phone': '07500000001'})
        assert client.get(P+'/account',headers=me).status_code==401
    assert client.get(P+'/account',headers=me).status_code==200


def test_links_made_with_an_isp_login_keep_working_until_they_expire(client, owner, configured):
    me=customer(client);assert link(client,me).status_code==200
    with SessionLocal() as db:
        row=db.query(KssInternetLink).one()
        row.encrypted_token=cipher().encrypt(b'PRIVATE-NATIVE-TOKEN').decode();db.commit()
    assert client.get(P+'/account',headers=me).json()['can_recharge'] is True
    configured['permissions']=[]
    assert client.get(P+'/account',headers=me).json()['can_recharge'] is False
    configured['id']=99
    assert client.get(P+'/account',headers=me).status_code==401
    configured['id']=7
    with SessionLocal() as db:
        row=db.query(KssInternetLink).one();row.expires_at=now()-timedelta(seconds=1);db.commit()
    assert client.get(P+'/link',headers=me).json()['verification_required'] is True


def test_unlink_and_kss_logout_revoke_linked_access_without_changing_isp_account(client, owner, configured):
    me=customer(client);assert link(client,me).status_code==200
    assert client.post('/api/zos/customer/logout',headers=me).status_code==200
    assert client.get(P+'/account',headers=me).status_code==401
    # Verify disconnect remains available when provider access is disabled.
    from test_zos import bearer
    signed=client.post('/api/zos/customer/login',json={'phone':'07701230000','password':'customer-1'})
    assert signed.status_code==200,signed.text
    headers=bearer(signed.json()['token'])
    client.put('/api/client-portal',headers=owner,json={'enabled':False,'subscriber_networks':[]})
    assert client.post(P+'/logout',headers={**headers,**HEADERS}).status_code==200
    with SessionLocal() as db:assert db.query(KssInternetLink).count()==0
    assert configured['enabled'] is True


def test_linked_recharge_rejects_direct_pins_without_changing_subscription(client, owner, configured, monkeypatch):
    me=customer(client);assert link(client,me).status_code==200
    calls=[]
    def recharge(identity,data,actor,db):
        calls.append((identity,data.pin));return {'recharged':True}
    monkeypatch.setattr(sas4,'recharge_user_card',recharge)
    body={'pin':'ISOLATED-TEST-PIN','transaction_id':'a'*32,'expected_profile_id':3}
    assert client.post(P+'/recharge',headers={**me,**HEADERS},json={**body,'customer_id':999}).status_code==422
    assert client.post(P+'/recharge',headers=HEADERS,json=body).status_code==401
    assert client.post(P+'/recharge',headers=me,json=body).status_code==403
    result=client.post(P+'/recharge',headers={**me,**HEADERS},json=body)
    assert result.status_code==403,result.text
    assert 'only through FIB Bank' in result.json()['detail']
    assert calls==[]


@pytest.mark.parametrize('package_profile_id', [None, 4])
def test_linked_checkout_uses_fib_and_verified_subscriber_only(client, owner, configured, monkeypatch, package_profile_id):
    from airlink import payments
    from airlink.models import RechargePayment
    me = customer(client)
    assert link(client, me).status_code == 200
    monkeypatch.setattr(portal, 'bank_payments_enabled', True)
    calls = []
    def begin(subscriber_id, data, actor, db, package_profile_id=None):
        calls.append((subscriber_id, data.provider, package_profile_id))
        return {'id': data.transaction_id, 'status': 'pending'}
    monkeypatch.setattr(payments, 'begin_payment', begin)
    monkeypatch.setattr(payments, 'begin_customer_payment', begin)
    body = {'transaction_id': 'a'*32, 'expected_amount': '25000',
            'expected_profile_id': 3, 'radius_card_id': 42, 'radius_series': 'SERIES-1'}
    if package_profile_id is not None:
        body['package_profile_id'] = package_profile_id
    for extra in [{'provider': 'fastpay'}, {'provider': 'cash'}, {'customer_id': 999}, {'pin': 'UNPAID-PIN'}]:
        result = client.post(P+'/payments', headers={**me, **HEADERS}, json={**body, **extra})
        assert result.status_code == 422, result.text
    assert calls == []
    result = client.post(P+'/payments', headers={**me, **HEADERS}, json=body)
    assert result.status_code == 200, result.text
    assert result.json()['status'] == 'pending'
    assert calls == [(7, 'fib', package_profile_id)]
    # No real bank payment or subscription activation occurs in this test.
    with SessionLocal() as db:
        assert db.query(RechargePayment).count() == 0


def test_unavailable_fib_never_suggests_pin_recharge(client, owner, configured, monkeypatch):
    me = customer(client)
    assert link(client, me).status_code == 200
    monkeypatch.setattr(portal, 'bank_payments_enabled', False)
    def forbidden(*args, **kwargs):
        raise AssertionError('Unavailable FIB must not create a payment')
    monkeypatch.setattr(portal, 'checkout', forbidden)
    result = client.post(P+'/payments', headers={**me, **HEADERS}, json={
        'transaction_id': 'a'*32, 'expected_amount': '25000',
        'expected_profile_id': 3, 'radius_card_id': 42, 'radius_series': 'SERIES-1'})
    assert result.status_code == 503, result.text
    assert result.json()['detail'] == 'FIB Bank recharge is not available right now. Please contact AirLink.'
