from datetime import timedelta
from types import SimpleNamespace
from uuid import uuid4
from concurrent.futures import ThreadPoolExecutor
import pytest
from sqlalchemy import func
from airlink import payments
from airlink.db import SessionLocal
from airlink.models import (KssWalletAccount, KssWalletPosting, KssWalletTransaction,
                           KssWalletFunding, KssOrder, KssCustomerProfile, ZosCustomer, now)
from test_zos import boss, customer, office_account
from test_kss_apps import app_list
from test_kss_ads import words

S = '/api/zos/kss/superapp'
W = '/api/zos/kss/wallet'
A = '/api/zos/kss/apps'


def catalog(client, boss):
    r = client.put(A + '/manage', headers=boss, json=app_list({'id': 'shop', 'mode': 'items', 'name': words('Market')}))
    assert r.status_code == 200, r.text
    return r.json()


def enable(client, boss, **extra):
    r = client.put(W + '/manage', headers=boss, json={'enabled': True, 'transfers': True, **extra})
    assert r.status_code == 200, r.text


@pytest.fixture
def bank(monkeypatch):
    state = {'status': 'pending', 'creates': 0}
    monkeypatch.setattr(payments, 'shared_gateway', lambda db, provider: SimpleNamespace(environment='production', encrypted_credentials='test-only'))
    def create(order):
        state['creates'] += 1
        return str(uuid4()), {'code': 'TEST ONLY'}
    monkeypatch.setattr(payments, 'create_provider_payment', create)
    monkeypatch.setattr(payments, 'verify_provider_payment', lambda order: state['status'])
    return state


def fund(client, token, bank, amount=100000):
    data = {'amount_iqd': amount, 'idempotency_key': uuid4().hex}
    response = client.post(W + '/funding', headers=token, json=data)
    assert response.status_code == 200, response.text
    identity = response.json()['id']
    bank['status'] = 'paid'
    r = client.post(W + '/funding/' + identity + '/verify', headers=token)
    assert r.json()['status'] == 'credited', r.text
    return identity


def test_config_catalog_preserves_existing_and_owner_permissions(client, boss):
    catalog(client, boss)
    cfg = client.get(S + '/config').json()
    assert cfg['shortcuts'] and all(s['app_id'] in ('', 'zos', 'section-airlink-company') for s in cfg['shortcuts'])
    _, manager = office_account(client, boss, 'manager', 'super-manager')
    assert client.get(S + '/manage', headers=manager).status_code == 403
    assert client.get(S + '/report').status_code == 401
    assert client.put(S + '/manage', headers=boss, json={k: v for k, v in cfg.items() if k != 'refresh_seconds'}).status_code == 200
    assert client.put(S + '/manage', headers=boss, json={k: v for k, v in cfg.items() if k != 'refresh_seconds'}).status_code == 409
    assert client.get(S + '/audit', headers=boss).json()['entries'][0]['action'] == 'shell.publish'


def test_internet_shortcut_opens_the_section_holding_airlink(client, boss):
    catalog(client, boss)
    cfg = client.get(S + '/config').json()
    internet = next(s for s in cfg['shortcuts'] if s['id'] == 'internet')
    apps = {a['id']: a for a in client.get(A).json()['apps']}
    assert internet['action'] == 'section'
    assert apps[internet['app_id']]['mode'] == 'section'
    assert apps['airlink-company']['parent'] == internet['app_id']
    body = {k: v for k, v in cfg.items() if k != 'refresh_seconds'}
    for wrong in ({**internet, 'app_id': 'airlink-company'}, {**internet, 'action': 'app'}, {**internet, 'app_id': ''}):
        shortcuts = [wrong if s['id'] == 'internet' else s for s in cfg['shortcuts']]
        assert client.put(S + '/manage', headers=boss, json={**body, 'shortcuts': shortcuts}).status_code == 422
    assert client.put(S + '/manage', headers=boss, json=body).status_code == 200


def test_food_shortcut_opens_the_section_holding_restaurant(client, boss):
    food_section = {'id': 'section-food', 'mode': 'section', 'name': words('Food')}
    restaurant = {'id': 'restaurant', 'mode': 'items', 'name': words('Restaurant'), 'parent': 'section-food'}
    burgers = {'mode': 'items', 'name': words('Burgers'), 'parent': 'section-food'}
    saved = client.put(A + '/manage', headers=boss, json=app_list(food_section, restaurant, burgers))
    assert saved.status_code == 200, saved.text
    food = next(s for s in client.get(S + '/config').json()['shortcuts'] if s['id'] == 'food')
    assert (food['action'], food['app_id']) == ('section', 'section-food')
    apps = client.get(A).json()['apps']
    assert sorted(a['name']['en'] for a in apps if a.get('parent') == food['app_id']) == ['Burgers', 'Restaurant']


def test_food_shortcut_opens_restaurants_own_section_by_default(client, boss):
    # Every app sits in a section; a Restaurant saved without one gets its own.
    lone = {'id': 'restaurant', 'mode': 'items', 'name': words('Restaurant'), 'parent': ''}
    assert client.put(A + '/manage', headers=boss, json=app_list(lone)).status_code == 200
    apps = {a['id']: a for a in client.get(A).json()['apps']}
    food = next(s for s in client.get(S + '/config').json()['shortcuts'] if s['id'] == 'food')
    assert apps['restaurant']['parent'] == 'section-restaurant'
    assert (food['action'], food['app_id']) == ('section', 'section-restaurant')
    assert apps[food['app_id']]['mode'] == 'section'


def test_pharmacy_shortcut_opens_the_section_holding_pharmacy(client, boss):
    section = {'id': 'section-pharmacy', 'mode': 'section', 'name': words('Pharmacy')}
    pharmacy = {'id': 'pharmacy', 'mode': 'items', 'name': words('Pharmacy'), 'parent': 'section-pharmacy'}
    other = {'mode': 'items', 'name': words('Ahmed pharmacy'), 'parent': 'section-pharmacy'}
    saved = client.put(A + '/manage', headers=boss, json=app_list(section, pharmacy, other))
    assert saved.status_code == 200, saved.text
    shortcut = next(s for s in client.get(S + '/config').json()['shortcuts'] if s['id'] == 'pharmacy')
    assert (shortcut['action'], shortcut['app_id']) == ('section', 'section-pharmacy')
    apps = client.get(A).json()['apps']
    assert sorted(a['name']['en'] for a in apps if a.get('parent') == shortcut['app_id']) == ['Ahmed pharmacy', 'Pharmacy']


def test_preferences_profile_notifications_and_access(client, boss):
    catalog(client, boss)
    one, two = customer(client), customer(client, '07701230001')
    user = client.get(S + '/me', headers=one).json()
    body = {'favorites': ['shop'], 'shortcuts': ['taxi'], 'version': user['version'], 'language': 'ar', 'appearance': 'night'}
    assert client.put(S + '/preferences', headers=one, json=body).status_code == 200
    assert client.put(S + '/preferences', headers=one, json=body).status_code == 409
    assert client.get(S + '/me', headers=two).json()['preferences'] == {}
    assert client.put(S + '/profile', headers=one, json={'name': 'New name', 'avatar': 'javascript:alert(1)'}).status_code == 422
    assert client.put(S + '/profile', headers=one, json={'name': 'New name'}).json()['name'] == 'New name'
    n = client.post(S + '/notifications/manage', headers=boss, json={'title': words('News'), 'app_id': 'shop'}).json()
    assert client.get(S + '/me', headers=one).json()['unread'] == 1
    assert client.post(S + '/notifications/seen', headers=one).status_code == 200
    assert client.get(S + '/me', headers=one).json()['unread'] == 0
    assert client.get(S + '/me', headers=two).json()['unread'] == 1
    assert client.delete(S + '/notifications/manage/' + n['id'], headers=one).status_code in (401, 403)
    assert client.delete(S + '/notifications/manage/' + n['id'], headers=boss).status_code == 200
    assert client.post(S + '/visits/shop', headers=one).status_code == 200
    client.post(S + '/visits/shop', headers=one)
    assert client.get(S + '/report', headers=boss).json()['usage'] == [{'app_id': 'shop', 'launches': 1}]


def test_large_catalog_and_service_access_rules(client, boss):
    result = client.put(A + '/manage', headers=boss, json=app_list(*[{'id': 'service-' + str(i), 'name': words('Service ' + str(i)), 'mode': 'items'} for i in range(130)]))
    assert result.status_code == 200, result.text
    data = result.json()
    service = next(a for a in data['apps'] if a['id'] == 'service-1')
    service['access'] = 'authenticated'
    assert client.put(A + '/manage', headers=boss, json=data).status_code == 200
    assert client.get(A + '/service-1/items').status_code == 401
    token = customer(client)
    assert client.get(A + '/service-1/items', headers=token).status_code == 200
    data = client.get(A + '/manage', headers=boss).json()
    next(a for a in data['apps'] if a['id'] == 'service-1')['maintenance'] = True
    assert client.put(A + '/manage', headers=boss, json=data).status_code == 200
    assert client.get(A + '/service-1/items', headers=token).status_code == 503
    data = client.get(A + '/manage', headers=boss).json()
    next(a for a in data['apps'] if a['id'] == 'service-1')['active'] = False
    client.put(A + '/manage', headers=boss, json=data)
    assert not any(a['id'] == 'service-1' for a in client.get(A).json()['apps'])
    assert client.get(A + '/service-1/items', headers=token).status_code == 404


def test_wallet_disabled_without_credentials_and_owner_enable(client, boss):
    token = customer(client)
    assert client.get(W, headers=token).json()['balance_iqd'] == 0
    assert client.post(W + '/funding', headers=token, json={'amount_iqd': 10000, 'idempotency_key': uuid4().hex}).status_code == 409
    assert client.put(W + '/manage', headers=boss, json={'enabled': True, 'deposits': True}).status_code == 409
    assert client.put(W + '/manage', headers=token, json={'enabled': True}).status_code in (401, 403)
    assert client.put(W + '/balance', headers=boss, json={'balance': 100000}).status_code in (404, 405)


def test_verified_funding_is_idempotent_and_never_credits_pending(client, boss, bank):
    token = customer(client)
    enable(client, boss, deposits=True)
    data = {'amount_iqd': 50000, 'idempotency_key': uuid4().hex}
    row = client.post(W + '/funding', headers=token, json=data).json()
    assert client.post(W + '/funding', headers=token, json=data).json()['id'] == row['id']
    assert bank['creates'] == 1
    assert client.post(W + '/funding/' + row['id'] + '/verify', headers=token).json()['status'] == 'pending'
    assert client.get(W, headers=token).json()['balance_iqd'] == 0
    bank['status'] = 'paid'
    for _ in range(3):
        assert client.post(W + '/funding/' + row['id'] + '/verify', headers=token).json()['status'] == 'credited'
    wallet = client.get(W, headers=token).json()
    assert wallet['balance_iqd'] == 50000 and len(wallet['transactions']) == 1
    assert 'encrypted_credentials' not in str(wallet)
    with SessionLocal() as db:
        assert db.query(func.sum(KssWalletPosting.delta_iqd)).scalar() == 0
        assert db.query(func.sum(KssWalletAccount.balance_iqd)).scalar() == 0


def test_uncertain_funding_and_late_payment_are_not_credit(client, boss, bank, monkeypatch):
    token = customer(client); enable(client, boss, deposits=True)
    def unknown(order): raise payments.PaymentError('unavailable')
    monkeypatch.setattr(payments, 'create_provider_payment', unknown)
    result = client.post(W + '/funding', headers=token, json={'amount_iqd': 10000, 'idempotency_key': uuid4().hex}).json()
    assert result['status'] == 'payment_unknown'
    assert client.get(W, headers=token).json()['balance_iqd'] == 0


def test_transfers_replay_receipt_ownership_and_no_overdraft(client, boss, bank):
    one, two = customer(client), customer(client, '07701230001')
    enable(client, boss, deposits=True); fund(client, one, bank)
    recipient = client.post(W + '/recipient', headers=one, json={'phone': '07701230001'}).json()
    body = {'amount_iqd': 40000, 'recipient_id': recipient['id'], 'idempotency_key': uuid4().hex}
    r = client.post(W + '/transfer', headers=one, json=body)
    assert r.status_code == 200, r.text
    assert client.post(W + '/transfer', headers=one, json=body).json()['id'] == r.json()['id']
    assert client.post(W + '/transfer', headers=one, json={**body, 'amount_iqd': 1000}).status_code == 409
    assert client.post(W + '/transfer', headers=one, json={**body, 'amount_iqd': 70000, 'idempotency_key': uuid4().hex}).status_code == 409
    assert client.get(W, headers=one).json()['balance_iqd'] == 60000
    assert client.get(W, headers=two).json()['balance_iqd'] == 40000
    third = customer(client, '07701230002')
    assert client.get(W + '/receipts/' + r.json()['id'], headers=third).status_code == 404
    assert client.get(W + '/receipts/' + r.json()['id'], headers=two).status_code == 200
    with SessionLocal() as db:
        assert db.query(func.sum(KssWalletPosting.delta_iqd)).scalar() == 0


def test_qr_validation_and_single_payment(client, boss, bank):
    catalog(client, boss)
    one, two, three = customer(client), customer(client, '07701230001'), customer(client, '07701230002')
    enable(client, boss, deposits=True); fund(client, one, bank); fund(client, three, bank)
    for code in ['https://evil.example', 'javascript:alert(1)', 'kss://app/shop?token=x', 'kss://app/../shop', 'kss://ticket/unknown']:
        assert client.post(S + '/qr/resolve', headers=one, json={'code': code}).status_code in (404, 422)
    assert client.post(S + '/qr/resolve', headers=one, json={'code': 'kss://app/shop'}).json()['app_id'] == 'shop'
    qr = client.post(W + '/requests', headers=two, json={'amount_iqd': 25000}).json()
    details = client.post(S + '/qr/resolve', headers=one, json={'code': qr['code']}).json()
    body = {'amount_iqd': 25000, 'recipient_id': details['recipient_id'], 'payment_request': details['request_id'], 'idempotency_key': uuid4().hex}
    assert client.post(W + '/transfer', headers=one, json=body).status_code == 200
    assert client.post(W + '/transfer', headers=three, json={**body, 'idempotency_key': uuid4().hex}).status_code == 409
    assert client.get(W, headers=two).json()['balance_iqd'] == 25000


def test_service_payment_uses_server_price_and_refund_once(client, boss, bank):
    catalog(client, boss); token = customer(client)
    enable(client, boss, deposits=True, service_apps=['shop']); fund(client, token, bank)
    identity = client.get(S + '/me', headers=token).json()['id']
    with SessionLocal() as db:
        row = KssOrder(id=str(uuid4()), app_id='shop', customer_id=identity, status='accepted', lines=[], total_iqd=15000, managers=[], contact={})
        db.add(row); db.commit(); order_id = row.id
    body = {'order_id': order_id, 'idempotency_key': uuid4().hex}
    assert client.post(W + '/pay', headers=token, json={**body, 'amount_iqd': 1}).status_code == 422
    paid = client.post(W + '/pay', headers=token, json=body)
    assert paid.status_code == 200, paid.text
    assert paid.json()['amount_iqd'] == 15000
    assert client.post(W + '/pay', headers=token, json={**body, 'idempotency_key': uuid4().hex}).status_code == 409
    assert client.get(W, headers=token).json()['balance_iqd'] == 85000
    for _ in range(2):
        assert client.post(W + '/manage/refund/' + paid.json()['id'], headers=boss).status_code == 200
    assert client.get(W, headers=token).json()['balance_iqd'] == 100000


def test_concurrent_transfer_cannot_spend_balance_twice(client, boss, bank):
    one, two = customer(client), customer(client, '07701230001')
    enable(client, boss, deposits=True); fund(client, one, bank, 10000)
    receiver = client.get(S + '/me', headers=two).json()['id']
    def send(_):
        return client.post(W + '/transfer', headers=one, json={'recipient_id': receiver, 'amount_iqd': 10000, 'idempotency_key': uuid4().hex}).status_code
    with ThreadPoolExecutor(max_workers=2) as executor:
        results = list(executor.map(send, range(2)))
    assert sorted(results) == [200, 409]
    assert client.get(W, headers=one).json()['balance_iqd'] == 0
    assert client.get(W, headers=two).json()['balance_iqd'] == 10000


def test_migration_keeps_existing_customer_accounts(client, boss):
    import importlib.util
    from pathlib import Path
    from alembic.migration import MigrationContext
    from alembic.operations import Operations
    from sqlalchemy import inspect, select
    from airlink.db import engine, Base
    token = customer(client)
    path = Path(__file__).resolve().parents[1] / 'database/versions/b6d8f0a2c4e6_kss_superapp.py'
    spec = importlib.util.spec_from_file_location('superapp_migration', path)
    migration = importlib.util.module_from_spec(spec); spec.loader.exec_module(migration)
    names = ['kss_customer_profile','kss_notification','kss_app_visit','kss_audit','kss_wallet_account','kss_wallet_transaction','kss_wallet_posting','kss_wallet_funding','kss_payment_request']
    with engine.begin() as connection:
        before = connection.execute(select(ZosCustomer.id, ZosCustomer.name, ZosCustomer.password_hash)).all()
        # Recreate the schema from before this migration. The newer withdrawal
        # table references wallet transactions and must be removed first on PostgreSQL.
        withdrawals = Base.metadata.tables['kss_wallet_withdrawal']
        withdrawals.drop(connection)
        for name in reversed(names): Base.metadata.tables[name].drop(connection)
        migration.op = Operations(MigrationContext.configure(connection))
        migration.upgrade()
        assert set(names) <= set(inspect(connection).get_table_names())
        assert 'disabled' in {c['name'] for c in inspect(connection).get_columns('kss_customer_profile')}
        assert connection.execute(select(ZosCustomer.id, ZosCustomer.name, ZosCustomer.password_hash)).all() == before
        withdrawals.create(connection)
    assert client.get(S + '/me', headers=token).status_code == 200


def test_managers_cannot_grant_publishing_or_payment_privileges(client, boss):
    data = catalog(client, boss)
    manager_id, manager = office_account(client, boss, 'manager', 'scoped-publisher')
    # The helper returns the account id, preserving the existing role workflow.
    staff = client.get('/api/zos/staff', headers=boss).json()['staff']
    identity = next(s['id'] for s in staff if s['username'] == 'scoped-publisher')
    assert client.put(A + '/managers', headers=boss, json={'managers': {identity: ['shop']}}).status_code == 200
    app = next(a for a in data['apps'] if a['id'] == 'shop')
    base = {'name': app['name'], 'description': app['description'], 'version': data['version']}
    for field, value in [('access','public'), ('active',True), ('integration','fib'), ('maintenance',False)]:
        assert client.put(A + '/shop/manage', headers=manager, json={**base, field:value}).status_code == 422
    assert client.put(W + '/manage', headers=manager, json={'enabled':True}).status_code == 403


def test_registered_integrations_and_embedded_website_validation(client, boss):
    valid = {'id':'wallet-service','name':words('Wallet'),'mode':'internal','route':'wallet','integration':'fib','integration_reference':'shared_fib'}
    result = client.put(A + '/manage', headers=boss, json=app_list(valid))
    assert result.status_code == 200, result.text
    for url in ['http://example.com','https://user:secret@example.com','https://127.0.0.1','https://device.local']:
        assert client.put(A + '/manage', headers=boss, json={**app_list({'id':'website','name':words('Site'),'mode':'embedded','link':url}), 'version':1}).status_code == 422
    assert client.put(A + '/manage', headers=boss, json={**app_list({'id':'website','name':words('Site'),'mode':'embedded','link':'https://example.com'}), 'version':1}).status_code == 200


def test_maintenance_blocks_new_legacy_orders_and_disabled_accounts(client, boss):
    from test_zos import HOSPITAL, DELAL
    from test_kss_flights import order_body, open_flights
    catalog(client, boss)
    token = customer(client)
    identity = client.get(S + '/me', headers=token).json()['id']
    open_flights(client, boss)
    cfg = client.get(S + '/manage', headers=boss).json()
    cfg['maintenance'] = True
    assert client.put(S + '/manage', headers=boss, json=cfg).status_code == 200
    assert client.post('/api/zos/customer/orders', headers=token, json={'pickup': HOSPITAL, 'destination': DELAL}).status_code == 503
    assert client.post('/api/zos/kss/flights/orders', headers=token, json=order_body()).status_code == 503
    # Existing history remains accessible during maintenance.
    assert client.get(S + '/activity', headers=token).status_code == 200
    assert client.put(S + '/customers/' + identity + '/status', headers=token, json={'disabled': True}).status_code in (401, 403)
    assert client.put(S + '/customers/' + identity + '/status', headers=boss, json={'disabled': True}).status_code == 200
    assert client.get(S + '/me', headers=token).status_code == 401
    assert client.get(S + '/customers', headers=boss).json()['customers'][0]['disabled'] is True
