import json
from datetime import date, timedelta
from types import SimpleNamespace

import pytest

from airlink import kss_flights, payments
from airlink.db import SessionLocal
from airlink.models import KssFlightOrder, now
from test_zos import boss, customer


@pytest.fixture(autouse=True)
def published_flight_app(client, boss):
    from test_kss_apps import app_list, APPS
    from test_kss_ads import words
    result = client.put(APPS + '/manage', headers=boss, json=app_list(
        {'id': 'flights', 'mode': 'flights', 'name': words('AL Flight Ticket')}))
    assert result.status_code == 200, result.text


@pytest.fixture
def fib(monkeypatch):
    state = {'status': 'pending', 'created': [], 'cancelled': []}
    gateway = SimpleNamespace(environment='sandbox', encrypted_credentials='secret')
    monkeypatch.setattr(payments, 'shared_gateway', lambda db, provider: gateway if provider == 'fib' else None)

    def create(order):
        state['created'].append((order.amount, order.description))
        return 'fib-%d' % len(state['created']), {'qr_data': 'data:image/png;base64,AA', 'code': 'ABC'}
    monkeypatch.setattr(payments, 'create_provider_payment', create)
    monkeypatch.setattr(payments, 'verify_provider_payment', lambda order: state['status'])
    monkeypatch.setattr(payments, 'cancel_fib_payment', lambda order: state['cancelled'].append(order.id))
    return state


def open_flights(client, boss, markup='5', fee=0):
    current = client.get('/api/zos/kss/flights/settings', headers=boss).json()
    r = client.put('/api/zos/kss/flights/settings', headers=boss, json={
        'markup_percent': markup, 'fee_iqd': fee, 'enabled': True, 'version': current['version']})
    assert r.status_code == 200, r.text


def order_body(**trip):
    return {
        'trip': {'origin': 'Erbil (EBL)', 'destination': 'Istanbul (IST)',
                 'departure_date': (date.today() + timedelta(days=20)).isoformat(), **trip},
        'flight': {'airline': 'Turkish Airlines', 'flight_number': 'TK 1191', 'departs': '08:00 → 10:50',
                   'price_seen': '210 USD'},
        'passengers': [{'type': 'adult', 'title': 'mr', 'given_name': 'Ali', 'family_name': 'Hassan',
                        'born_on': '1990-05-04'}],
    }


def test_settings_and_closed_flights(client, boss):
    assert client.get('/api/zos/kss/flights/settings').status_code == 401
    assert client.get('/api/zos/kss/flights/config').json() == {'open': False}
    token = customer(client)
    assert client.post('/api/zos/kss/flights/orders', headers=token, json=order_body()).status_code == 503
    open_flights(client, boss, markup='7.5', fee=2000)
    assert client.get('/api/zos/kss/flights/config').json() == {'open': True}
    view = client.get('/api/zos/kss/flights/settings', headers=boss).json()
    assert view['markup_percent'] == '7.5' and view['fee_iqd'] == 2000


def test_order_price_pay_and_ticket(client, boss, fib):
    open_flights(client, boss, markup='5', fee=1000)
    token = customer(client)
    assert client.post('/api/zos/kss/flights/orders', json=order_body()).status_code == 401
    r = client.post('/api/zos/kss/flights/orders', headers=token, json=order_body())
    assert r.status_code == 201, r.text
    order = r.json()
    assert order['status'] == 'requested' and order['passenger_names'] == ['Ali Hassan']
    with SessionLocal() as db:
        assert 'Hassan' not in db.get(KssFlightOrder, order['id']).passengers  # encrypted
    path = '/api/zos/kss/flights/orders/' + order['id']
    assert client.post(path + '/pay', headers=token).status_code == 409  # no price yet

    office = client.get('/api/zos/kss/flights/orders', headers=boss).json()['orders'][0]
    assert office['passengers'][0]['born_on'] == '1990-05-04' and office['contact']['phone'] == '07701230000'
    assert client.post(path + '/price', headers=token, json={'cost_iqd': 275000}).status_code in (401, 403)
    # 275,100 + 5% = 288,855; + 1,000 fee = 289,855 → rounded up to 290,000.
    priced = client.post(path + '/price', headers=boss, json={'cost_iqd': 275100, 'note': 'Price for 24h'}).json()
    assert priced['status'] == 'priced' and priced['amount'] == '290000'

    paying = client.post(path + '/pay', headers=token).json()
    assert paying['status'] == 'pending' and paying['checkout']['code'] == 'ABC' and paying['deadline']
    assert fib['created'] == [('290000', 'KSS flight ticket ' + order['id'][:12])]
    assert client.post(path + '/pay', headers=token).json()['status'] == 'pending'  # a second tap pays nothing new
    assert len(fib['created']) == 1
    assert client.post(path + '/ticket', headers=boss, json={'booking_reference': 'RZPVXX'}).status_code == 409

    fib['status'] = 'paid'
    assert client.get(path, headers=token).json()['status'] == 'paid'
    done = client.post(path + '/ticket', headers=boss, json={'booking_reference': 'rzpvxx', 'note': 'Seat 12A'}).json()
    assert done['status'] == 'ticketed' and done['booking_reference'] == 'RZPVXX'
    mine = client.get('/api/zos/kss/flights/orders/mine', headers=token).json()['orders']
    assert mine[0]['booking_reference'] == 'RZPVXX' and 'passengers' not in mine[0]
    other = customer(client, phone='07701239999')
    assert client.get(path, headers=other).status_code == 404


def test_unpaid_payment_returns_to_the_price_and_prices_end(client, boss, fib):
    open_flights(client, boss)
    token = customer(client)
    order = client.post('/api/zos/kss/flights/orders', headers=token, json=order_body()).json()
    path = '/api/zos/kss/flights/orders/' + order['id']
    client.post(path + '/price', headers=boss, json={'cost_iqd': 100000, 'valid_hours': 2})
    client.post(path + '/pay', headers=token)
    fib['status'] = 'expired'
    kss_flights.process_pending()
    again = client.get(path, headers=token).json()
    assert again['status'] == 'priced' and again['detail'] == 'The payment time ended.'
    with SessionLocal() as db:
        db.get(KssFlightOrder, order['id']).price_valid_until = now() - timedelta(minutes=1)
        db.commit()
    assert client.get(path, headers=token).json()['status'] == 'price_ended'
    assert client.post(path + '/pay', headers=token).status_code == 409
    assert client.post(path + '/price', headers=boss, json={'cost_iqd': 110000}).json()['status'] == 'priced'


def test_paid_but_no_ticket_waits_for_a_refund(client, boss, fib):
    open_flights(client, boss)
    token = customer(client)
    order = client.post('/api/zos/kss/flights/orders', headers=token, json=order_body()).json()
    path = '/api/zos/kss/flights/orders/' + order['id']
    client.post(path + '/price', headers=boss, json={'cost_iqd': 100000})
    client.post(path + '/pay', headers=token)
    fib['status'] = 'paid'
    kss_flights.process_pending()
    r = client.post(path + '/cannot-buy', headers=boss, json={'note': 'The flight is full.'})
    assert r.json()['status'] == 'needs_refund'
    assert client.get(path, headers=token).json()['office_note'] == 'The flight is full.'
    assert client.post(path + '/refunded', headers=boss).json()['status'] == 'refunded'


def test_order_checks(client, boss, fib):
    open_flights(client, boss)
    token = customer(client)
    url = '/api/zos/kss/flights/orders'
    bad_name = order_body()
    bad_name['passengers'][0]['given_name'] = 'علی'
    assert client.post(url, headers=token, json=bad_name).status_code == 422
    assert client.post(url, headers=token, json=order_body(adults=2)).status_code == 422  # one passenger missing
    past = order_body(departure_date=(date.today() - timedelta(days=1)).isoformat())
    assert client.post(url, headers=token, json=past).status_code == 422
    with_passport = order_body()
    with_passport['passengers'][0]['passport'] = {'number': 'A1234567', 'country': 'IQ', 'expires_on': '2030-01-01'}
    assert client.post(url, headers=token, json=with_passport).status_code == 201


def test_customer_cancels_and_office_refuses(client, boss, fib):
    open_flights(client, boss)
    token = customer(client)
    first = client.post('/api/zos/kss/flights/orders', headers=token, json=order_body()).json()
    second = client.post('/api/zos/kss/flights/orders', headers=token, json=order_body()).json()
    assert client.post(f"/api/zos/kss/flights/orders/{first['id']}/cancel", headers=token).json()['status'] == 'cancelled'
    refused = client.post(f"/api/zos/kss/flights/orders/{second['id']}/refuse", headers=boss,
                          json={'note': 'No seats on this day.'}).json()
    assert refused['status'] == 'refused'
    assert client.post(f"/api/zos/kss/flights/orders/{second['id']}/price", headers=boss,
                       json={'cost_iqd': 100000}).status_code == 409


def publish_flight(client, boss, **overrides):
    day = (date.today() + timedelta(days=20)).isoformat()
    data = {'kind': 'flight', 'title': {k: 'Erbil to Istanbul' for k in ('en','ku','ckb','ar')},
            'origin': 'Erbil (EBL)', 'destination': 'Istanbul (IST)',
            'airline': 'Test airline', 'flight_number': 'QA101',
            'departure_at': day + 'T23:30:00+03:00',
            'arrival_at': (date.today() + timedelta(days=21)).isoformat() + 'T02:30:00+03:00',
            'source': 'Owner verified schedule', 'price_iqd': 250000,
            'baggage': '20 kg', 'fare_rules': 'Office confirmation required', **overrides}
    response = client.post('/api/zos/kss/services/flights/manage/resources', headers=boss, json=data)
    assert response.status_code == 201, response.text
    return response.json()


def test_internal_search_filters_airport_date_status_cabin_and_visibility(client, boss):
    wanted = publish_flight(client, boss)
    publish_flight(client, boss, flight_status='cancelled')
    publish_flight(client, boss, active=False)
    publish_flight(client, boss, destination='Istanbul Sabiha (SAW)')
    publish_flight(client, boss, cabin='business')
    data = {'trip': order_body()['trip']}
    result = client.post('/api/zos/kss/flights/search', json=data)
    assert result.status_code == 200, result.text
    assert [f['id'] for f in result.json()['outbound']] == [wanted['id']]
    assert result.json()['source'] == 'owner-managed'
    assert result.json()['inbound'] == []
    data['trip']['origin'] = 'EBL'
    assert len(client.post('/api/zos/kss/flights/search', json=data).json()['outbound']) == 1
    data['trip']['departure_date'] = (date.today() + timedelta(days=21)).isoformat()
    assert client.post('/api/zos/kss/flights/search', json=data).json()['outbound'] == []
    assert client.post('/api/zos/kss/flights/search', json={**data, 'app_id': 'missing'}).status_code == 404
    token = customer(client)
    assert client.post('/api/zos/kss/services/flights/manage/resources', headers=token, json={}).status_code in (401,403)


def test_selected_schedule_is_canonical_and_stale_selection_rejected(client, boss):
    open_flights(client, boss)
    row = publish_flight(client, boss)
    body = order_body()
    body['selection'] = {'outbound': {'id': row['id'], 'version': row['version']}}
    body['flight'] = {'airline': 'tampered', 'price_seen': '1 IQD', 'note': 'Window preferred'}
    token = customer(client)
    response = client.post('/api/zos/kss/flights/orders', headers=token, json=body)
    assert response.status_code == 201, response.text
    order = response.json()
    assert order['amount'] is None and order['status'] == 'requested'
    assert order['flight']['airline'] == 'Test airline'
    assert order['flight']['schedules'][0]['price_iqd'] == 250000
    assert order['flight']['price_seen'] == '' and order['flight']['note'] == 'Window preferred'
    body['selection']['outbound']['version'] += 1
    assert client.post('/api/zos/kss/flights/orders', headers=token, json=body).status_code == 409
    body['selection']['outbound']['version'] -= 1
    client.delete('/api/zos/kss/services/flights/manage/resources/' + row['id'], headers=boss)
    assert client.post('/api/zos/kss/flights/orders', headers=token, json=body).status_code == 409


def test_round_trip_search_selection_and_custom_request(client, boss):
    open_flights(client, boss)
    outbound = publish_flight(client, boss)
    return_day = (date.today() + timedelta(days=25)).isoformat()
    inbound = publish_flight(client, boss, origin='Istanbul (IST)', destination='Erbil (EBL)',
                            departure_at=return_day+'T10:00:00+03:00', arrival_at=return_day+'T13:00:00+03:00')
    body = order_body(return_date=return_day)
    result = client.post('/api/zos/kss/flights/search', json={'trip': body['trip']}).json()
    assert [r['id'] for r in result['inbound']] == [inbound['id']]
    body['selection'] = {'outbound': {k: outbound[k] for k in ('id','version')}}
    token = customer(client)
    assert client.post('/api/zos/kss/flights/orders', headers=token, json=body).status_code == 422
    body['selection']['inbound'] = {k: inbound[k] for k in ('id','version')}
    order = client.post('/api/zos/kss/flights/orders', headers=token, json=body)
    assert order.status_code == 201, order.text
    assert len(order.json()['flight']['schedules']) == 2
    body.pop('selection'); body['flight'] = {'note': 'Please find a suitable flight'}
    custom = client.post('/api/zos/kss/flights/orders', headers=token, json=body)
    assert custom.status_code == 201 and custom.json()['flight']['source'] == 'custom-request'


def test_search_honors_app_publishing_and_requires_real_route(client, boss):
    from airlink.models import ZosSetting
    from airlink.kss_apps import APPS_KEY
    with SessionLocal() as db:
        setting = db.get(ZosSetting, APPS_KEY)
        data = json.loads(setting.value)
        for app in data['apps']:
            if app['id'] == 'flights': app['hidden'] = True
        setting.value = json.dumps(data); db.commit()
    assert client.post('/api/zos/kss/flights/search', json={'trip': order_body()['trip']}).status_code == 404
    body = order_body(destination='Erbil (EBL)')
    assert client.post('/api/zos/kss/flights/search', json={'trip': body['trip']}).status_code == 422
