from datetime import timedelta
from uuid import uuid4
from test_zos import boss, customer, office_account, HOSPITAL, DELAL, bearer
from test_kss_services import setup, resource, reserve, S
from airlink.db import SessionLocal
from airlink.models import KssServiceBooking, KssWalletTransaction, ZosStaff, now

B='/api/zos/kss/bus'


def journey(client,boss,hours=1):
    setup(client,boss)
    line=client.post('/api/zos/bus-lines',headers=boss,json={'name':'Boarding route','stations':[HOSPITAL,DELAL]}).json()
    bus=client.post('/api/zos/buses',headers=boss,json={'number':'BOARD-1','plate':'TEST','line_id':line['id']}).json()
    _,staff=office_account(client,boss,'bus_driver','boarding-driver',bus_id=bus['id'])
    row=resource(client,boss,S+'/kss-bus','departure',capacity=4,price_iqd=3000,line_id=line['id'],bus_id=bus['id'],
        origin=HOSPITAL['name'],destination=DELAL['name'],departure_at=(now()+timedelta(hours=hours)).isoformat())
    me=customer(client)
    response=client.post(S+'/kss-bus/bookings',headers=me,json=reserve(row,'bus',seats=[1],passengers=['Passenger']))
    assert response.status_code==201,response.text
    return bus,staff,me,response.json()


def test_ticket_access_requires_assigned_staff_not_customer_gps_or_other_bus(client,boss):
    bus,staff,me,booking=journey(client,boss)
    body={'code':booking['qr']}
    for who in ({},me,boss):
        assert client.post(B+'/tickets/lookup',headers=who,json=body).status_code in (401,403)
    key=client.post('/api/zos/buses/'+bus['id']+'/gps-link',headers=boss).json()['key']
    assert client.post(B+'/tickets/lookup',headers=bearer(key),json=body).status_code==401
    other=client.post('/api/zos/buses',headers=boss,json={'number':'BOARD-2','plate':'OTHER'}).json()
    _,another=office_account(client,boss,'bus_driver','other-driver',bus_id=other['id'])
    assert client.post(B+'/tickets/lookup',headers=another,json=body).status_code==404
    response=client.post(B+'/tickets/lookup',headers=staff,json=body)
    assert response.status_code==200,response.text
    assert response.json()['passengers']==['Passenger']
    assert 'customer_id' not in response.text and 'phone' not in response.text
    assert client.get(B+'/departures',headers=another).json()['departures']==[]
    assert len(client.get(B+'/departures',headers=staff).json()['departures'])==1
    for code in ('https://evil.example',booking['qr']+'?override=1','kss://reservation/not-an-id'):
        assert client.post(B+'/tickets/lookup',headers=staff,json={'code':code}).status_code==422


def test_cash_boarding_is_explicit_once_and_not_a_wallet_credit(client,boss):
    bus,staff,me,booking=journey(client,boss)
    body={'code':booking['qr'],'version':booking['version']}
    assert client.post(B+'/tickets/check-in',headers=staff,json=body).status_code==409
    assert client.get(S+'/reservations/'+booking['id'],headers=me).json()['status']=='confirmed'
    response=client.post(B+'/tickets/check-in',headers=staff,json={**body,'cash_received':True})
    assert response.status_code==200,response.text
    assert response.json()['status']=='checked_in' and response.json()['cash_received']
    assert not response.json()['wallet_paid']
    assert client.post(B+'/tickets/check-in',headers=staff,json={**body,'cash_received':True}).status_code==409
    assert client.post(S+'/reservations/'+booking['id']+'/cancel',headers=me).status_code==409
    notification=client.get('/api/zos/kss/superapp/notifications',headers=me).json()['notifications']
    assert len(notification)==2  # Booking creation and one successful boarding.
    assert sum('Checked in' in str(n) for n in notification)==1
    with SessionLocal() as db:
        assert db.query(KssWalletTransaction).count()==0
        assert db.get(KssServiceBooking,booking['id']).data['boarding']['cash_iqd']==3000
    # Even with wallet enabled, cash cannot be charged a second time.
    enable_wallet(client,boss)
    assert client.post(S+'/reservations/'+booking['id']+'/pay',headers=me,json={'idempotency_key':uuid4().hex}).status_code==409


def enable_wallet(client,boss):
    W='/api/zos/kss/wallet'
    cfg=client.get(W+'/config').json()
    cfg={k:v for k,v in cfg.items() if k in ('enabled','deposits','transfers','service_apps','max_transaction_iqd','version')}
    assert client.put(W+'/manage',headers=boss,json={**cfg,'enabled':True,'service_apps':['kss-bus']}).status_code==200


def test_wallet_paid_ticket_boards_without_cash_and_prevents_stale_scan(client,boss):
    bus,staff,me,booking=journey(client,boss)
    enable_wallet(client,boss)
    who=client.get('/api/zos/customer/me',headers=me).json()['id']
    from airlink.kss_wallet import post
    with SessionLocal() as db:
        post(db,who,uuid4().hex,'deposit',10000,'__funding__',who,'isolated-test');db.commit()
    paid=client.post(S+'/reservations/'+booking['id']+'/pay',headers=me,json={'idempotency_key':uuid4().hex})
    assert paid.status_code==200,paid.text
    assert client.post(B+'/tickets/check-in',headers=staff,json={'code':booking['qr'],'version':booking['version']}).status_code==409
    lookup=client.post(B+'/tickets/lookup',headers=staff,json={'code':booking['qr']}).json()
    response=client.post(B+'/tickets/check-in',headers=staff,json={'code':booking['qr'],'version':lookup['version']})
    assert response.status_code==200,response.text
    assert response.json()['wallet_paid'] and not response.json()['cash_received']
    assert client.get('/api/zos/kss/wallet',headers=me).json()['balance_iqd']==7000


def test_boarding_window_cancellation_and_staff_revocation(client,boss):
    bus,staff,me,booking=journey(client,boss,hours=3)
    code={'code':booking['qr']}
    assert client.post(B+'/tickets/lookup',headers=staff,json=code).json()['can_board'] is False
    assert client.post(B+'/tickets/check-in',headers=staff,json={**code,'version':booking['version'],'cash_received':True}).status_code==409
    cfg=client.get(S+'/kss-bus/manage/settings',headers=boss).json()
    assert client.put(S+'/kss-bus/manage/settings',headers=boss,json={**cfg,'boarding_before_minutes':240}).status_code==200
    assert client.post(B+'/tickets/lookup',headers=staff,json=code).json()['can_board'] is True
    assert client.post(S+'/reservations/'+booking['id']+'/cancel',headers=me).status_code==200
    assert client.post(B+'/tickets/check-in',headers=staff,json={**code,'version':booking['version'],'cash_received':True}).status_code==409
    with SessionLocal() as db:
        row=db.query(ZosStaff).filter_by(username='boarding-driver').one();row.status='stopped';db.commit()
    assert client.post(B+'/tickets/lookup',headers=staff,json=code).status_code==401
