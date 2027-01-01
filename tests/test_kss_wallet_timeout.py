"""Three-minute wallet deadline, bank-confirmed cancellation and safe crediting."""
from datetime import timedelta
from uuid import uuid4
import httpx
import pytest
from airlink import kss_wallet, payments
from airlink.db import SessionLocal
from airlink.models import KssWalletFunding, KssWalletTransaction
from test_zos import boss, customer
from test_kss_superapp import bank, enable, W
from test_payments import order


def checkout(client, boss, bank):
    token = customer(client)
    enable(client, boss, deposits=True)
    body = {'amount_iqd': 10000, 'idempotency_key': uuid4().hex}
    response = client.post(W + '/funding', headers=token, json=body)
    assert response.status_code == 200, response.text
    return token, body, response.json()


def age(identity, seconds=180):
    with SessionLocal() as db:
        row = db.get(KssWalletFunding, identity)
        row.created_at = payments.now() - timedelta(seconds=seconds)
        db.commit()


def test_deadline_persists_through_retry_refresh_and_is_private(client, boss, bank):
    token, body, result = checkout(client, boss, bank)
    created = payments.payment_time(result['created_at'])
    assert payments.payment_time(result['expires_at']) == created + timedelta(minutes=3)
    assert client.post(W + '/funding', headers=token, json=body).json()['expires_at'] == result['expires_at']
    current = client.get(W + '/funding/' + result['id'], headers=token).json()
    assert current['expires_at'] == result['expires_at']
    assert 'encrypted_credentials' not in current
    other = customer(client, '07701230001')
    assert client.get(W + '/funding/' + result['id'], headers=other).status_code == 404
    assert client.post(W + '/funding/' + result['id'] + '/verify', headers=other).status_code == 404
    assert client.get(W + '/funding/' + result['id']).status_code == 401
    assert bank['creates'] == 1


def test_worker_cancels_at_three_minutes_without_customer_request(client, boss, bank, monkeypatch):
    token, _, result = checkout(client, boss, bank)
    cancels = []
    monkeypatch.setattr(payments, 'cancel_fib_payment', lambda row: cancels.append(row.id))
    age(result['id'], 179)
    kss_wallet.process_pending()
    assert not cancels
    with SessionLocal() as db:
        created = db.get(KssWalletFunding, result['id']).created_at
    monkeypatch.setattr(kss_wallet, 'now', lambda: payments.aware(created) + timedelta(minutes=3))
    kss_wallet.process_pending()
    assert cancels == [result['id']]
    wallet = client.get(W, headers=token).json()
    assert wallet['funding'][0]['status'] == 'cancelled'
    assert wallet['balance_iqd'] == 0 and wallet['transactions'] == []
    bank['status'] = 'paid'
    kss_wallet.process_pending()
    assert client.post(W + '/funding/' + result['id'] + '/verify', headers=token).json()['status'] == 'cancelled'
    assert cancels == [result['id']]


@pytest.mark.parametrize('bank_state,expected', [('pending', 'pending'), ('paid', 'credited'),
                                               ('paid_review', 'paid_review'), ('expired', 'cancelled'),
                                               ('declined', 'cancelled')])
def test_cancel_race_and_bank_outage_do_not_lose_or_invent_money(client, boss, bank, monkeypatch, bank_state, expected):
    token, _, result = checkout(client, boss, bank)
    age(result['id'])
    def cancel(row):
        raise httpx.ReadTimeout('Cancellation was not confirmed')
    monkeypatch.setattr(payments, 'cancel_fib_payment', cancel)
    bank['status'] = bank_state
    for _ in range(2):
        kss_wallet.process_pending()
    wallet = client.get(W, headers=token).json()
    assert wallet['funding'][0]['status'] == expected
    assert wallet['balance_iqd'] == (10000 if expected == 'credited' else 0)
    assert len(wallet['transactions']) == int(expected == 'credited')
    if expected == 'pending':
        monkeypatch.setattr(payments, 'cancel_fib_payment', lambda row: None)
        kss_wallet.process_pending()
        assert client.get(W, headers=token).json()['funding'][0]['status'] == 'cancelled'


def test_bank_unavailable_keeps_unconfirmed_funding_for_retry(client, boss, bank, monkeypatch):
    token, _, result = checkout(client, boss, bank)
    age(result['id'])
    def unavailable(row):
        raise httpx.ConnectError('offline')
    monkeypatch.setattr(payments, 'cancel_fib_payment', unavailable)
    monkeypatch.setattr(payments, 'verify_provider_payment', unavailable)
    kss_wallet.process_pending()
    assert client.get(W, headers=token).json()['funding'][0]['status'] == 'pending'
    with SessionLocal() as db:
        assert db.query(KssWalletTransaction).count() == 0


@pytest.mark.parametrize('offset,expected', [(-1, 'paid'), (0, 'paid'), (1, 'paid_review'), (None, 'paid_review')])
def test_bank_paid_time_uses_wallet_window_without_changing_other_payments(offset, expected):
    row = order()
    row.created_at = payments.now() - timedelta(minutes=4)
    row.payment_window = kss_wallet.FUNDING_WINDOW
    deadline = row.created_at + timedelta(minutes=3)
    paid_at = (deadline + timedelta(seconds=offset)).isoformat() if offset is not None else None
    def handler(request):
        if request.url.path.endswith('/token'):
            return httpx.Response(200, json={'access_token': 'mock-token'})
        return httpx.Response(200, json={'paymentId': row.provider_id, 'status': 'PAID', 'paidAt': paid_at,
            'amount': {'amount': row.amount, 'currency': 'IQD'}})
    assert payments.verify_provider_payment(row, httpx.MockTransport(handler)) == expected
    del row.payment_window
    assert payments.fib_deadline(row) == row.created_at + timedelta(minutes=5)


def test_earlier_bank_expiry_is_respected_and_uncertain_creation_is_not_cancelled(client, boss, bank, monkeypatch):
    token, _, result = checkout(client, boss, bank)
    with SessionLocal() as db:
        row = db.get(KssWalletFunding, result['id'])
        bank_end = payments.aware(row.created_at) + timedelta(minutes=1)
        row.checkout = {'valid_until': bank_end.isoformat()}
        db.commit()
    assert client.get(W + '/funding/' + result['id'], headers=token).json()['expires_at'] == bank_end.isoformat()
    with SessionLocal() as db:
        row = db.get(KssWalletFunding, result['id'])
        row.status, row.provider_id = 'creating', None
        row.created_at = payments.now() - timedelta(minutes=4)
        db.commit()
    monkeypatch.setattr(payments, 'cancel_fib_payment', lambda row: pytest.fail('Cannot cancel without a bank ID'))
    kss_wallet.process_pending()
    assert client.get(W, headers=token).json()['funding'][0]['status'] == 'payment_unknown'
