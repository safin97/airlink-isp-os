from concurrent.futures import ThreadPoolExecutor
from datetime import timedelta
from uuid import uuid4
import pytest
from sqlalchemy import func
from airlink.db import SessionLocal
from airlink import kss_wallet_withdrawals as withdrawals
from airlink.models import (KssWalletWithdrawal, KssWalletTransaction, KssWalletPosting,
                           KssCustomerProfile, ZosSetting, ZosCustomer)
from test_zos import boss, customer, office_account
from test_kss_superapp import bank, enable, fund, W, S, A

P = W + '/withdrawals'


def setup(client, boss, bank, balance=20000):
    token = customer(client)
    enable(client, boss, deposits=True, withdrawals=True, transfers=True)
    fund(client, token, bank, balance)
    return token


def create(client, token, amount=10000, key=None):
    response = client.post(P, headers=token, json={'amount_iqd': amount, 'idempotency_key': key or uuid4().hex})
    assert response.status_code == 200, response.text
    return response.json()


def complete(client, staff, row, **values):
    return client.post(P + '/' + row['id'] + '/complete', headers=staff,
                       json={'code': 'kss://withdraw/' + row['id'], 'amount_iqd': row['amount_iqd'], 'confirmed': True, **values})


def balance(client, token):
    return client.get(W, headers=token).json()['balance_iqd']


def test_qr_creation_scan_confirmation_and_replay_are_balanced(client, boss, bank):
    token = setup(client, boss, bank)
    row = create(client, token)
    assert balance(client, token) == 20000
    scanned = client.post(P + '/resolve', headers=boss, json={'code': row['code']})
    assert scanned.status_code == 200 and scanned.json()['status'] == 'pending'
    assert scanned.json()['phone_ending'] == '0000' and 'phone' not in scanned.json()
    assert balance(client, token) == 20000
    paid = complete(client, boss, row)
    assert paid.status_code == 200, paid.text
    assert paid.json()['status'] == 'completed' and paid.json()['already_completed'] is False
    replay = complete(client, boss, row)
    assert replay.status_code == 200 and replay.json()['already_completed'] is True
    assert replay.json()['transaction_id'] == paid.json()['transaction_id']
    assert balance(client, token) == 10000
    history = client.get(W, headers=token).json()
    assert history['withdrawals'][0]['code'] is None and history['transactions'][0]['kind'] == 'withdrawal'
    receipt = client.get(W + '/receipts/' + paid.json()['transaction_id'], headers=token)
    assert receipt.json()['delta_iqd'] == -10000
    with SessionLocal() as db:
        assert db.query(KssWalletTransaction).filter_by(kind='withdrawal').count() == 1
        assert db.query(func.sum(KssWalletPosting.delta_iqd)).filter_by(transaction_id=paid.json()['transaction_id']).scalar() == 0


def test_only_authorized_owner_or_manager_can_scan_and_redeem(client, boss, bank):
    token = setup(client, boss, bank)
    row = create(client, token)
    other = customer(client, '07701230001')
    manager_id, manager = office_account(client, boss, 'manager', 'cashier', permissions=[])
    _, viewer = office_account(client, boss, 'viewer', 'observer', permissions=['wallet_withdrawals'])
    for auth in ({}, token, other, manager, viewer):
        assert client.post(P + '/resolve', headers=auth, json={'code': row['code']}).status_code in (401, 403)
        assert complete(client, auth, row).status_code in (401, 403)
    assert client.get(P + '/' + row['id'], headers=other).status_code == 404
    assert client.post(P + '/' + row['id'] + '/cancel', headers=other).status_code == 404
    assert client.get(A + '/mine', headers=manager).json()['can_withdraw'] is False
    client.put('/api/zos/staff/' + manager_id, headers=boss, json={'permissions': ['wallet_withdrawals']})
    assert client.get(A + '/mine', headers=manager).json()['can_withdraw'] is True
    assert client.post(P + '/resolve', headers=manager, json={'code': row['code']}).status_code == 200
    client.put('/api/zos/staff/' + manager_id, headers=boss, json={'permissions': []})
    assert complete(client, manager, row).status_code == 403
    client.put('/api/zos/staff/' + manager_id, headers=boss, json={'permissions': ['wallet_withdrawals']})
    assert complete(client, manager, row).status_code == 200
    assert balance(client, token) == 10000


@pytest.mark.parametrize('terminal', ['expired', 'cancelled'])
def test_expired_cancelled_and_reopened_codes_do_not_charge(client, boss, bank, terminal, monkeypatch):
    token = setup(client, boss, bank)
    row = create(client, token)
    if terminal == 'cancelled':
        assert client.post(P + '/' + row['id'] + '/cancel', headers=token).json()['status'] == terminal
    else:
        with SessionLocal() as db:
            expires = db.get(KssWalletWithdrawal, row['id']).expires_at
        monkeypatch.setattr(withdrawals, 'now', lambda: expires)
    state = client.get(P + '/' + row['id'], headers=token).json()
    assert state['status'] == terminal and state['code'] is None
    assert complete(client, boss, row).status_code == 409
    assert balance(client, token) == 20000


def test_creation_retries_limits_and_confirmation_amount_cannot_be_changed(client, boss, bank):
    token = setup(client, boss, bank)
    key = uuid4().hex
    row = create(client, token, key=key)
    assert create(client, token, key=key)['id'] == row['id']
    assert client.post(P, headers=token, json={'amount_iqd': 11000, 'idempotency_key': key}).status_code == 409
    for amount in (999, 1000.5, 5000001):
        assert client.post(P, headers=token, json={'amount_iqd': amount, 'idempotency_key': uuid4().hex}).status_code == 422
    assert client.post(P, headers=token, json={'amount_iqd': 21000, 'idempotency_key': uuid4().hex}).status_code == 409
    assert complete(client, boss, row, amount_iqd=11000).status_code == 409
    assert complete(client, boss, row, confirmed=False).status_code == 422
    assert complete(client, boss, row, code='kss://withdraw/' + str(uuid4())).status_code == 404
    cfg = client.get(W + '/config').json()
    from airlink.kss_wallet import WalletSettings
    body = {k: cfg[k] for k in WalletSettings.model_fields}
    assert client.put(W + '/manage', headers=boss, json={**body, 'max_transaction_iqd': 5000}).status_code == 200
    assert complete(client, boss, row).status_code == 409
    assert balance(client, token) == 20000


def test_insufficient_funds_after_qr_creation_rolls_back_completion(client, boss, bank):
    token = setup(client, boss, bank, balance=10000)
    other = customer(client, '07701230001')
    receiver = client.get(S + '/me', headers=other).json()['id']
    row = create(client, token)
    assert client.post(W + '/transfer', headers=token, json={'recipient_id': receiver, 'amount_iqd': 10000, 'idempotency_key': uuid4().hex}).status_code == 200
    assert complete(client, boss, row).status_code == 409
    assert client.get(P + '/' + row['id'], headers=token).json()['status'] == 'pending'
    with SessionLocal() as db:
        assert db.query(KssWalletTransaction).filter_by(kind='withdrawal').count() == 0
    assert balance(client, token) == 0


def test_disabling_wallet_withdrawals_or_customer_prevents_payment(client, boss, bank):
    token = setup(client, boss, bank)
    row = create(client, token)
    identity = client.get(S + '/me', headers=token).json()['id']
    assert client.put(S + '/customers/' + identity + '/status', headers=boss, json={'disabled': True}).status_code == 200
    assert complete(client, boss, row).status_code == 409
    assert client.put(S + '/customers/' + identity + '/status', headers=boss, json={'disabled': False}).status_code == 200
    with SessionLocal() as db:
        import json
        config = db.get(ZosSetting, 'kss_wallet')
        data = json.loads(config.value); data['withdrawals'] = False
        config.value = json.dumps(data); db.commit()
    assert complete(client, boss, row).status_code == 409


@pytest.mark.parametrize('same', [True, False])
def test_concurrent_scans_and_withdrawals_cannot_double_spend(client, boss, bank, same):
    token = setup(client, boss, bank, balance=10000)
    first = create(client, token)
    second = first if same else create(client, token)
    with ThreadPoolExecutor(max_workers=2) as workers:
        responses = list(workers.map(lambda row: complete(client, boss, row), [first, second]))
    assert sorted(r.status_code for r in responses) == ([200, 200] if same else [200, 409])
    if same:
        assert sorted(r.json()['already_completed'] for r in responses) == [False, True]
    assert balance(client, token) == 0
    with SessionLocal() as db:
        assert db.query(KssWalletTransaction).filter_by(kind='withdrawal').count() == 1
        assert db.query(KssWalletWithdrawal).filter_by(status='completed').count() == 1


@pytest.mark.parametrize('code', ['https://example.com', 'kss://pay/' + str(uuid4()), 'kss://withdraw/not-a-uuid',
                                 'kss://withdraw/' + str(uuid4()) + '?amount=1000', 'kss://withdraw/a/b'])
def test_scanner_rejects_wrong_or_modified_codes(client, boss, code):
    assert client.post(P + '/resolve', headers=boss, json={'code': code}).status_code == 422


def test_withdrawal_migration_preserves_existing_wallet_records(client, boss, bank):
    import importlib.util
    from pathlib import Path
    from alembic.migration import MigrationContext
    from alembic.operations import Operations
    from airlink.db import engine
    token = setup(client, boss, bank)
    before = balance(client, token)
    path = Path(__file__).resolve().parents[1] / 'database/versions/a0c2e4f6b8d1_kss_wallet_withdrawals.py'
    spec = importlib.util.spec_from_file_location('withdrawal_migration', path)
    migration = importlib.util.module_from_spec(spec); spec.loader.exec_module(migration)
    with engine.begin() as connection:
        KssWalletWithdrawal.__table__.drop(connection)
        migration.op = Operations(MigrationContext.configure(connection))
        migration.upgrade()
    assert balance(client, token) == before
    row = create(client, token)
    assert complete(client, boss, row).status_code == 200


def test_cancellation_and_redemption_have_one_atomic_outcome(client, boss, bank):
    token = setup(client, boss, bank, balance=10000)
    row = create(client, token)
    def act(action):
        if action == 'cancel':
            return client.post(P + '/' + row['id'] + '/cancel', headers=token)
        return complete(client, boss, row)
    with ThreadPoolExecutor(max_workers=2) as workers:
        responses = list(workers.map(act, ['cancel', 'complete']))
    assert all(r.status_code in (200, 409) for r in responses)
    state = client.get(P + '/' + row['id'], headers=token).json()['status']
    assert state in ('completed', 'cancelled')
    assert balance(client, token) == (0 if state == 'completed' else 10000)
    with SessionLocal() as db:
        assert db.query(KssWalletTransaction).filter_by(kind='withdrawal').count() == int(state == 'completed')
