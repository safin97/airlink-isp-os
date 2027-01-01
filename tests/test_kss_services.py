from datetime import timedelta
from uuid import uuid4
from test_zos import boss, customer, office_account, no_road_service
from test_kss_apps import app_list, APPS
from test_kss_ads import words
from airlink.models import now, KssPrivateDocument, KssWalletAccount, KssWalletTransaction, KssWalletPosting
from airlink.db import SessionLocal

S='/api/zos/kss/services'

def setup(client,boss,kind='hotels'):
    r=client.put(APPS+'/manage',headers=boss,json=app_list({'id':kind,'name':words(kind),'mode':'items'}))
    assert r.status_code==200,r.text
    return S+'/'+kind

def resource(client,boss,path,kind='room',**changes):
    body={'kind':kind,'title':words('Test room'),'price_iqd':50000,'capacity':1,'guests':2,
          'available_from':str(now().date()),'available_until':str((now()+timedelta(days=90)).date()),**changes}
    r=client.post(path+'/manage/resources',headers=boss,json=body)
    assert r.status_code==201,r.text
    return r.json()

def reserve(row,kind='hotels',**changes):
    return {'resource_id':row['id'],'kind':kind,'idempotency_key':uuid4().hex,
            'start_date':str((now()+timedelta(days=2)).date()),'end_date':str((now()+timedelta(days=4)).date()),**changes}


def test_hotel_dates_ownership_capacity_idempotency_and_cancel(client,boss):
    path=setup(client,boss);r=resource(client,boss,path);me=customer(client);other=customer(client,'07701230001')
    body=reserve(r)
    first=client.post(path+'/bookings',headers=me,json=body)
    assert first.status_code==201,first.text
    booking=first.json();assert booking['total_iqd']==100000
    assert client.post(path+'/bookings',headers=me,json=body).json()['id']==booking['id']
    assert client.post(path+'/bookings',headers=me,json={**body,'guests':2}).status_code==409
    assert client.post(path+'/bookings',headers=other,json=reserve(r)).status_code==409
    assert client.get(S+'/reservations/'+booking['id'],headers=other).status_code==404
    assert client.post(S+'/reservations/'+booking['id']+'/cancel',headers=me).status_code==200
    assert client.post(path+'/bookings',headers=other,json=reserve(r)).status_code==201
    assert client.post(path+'/bookings',headers=me,json=reserve(r,start_date=str((now()+timedelta(days=4)).date()),end_date=str((now()+timedelta(days=6)).date()))).status_code==201
    assert client.get(path+'/resources').json()['resources'][0]['rating'] is None


def test_inventory_permissions_versions_and_archive_preserve_reservations(client,boss):
    path=setup(client,boss);r=resource(client,boss,path);me=customer(client)
    _,manager=office_account(client,boss,'manager','unassigned')
    assert client.get(path+'/manage/resources',headers=manager).status_code==403
    assert client.post(path+'/manage/resources',headers=me,json={}).status_code in (401,403)
    booking=client.post(path+'/bookings',headers=me,json=reserve(r)).json()
    current=client.get(path+'/manage/resources',headers=boss).json()['resources'][0]
    clean={k:v for k,v in current.items() if k not in ('id','app_id','rating','review_count')}
    assert client.put(path+'/manage/resources/'+r['id'],headers=boss,json={**clean,'capacity':2}).status_code==409
    assert client.delete(path+'/manage/resources/'+r['id'],headers=boss).status_code==200
    assert client.get(path+'/resources').json()['resources']==[]
    assert client.get(S+'/reservations/'+booking['id'],headers=me).status_code==200


def test_jobs_cv_is_private_and_requires_actual_application(client,boss):
    path=setup(client,boss,'jobs');job=resource(client,boss,path,'job');me=customer(client);other=customer(client,'07701230001')
    import base64
    upload=client.post(path+'/documents',headers=me,json={'purpose':'cv','name':'cv.pdf','content_base64':base64.b64encode(b'%PDF-1.7\nTest CV').decode()})
    assert upload.status_code==201,upload.text
    doc=upload.json()['id']
    assert client.get(S+'/documents/'+doc+'/content').status_code==401
    assert client.get(S+'/documents/'+doc+'/content',headers=other).status_code==404
    assert client.get(path+'/manage/documents/'+doc,headers=boss).status_code==404
    r=client.post(path+'/bookings',headers=me,json=reserve(job,'jobs',document_id=doc))
    assert r.status_code==201,r.text
    assert r.json()['total_iqd']==0
    assert client.get(path+'/manage/documents/'+doc,headers=boss).status_code==200
    assert client.post(path+'/bookings',headers=me,json=reserve(job,'jobs',document_id=doc)).status_code==409
    with SessionLocal() as db:
        assert b'Test CV' not in db.get(KssPrivateDocument,doc).content
    assert client.put(path+'/profile',headers=other,json={'document_id':doc}).status_code==422


def test_delivery_quotes_are_configured_server_side_and_tracking_is_private(client,boss):
    path=setup(client,boss,'delivery');me=customer(client)
    body={'kind':'delivery','idempotency_key':uuid4().hex,'pickup':'Office','destination':'Home',
          'pickup_lat':37.14,'pickup_lng':42.68,'destination_lat':37.15,'destination_lng':42.69,'weight_kg':2}
    assert client.post(path+'/delivery/quote',headers=me,json=body).status_code==409
    cfg=client.get(path+'/manage/settings',headers=boss).json()
    r=client.put(path+'/manage/settings',headers=boss,json={**cfg,'delivery_base_iqd':2000,'delivery_per_km_iqd':500,'delivery_per_kg_iqd':100})
    assert r.status_code==200,r.text
    quote=client.post(path+'/delivery/quote',headers=me,json=body).json()
    assert quote['total_iqd']==3200
    r=client.post(path+'/bookings',headers=me,json=body)
    assert r.status_code==201,r.text
    assert r.json()['total_iqd']==quote['total_iqd']
    assert 'courier' not in r.json()['data']
    assert client.post(path+'/bookings',headers=me,json={**body,'total_iqd':1}).status_code==422


def test_booking_wallet_uses_ledger_and_cancellation_refunds_once(client,boss):
    path=setup(client,boss);r=resource(client,boss,path);me=customer(client)
    booking=client.post(path+'/bookings',headers=me,json=reserve(r)).json()
    pay=S+'/reservations/'+booking['id']+'/pay'
    assert client.post(pay,headers=me,json={'idempotency_key':uuid4().hex}).status_code==409
    W='/api/zos/kss/wallet'
    cfg=client.get(W+'/config').json()
    cfg={k:v for k,v in cfg.items() if k in ('enabled','deposits','transfers','service_apps','max_transaction_iqd','version')}
    assert client.put(W+'/manage',headers=boss,json={**cfg,'enabled':True,'service_apps':['hotels']}).status_code==200
    assert client.post(pay,headers=me,json={'idempotency_key':uuid4().hex}).status_code==409
    # Isolated test DB only: a balanced opening ledger, no payment provider calls.
    who=client.get('/api/zos/customer/me',headers=me).json()['id']
    from airlink.kss_wallet import post
    with SessionLocal() as db:
        post(db,who,uuid4().hex,'deposit',200000,'__funding__',who,'test-funding');db.commit()
    first=client.post(pay,headers=me,json={'idempotency_key':uuid4().hex})
    assert first.status_code==200,first.text
    assert first.json()['amount_iqd']==100000
    assert client.post(pay,headers=me,json={'idempotency_key':uuid4().hex}).json()['id']==first.json()['id']
    cancel=S+'/reservations/'+booking['id']+'/cancel'
    assert client.post(cancel,headers=me).status_code==200
    assert client.post(cancel,headers=me).status_code==200
    assert client.get(W,headers=me).json()['balance_iqd']==200000
    assert client.post(pay,headers=me,json={'idempotency_key':uuid4().hex}).status_code==409
    with SessionLocal() as db:
        assert db.query(KssWalletTransaction).filter_by(kind='refund').count()==1
        assert sum(p.delta_iqd for p in db.query(KssWalletPosting).all())==0


def test_concurrent_hotel_requests_do_not_oversell(client,boss):
    from concurrent.futures import ThreadPoolExecutor
    path=setup(client,boss);room=resource(client,boss,path)
    one=customer(client);two=customer(client,'07701230001')
    with ThreadPoolExecutor(2) as pool:
        responses=list(pool.map(lambda h:client.post(path+'/bookings',headers=h,json=reserve(room)),[one,two]))
    assert sorted(r.status_code for r in responses)==[201,409],[r.text for r in responses]


def test_pharmacy_requires_licensed_pharmacist_and_single_use_private_approval(client,boss):
    import base64
    path=setup(client,boss,'pharmacy');me=customer(client);other=customer(client,'07701230001')
    items=client.put(APPS+'/pharmacy/items/manage',headers=boss,json={'items':[{'price_iqd':4000,'prescription_required':True,'available':True}]}).json()['items']
    identity=items[0]['id'];order={'app_id':'pharmacy','lines':[{'item_id':identity,'quantity':1}]}
    assert client.post('/api/zos/kss/orders',headers=me,json=order).status_code==409
    doc=client.post(path+'/documents',headers=me,json={'purpose':'prescription','name':'rx.pdf','content_base64':base64.b64encode(b'%PDF-1.7 rx').decode()}).json()['id']
    staff=client.get('/api/zos/me',headers=boss).json()['id']
    cfg=client.get(path+'/manage/settings',headers=boss).json()
    assert client.put(path+'/manage/settings',headers=boss,json={**cfg,'pharmacy_license':'owner-verified-test-license','license_expires':str((now()+timedelta(days=365)).date()),'pharmacist_ids':[staff]}).status_code==200
    approved=client.post(path+'/manage/documents/'+doc+'/review',headers=boss,json={'status':'approved','item_ids':[identity],'expires_at':(now()+timedelta(days=7)).isoformat()})
    assert approved.status_code==200,approved.text
    assert client.post('/api/zos/kss/orders',headers=other,json={**order,'prescription_id':doc}).status_code==403
    assert client.post('/api/zos/kss/orders',headers=me,json={**order,'lines':[{'item_id':identity,'quantity':2}],'prescription_id':doc}).status_code==403
    assert client.post(path+'/manage/documents/'+doc+'/review',headers=boss,json={'status':'approved','item_ids':[identity],'expires_at':(now()+timedelta(days=7)).isoformat()}).status_code==409
    assert client.post('/api/zos/kss/orders',headers=me,json={**order,'prescription_id':doc}).status_code==201
    assert client.post('/api/zos/kss/orders',headers=me,json={**order,'prescription_id':doc}).status_code==403


def test_personal_booking_notifications_are_not_broadcast(client,boss):
    path=setup(client,boss);room=resource(client,boss,path);me=customer(client);other=customer(client,'07701230001')
    client.post(path+'/bookings',headers=me,json=reserve(room))
    endpoint='/api/zos/kss/superapp/notifications'
    assert len(client.get(endpoint,headers=me).json()['notifications'])==1
    assert client.get(endpoint,headers=other).json()['notifications']==[]
    assert client.get('/api/zos/kss/superapp/me',headers=other).json()['unread']==0


def test_taxi_matching_only_fresh_available_category_and_chat_is_private(client,boss):
    from test_zos import ready_driver,HOSPITAL,DELAL
    setup(client,boss)
    me=customer(client);other=customer(client,'07701230001');driver_id,driver=ready_driver(client,boss)
    body={'pickup':HOSPITAL,'destination':DELAL,'mini_app':True,'category':'standard'}
    result=client.post('/api/zos/customer/orders',headers=me,json=body)
    assert result.status_code==201,result.text
    order=result.json();assert order['status']=='sent'
    assert client.get('/api/zos/driver/order',headers=driver).json()['order']['id']==order['id']
    endpoint='/api/zos/kss/taxi/'+str(order['id'])
    assert client.post(endpoint+'/messages',headers=me,json={'text':'I am outside'}).status_code==200
    assert client.get('/api/zos/kss/taxi/driver/'+str(order['id'])+'/messages',headers=driver).json()['messages'][0]['text']=='I am outside'
    assert client.get(endpoint+'/messages',headers=other).status_code==404
    shared=client.post(endpoint+'/share',headers=me).json()['code']
    snapshot=client.get('/api/zos/kss/taxi/shared/'+shared)
    assert snapshot.status_code==200 and 'customer_phone' not in snapshot.text


def test_scheduled_taxi_is_not_offered_early(client,boss):
    from test_zos import ready_driver,HOSPITAL,DELAL
    setup(client,boss);me=customer(client);_,driver=ready_driver(client,boss)
    response=client.post('/api/zos/customer/orders',headers=me,json={'pickup':HOSPITAL,'destination':DELAL,'mini_app':True,'scheduled_at':(now()+timedelta(hours=2)).isoformat()})
    assert response.status_code==201,response.text
    assert response.json()['status']=='new'
    assert client.get('/api/zos/driver/order',headers=driver).json()['order'] is None


def test_bus_seats_are_server_reserved_and_cancel_releases_them(client,boss):
    from test_zos import HOSPITAL,DELAL
    setup(client,boss)
    line=client.post('/api/zos/bus-lines',headers=boss,json={'name':'Test route','stations':[HOSPITAL,DELAL]}).json()
    bus=client.post('/api/zos/buses',headers=boss,json={'number':'T1','plate':'TEST','line_id':line['id']}).json()
    path=S+'/kss-bus'
    row=resource(client,boss,path,'departure',capacity=2,price_iqd=3000,line_id=line['id'],bus_id=bus['id'],origin=HOSPITAL['name'],destination=DELAL['name'],departure_at=(now()+timedelta(days=1)).isoformat())
    me=customer(client);other=customer(client,'07701230001')
    request=reserve(row,'bus',seats=[1],passengers=['Test passenger'])
    first=client.post(path+'/bookings',headers=me,json=request)
    assert first.status_code==201,first.text
    assert first.json()['total_iqd']==3000
    assert client.post(path+'/bookings',headers=other,json={**request,'idempotency_key':uuid4().hex}).status_code==409
    assert client.post(path+'/bookings',headers=other,json={**request,'idempotency_key':uuid4().hex,'seats':[3]}).status_code==422
    assert client.get(path+'/resources').json()['resources'][0]['reserved_seats']==[1]
    assert client.get(S+'/config').json()['apps']['kss-bus']['kind']=='bus'
    assert client.post(S+'/reservations/'+first.json()['id']+'/cancel',headers=me).status_code==200
    assert client.post(path+'/bookings',headers=other,json={**request,'idempotency_key':uuid4().hex}).status_code==201


def test_driver_photo_validation_and_customer_trip_assignment(client,boss):
    import base64
    from io import BytesIO
    from PIL import Image
    from test_zos import ready_driver,HOSPITAL,DELAL
    setup(client,boss);me=customer(client);_,driver=ready_driver(client,boss)
    assert client.put('/api/zos/kss/taxi/driver/photo',headers=driver,json={'avatar':'data:image/png;base64,invalid'}).status_code==422
    data=BytesIO();Image.new('RGB',(16,16),(0,40,80)).save(data,format='PNG')
    avatar='data:image/png;base64,'+base64.b64encode(data.getvalue()).decode()
    result=client.put('/api/zos/kss/taxi/driver/photo',headers=driver,json={'avatar':avatar})
    assert result.status_code==200,result.text
    trip=client.post('/api/zos/customer/orders',headers=me,json={'pickup':HOSPITAL,'destination':DELAL,'mini_app':True}).json()
    assert client.post('/api/zos/driver/orders/'+str(trip['id'])+'/accept',headers=driver).status_code==200
    trip=client.get('/api/zos/customer/order',headers=me).json()['order']
    assert trip['driver']['avatar'].startswith('data:image/')


def test_flight_watch_notifications_are_private_and_localized(client,boss):
    path=setup(client,boss,'flights');me=customer(client);other=customer(client,'07701230001')
    row=resource(client,boss,path,'flight',flight_number='TEST123',source='Operator test schedule',departure_at=(now()+timedelta(days=1)).isoformat())
    assert client.put(path+'/profile',headers=me,json={'saved':[row['id']]}).status_code==200
    body={k:v for k,v in row.items() if k not in ('id','app_id','rating','review_count')}
    changed=client.put(path+'/manage/resources/'+row['id'],headers=boss,json={**body,'flight_status':'delayed'})
    assert changed.status_code==200,changed.text
    endpoint='/api/zos/kss/superapp/notifications'
    messages=client.get(endpoint,headers=me).json()['notifications']
    assert len(messages)==1 and 'TEST123' in str(messages)
    assert 'متأخرة' in str(messages)
    assert client.get(endpoint,headers=other).json()['notifications']==[]
    report=client.get(path+'/manage/report',headers=boss)
    assert report.status_code==200 and report.json()['active_resources']==1
    assert client.get(path+'/manage/report',headers=me).status_code in (401,403)


def test_restaurant_reviews_require_own_completed_order_and_keep_product_ratings_separate(client,boss):
    from test_kss_orders import shop, ORDERS
    s=shop(client,boss);me=customer(client);other=customer(client,'07701230001')
    order=client.post(ORDERS,headers=me,json={'app_id':'shop','lines':[{'item_id':s['tea'],'quantity':1}]}).json()['orders'][0]
    path=S+'/shop/reviews'
    body={'target':'app:shop','reference':order['id'],'rating':4,'text':'Good service'}
    assert client.post(path,headers=me,json=body).status_code==403
    endpoint=ORDERS+'/manage/'+order['id']
    assert client.post(endpoint+'/accept',headers=boss,json={}).status_code==200
    assert client.post(endpoint+'/done',headers=boss,json={}).status_code==200
    assert client.post(path,headers=other,json=body).status_code==403
    assert client.post(path,headers=me,json={**body,'target':'app:cafe'}).status_code==403
    assert client.post(path,headers=me,json=body).status_code==201
    assert client.post(path,headers=me,json=body).status_code==409
    assert client.post(path,headers=me,json={**body,'target':s['tea'],'rating':5}).status_code==201
    summary=client.get(path+'/app:shop').json()
    assert summary['rating']==4 and summary['review_count']==1
    assert client.get(path+'/'+s['tea']).json()['rating']==5
    assert client.get(S+'/cafe/reviews/app:cafe').json()['rating'] is None
    assert 'customer_id' not in str(summary)
    catalog=client.get(APPS+'/manage',headers=boss).json()
    next(a for a in catalog['apps'] if a['id']=='shop')['access']='authenticated'
    assert client.put(APPS+'/manage',headers=boss,json=catalog).status_code==200
    assert client.get(path+'/app:shop').status_code==401
    assert client.get(path+'/app:shop',headers=me).json()['rating']==4
    catalog=client.get(APPS+'/manage',headers=boss).json()
    next(a for a in catalog['apps'] if a['id']=='shop')['maintenance']=True
    assert client.put(APPS+'/manage',headers=boss,json=catalog).status_code==200
    assert client.post(path,headers=me,json=body).status_code==503
