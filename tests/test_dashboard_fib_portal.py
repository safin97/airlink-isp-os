"""Staff FIB checkout uses the customer package and retry safeguards."""
from dataclasses import replace
import pytest
from airlink import payments, radius_pin, client_catalog
from airlink.db import SessionLocal
from airlink.models import RadiusCardReservation
from test_api import user
from test_client_portal import configured
from test_client_packages import package_checkout
from test_client_payment_retry import elapsed
from test_radius_pin import remote


def test_staff_catalog_quote_and_paid_package_use_portal_flow(client, owner, package_checkout, monkeypatch):
    state, creates, body = package_checkout
    catalog = client.get('/api/payments/users/7/packages', headers=owner)
    assert catalog.status_code == 200
    assert [p['name'] for p in catalog.json()['items']] == ['AirLink Basic', 'AirLink Plus']
    quote = client.get('/api/payments/users/7/radius-card?package_profile_id=98', headers=owner)
    assert quote.status_code == 200 and quote.json()['items'][0]['profile_id'] == 98
    assert 'PRIVATE' not in quote.text and not creates and not state['changes']
    response = client.post('/api/payments/users/7', headers=owner, json={**body, 'provider': 'fib', 'card_source': 'radius_pin'})
    assert response.status_code == 200 and response.json()['profile'] == 'AirLink Plus'
    assert len(creates) == 1 and not state['changes']
    monkeypatch.setattr(payments, 'verify_provider_payment', lambda order: 'paid')
    payments.process_pending(saved_pin_only=True)
    payments.process_pending(saved_pin_only=True)
    assert len(state['changes']) == 1 and state['activations'] == [body['transaction_id']]


@pytest.mark.parametrize('problem', ['price', 'permission', 'stock', 'unlisted', 'fastpay'])
def test_invalid_staff_package_never_creates_payment(client, owner, package_checkout, problem):
    state, creates, body = package_checkout
    body = {**body, 'provider': 'fib', 'card_source': 'radius_pin'}
    if problem == 'price': body['expected_amount'] = '1'
    if problem == 'permission': state['permissions'].remove('prm_users_change_profile_active')
    if problem == 'stock': state['stock'] = False
    if problem == 'unlisted': body['package_profile_id'] = 999
    if problem == 'fastpay': body['provider'] = 'fastpay'
    assert client.post('/api/payments/users/7', headers=owner, json=body).status_code in (403, 409, 422)
    assert not creates and not state['changes']


def test_staff_retry_cancels_expired_payment_without_charging(client, owner, elapsed, monkeypatch):
    body, creates, _ = elapsed
    cancels = []
    monkeypatch.setattr(payments, 'cancel_fib_payment', lambda row: cancels.append(row.id))
    response = client.post('/api/payments/orders/' + body['transaction_id'] + '/retry', headers=owner)
    assert response.status_code == 200 and response.json()['can_retry'] is True
    assert response.json()['payment']['status'] == 'expired'
    assert len(creates) == 1 and cancels == [body['transaction_id']]
    with SessionLocal() as db:
        assert db.query(RadiusCardReservation).count() == 0


def test_staff_retry_cannot_touch_another_actors_order(client, owner, elapsed):
    body, creates, _ = elapsed
    mid, manager = user(client, owner, 'manager', 'other-fib-operator')
    result = client.put('/api/users/' + mid + '/sections', headers=owner,
        json={'sections':['isp_card','fib_recharge'],'editable_sections':['isp_card','fib_recharge'],'deletable_sections':[]})
    assert result.status_code == 200
    response = client.post('/api/payments/orders/' + body['transaction_id'] + '/retry', headers=manager)
    assert response.status_code == 404 and len(creates) == 1
    with SessionLocal() as db:
        assert db.query(RadiusCardReservation).count() == 1


def test_catalog_honors_zakho_owner_when_remote_ignores_filter(client, owner, package_checkout, monkeypatch):
    state, creates, _ = package_checkout
    monkeypatch.setattr(radius_pin, 'settings', replace(radius_pin.settings, fib_card_manager_id=559))
    # Fixture series deliberately lacks an owner: it must never advertise stock.
    result = client.get('/api/payments/users/7/packages', headers=owner)
    assert result.status_code == 200
    assert all(p['stock_status'] == 'no_cards' for p in result.json()['items'])
    assert not creates
