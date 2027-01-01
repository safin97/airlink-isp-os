import json
from datetime import date, timedelta
from urllib.error import HTTPError, URLError

import pytest
from fastapi import HTTPException
from airlink import kss_google_flights as google
from airlink.db import SessionLocal
from airlink.models import ZosSetting, KssFlightOrder
from airlink.security import cipher
from test_kss_flights import published_flight_app, open_flights, order_body
from test_zos import boss, customer, office_account

API = '/api/zos/kss/flights'
KEY = 'test-key-only-never-a-real-provider-key'


@pytest.fixture(autouse=True)
def no_provider_network(monkeypatch):
    google._cache.clear()
    def forbidden(*args, **kwargs):
        raise AssertionError('Tests must not contact a real flight provider')
    monkeypatch.setattr(google, 'urlopen', forbidden)


def connect(client, boss, **extra):
    response = client.put(API+'/connection', headers=boss, json={
        'enabled': True, 'api_key': KEY, 'version': 0, **extra})
    assert response.status_code == 200, response.text
    return response.json()


def result(params, secret):
    assert secret == KEY
    returning = 'departure_token' in params
    dep, arr = ('IST','EBL') if returning else ('EBL','IST')
    day = params.get('return_date') if returning else params['outbound_date']
    option = {'flights': [{'departure_airport': {'id': dep, 'time': day+' 09:00'},
                          'arrival_airport': {'id': arr, 'time': day+' 12:00'},
                          'airline': 'Fixture Airline', 'flight_number': 'QA 321', 'airplane': 'Fixture aircraft',
                          'travel_class': 'Economy', 'extensions': ['Baggage confirmed by manager']}],
              'price': 450 if returning else 300, 'total_duration': 180,
              'extensions': ['Fare conditions depend on selection']}
    if not returning and params['type'] == 1:
        option['departure_token'] = 'provider-return-token'
    return {'search_metadata': {'status': 'Success'}, 'best_flights': [option], 'other_flights': [option]}


def search(client, trip=None, **extra):
    return client.post(API+'/search', json={'source':'google', 'trip': trip or order_body()['trip'], **extra})


def test_connection_key_is_encrypted_owner_only_and_cas(client, boss):
    assert client.get(API+'/connection').status_code == 401
    token = customer(client)
    assert client.get(API+'/connection', headers=token).status_code in (401,403)
    assert search(client).status_code == 503
    saved = connect(client, boss)
    assert saved['key_saved'] and saved['enabled'] and KEY not in json.dumps(saved)
    with SessionLocal() as db:
        stored = json.loads(db.get(ZosSetting, google.KEY).value)
        assert KEY not in json.dumps(stored)
        assert cipher().decrypt(stored['encrypted_key'].encode()).decode() == KEY
    assert client.put(API+'/connection', headers=boss, json={'enabled':False,'version':0}).status_code == 409
    keep = client.put(API+'/connection', headers=boss, json={'enabled':True,'version':1})
    assert keep.status_code == 200 and keep.json()['key_saved']
    clear = client.put(API+'/connection', headers=boss, json={'enabled':False,'clear_key':True,'version':2})
    assert clear.status_code == 200 and not clear.json()['key_saved']
    assert search(client).status_code == 503


def test_search_uses_only_trip_fields_and_preserves_currency_local_time(client, boss, monkeypatch):
    connect(client, boss)
    requests=[]
    def provider(params, secret):
        requests.append(params)
        return result(params, secret)
    monkeypatch.setattr(google, 'provider_request', provider)
    response = search(client)
    assert response.status_code == 200, response.text
    data=response.json(); assert data['source']=='google-flights' and len(data['outbound'])==1
    flight=data['outbound'][0]
    assert flight['fare_currency']=='USD' and flight['fare_amount']==300
    assert flight['time_basis']=='airport-local' and not flight['departure_at'].endswith('Z')
    assert flight['source']=='Google Flights via SerpApi' and flight['duration_minutes']==180
    assert 'api_key' not in response.text and KEY not in response.text and 'provider-return-token' not in response.text
    assert requests[0]['departure_id']=='EBL' and requests[0]['arrival_id']=='IST' and requests[0]['type']==2
    assert 'passengers' not in requests[0] and 'phone' not in requests[0]
    assert search(client).status_code == 200 and len(requests)==1  # local cache
    assert client.get(API+'/connection', headers=boss).json()['searches_today']==1
    assert search(client, {**order_body()['trip'], 'origin':'Not an airport'}).status_code==422


def test_google_selection_is_bound_to_trip_and_never_prices_or_pays_order(client, boss, monkeypatch):
    open_flights(client,boss);connect(client,boss)
    monkeypatch.setattr(google,'provider_request',result)
    flight=search(client).json()['outbound'][0]
    body=order_body();body['google_selection']={'outbound':flight['offer_token']}
    body['flight']={'airline':'Forged airline','price_seen':'1 IQD','note':'Please check this option'}
    token=customer(client)
    response=client.post(API+'/orders',headers=token,json=body)
    assert response.status_code==201,response.text
    order=response.json()
    assert order['status']=='requested' and order['amount'] is None
    assert order['flight']['airline']=='Fixture Airline' and order['flight']['google_fare']['fare_amount']==300
    assert 'offer_token' not in json.dumps(order['flight']) and 'encrypted_key' not in response.text
    assert client.post(API+'/orders/'+order['id']+'/pay',headers=token).status_code==409
    body['trip']['destination']='Dubai (DXB)'
    assert client.post(API+'/orders',headers=token,json=body).status_code==409
    body['trip']['destination']='Istanbul (IST)';body['google_selection']['outbound']='tampered'
    assert client.post(API+'/orders',headers=token,json=body).status_code==409


def test_round_trip_returns_are_linked_to_outbound_and_fare_is_not_added(client,boss,monkeypatch):
    open_flights(client,boss);connect(client,boss);calls=[]
    def provider(params, secret):calls.append(params);return result(params,secret)
    monkeypatch.setattr(google,'provider_request',provider)
    body=order_body(return_date=str(date.today()+timedelta(days=27)))
    outbound=search(client,body['trip']).json()['outbound'][0]
    returning=search(client,body['trip'],outbound_token=outbound['offer_token'])
    assert returning.status_code==200,returning.text
    inbound=returning.json()['inbound'][0]
    assert calls[-1]['departure_token']=='provider-return-token'
    body['google_selection']={'outbound':outbound['offer_token']}
    token=customer(client)
    assert client.post(API+'/orders',headers=token,json=body).status_code==422
    body['google_selection']['inbound']=inbound['offer_token']
    order=client.post(API+'/orders',headers=token,json=body)
    assert order.status_code==201,order.text
    assert order.json()['flight']['google_fare']['fare_amount']==450
    assert len(order.json()['flight']['schedules'])==2
    another=search(client,body['trip']).json()['outbound'][0]
    body['google_selection']['outbound']=another['offer_token']
    assert client.post(API+'/orders',headers=token,json=body).status_code==409


def test_budget_errors_and_empty_results_are_distinct(client,boss,monkeypatch):
    actual_request = google.provider_request
    connect(client,boss,daily_limit=1)
    monkeypatch.setattr(google,'provider_request',lambda *args: {'search_metadata':{'status':'Success'}, 'other_flights':[]})
    assert search(client).json()['outbound']==[]
    next_trip={**order_body()['trip'],'departure_date':str(date.today()+timedelta(days=22))}
    assert search(client,next_trip).status_code==429
    # HTTP failures never include the provider URL or credentials in customer errors.
    for code in (401,403,429,500):
        def fail(*args,**kwargs):raise HTTPError('https://serpapi.com/?api_key='+KEY,code,'private',{},None)
        monkeypatch.setattr(google,'urlopen',fail)
        with pytest.raises(HTTPException) as error:actual_request({},KEY)
        assert KEY not in error.value.detail and 'https://' not in error.value.detail


def test_expired_or_reconfigured_offer_cannot_be_ordered(client,boss,monkeypatch):
    open_flights(client,boss);connect(client,boss);monkeypatch.setattr(google,'provider_request',result)
    flight=search(client).json()['outbound'][0]
    token=customer(client);body=order_body();body['google_selection']={'outbound':flight['offer_token']}
    payload=cipher().decrypt(flight['offer_token'].encode())
    import time
    body['google_selection']['outbound']=cipher().encrypt_at_time(payload,int(time.time())-google.OFFER_TTL-1).decode()
    assert client.post(API+'/orders',headers=token,json=body).status_code==409
    body['google_selection']['outbound']=flight['offer_token']
    client.put(API+'/connection',headers=boss,json={'enabled':True,'version':1})
    assert client.post(API+'/orders',headers=token,json=body).status_code==409


def test_assigned_manager_can_handle_only_their_flight_requests(client,boss):
    open_flights(client,boss)
    manager_id,manager=office_account(client,boss,'manager','flight-manager')
    _,unassigned=office_account(client,boss,'manager','other-manager')
    assigned=client.put('/api/zos/kss/apps/managers',headers=boss,json={'managers':{manager_id:['flights']}})
    assert assigned.status_code==200,assigned.text
    assert client.get(API+'/settings',headers=manager).json()['can_configure'] is False
    assert client.get(API+'/connection',headers=manager).status_code==403
    token=customer(client)
    order=client.post(API+'/orders',headers=token,json=order_body()).json()
    assert client.get(API+'/orders',headers=manager).json()['orders'][0]['id']==order['id']
    assert client.get(API+'/orders',headers=unassigned).status_code==403
    priced=client.post(API+'/orders/'+order['id']+'/price',headers=manager,json={'cost_iqd':100000})
    assert priced.status_code==200,priced.text
    assert client.post(API+'/orders/'+order['id']+'/ticket',headers=manager,json={'booking_reference':'ABC123'}).status_code==409
    with SessionLocal() as db:
        row=db.get(KssFlightOrder,order['id']);row.flight={**row.flight,'app_id':'unassigned-flight-app'};db.commit()
    assert client.get(API+'/orders',headers=manager).json()['orders']==[]
    assert client.post(API+'/orders/'+order['id']+'/price',headers=manager,json={'cost_iqd':100000}).status_code==404
