"""Configured FIB manager is enforced at quote, checkout and fulfillment."""
from dataclasses import replace
import pytest
from airlink import radius_pin, payments, card_system, sas4
from airlink.db import SessionLocal
from airlink.models import RechargePayment
from test_radius_pin import remote, checkout
from test_fib_cards import checkout as saved_checkout


def policy(monkeypatch, manager_id=559):
    for module in (radius_pin, payments, card_system):
        monkeypatch.setattr(module, 'settings', replace(module.settings,
            fib_card_manager_id=manager_id, fib_card_manager_name='zakho' if manager_id == 559 else 'other'))


def test_only_zakho_quote_and_checkout_snapshot(client, owner, monkeypatch, remote):
    body, creates = checkout(client, owner, monkeypatch)
    policy(monkeypatch)
    remote['series']['owner_details'] = {'id': 559, 'username': 'zakho'}
    response = client.get('/api/payments/users/7/radius-card', headers=owner)
    assert response.status_code == 200 and len(response.json()['items']) == 1
    assert all(payload['parent_id'] == 559 for path, payload in remote['calls'] if path == 'index/series')
    response = client.post('/api/payments/users/7', headers=owner, json=body)
    assert response.status_code == 200 and len(creates) == 1
    with SessionLocal() as db:
        assert db.get(RechargePayment, body['transaction_id']).quote['radius_manager_id'] == 559
    source = client.get('/api/card-system/fib-source', headers=owner).json()
    assert source == {'manager_id': 559, 'manager_name': 'zakho', 'saved_pins_allowed': False}


@pytest.mark.parametrize('owner_details', [None, {}, {'id': 567, 'username': 'zakho.free'},
    {'id': 617, 'username': 'zakho.sell'}, {'id': '559'}, {'id': True}])
def test_unverified_or_other_manager_never_creates_payment(client, owner, monkeypatch, remote, owner_details):
    body, creates = checkout(client, owner, monkeypatch)
    policy(monkeypatch)
    remote['series']['owner_details'] = owner_details
    response = client.get('/api/payments/users/7/radius-card', headers=owner)
    assert response.status_code == 200 and response.json()['items'] == []
    assert client.post('/api/payments/users/7', headers=owner, json=body).status_code == 409
    assert not creates
    assert not any(path.startswith('index/card/') for path, _ in remote['calls'])


def test_saved_csv_pin_cannot_bypass_policy(client, owner, monkeypatch):
    body, creates = saved_checkout(client, owner, monkeypatch)
    policy(monkeypatch)
    assert client.post('/api/payments/users/7', headers=owner, json=body).status_code == 409
    assert not creates
    assert client.get('/api/card-system?available=true', headers=owner).json()['total'] == 1


@pytest.mark.parametrize('legacy_saved', [False, True])
def test_preexisting_orders_keep_original_reserved_stock(client, owner, monkeypatch, remote, legacy_saved):
    body, creates = saved_checkout(client, owner, monkeypatch) if legacy_saved else checkout(client, owner, monkeypatch)
    assert client.post('/api/payments/users/7', headers=owner, json=body).status_code == 200
    policy(monkeypatch)
    # Return the same existing order even if its source predates this policy.
    assert client.post('/api/payments/users/7', headers=owner, json=body).status_code == 200
    assert len(creates) == 1
    calls = []
    monkeypatch.setattr(payments, 'verify_provider_payment', lambda order: 'paid')
    monkeypatch.setattr(sas4, 'redeem_card', lambda *a: calls.append(a[-1].pin) or {'recharged': True})
    payments.process_pending(saved_pin_only=True)
    assert len(calls) == 1
    assert client.get('/api/payments/orders/' + body['transaction_id'], headers=owner).json()['status'] == 'completed'


@pytest.mark.parametrize('changed_owner', [False, True])
def test_paid_order_rechecks_its_pinned_manager(client, owner, monkeypatch, remote, changed_owner):
    body, _ = checkout(client, owner, monkeypatch)
    policy(monkeypatch)
    remote['series']['owner_details'] = {'id': 559, 'username': 'zakho'}
    assert client.post('/api/payments/users/7', headers=owner, json=body).status_code == 200
    policy(monkeypatch, 573)
    if changed_owner:
        remote['series']['owner_details'] = {'id': 573, 'username': 'AirLink'}
    calls = []
    monkeypatch.setattr(payments, 'verify_provider_payment', lambda order: 'paid')
    monkeypatch.setattr(sas4, 'redeem_card', lambda *a: calls.append(1) or {'recharged': True})
    payments.process_pending(saved_pin_only=True)
    assert len(calls) == (0 if changed_owner else 1)
    response = client.get('/api/payments/orders/' + body['transaction_id'], headers=owner)
    assert response.json()['status'] == ('paid_review' if changed_owner else 'completed')
    assert [payload['parent_id'] for path, payload in remote['calls'] if path == 'index/series'][-1] == 559
