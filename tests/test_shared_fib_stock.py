"""All authorized operators use shared stock without exposing or double-selling PINs."""
from dataclasses import replace
import pytest
from sqlalchemy import select
from airlink import payments, fib_stock, radius_pin, card_system, sas4
from airlink.db import SessionLocal
from airlink.models import RechargePayment, SharedPinReservation, RadiusCardReservation, User, PaymentGatewayAccess
from test_api import user
from test_sas4 import SETTINGS
from test_fib_cards import checkout as saved_setup, PIN
from test_radius_pin import remote, checkout as radius_setup
from test_shared_payments import grant_fib
from test_client_portal import configured, HEADERS
from test_client_packages import package_checkout


def sharing(monkeypatch, enabled=True):
    for module in (payments, fib_stock, radius_pin, card_system):
        monkeypatch.setattr(module, 'settings', replace(module.settings, fib_shared_stock=enabled, fib_card_manager_id=0))


def manager(client, owner, name='stock-manager'):
    mid, headers = user(client, owner, 'manager', name)
    grant_fib(client, owner, mid)
    assert client.put('/api/integrations/sas4', headers=headers, json={**SETTINGS,'username':name}).status_code == 200
    return mid, headers


def test_manager_uses_owner_saved_pin_without_inventory_or_bank_admin_access(client, owner, monkeypatch):
    body, creates = saved_setup(client, owner, monkeypatch)
    mid, auth = manager(client, owner)
    sharing(monkeypatch)
    with SessionLocal() as db:
        db.merge(PaymentGatewayAccess(provider='fib', mode='selected', manager_ids=[]));db.commit()
    assert next(p for p in client.get('/api/payments/methods', headers=auth).json() if p['provider']=='fib')['allowed']
    quote = client.get('/api/payments/users/7/radius-card', headers=auth)
    assert quote.status_code == 200 and quote.json()['items'][0]['card_source'] == 'saved_pin'
    assert quote.json()['items'][0]['id'] == body['card_id'] and PIN not in quote.text
    assert client.get('/api/card-system', headers=auth).status_code == 403
    assert client.post('/api/card-system/'+body['card_id']+'/pin',headers=auth).status_code == 403
    response = client.post('/api/payments/users/7',headers=auth,json=body)
    assert response.status_code == 200 and len(creates)==1
    with SessionLocal() as db:
        order=db.get(RechargePayment,body['transaction_id'])
        assert order.user_id==mid and order.quote['card_owner_id']!=mid and order.quote['shared_saved_stock']
        assert db.query(SharedPinReservation).count()==1
    activations=[]
    def redeem(connection,password,customer,request):
        assert connection.username=='stock-manager' and customer==7 and request.pin==PIN
        activations.append(request.transaction_id);return {'recharged':True}
    monkeypatch.setattr(sas4,'redeem_card',redeem)
    monkeypatch.setattr(payments,'verify_provider_payment',lambda row:'paid')
    # Existing paid reservations remain fulfillable after policy changes.
    sharing(monkeypatch,False)
    payments.process_pending(saved_pin_only=True);payments.process_pending(saved_pin_only=True)
    assert activations==[body['transaction_id']]
    assert client.get('/api/payments/orders/'+body['transaction_id'],headers=auth).json()['status']=='completed'


def test_shared_radius_uses_stock_owner_but_recharges_as_manager(client, owner, monkeypatch, remote):
    body, creates=radius_setup(client,owner,monkeypatch)
    mid,auth=manager(client,owner,'radius-manager')
    sharing(monkeypatch)
    seen=[];original=radius_pin.find_card
    def find(connection,password,*a,**kw):
        seen.append(connection.username);return original(connection,password,*a,**kw)
    monkeypatch.setattr(radius_pin,'find_card',find)
    q=client.get('/api/payments/users/7/radius-card',headers=auth)
    assert q.status_code==200 and q.json()['items'][0]['card_source']=='radius_pin'
    assert seen==[SETTINGS['username']]
    assert client.post('/api/payments/users/7',headers=auth,json=body).status_code==200
    with SessionLocal() as db:assert db.get(RechargePayment,body['transaction_id']).quote['stock_owner_id']!=mid
    activations=[]
    monkeypatch.setattr(sas4,'redeem_card',lambda conn,*a:activations.append(conn.username) or {'recharged':True})
    monkeypatch.setattr(payments,'verify_provider_payment',lambda row:'paid')
    payments.process_pending(saved_pin_only=True)
    assert activations==['radius-manager'] and set(seen)=={SETTINGS['username']}


def test_no_fib_permission_still_blocks_shared_stock(client,owner,monkeypatch):
    body,creates=saved_setup(client,owner,monkeypatch);sharing(monkeypatch)
    _,auth=user(client,owner,'manager','no-fib')
    assert client.get('/api/payments/users/7/radius-card',headers=auth).status_code==403
    assert client.post('/api/payments/users/7',headers=auth,json=body).status_code==403
    assert not creates


def test_duplicate_saved_copies_cannot_be_reserved_twice_even_if_selection_races(client,owner,monkeypatch):
    body,creates=saved_setup(client,owner,monkeypatch);sharing(monkeypatch)
    mid,auth=manager(client,owner,'second-stock-manager')
    # Add a pre-existing duplicate under another account without granting that
    # operator inventory administration just to exercise the global guard.
    from airlink.models import SavedRechargeCard
    from airlink.security import cipher
    with SessionLocal() as db:
        actor=db.get(User,mid)
        duplicate=SavedRechargeCard(user_id=mid,label='Duplicate',profile_id=3,price_iqd='2500',
            pin_digest=card_system.pin_fingerprint(actor,PIN),encrypted_pin=cipher().encrypt(PIN.encode()).decode())
        db.add(duplicate);db.commit();duplicate_id=duplicate.id
    monkeypatch.setattr(fib_stock,'pin_held',lambda *a,**kw:False)
    assert client.post('/api/payments/users/7',headers=owner,json=body).status_code==200
    retry={**body,'transaction_id':'d'*32,'card_id':duplicate_id}
    assert client.post('/api/payments/users/8',headers=auth,json=retry).status_code==409
    assert len(creates)==1
    with SessionLocal() as db:assert db.query(SharedPinReservation).count()==1


def test_legacy_saved_hold_blocks_shared_radius_copy(client,owner,monkeypatch,remote):
    body,creates=saved_setup(client,owner,monkeypatch)
    assert client.post('/api/payments/users/7',headers=owner,json=body).status_code==200
    with SessionLocal() as db:
        db.query(SharedPinReservation).delete();db.commit()
    sharing(monkeypatch)
    remote['card']['pin']=PIN
    quote=client.get('/api/payments/users/8/radius-card',headers=owner)
    assert quote.status_code==200 and quote.json()['items']==[]
    assert len(creates)==1


def test_client_can_buy_selected_package_using_saved_shared_pin(client,owner,package_checkout,monkeypatch):
    state,creates,body=package_checkout;sharing(monkeypatch)
    saved=client.post('/api/card-system',headers=owner,json={'pin':'SAVED-PACKAGE-PIN','profile_id':98,'price_iqd':'25000'}).json()
    quote=client.get('/api/client/fib-quote?package_profile_id=98')
    assert quote.status_code==200 and quote.json()['items'][0]['id']==saved['id']
    body={k:v for k,v in body.items() if k not in ('radius_card_id','radius_series')}
    body.update(card_source='saved_pin',card_id=saved['id'])
    assert client.post('/api/client/payments',headers=HEADERS,json=body).status_code==200
    assert not state['changes']
    calls=[]
    monkeypatch.setattr(sas4,'redeem_card',lambda conn,pwd,uid,data:calls.append(data.pin) or {'recharged':True})
    monkeypatch.setattr(payments,'verify_provider_payment',lambda order:'paid')
    payments.process_pending(saved_pin_only=True)
    assert calls==['SAVED-PACKAGE-PIN'] and len(state['changes'])==1


def test_global_hold_released_on_decline_not_on_completion(client,owner,monkeypatch):
    body,creates=saved_setup(client,owner,monkeypatch);sharing(monkeypatch)
    assert client.post('/api/payments/users/7',headers=owner,json=body).status_code==200
    monkeypatch.setattr(payments,'verify_provider_payment',lambda row:'declined')
    payments.process_pending(saved_pin_only=True)
    with SessionLocal() as db:assert db.query(SharedPinReservation).count()==0
    assert client.get('/api/payments/users/7/radius-card',headers=owner).json()['items'][0]['id']==body['card_id']
