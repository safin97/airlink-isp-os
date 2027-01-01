"""Subscription wallet checkout is removed without losing earlier payments."""
import json
from uuid import uuid4
import pytest
from airlink import kss_wallet, payments
from airlink.db import SessionLocal
from airlink.models import KssInternetLink, RechargePayment, ZosSetting, KssWalletAccount, KssWalletTransaction
from test_kss_internet import configured, isp_configured, link, P
from test_client_portal import HEADERS
from test_zos import boss, customer


def setup_wallet(client):
    headers = customer(client)
    assert link(client, headers).status_code == 200
    with SessionLocal() as db:
        connected = db.query(KssInternetLink).one()
        identity, owner = connected.customer_id, connected.owner_id
        db.add(ZosSetting(key='kss_wallet', value=json.dumps({**kss_wallet.WalletSettings().model_dump(), 'enabled': True})))
        kss_wallet.post(db, identity, 'seed-'+uuid4().hex, 'deposit', 50000, '__fixture__', identity, identity)
        db.commit()
    return headers, identity, owner


def payload(identity=None):
    return {'transaction_id': identity or uuid4().hex, 'expected_amount': '25000', 'expected_profile_id': 3,
            'radius_card_id': 42, 'radius_series': 'SERIES-1'}


def test_account_omits_wallet_and_cached_clients_cannot_make_new_wallet_purchases(client, configured, monkeypatch):
    headers, identity, _ = setup_wallet(client)
    monkeypatch.setattr(payments, 'begin_customer_payment', lambda *a, **k: pytest.fail('Removed checkout cannot start a charge'))
    account = client.get(P+'/account', headers=headers)
    assert account.status_code == 200
    assert not any(key.startswith('wallet_') for key in account.json())
    for extra in ({}, {'package_profile_id': 99}):
        response = client.post(P+'/wallet-recharge', headers={**headers, **HEADERS}, json={**payload(), **extra})
        assert response.status_code == 403
        assert 'no longer available' in response.json()['detail']
    wallet = client.get('/api/zos/kss/wallet', headers=headers).json()
    assert wallet['config']['enabled'] is True and wallet['balance_iqd'] == 50000
    with SessionLocal() as db:
        assert db.query(RechargePayment).count() == 0
        assert db.query(KssWalletTransaction).filter_by(customer_id=identity, kind='payment').count() == 0


@pytest.mark.parametrize('status', ['completed', 'activating', 'paid_review'])
def test_existing_payment_retries_only_return_record_without_debit_or_activation(client, configured, monkeypatch, status):
    headers, identity, owner = setup_wallet(client)
    payment_id = uuid4().hex
    with SessionLocal() as db:
        kss_wallet.post(db, identity, 'internet-'+payment_id, 'payment', 25000, identity, '__merchant__', 'airlink-company', order_reference='internet:'+payment_id)
        db.add(RechargePayment(id=payment_id, user_id=owner, sas4_user_id=7, sas4_username='subscriber',
            provider='kss_wallet', environment='production', encrypted_credentials='', amount='25000', currency='IQD',
            status=status, quote={'wallet_customer_id': identity, 'fulfillment': 'radius_pin'}))
        db.commit()
    monkeypatch.setattr(payments, 'begin_customer_payment', lambda *a, **k: pytest.fail('Must not charge again'))
    monkeypatch.setattr(payments, 'activate_paid_order', lambda *a, **k: pytest.fail('Must not activate again'))
    for _ in range(2):
        response = client.post(P+'/wallet-recharge', headers={**headers, **HEADERS}, json=payload(payment_id))
        assert response.status_code == 200 and response.json()['status'] == status
    assert client.get(P+'/payments/'+payment_id, headers=headers).json()['status'] == status
    with SessionLocal() as db:
        assert db.get(KssWalletAccount, identity).balance_iqd == 25000
        assert db.query(KssWalletTransaction).filter_by(customer_id=identity, kind='payment').count() == 1
    other = customer(client, '07701230001')
    assert link(client, other).status_code == 200
    assert client.post(P+'/wallet-recharge', headers={**other, **HEADERS}, json=payload(payment_id)).status_code == 403


def test_removed_route_keeps_auth_and_request_guards(client, configured):
    headers, _, _ = setup_wallet(client)
    assert client.post(P+'/wallet-recharge', headers=HEADERS, json=payload()).status_code == 401
    assert client.post(P+'/wallet-recharge', headers=headers, json=payload()).status_code == 403
