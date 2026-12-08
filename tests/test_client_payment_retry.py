"""An elapsed checkout can release its own unused PIN and start a fresh payment."""
from datetime import timedelta
import httpx
import pytest

from airlink import payments, sas4
from airlink.db import SessionLocal
from airlink.models import RechargePayment, RadiusCardReservation
from test_client_portal import configured, login, HEADERS
from test_radius_pin import remote, checkout, PIN


@pytest.fixture
def elapsed(client, owner, configured, remote, monkeypatch):
    body, creates = checkout(client, owner, monkeypatch)
    def create(row):
        creates.append(row.id)
        return 'bank-' + row.id, {'code': 'payment-code'}
    monkeypatch.setattr(payments, 'create_provider_payment', create)
    login(client)
    body = {key: value for key, value in body.items()
            if key not in ('provider', 'expected_cost', 'card_source')}
    response = client.post('/api/client/payments', headers=HEADERS, json=body)
    assert response.status_code == 200, response.text
    with SessionLocal() as db:
        row = db.get(RechargePayment, body['transaction_id'])
        row.created_at = payments.now() - timedelta(minutes=6)
        db.commit()
    return body, creates, '/api/client/payments/' + body['transaction_id'] + '/retry'


def test_retry_confirms_expiry_releases_hold_and_allows_fresh_checkout(client, elapsed, monkeypatch):
    body, creates, path = elapsed
    monkeypatch.setattr(payments, 'verify_provider_payment', lambda row: pytest.fail('Cancellation accepted; no status wait'))
    cancels = []
    monkeypatch.setattr(payments, 'cancel_fib_payment', lambda row: cancels.append(row.id))
    monkeypatch.setattr(sas4, 'redeem_card', lambda *a, **k: pytest.fail('Unpaid PIN must not be used'))
    response = client.post(path, headers=HEADERS)
    assert response.status_code == 200, response.text
    assert response.json()['can_retry'] is True
    assert response.json()['payment']['status'] == 'expired'
    assert PIN not in response.text
    assert cancels == [body['transaction_id']]
    with SessionLocal() as db:
        assert db.query(RadiusCardReservation).count() == 0
    quote = client.get('/api/client/fib-quote')
    assert quote.status_code == 200 and quote.json()['items'][0]['id'] == '42'
    next_body = {**body, 'transaction_id': 'c' * 32}
    response = client.post('/api/client/payments', headers=HEADERS, json=next_body)
    assert response.status_code == 200 and response.json()['status'] == 'pending', response.text
    assert len(creates) == 2
    # Retrying the old order again cannot delete the newer hold on this PIN.
    assert client.post(path, headers=HEADERS).json()['can_retry'] is True
    with SessionLocal() as db:
        assert db.query(RadiusCardReservation).one().payment_id == next_body['transaction_id']


@pytest.mark.parametrize('result', ['pending', 'paid_review', 'timeout'])
def test_uncertain_or_paid_payment_remains_locked(client, elapsed, monkeypatch, result):
    _, creates, path = elapsed
    def verify(row):
        if result == 'timeout':
            raise httpx.ReadTimeout('not confirmed')
        return result
    monkeypatch.setattr(payments, 'verify_provider_payment', verify)
    def cancel(row):
        raise payments.PaymentError('Cancellation not accepted')
    monkeypatch.setattr(payments, 'cancel_fib_payment', cancel)
    response = client.post(path, headers=HEADERS)
    assert response.status_code == 200
    assert response.json()['can_retry'] is False
    with SessionLocal() as db:
        assert db.query(RadiusCardReservation).count() == 1
    assert len(creates) == 1


def test_retry_does_not_cancel_an_open_window(client, elapsed, monkeypatch):
    body, _, path = elapsed
    with SessionLocal() as db:
        db.get(RechargePayment, body['transaction_id']).created_at = payments.now()
        db.commit()
    monkeypatch.setattr(payments, 'verify_provider_payment', lambda row: pytest.fail('Window is still open'))
    assert client.post(path, headers=HEADERS).json()['can_retry'] is False


def test_payment_confirmed_during_retry_is_fulfilled_not_released(client, elapsed, monkeypatch):
    body, creates, path = elapsed
    monkeypatch.setattr(payments, 'verify_provider_payment', lambda row: 'paid')
    def cancel(row):
        raise payments.PaymentError('Cancellation not accepted')
    monkeypatch.setattr(payments, 'cancel_fib_payment', cancel)
    activations = []
    def redeem(connection, password, user_id, request):
        activations.append(request.transaction_id)
        return {'recharged': True}
    monkeypatch.setattr(sas4, 'redeem_card', redeem)
    response = client.post(path, headers=HEADERS)
    assert response.json()['can_retry'] is False
    assert response.json()['payment']['status'] == 'completed'
    assert activations == [body['transaction_id']]
    assert len(creates) == 1
    with SessionLocal() as db:
        assert db.query(RadiusCardReservation).count() == 1


def test_retry_requires_customer_scope_and_request_guard(client, elapsed, monkeypatch):
    body, _, path = elapsed
    monkeypatch.setattr(payments, 'verify_provider_payment', lambda row: pytest.fail('Unauthorized bank check'))
    assert client.post(path).status_code == 403
    with SessionLocal() as db:
        db.get(RechargePayment, body['transaction_id']).sas4_user_id = 8
        db.commit()
    assert client.post(path, headers=HEADERS).status_code == 404


def test_worker_reloads_a_stale_order_before_bank_action(client, elapsed, monkeypatch):
    body, _, path = elapsed
    with SessionLocal() as stale_db:
        stale = stale_db.get(RechargePayment, body['transaction_id'])
        monkeypatch.setattr(payments, 'cancel_fib_payment', lambda row: None)
        assert client.post(path, headers=HEADERS).json()['can_retry'] is True
        monkeypatch.setattr(payments, 'verify_provider_payment', lambda row: pytest.fail('Old worker must not revive expired order'))
        payments.reconcile_order(stale_db, stale)
        assert stale.status == 'expired'
