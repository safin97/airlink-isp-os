from datetime import timedelta

import pytest

from airlink import zos
from airlink.db import SessionLocal
from airlink.models import ZosDriver, ZosOrder, now

PASSWORD = 'AirLink-Testing-Password-428!'


REAL_ROAD_PATH = zos.road_path


@pytest.fixture(autouse=True)
def no_road_service(monkeypatch):
    """Tests never ask the real road service; lines stay straight unless a test gives roads."""
    monkeypatch.setattr(zos, 'road_path', lambda stations: None)
    monkeypatch.setattr(zos, 'customer_road_routes', lambda a, b: [{
        'path': [[a.lat, a.lng], [b.lat, b.lng]], 'distance_m': 2800.0, 'duration_s': 400.0}])
    zos._customer_road_routes.cache_clear()
CENTRE = {'lat': 37.1436, 'lng': 42.6820}
HOSPITAL = {'name': 'Zakho Hospital', 'lat': 37.1460, 'lng': 42.6700}
DELAL = {'name': 'Delal Road', 'lat': 37.1390, 'lng': 42.6900}


def bearer(token):
    return {'Authorization': 'Bearer ' + token}


@pytest.fixture()
def boss(client, owner):
    """The ZOS owner, made by the AirLink OS owner."""
    r = client.post('/api/zos/setup', json={'airlink_username': 'owner', 'airlink_password': PASSWORD,
                                            'name': 'Safin', 'username': 'Safin', 'password': 'zos-owner-1'})
    assert r.status_code == 201, r.text
    assert r.json()['staff']['role'] == 'owner' and r.json()['staff']['username'] == 'safin'
    return bearer(r.json()['token'])


# What these tests' owner ticks for a manager; new managers start with nothing.
MANAGER_PAGES = ['map', 'orders', 'send', 'drivers', 'add_drivers', 'prices', 'buses']


def office_account(client, boss, role, username, permissions=None, bus_id=None):
    body = {'name': username.title(), 'username': username, 'password': 'first-pass-1', 'role': role}
    if permissions is None and role == 'manager':
        permissions = MANAGER_PAGES
    if permissions is not None:
        body['permissions'] = permissions
    if bus_id is not None:
        body['bus_id'] = bus_id
    r = client.post('/api/zos/staff', headers=boss, json=body)
    assert r.status_code == 201, r.text
    r = client.post('/api/zos/login', json={'username': username, 'password': 'first-pass-1'})
    assert r.status_code == 200 and r.json()['staff']['must_change_password']
    token = bearer(r.json()['token'])
    assert client.get('/api/zos/cars', headers=token).status_code == 403  # password first
    r = client.post('/api/zos/password', headers=token, json={'current': 'first-pass-1', 'password': 'second-pass-2'})
    assert r.status_code == 200, r.text
    return r.json()['id'], token


def ready_driver(client, manager, phone='07501110001', name='Omar', at=CENTRE):
    r = client.post('/api/zos/drivers', headers=manager, json={
        'name': name, 'phone': phone, 'car': 'Yellow sedan', 'plate': 'TX 104', 'password': 'first-pass-1'})
    assert r.status_code == 201, r.text
    r = client.post('/api/zos/driver/login', json={'phone': phone, 'password': 'first-pass-1'})
    assert r.status_code == 200 and r.json()['driver']['must_change_password']
    token = bearer(r.json()['token'])
    assert client.post('/api/zos/driver/location', headers=token, json=at).status_code == 403  # password first
    assert client.post('/api/zos/driver/password', headers=token, json={'password': 'new-pass-22'}).status_code == 200
    assert client.post('/api/zos/driver/duty', headers=token, json={'on_duty': True}).status_code == 200
    assert client.post('/api/zos/driver/location', headers=token, json={**at, 'heading': 90}).status_code == 200
    return r.json()['driver']['id'], token


def customer(client, phone='07701230000'):
    r = client.post('/api/zos/customer/signup', json={'name': 'Ali', 'phone': phone, 'password': 'customer-1'})
    assert r.status_code == 201, r.text
    return bearer(r.json()['token'])


def test_price_rule_matches_the_manager_example():
    prices = zos.DEFAULT_PRICES
    assert zos.trip_price(1.5, prices) == 3000  # minimum
    assert zos.trip_price(4.2, prices) == 3100
    assert zos.trip_price(6, prices) == 4000
    assert round(zos.distance_km(37.0, 42.0, 37.0, 42.0), 3) == 0


def test_zos_has_its_own_accounts(client, owner):
    assert client.get('/api/zos/setup').json() == {'needs_owner': True}
    assert client.get('/api/zos/cars', headers=owner).status_code == 401  # an AirLink sign-in does not open ZOS
    wrong = {'airlink_username': 'owner', 'airlink_password': 'not-the-password', 'name': 'X', 'username': 'boss', 'password': 'zos-owner-1'}
    assert client.post('/api/zos/setup', json=wrong).status_code == 401
    r = client.post('/api/users', headers=owner, json={'username': 'helper', 'password': PASSWORD, 'role': 'manager'})
    assert r.status_code == 201
    assert client.post('/api/zos/setup', json={**wrong, 'airlink_username': 'helper', 'airlink_password': PASSWORD}).status_code == 401
    r = client.post('/api/zos/setup', json={**wrong, 'airlink_password': PASSWORD})
    assert r.status_code == 201
    boss = bearer(r.json()['token'])
    assert client.post('/api/zos/setup', json={**wrong, 'airlink_password': PASSWORD}).status_code == 409  # only once
    assert client.get('/api/zos/setup').json() == {'needs_owner': False}
    me = client.get('/api/zos/me', headers=boss).json()
    assert me['role'] == 'owner' and 'mode' not in me and set(me['permissions']) == set(zos.STAFF_PERMISSIONS)
    assert client.get('/api/zos/cars', headers=boss).json()['cars'] == []
    assert client.post('/api/zos/login', json={'username': 'BOSS', 'password': 'zos-owner-1'}).status_code == 200
    assert client.post('/api/zos/login', json={'username': 'boss', 'password': 'wrong-pass'}).status_code == 401
    assert client.get('/api/zos/cars').status_code == 401
    assert client.post('/api/zos/logout', headers=boss).status_code == 200
    assert client.get('/api/zos/me', headers=boss).status_code == 401


def test_owner_chooses_what_each_account_can_do(client, boss):
    manager_id, manager = office_account(client, boss, 'manager', 'karwan')
    viewer_id, viewer = office_account(client, boss, 'viewer', 'dilan')
    assert client.get('/api/zos/staff', headers=manager).status_code == 403  # accounts are the owner's
    assert client.post('/api/zos/staff', headers=manager, json={
        'name': 'X', 'username': 'xx-1', 'password': 'first-pass-1', 'role': 'manager'}).status_code == 403
    # A manager adds drivers; view only sees but cannot change.
    driver_id, _ = ready_driver(client, manager)
    assert client.get('/api/zos/drivers', headers=viewer).status_code == 200
    assert client.post('/api/zos/drivers', headers=viewer, json={
        'name': 'Y', 'phone': '07509999999', 'car': 'c', 'plate': 'p', 'password': 'first-pass-1'}).status_code == 403
    assert client.post(f'/api/zos/drivers/{driver_id}/stop', headers=viewer).status_code == 403
    assert client.put('/api/zos/prices', headers=manager, json={'start_price': 1, 'per_km': 1, 'minimum': 1, 'currency': 'IQD'}).status_code == 403
    assert client.put(f'/api/zos/drivers/{driver_id}/access', headers=manager, json={'permissions': []}).status_code == 403
    # The owner gives the viewer price editing; seeing prices comes with it.
    r = client.put(f'/api/zos/staff/{viewer_id}', headers=boss, json={'permissions': ['edit_prices']})
    assert r.json()['permissions'] == ['prices', 'edit_prices']
    assert client.put('/api/zos/prices', headers=viewer, json={'start_price': 1, 'per_km': 1, 'minimum': 1, 'currency': 'IQD'}).status_code == 200
    assert client.get('/api/zos/drivers', headers=viewer).status_code == 403  # no longer given
    owner_id = client.get('/api/zos/me', headers=boss).json()['id']
    assert client.put(f'/api/zos/staff/{owner_id}', headers=boss, json={'status': 'stopped'}).status_code == 403
    assert client.put(f'/api/zos/staff/{manager_id}', headers=boss, json={'status': 'stopped'}).json()['status'] == 'stopped'
    assert client.get('/api/zos/me', headers=manager).status_code == 401
    assert client.post('/api/zos/login', json={'username': 'karwan', 'password': 'second-pass-2'}).status_code == 403
    assert client.post(f'/api/zos/staff/{viewer_id}/password', headers=boss, json={'password': 'reset-pass-3'}).json()['must_change_password']
    assert client.get('/api/zos/me', headers=viewer).status_code == 401  # signed out by the reset


def test_owner_chooses_what_a_driver_can_do(client, boss):
    driver_id, driver = ready_driver(client, boss)
    cust = customer(client)
    order_id = client.post('/api/zos/customer/orders', headers=cust, json={'pickup': HOSPITAL, 'destination': DELAL}).json()['id']
    r = client.put(f'/api/zos/drivers/{driver_id}/access', headers=boss, json={'permissions': []})
    assert r.json()['permissions'] == []
    client.post(f'/api/zos/orders/{order_id}/send', headers=boss, json={'driver_id': driver_id})
    offer = client.get('/api/zos/driver/order', headers=driver).json()['order']
    assert offer['customer_phone'] is None
    assert client.post(f'/api/zos/driver/orders/{order_id}/refuse', headers=driver).status_code == 403
    client.put(f'/api/zos/drivers/{driver_id}/access', headers=boss, json={'permissions': ['customer_phone', 'refuse']})
    assert client.get('/api/zos/driver/order', headers=driver).json()['order']['customer_phone'] == '07701230000'
    assert client.post(f'/api/zos/driver/orders/{order_id}/refuse', headers=driver).json()['status'] == 'new'


def test_prices_are_saved_and_used_by_the_server(client, boss):
    assert client.get('/api/zos/prices', headers=boss).json() == {
        'start_price': 1000, 'per_km': 500, 'minimum': 3000, 'currency': 'IQD'}
    r = client.put('/api/zos/prices', headers=boss, json={'start_price': 2000, 'per_km': 750, 'minimum': 4000, 'currency': 'IQD'})
    assert r.status_code == 200
    assert client.get('/api/zos/quote?km=6', headers=boss).json() == {'km': 6.0, 'price': 6500, 'currency': 'IQD'}
    assert client.put('/api/zos/prices', headers=boss, json={'start_price': -1, 'per_km': 1, 'minimum': 1, 'currency': 'IQD'}).status_code == 422


def test_each_bus_line_has_its_own_passenger_fare(client, boss):
    first = client.post('/api/zos/bus-lines', headers=boss, json={'name': 'Hospital', 'stations': [HOSPITAL, DELAL]}).json()
    second = client.post('/api/zos/bus-lines', headers=boss, json={'name': 'Bazaar', 'stations': [DELAL, HOSPITAL]}).json()
    taxi = client.get('/api/zos/prices', headers=boss).json()
    listed = client.get('/api/zos/bus-prices', headers=boss).json()['lines']
    assert [line['name'] for line in listed] == ['Bazaar', 'Hospital']
    assert all(line['fare'] is None and line['currency'] == 'IQD' for line in listed)
    first_url, second_url = f"/api/zos/bus-prices/{first['id']}", f"/api/zos/bus-prices/{second['id']}"
    response = client.put(first_url, headers=boss, json={'fare': 1000, 'currency': 'IQD'})
    assert response.status_code == 200 and response.json()['fare'] == 1000
    assert client.put(second_url, headers=boss, json={'fare': 2500, 'currency': 'IQD'}).status_code == 200
    listed = {line['id']: line for line in client.get('/api/zos/bus-prices', headers=boss).json()['lines']}
    assert listed[first['id']]['fare'] == 1000 and listed[second['id']]['fare'] == 2500
    assert client.get('/api/zos/prices', headers=boss).json() == taxi
    # Route edits and taxi price edits preserve both bus fares.
    client.put(f"/api/zos/bus-lines/{first['id']}", headers=boss, json={'name': 'Hospital Express', 'stations': [DELAL, HOSPITAL]})
    client.put('/api/zos/prices', headers=boss, json={**taxi, 'minimum': 5000})
    token = customer(client)
    visible = {line['id']: line for line in client.get('/api/zos/customer/bus-lines', headers=token).json()['lines']}
    assert visible[first['id']]['name'] == 'Hospital Express'
    assert visible[first['id']]['fare'] == 1000 and visible[first['id']]['fare_currency'] == 'IQD'
    assert visible[second['id']]['fare'] == 2500
    # An explicit free fare differs from a fare that has not been set.
    client.put(first_url, headers=boss, json={'fare': 0, 'currency': 'USD'})
    free = {line['id']: line for line in client.get('/api/zos/customer/bus-lines', headers=token).json()['lines']}[first['id']]
    assert free['fare'] == 0 and free['fare_currency'] == 'USD'
    cleared = client.put(first_url, headers=boss, json={'fare': None, 'currency': 'IQD'})
    assert cleared.status_code == 200 and cleared.json()['fare'] is None


def test_bus_fare_permissions_and_validation(client, boss):
    line = client.post('/api/zos/bus-lines', headers=boss, json={'name': 'Line', 'stations': [HOSPITAL, DELAL]}).json()
    url = f"/api/zos/bus-prices/{line['id']}"
    payload = {'fare': 1000, 'currency': 'IQD'}
    assert client.get('/api/zos/bus-prices').status_code == 401
    assert client.put(url, json=payload).status_code == 401
    viewer_id, viewer = office_account(client, boss, 'viewer', 'price-viewer', permissions=['prices'])
    assert client.get('/api/zos/bus-prices', headers=viewer).status_code == 200
    assert client.put(url, headers=viewer, json=payload).status_code == 403
    _, bus_editor = office_account(client, boss, 'manager', 'bus-editor', permissions=['edit_buses'])
    assert client.get('/api/zos/bus-prices', headers=bus_editor).status_code == 403
    assert client.put(url, headers=bus_editor, json=payload).status_code == 403
    client.put(f'/api/zos/staff/{viewer_id}', headers=boss, json={'permissions': ['edit_prices']})
    assert client.put(url, headers=viewer, json=payload).status_code == 200
    for invalid in ({'fare': -1}, {'fare': 10000001}, {'fare': 1.5}, {'currency': ''}, {'currency': 'TOO-LONG-CURRENCY'}):
        assert client.put(url, headers=boss, json={**payload, **invalid}).status_code == 422
    assert client.put('/api/zos/bus-prices/99999', headers=boss, json=payload).status_code == 404
    assert client.get('/api/zos/bus-prices', headers=boss).json()['lines'][0]['fare'] == 1000


def test_bus_fare_migration_preserves_existing_lines():
    import importlib.util
    from pathlib import Path
    import sqlalchemy as sa
    from alembic.migration import MigrationContext
    from alembic.operations import Operations
    path = Path(__file__).resolve().parents[1] / 'database/versions/c6e8a0b2d4f5_zos_bus_fares.py'
    spec = importlib.util.spec_from_file_location('bus_fare_migration_test', path)
    migration = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(migration)
    engine = sa.create_engine('sqlite://')
    with engine.begin() as connection:
        connection.exec_driver_sql('CREATE TABLE zos_bus_line (id INTEGER PRIMARY KEY, name TEXT, stations JSON)')
        connection.exec_driver_sql("INSERT INTO zos_bus_line VALUES (1, 'Existing line', '[1,2]')")
        with Operations.context(MigrationContext.configure(connection)):
            migration.upgrade()
            migration.upgrade()
            assert connection.exec_driver_sql('SELECT name, stations, fare, fare_currency FROM zos_bus_line').one() == ('Existing line', '[1,2]', None, 'IQD')
            migration.downgrade()
            assert connection.exec_driver_sql('SELECT name, stations FROM zos_bus_line').one() == ('Existing line', '[1,2]')
    engine.dispose()


def test_driver_signup_waits_for_the_manager(client, boss):
    signup = {'name': 'Hassan', 'phone': '0750 111 2222', 'car': 'White sedan', 'plate': 'TX 151', 'password': 'driver-pass'}
    assert client.post('/api/zos/driver/signup', json=signup).status_code == 201
    assert client.post('/api/zos/driver/signup', json=signup).status_code == 409
    login = {'phone': '07501112222', 'password': 'driver-pass'}
    assert client.post('/api/zos/driver/login', json=login).status_code == 403
    assert client.post('/api/zos/driver/login', json={**login, 'password': 'wrong-pass'}).status_code == 401
    pending = client.get('/api/zos/drivers', headers=boss).json()['drivers'][0]
    assert pending['account'] == 'pending'
    assert client.post(f"/api/zos/drivers/{pending['id']}/accept", headers=boss).json()['account'] == 'active'
    token = bearer(client.post('/api/zos/driver/login', json=login).json()['token'])
    assert client.get('/api/zos/driver/me', headers=token).status_code == 200
    assert client.post(f"/api/zos/drivers/{pending['id']}/stop", headers=boss).json()['account'] == 'stopped'
    assert client.get('/api/zos/driver/me', headers=token).status_code == 401  # signed out
    assert client.post('/api/zos/driver/login', json=login).status_code == 403
    assert client.post(f"/api/zos/drivers/{pending['id']}/start", headers=boss).json()['account'] == 'active'


def test_validation_errors_never_echo_passwords(client):
    r = client.post('/api/zos/driver/login', json={'phone': 'x', 'password': 'secret-value-123'})
    assert r.status_code == 422 and 'secret-value-123' not in r.text


def test_live_map_colours(client, boss):
    free_id, _ = ready_driver(client, boss)
    stopped_id, token = ready_driver(client, boss, phone='07501110002', name='Sara')
    client.post('/api/zos/driver/duty', headers=token, json={'on_duty': False})
    cars = {c['id']: c for c in client.get('/api/zos/cars', headers=boss).json()['cars']}
    assert cars[free_id]['status'] == 'free' and cars[free_id]['heading'] == 90
    assert cars[free_id]['driver_name'] == 'Omar'  # the live map reads this name
    assert cars[stopped_id]['status'] == 'stopped'
    with SessionLocal() as db:
        db.get(ZosDriver, free_id).located_at = now() - timedelta(minutes=5)
        db.commit()
    cars = {c['id']: c for c in client.get('/api/zos/cars', headers=boss).json()['cars']}
    assert cars[free_id]['status'] == 'stopped'  # old GPS


def test_order_from_customer_to_done(client, boss):
    driver_id, driver = ready_driver(client, boss)
    other_id, other = ready_driver(client, boss, phone='07501110002', name='Far', at={'lat': 37.20, 'lng': 42.75})
    cust = customer(client)
    quote = client.post('/api/zos/customer/quote', headers=cust, json={'pickup': HOSPITAL, 'destination': DELAL}).json()
    assert quote['currency'] == 'IQD' and quote['price'] == zos.trip_price(quote['km'], zos.DEFAULT_PRICES)
    r = client.post('/api/zos/customer/orders', headers=cust, json={'pickup': HOSPITAL, 'destination': DELAL, 'price': 1})
    assert r.status_code == 201 and r.json()['price'] == quote['price']  # the server sets the price
    assert r.json()['road_route'] == quote['route']
    order_id = r.json()['id']
    assert client.post('/api/zos/customer/orders', headers=cust, json={'pickup': HOSPITAL, 'destination': DELAL}).status_code == 409

    listed = client.get('/api/zos/orders', headers=boss).json()['orders'][0]
    assert listed['status'] == 'new' and listed['suggested_driver']['id'] == driver_id  # nearest free car

    # The first driver refuses; the order goes back to new and suggests the other car.
    assert client.post(f'/api/zos/orders/{order_id}/send', headers=boss, json={'driver_id': driver_id}).json()['status'] == 'sent'
    offer = client.get('/api/zos/driver/order', headers=driver).json()['order']
    assert offer['id'] == order_id and 'km_to_pickup' in offer
    assert client.post(f'/api/zos/driver/orders/{order_id}/refuse', headers=driver).json()['status'] == 'new'
    assert client.get('/api/zos/orders', headers=boss).json()['orders'][0]['suggested_driver']['id'] == other_id

    client.post(f'/api/zos/orders/{order_id}/send', headers=boss, json={'driver_id': other_id})
    assert client.get('/api/zos/customer/order', headers=cust).json()['order'].get('driver') is None
    assert client.post(f'/api/zos/driver/orders/{order_id}/pickup', headers=other).status_code == 409
    assert client.post(f'/api/zos/driver/orders/{order_id}/accept', headers=driver).status_code == 404
    assert client.post(f'/api/zos/driver/orders/{order_id}/accept', headers=other).json()['status'] == 'accepted'
    seen = client.get('/api/zos/customer/order', headers=cust).json()['order']
    assert seen['driver']['name'] == 'Far' and 'driver_id' not in seen
    cars = {c['id']: c for c in client.get('/api/zos/cars', headers=boss).json()['cars']}
    assert cars[other_id]['status'] == 'on_trip'
    assert client.post('/api/zos/driver/duty', headers=other, json={'on_duty': False}).status_code == 409
    assert client.post(f'/api/zos/drivers/{other_id}/stop', headers=boss).status_code == 409

    assert client.post(f'/api/zos/driver/orders/{order_id}/pickup', headers=other).json()['status'] == 'picked_up'
    assert client.post(f'/api/zos/customer/orders/{order_id}/cancel', headers=cust).status_code == 409
    assert client.post(f'/api/zos/driver/orders/{order_id}/done', headers=other).json()['status'] == 'done'
    assert client.get('/api/zos/customer/order', headers=cust).json()['order'] is None
    assert client.get('/api/zos/orders', headers=boss).json()['orders'][0]['status'] == 'done'


def test_busy_or_offline_cars_cannot_be_sent(client, boss):
    driver_id, driver = ready_driver(client, boss)
    a, b = customer(client), customer(client, phone='07701230001')
    first = client.post('/api/zos/customer/orders', headers=a, json={'pickup': HOSPITAL, 'destination': DELAL}).json()['id']
    second = client.post('/api/zos/customer/orders', headers=b, json={'pickup': HOSPITAL, 'destination': DELAL}).json()['id']
    client.post(f'/api/zos/orders/{first}/send', headers=boss, json={'driver_id': driver_id})
    assert client.post(f'/api/zos/orders/{second}/send', headers=boss, json={'driver_id': driver_id}).status_code == 409
    client.post('/api/zos/driver/duty', headers=driver, json={'on_duty': False})  # offer goes back to new
    assert client.get('/api/zos/driver/order', headers=driver).json()['order'] is None
    assert client.post(f'/api/zos/orders/{first}/send', headers=boss, json={'driver_id': driver_id}).status_code == 409
    assert client.post(f'/api/zos/customer/orders/{second}/cancel', headers=a).status_code == 404  # not theirs
    assert client.post(f'/api/zos/orders/{second}/cancel', headers=boss).json()['status'] == 'cancelled'


def test_places_outside_zakho_are_refused(client, boss):
    _, driver = ready_driver(client, boss)
    assert client.post('/api/zos/driver/location', headers=driver, json={'lat': 33.3, 'lng': 44.4}).status_code == 422
    cust = customer(client)
    far = {'name': 'Baghdad', 'lat': 33.3, 'lng': 44.4}
    assert client.post('/api/zos/customer/orders', headers=cust, json={'pickup': HOSPITAL, 'destination': far}).status_code == 422
    assert client.get('/api/zos/customer/order', headers=bearer('made-up')).status_code == 401
    assert client.get('/api/zos/driver/me', headers=cust).status_code == 401  # a customer token is not a driver token


def test_customer_rates_the_trip_with_stars(client, boss):
    driver_id, driver = ready_driver(client, boss)
    cust = customer(client)
    order_id = client.post('/api/zos/customer/orders', headers=cust, json={'pickup': HOSPITAL, 'destination': DELAL}).json()['id']
    assert client.post(f'/api/zos/customer/orders/{order_id}/rate', headers=cust, json={'stars': 5}).status_code == 409  # not done
    client.post(f'/api/zos/orders/{order_id}/send', headers=boss, json={'driver_id': driver_id})
    for step in ('accept', 'pickup', 'done'):
        client.post(f'/api/zos/driver/orders/{order_id}/{step}', headers=driver)
    seen = client.get('/api/zos/customer/order', headers=cust).json()
    assert seen['order'] is None and seen['to_rate']['id'] == order_id and seen['to_rate']['driver']['name'] == 'Omar'
    assert client.post(f'/api/zos/customer/orders/{order_id}/rate', headers=cust, json={'stars': 6}).status_code == 422
    assert client.post(f'/api/zos/customer/orders/{order_id}/rate', headers=cust, json={'stars': 0}).status_code == 422
    other = customer(client, phone='07701239999')
    assert client.post(f'/api/zos/customer/orders/{order_id}/rate', headers=other, json={'stars': 1}).status_code == 404
    r = client.post(f'/api/zos/customer/orders/{order_id}/rate', headers=cust, json={'stars': 4, 'comment': '  Good   driver '})
    assert r.json()['rating'] == 4 and r.json()['rating_comment'] == 'Good driver'
    assert client.post(f'/api/zos/customer/orders/{order_id}/rate', headers=cust, json={'stars': 1}).status_code == 409  # once
    assert client.get('/api/zos/customer/order', headers=cust).json()['to_rate'] is None
    listed = {d['id']: d for d in client.get('/api/zos/drivers', headers=boss).json()['drivers']}
    assert listed[driver_id]['rating'] == 4.0 and listed[driver_id]['ratings'] == 1
    assert client.get('/api/zos/orders', headers=boss).json()['orders'][0]['rating'] == 4


def test_gmail_sign_in(client, boss, monkeypatch):
    assert client.get('/api/zos/customer/config').json() == {'google_client_id': None, 'email_signup': False, 'whatsapp_signup': False, 'sms_signup': False}
    assert client.post('/api/zos/customer/google', json={'credential': 'x' * 40}).status_code == 503  # not set up
    assert client.put('/api/zos/settings', headers=boss, json={'google_client_id': 'not-a-client-id'}).status_code == 422
    client_id = '1234567890-abc.apps.googleusercontent.com'
    assert client.put('/api/zos/settings', headers=boss, json={'google_client_id': client_id}).status_code == 200
    assert client.get('/api/zos/customer/config').json() == {'google_client_id': client_id, 'email_signup': False, 'whatsapp_signup': False, 'sms_signup': False}
    seen = []

    def fake_identity(credential, audience):
        seen.append(audience)
        if credential != 'g' * 40:
            raise zos.HTTPException(401, 'Google sign-in failed; try again')
        return {'sub': '1098', 'email': 'rezan@gmail.com', 'name': 'Rezan', 'email_verified': True}
    monkeypatch.setattr(zos, 'google_identity', fake_identity)
    assert client.post('/api/zos/customer/google', json={'credential': 'b' * 40}).status_code == 401
    r = client.post('/api/zos/customer/google', json={'credential': 'g' * 40})
    assert r.status_code == 200 and seen[-1] == client_id
    me = r.json()['customer']
    assert me['name'] == 'Rezan' and me['email'] == 'rezan@gmail.com' and me['needs_phone']
    token = bearer(r.json()['token'])
    assert client.post('/api/zos/customer/orders', headers=token, json={'pickup': HOSPITAL, 'destination': DELAL}).status_code == 409
    customer(client, phone='07701230000')
    assert client.post('/api/zos/customer/phone', headers=token, json={'phone': '07701230000'}).status_code == 409  # taken
    assert client.post('/api/zos/customer/phone', headers=token, json={'phone': '0770 555 1111'}).json()['needs_phone'] is False
    assert client.post('/api/zos/customer/orders', headers=token, json={'pickup': HOSPITAL, 'destination': DELAL}).status_code == 201
    again = client.post('/api/zos/customer/google', json={'credential': 'g' * 40}).json()['customer']
    assert again['id'] == me['id'] and again['phone'] == '07705551111'  # same account next time
    assert client.post('/api/zos/customer/login', json={'phone': '07705551111', 'password': 'any-password'}).status_code == 401


def test_google_token_is_checked_for_this_app(monkeypatch):
    import jwt as pyjwt
    from cryptography.hazmat.primitives.asymmetric import rsa
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)

    class Keys:
        def get_signing_key_from_jwt(self, token):
            return type('K', (), {'key': key.public_key()})()
    monkeypatch.setattr(zos, '_google_keys', Keys())
    import time
    base = {'iss': 'https://accounts.google.com', 'sub': '1', 'aud': 'app.apps.googleusercontent.com',
            'iat': int(time.time()), 'exp': int(time.time()) + 600, 'email': 'a@gmail.com', 'email_verified': True}
    good = pyjwt.encode(base, key, algorithm='RS256')
    assert zos.google_identity(good, 'app.apps.googleusercontent.com')['sub'] == '1'
    for bad, audience in ((good, 'other.apps.googleusercontent.com'),
                          (pyjwt.encode({**base, 'iss': 'evil.example'}, key, algorithm='RS256'), base['aud']),
                          (pyjwt.encode({**base, 'email_verified': False}, key, algorithm='RS256'), base['aud']),
                          (pyjwt.encode({**base, 'exp': int(time.time()) - 600}, key, algorithm='RS256'), base['aud'])):
        with pytest.raises(zos.HTTPException) as caught:
            zos.google_identity(bad, audience)
        assert caught.value.status_code == 401


def test_there_is_no_test_mode(client, boss):
    for method, path in (('post', '/api/zos/mode'), ('post', '/api/zos/test-data'), ('delete', '/api/zos/test-data'),
                         ('post', '/api/zos/test-order')):
        assert getattr(client, method)(path, headers=boss).status_code in (404, 405)
    assert 'mode' not in client.get('/api/zos/orders', headers=boss).json()


def gmail_sending(client, boss, monkeypatch):
    """Saves the sending Gmail, and catches what would be sent."""
    sent = []

    class FakeSMTP:
        def __init__(self, host, port, timeout, context):
            assert (host, port) == ('smtp.gmail.com', 465)

        def __enter__(self):
            return self

        def __exit__(self, *a):
            return False

        def login(self, user, password):
            if password != 'abcdefghijklmnop':
                import smtplib
                raise smtplib.SMTPAuthenticationError(535, b'bad')

        def send_message(self, message):
            sent.append(message)
    monkeypatch.setattr(zos.smtplib, 'SMTP_SSL', FakeSMTP)
    return sent


def test_owner_sets_up_gmail_codes(client, boss, monkeypatch):
    sent = gmail_sending(client, boss, monkeypatch)
    assert client.post('/api/zos/settings/mail-test', headers=boss).status_code == 409  # not saved yet
    assert client.put('/api/zos/settings', headers=boss, json={'mail_from': 'office@yahoo.com'}).status_code == 422
    assert client.put('/api/zos/settings', headers=boss, json={'mail_password': 'short'}).status_code == 422
    r = client.put('/api/zos/settings', headers=boss,
                   json={'mail_from': 'ZOS.Office@gmail.com', 'mail_password': 'wrongwrongwrongw'})
    assert r.status_code == 200 and r.json()['mail_from'] == 'zos.office@gmail.com' and r.json()['mail_ready']
    assert 'wrong' not in r.text and 'mail_password' not in r.json()
    assert client.post('/api/zos/settings/mail-test', headers=boss).status_code == 502  # Gmail says no
    r = client.put('/api/zos/settings', headers=boss, json={'mail_password': 'abcd efgh ijkl mnop'})
    assert r.json()['mail_password_saved'] and r.json()['google_client_id'] == ''
    assert client.post('/api/zos/settings/mail-test', headers=boss).json() == {'ok': True, 'sent_to': 'zos.office@gmail.com'}
    assert sent[-1]['To'] == 'zos.office@gmail.com'
    with SessionLocal() as db:  # the app password is kept locked
        assert 'abcdefghijklmnop' not in (zos.setting(db, 'mail_password') or '')
    # a new sending Gmail needs its own app password
    r = client.put('/api/zos/settings', headers=boss, json={'mail_from': 'other@gmail.com'})
    assert not r.json()['mail_ready']
    _, manager = office_account(client, boss, 'manager', 'mona')
    assert client.put('/api/zos/settings', headers=manager, json={'mail_from': 'x@gmail.com'}).status_code == 403


def test_customer_registers_with_gmail_and_a_code(client, boss, monkeypatch):
    sent = gmail_sending(client, boss, monkeypatch)
    body = {'name': 'Rezan', 'email': 'Rezan.K@gmail.com', 'password': 'customer-1'}
    assert client.post('/api/zos/customer/email/start', json=body).status_code == 503  # not set up
    client.put('/api/zos/settings', headers=boss, json={'mail_from': 'zos@gmail.com', 'mail_password': 'abcdefghijklmnop'})
    assert client.get('/api/zos/customer/config').json()['email_signup'] is True
    assert client.post('/api/zos/customer/email/start', json={**body, 'email': 'rezan@hotmail.com'}).status_code == 422
    r = client.post('/api/zos/customer/email/start', json=body)
    assert r.status_code == 202 and r.json()['email'] == 'rezan.k@gmail.com'
    assert 'customer-1' not in r.text
    message = sent[-1]
    assert message['To'] == 'rezan.k@gmail.com'
    import re
    code = re.search(r'\b(\d{6})\b', message.get_content()).group(1)
    assert code in message['Subject']
    assert client.post('/api/zos/customer/email/start', json=body).status_code == 429  # wait a minute
    assert client.post('/api/zos/customer/login', json={'email': 'rezan.k@gmail.com', 'password': 'customer-1'}).status_code == 401
    wrong = '000000' if code != '000000' else '111111'
    r = client.post('/api/zos/customer/email/confirm', json={'email': 'rezan.k@gmail.com', 'code': wrong})
    assert r.status_code == 400
    assert client.post('/api/zos/customer/email/confirm', json={'email': 'rezan.k@gmail.com', 'code': '12'}).status_code == 422
    r = client.post('/api/zos/customer/email/confirm', json={'email': 'REZAN.K@gmail.com', 'code': code})
    assert r.status_code == 201, r.text
    me = r.json()['customer']
    assert me['email'] == 'rezan.k@gmail.com' and me['name'] == 'Rezan' and me['needs_phone']
    token = bearer(r.json()['token'])
    assert client.post('/api/zos/customer/phone', headers=token, json={'phone': '0750 111 2233'}).status_code == 200
    # the code works once; the Gmail is now taken
    assert client.post('/api/zos/customer/email/confirm', json={'email': 'rezan.k@gmail.com', 'code': code}).status_code == 410
    assert client.post('/api/zos/customer/email/start', json=body).status_code == 409
    # sign in later with the Gmail address or the phone
    r = client.post('/api/zos/customer/login', json={'email': 'rezan.k@gmail.com', 'password': 'customer-1'})
    assert r.status_code == 200 and r.json()['customer']['id'] == me['id']
    assert client.post('/api/zos/customer/login', json={'phone': '07501112233', 'password': 'customer-1'}).status_code == 200
    assert client.post('/api/zos/customer/login', json={'password': 'customer-1'}).status_code == 422
    # the Gmail button later opens the same account
    client.put('/api/zos/settings', headers=boss, json={'google_client_id': '1234567890-abc.apps.googleusercontent.com'})
    monkeypatch.setattr(zos, 'google_identity', lambda c, a: {'sub': '77', 'email': 'rezan.k@gmail.com', 'name': 'R', 'email_verified': True})
    assert client.post('/api/zos/customer/google', json={'credential': 'g' * 40}).json()['customer']['id'] == me['id']


def test_gmail_code_stops_after_wrong_tries(client, boss, monkeypatch):
    sent = gmail_sending(client, boss, monkeypatch)
    client.put('/api/zos/settings', headers=boss, json={'mail_from': 'zos@gmail.com', 'mail_password': 'abcdefghijklmnop'})
    client.post('/api/zos/customer/email/start', json={'name': 'Ali', 'email': 'ali@gmail.com', 'password': 'customer-1'})
    import re
    code = re.search(r'\b(\d{6})\b', sent[-1].get_content()).group(1)
    wrong = '000000' if code != '000000' else '111111'
    for _ in range(zos.CODE_TRIES):
        assert client.post('/api/zos/customer/email/confirm', json={'email': 'ali@gmail.com', 'code': wrong}).status_code == 400
    assert client.post('/api/zos/customer/email/confirm', json={'email': 'ali@gmail.com', 'code': code}).status_code == 410
    # an old code is refused too
    from airlink.models import ZosEmailCode
    client.post('/api/zos/customer/email/start', json={'name': 'Sara', 'email': 'sara@gmail.com', 'password': 'customer-1'})
    code = re.search(r'\b(\d{6})\b', sent[-1].get_content()).group(1)
    with SessionLocal() as db:
        db.get(ZosEmailCode, ('customer', 'sara@gmail.com')).expires_at = now() - timedelta(seconds=1)
        db.commit()
    assert client.post('/api/zos/customer/email/confirm', json={'email': 'sara@gmail.com', 'code': code}).status_code == 410


def test_driver_asks_for_an_account_with_gmail(client, boss, monkeypatch):
    sent = gmail_sending(client, boss, monkeypatch)
    body = {'name': 'Karim', 'email': 'karim.taxi@gmail.com', 'phone': '0750 222 3344', 'car': 'Kia', 'plate': 'TX 9',
            'password': 'driver-pass-1'}
    assert client.get('/api/zos/driver/config').json() == {'email_signup': False}
    assert client.post('/api/zos/driver/email/start', json=body).status_code == 503
    client.put('/api/zos/settings', headers=boss, json={'mail_from': 'zos@gmail.com', 'mail_password': 'abcdefghijklmnop'})
    assert client.get('/api/zos/driver/config').json() == {'email_signup': True}
    assert client.post('/api/zos/driver/email/start', json={**body, 'phone': '12'}).status_code == 422
    assert client.post('/api/zos/driver/email/start', json=body).status_code == 202
    import re
    code = re.search(r'\b(\d{6})\b', sent[-1].get_content()).group(1)
    # a customer code does not open a driver sign-up
    assert client.post('/api/zos/customer/email/confirm', json={'email': 'karim.taxi@gmail.com', 'code': code}).status_code == 410
    r = client.post('/api/zos/driver/email/confirm', json={'email': 'karim.taxi@gmail.com', 'code': code})
    assert r.status_code == 201 and r.json()['status'] == 'pending'
    login = {'email': 'karim.taxi@gmail.com', 'password': 'driver-pass-1'}
    assert client.post('/api/zos/driver/login', json=login).status_code == 403  # waits for the office
    drivers = client.get('/api/zos/drivers', headers=boss).json()['drivers']
    karim = next(d for d in drivers if d['name'] == 'Karim')
    assert karim['email'] == 'karim.taxi@gmail.com' and karim['phone'] == '07502223344' and karim['account'] == 'pending'
    assert client.post(f"/api/zos/drivers/{karim['id']}/accept", headers=boss).status_code == 200
    r = client.post('/api/zos/driver/login', json=login)
    assert r.status_code == 200 and r.json()['driver']['id'] == karim['id']
    assert client.post('/api/zos/driver/login', json={'phone': '07502223344', 'password': 'driver-pass-1'}).status_code == 200
    # the same Gmail or phone cannot ask twice
    assert client.post('/api/zos/driver/email/start', json=body).status_code == 409
    assert client.post('/api/zos/driver/email/start', json={**body, 'email': 'new@gmail.com'}).status_code == 409


def test_office_makes_a_driver_account_with_gmail(client, boss):
    body = {'name': 'Dilshad', 'phone': '0750 333 4455', 'email': 'Dilshad@gmail.com', 'car': 'Opel', 'plate': 'TX 7',
            'password': 'first-pass-1'}
    assert client.post('/api/zos/drivers', headers=boss, json={**body, 'email': 'd@yahoo.com'}).status_code == 422
    r = client.post('/api/zos/drivers', headers=boss, json=body)
    assert r.status_code == 201 and r.json()['email'] == 'dilshad@gmail.com' and r.json()['account'] == 'active'
    assert client.post('/api/zos/drivers', headers=boss, json={**body, 'phone': '07509998877'}).status_code == 409
    r = client.post('/api/zos/drivers', headers=boss, json={**body, 'phone': '07509998877', 'email': ''})
    assert r.status_code == 201 and r.json()['email'] is None
    r = client.post('/api/zos/driver/login', json={'email': 'dilshad@gmail.com', 'password': 'first-pass-1'})
    assert r.status_code == 200 and r.json()['driver']['must_change_password']


CASTLE = {'name': 'Zakho Castle', 'lat': 37.1447, 'lng': 42.6822}
BAZAAR = {'name': 'Bazaar', 'lat': 37.1440, 'lng': 42.6855}
UNIVERSITY = {'name': 'University', 'lat': 37.1180, 'lng': 42.6720}


def test_owner_adds_bus_lines_with_stations_and_buses(client, boss):
    line = {'name': 'Line 1', 'stations': [CASTLE, BAZAAR, UNIVERSITY]}
    r = client.post('/api/zos/bus-lines', headers=boss, json=line)
    assert r.status_code == 201, r.text
    made = r.json()
    assert [s['name'] for s in made['going']] == ['Zakho Castle', 'Bazaar', 'University']
    assert [s['name'] for s in made['coming_back']] == ['University', 'Bazaar', 'Zakho Castle']
    assert made['km'] > 3
    assert client.post('/api/zos/bus-lines', headers=boss, json={**line, 'name': 'line 1'}).status_code == 409
    assert client.post('/api/zos/bus-lines', headers=boss, json={'name': 'Short', 'stations': [CASTLE]}).status_code == 422
    far = {'name': 'Erbil', 'lat': 36.19, 'lng': 44.01}
    assert client.post('/api/zos/bus-lines', headers=boss, json={'name': 'Far', 'stations': [CASTLE, far]}).status_code == 422

    bus = {'number': 'B-1', 'plate': 'BUS 11', 'line_id': made['id'], 'driver_name': ' Azad ', 'driver_phone': '0750 123 4567'}
    r = client.post('/api/zos/buses', headers=boss, json=bus)
    assert r.status_code == 201 and r.json()['line_name'] == 'Line 1' and r.json()['driver_phone'] == '07501234567'
    assert r.json()['driver_name'] == 'Azad'
    bus_id = r.json()['id']
    assert client.post('/api/zos/buses', headers=boss, json={**bus, 'number': 'b-1'}).status_code == 409
    assert client.post('/api/zos/buses', headers=boss, json={**bus, 'number': 'B-2', 'line_id': 999}).status_code == 404

    # edit: change the stations and the name; the bus stays on the line
    r = client.put(f"/api/zos/bus-lines/{made['id']}", headers=boss,
                   json={'name': 'Line 1 Castle', 'stations': [BAZAAR, CASTLE]})
    assert r.status_code == 200 and r.json()['buses'] == 1 and r.json()['going'][-1]['name'] == 'Zakho Castle'
    r = client.put(f'/api/zos/buses/{bus_id}', headers=boss, json={**bus, 'plate': 'BUS 12', 'status': 'stopped'})
    assert r.json()['plate'] == 'BUS 12' and r.json()['status'] == 'stopped'
    data = client.get('/api/zos/bus-lines', headers=boss).json()
    assert [l['name'] for l in data['lines']] == ['Line 1 Castle'] and data['buses'][0]['line_name'] == 'Line 1 Castle'

    # a deleted line keeps its buses, without a line
    assert client.delete(f"/api/zos/bus-lines/{made['id']}", headers=boss).json() == {'ok': True}
    data = client.get('/api/zos/bus-lines', headers=boss).json()
    assert data['lines'] == [] and data['buses'][0]['line_id'] is None
    assert client.delete(f'/api/zos/buses/{bus_id}', headers=boss).json() == {'ok': True}
    assert client.get('/api/zos/bus-lines', headers=boss).json()['buses'] == []


def test_only_the_owner_edits_bus_lines_unless_given(client, boss):
    _, manager = office_account(client, boss, 'manager', 'mona')
    _, viewer = office_account(client, boss, 'viewer', 'vian')
    assert client.get('/api/zos/bus-lines', headers=manager).status_code == 200
    assert client.get('/api/zos/bus-lines', headers=viewer).status_code == 200
    line = {'name': 'Line 2', 'stations': [CASTLE, BAZAAR]}
    assert client.post('/api/zos/bus-lines', headers=manager, json=line).status_code == 403
    assert client.post('/api/zos/buses', headers=viewer, json={'number': 'B-9', 'plate': 'P'}).status_code == 403
    staff = client.get('/api/zos/staff', headers=boss).json()['staff']
    mona = next(s for s in staff if s['username'] == 'mona')
    r = client.put(f"/api/zos/staff/{mona['id']}", headers=boss,
                   json={'permissions': ['map', 'edit_buses']})
    assert r.status_code == 200 and 'buses' in r.json()['permissions']  # editing needs seeing
    assert client.post('/api/zos/bus-lines', headers=manager, json=line).status_code == 201


def test_customers_see_working_bus_lines(client, boss):
    assert client.get('/api/zos/customer/bus-lines').status_code == 401
    one = client.post('/api/zos/bus-lines', headers=boss, json={'name': 'Line 1', 'stations': [CASTLE, BAZAAR]}).json()
    client.post('/api/zos/bus-lines', headers=boss, json={'name': 'Line 2', 'stations': [BAZAAR, UNIVERSITY],
                                                         'status': 'stopped'})
    client.post('/api/zos/buses', headers=boss, json={'number': 'B-1', 'plate': 'P1', 'line_id': one['id'],
                                                      'driver_phone': '07501234567'})
    client.post('/api/zos/buses', headers=boss, json={'number': 'B-2', 'plate': 'P2', 'line_id': one['id'],
                                                      'status': 'stopped'})
    token = customer(client)
    r = client.get('/api/zos/customer/bus-lines', headers=token)
    assert r.status_code == 200
    lines = r.json()['lines']
    assert [l['name'] for l in lines] == ['Line 1'] and lines[0]['buses'] == 1
    assert [s['name'] for s in lines[0]['coming_back']] == ['Bazaar', 'Zakho Castle']
    assert '07501234567' not in r.text and 'B-1' not in r.text


def test_bus_phone_shows_the_bus_live_on_the_map(client, boss):
    line = client.post('/api/zos/bus-lines', headers=boss, json={'name': 'Line 1', 'stations': [CASTLE, BAZAAR]}).json()
    bus = client.post('/api/zos/buses', headers=boss, json={'number': 'B-7', 'plate': 'P7', 'line_id': line['id'],
                                                            'driver_phone': '07501234567'}).json()
    assert bus['gps_link'] is False and bus['live'] is None
    assert client.get('/api/zos/bus/me').status_code == 401
    # Only the owner (edit_buses) makes the link.
    _, viewer = office_account(client, boss, 'viewer', 'look')
    assert client.post(f"/api/zos/buses/{bus['id']}/gps-link", headers=viewer).status_code == 403
    key = client.post(f"/api/zos/buses/{bus['id']}/gps-link", headers=boss).json()['key']
    assert client.get(f"/api/zos/buses/{bus['id']}/gps-link", headers=boss).json()['key'] == key
    phone = bearer(key)
    me = client.get('/api/zos/bus/me', headers=phone).json()
    assert me['number'] == 'B-7' and me['line']['name'] == 'Line 1' and me['sharing'] is False
    assert client.post('/api/zos/bus/location', headers=phone, json={'lat': 36.3, 'lng': 43.1}).status_code == 422
    assert client.post('/api/zos/bus/location', headers=phone,
                       json={'lat': 37.1443, 'lng': 42.684, 'heading': 90, 'direction': 'back'}).status_code == 200
    assert client.get('/api/zos/bus/me', headers=phone).json()['sharing'] is True
    office = client.get('/api/zos/bus-lines', headers=boss).json()['buses'][0]
    assert office['gps_link'] is True and office['live']['direction'] == 'back'
    r = client.get('/api/zos/customer/bus-lines', headers=customer(client))
    live = r.json()['live']
    assert len(live) == 1 and live[0]['number'] == 'B-7' and live[0]['line_id'] == line['id']
    assert live[0]['lat'] == 37.1443 and live[0]['direction'] == 'back'
    assert 'P7' not in r.text and '07501234567' not in r.text and key not in r.text
    # Stop sharing hides the bus.
    client.post('/api/zos/bus/stop', headers=phone)
    assert client.get('/api/zos/customer/bus-lines', headers=customer(client, '07701230001')).json()['live'] == []
    # A stopped bus can't send; a new link stops the old phone.
    client.put(f"/api/zos/buses/{bus['id']}", headers=boss, json={'number': 'B-7', 'plate': 'P7',
                                                                  'line_id': line['id'], 'status': 'stopped'})
    assert client.post('/api/zos/bus/location', headers=phone, json={'lat': 37.1443, 'lng': 42.684}).status_code == 403
    client.post(f"/api/zos/buses/{bus['id']}/gps-link", headers=boss)
    assert client.get('/api/zos/bus/me', headers=phone).status_code == 401
    client.delete(f"/api/zos/buses/{bus['id']}/gps-link", headers=boss)
    assert client.get(f"/api/zos/buses/{bus['id']}/gps-link", headers=boss).json()['key'] is None


def test_bus_driver_account_logs_in_and_only_controls_its_assigned_bus(client, boss):
    bus = client.post('/api/zos/buses', headers=boss, json={'number': 'B-1', 'plate': 'P1'}).json()
    other = client.post('/api/zos/buses', headers=boss, json={'number': 'B-2', 'plate': 'P2'}).json()
    body = {'name': 'Bus Driver', 'username': 'bus-driver', 'password': 'first-pass-1', 'role': 'bus_driver'}
    assert client.post('/api/zos/staff', headers=boss, json=body).status_code == 422
    assert client.post('/api/zos/staff', headers=boss, json={**body, 'bus_id': 'missing'}).status_code == 422
    body['bus_id'] = bus['id']
    assert client.post('/api/zos/staff', headers=boss, json={**body, 'permissions': ['map']}).status_code == 422
    assert client.post('/api/zos/staff', headers=boss, json={**body, 'role': 'manager'}).status_code == 422
    _, manager = office_account(client, boss, 'manager', 'manager')
    assert client.post('/api/zos/staff', headers=manager, json=body).status_code == 403
    made = client.post('/api/zos/staff', headers=boss, json=body)
    assert made.status_code == 201, made.text
    account = made.json()
    assert account['bus_id'] == bus['id'] and account['permissions'] == []
    assert 'password' not in account and 'password_hash' not in account
    listed = client.get('/api/zos/staff', headers=boss).json()
    assert {b['id'] for b in listed['buses']} == {bus['id'], other['id']}
    assert any(s['id'] == account['id'] and s['role'] == 'bus_driver' for s in listed['staff'])
    login = client.post('/api/zos/login', json={'username': 'BUS-DRIVER', 'password': 'first-pass-1'})
    assert login.status_code == 200 and login.json()['staff']['must_change_password']
    token = bearer(login.json()['token'])
    assert client.get('/api/zos/bus/me', headers=token).status_code == 403
    assert client.post('/api/zos/bus/location', headers=token, json=CENTRE).status_code == 403
    assert client.post('/api/zos/password', headers=token,
                       json={'current': 'first-pass-1', 'password': 'second-pass-2'}).status_code == 200
    assert client.get('/api/zos/me', headers=token).json()['bus_id'] == bus['id']
    assert client.get('/api/zos/bus/me', headers=token).json()['number'] == 'B-1'
    for path in ('cars', 'staff', 'drivers', 'settings', 'bus-lines', 'driver/me', 'customer/me'):
        assert client.get('/api/zos/' + path, headers=token).status_code in (401, 403)
    assert client.get('/api/zos/bus/me', headers=manager).status_code == 403
    assert client.post('/api/zos/bus/location', headers=token,
                       json={**CENTRE, 'direction': 'back', 'bus_id': other['id']}).status_code == 200
    buses = {b['id']: b for b in client.get('/api/zos/bus-lines', headers=boss).json()['buses']}
    assert buses[bus['id']]['live']['direction'] == 'back' and buses[other['id']]['live'] is None
    assert client.post('/api/zos/bus/stop', headers=token).status_code == 200
    assert client.get('/api/zos/bus/me', headers=token).json()['sharing'] is False
    client.post('/api/zos/bus/location', headers=token, json=CENTRE)
    client.post(f"/api/zos/staff/{account['id']}/password", headers=boss, json={'password': 'reset-pass-3'})
    assert client.get('/api/zos/bus/me', headers=token).status_code == 401
    reset = client.post('/api/zos/login', json={'username': 'bus-driver', 'password': 'reset-pass-3'})
    token = bearer(reset.json()['token'])
    assert client.get('/api/zos/bus/me', headers=token).status_code == 403
    client.post('/api/zos/password', headers=token, json={'current': 'reset-pass-3', 'password': 'third-pass-3'})
    assert client.get('/api/zos/bus/me', headers=token).json()['sharing'] is False
    assert client.post('/api/zos/bus/location', headers=token, json=CENTRE).status_code == 200
    client.put(f"/api/zos/staff/{account['id']}", headers=boss, json={'status': 'stopped'})
    assert client.post('/api/zos/bus/location', headers=token, json=CENTRE).status_code == 401
    assert client.post('/api/zos/login', json={'username': 'bus-driver', 'password': 'third-pass-3'}).status_code == 403
    buses = {b['id']: b for b in client.get('/api/zos/bus-lines', headers=boss).json()['buses']}
    assert buses[bus['id']]['live'] is None


def test_bus_driver_reassignment_deletion_and_role_changes(client, boss):
    first = client.post('/api/zos/buses', headers=boss, json={'number': 'B-1', 'plate': 'P1'}).json()
    second = client.post('/api/zos/buses', headers=boss, json={'number': 'B-2', 'plate': 'P2'}).json()
    account_id, token = office_account(client, boss, 'bus_driver', 'bus-one', bus_id=first['id'])
    account_url = f'/api/zos/staff/{account_id}'
    assert client.put(account_url, headers=boss, json={'permissions': ['buses']}).status_code == 422
    assert client.put(account_url, headers=boss, json={'bus_id': None}).status_code == 422
    assert client.post('/api/zos/bus/location', headers=token, json=CENTRE).status_code == 200
    changed = client.put(account_url, headers=boss, json={'bus_id': second['id']})
    assert changed.status_code == 200 and changed.json()['bus_id'] == second['id']
    assert client.post('/api/zos/bus/location', headers=token, json=CENTRE).status_code == 401
    token = bearer(client.post('/api/zos/login', json={'username': 'bus-one', 'password': 'second-pass-2'}).json()['token'])
    assert client.get('/api/zos/bus/me', headers=token).json()['number'] == 'B-2'
    assert client.delete(f"/api/zos/buses/{second['id']}", headers=boss).status_code == 200
    assert client.get('/api/zos/me', headers=token).json()['bus_id'] is None
    assert client.get('/api/zos/bus/me', headers=token).status_code == 403
    # An unassigned account can still be stopped and later assigned again.
    assert client.put(account_url, headers=boss, json={'status': 'stopped'}).status_code == 200
    assert client.put(account_url, headers=boss, json={'status': 'active', 'bus_id': first['id']}).status_code == 200
    changed = client.put(account_url, headers=boss, json={'role': 'viewer'})
    assert changed.status_code == 200 and changed.json()['bus_id'] is None and 'map' in changed.json()['permissions']
    token = bearer(client.post('/api/zos/login', json={'username': 'bus-one', 'password': 'second-pass-2'}).json()['token'])
    assert client.get('/api/zos/bus/me', headers=token).status_code == 403
    assert client.get('/api/zos/cars', headers=token).status_code == 200
    changed = client.put(account_url, headers=boss, json={'role': 'bus_driver', 'bus_id': first['id']})
    assert changed.status_code == 200 and changed.json()['permissions'] == []
    assert client.get('/api/zos/cars', headers=token).status_code == 401


def test_bus_account_migration_preserves_existing_accounts():
    import importlib.util
    from pathlib import Path
    import sqlalchemy as sa
    from alembic.migration import MigrationContext
    from alembic.operations import Operations

    path = Path(__file__).resolve().parents[1] / 'database/versions/a4c6e8f0b2d3_zos_bus_driver_accounts.py'
    spec = importlib.util.spec_from_file_location('bus_accounts_migration_test', path)
    migration = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(migration)
    engine = sa.create_engine('sqlite://')
    with engine.begin() as db:
        db.exec_driver_sql('PRAGMA foreign_keys=ON')
        db.exec_driver_sql('CREATE TABLE zos_bus (id VARCHAR(36) PRIMARY KEY)')
        db.exec_driver_sql('CREATE TABLE zos_staff (id VARCHAR(36) PRIMARY KEY, username VARCHAR(32) UNIQUE, password_hash TEXT)')
        db.exec_driver_sql("INSERT INTO zos_staff VALUES ('old', 'existing', 'saved-hash')")
        with Operations.context(MigrationContext.configure(db)):
            migration.upgrade()
            migration.upgrade()  # safe if preview already upgraded it
            assert db.exec_driver_sql('SELECT username, password_hash, bus_id FROM zos_staff').one() == ('existing', 'saved-hash', None)
            db.exec_driver_sql("INSERT INTO zos_bus VALUES ('bus')")
            db.exec_driver_sql("UPDATE zos_staff SET bus_id='bus'")
            db.exec_driver_sql("DELETE FROM zos_bus WHERE id='bus'")
            assert db.exec_driver_sql('SELECT bus_id FROM zos_staff').scalar() is None
            migration.downgrade()
            assert db.exec_driver_sql('SELECT username, password_hash FROM zos_staff').one() == ('existing', 'saved-hash')
    engine.dispose()


def test_bus_lines_follow_the_roads(client, boss, monkeypatch):
    asked = []

    def roads(stations):
        asked.append([s['name'] for s in stations])
        first, last = stations[0], stations[-1]
        middle = [37.1452, 42.6838] if first['name'] == 'Zakho Castle' else [37.1436, 42.6842]
        return [[first['lat'], first['lng']], middle, [last['lat'], last['lng']]]

    monkeypatch.setattr(zos, 'road_path', roads)
    line = client.post('/api/zos/bus-lines', headers=boss, json={'name': 'Line 1', 'stations': [CASTLE, BAZAAR]}).json()
    assert asked == [['Zakho Castle', 'Bazaar'], ['Bazaar', 'Zakho Castle']]
    assert line['roads'] is True and line['road_going'][1] == [37.1452, 42.6838]
    assert line['road_back'][1] == [37.1436, 42.6842]
    # Renaming only keeps the saved road; moving stations asks again.
    client.put(f"/api/zos/bus-lines/{line['id']}", headers=boss, json={'name': 'Line A', 'stations': [CASTLE, BAZAAR]})
    assert len(asked) == 2
    client.put(f"/api/zos/bus-lines/{line['id']}", headers=boss,
               json={'name': 'Line A', 'stations': [CASTLE, BAZAAR, UNIVERSITY]})
    assert len(asked) == 4
    r = client.get('/api/zos/customer/bus-lines', headers=customer(client)).json()['lines'][0]
    assert r['roads'] is True and r['road_going'][-1] == [UNIVERSITY['lat'], UNIVERSITY['lng']]
    # When the road service is down the line is saved straight, and the owner can try again.
    monkeypatch.setattr(zos, 'road_path', lambda stations: None)
    two = client.post('/api/zos/bus-lines', headers=boss, json={'name': 'Line 2', 'stations': [BAZAAR, UNIVERSITY]})
    assert two.status_code == 201 and two.json()['roads'] is False and two.json()['road_going'] is None
    assert client.post(f"/api/zos/bus-lines/{two.json()['id']}/roads", headers=boss).status_code == 502
    monkeypatch.setattr(zos, 'road_path', roads)
    again = client.post(f"/api/zos/bus-lines/{two.json()['id']}/roads", headers=boss)
    assert again.status_code == 200 and again.json()['roads'] is True
    _, viewer = office_account(client, boss, 'viewer', 'look')
    assert client.post(f"/api/zos/bus-lines/{two.json()['id']}/roads", headers=viewer).status_code == 403


def test_road_service_answer_is_read(monkeypatch):
    seen = {}

    class Answer:
        status_code = 200

        @staticmethod
        def json():
            return {'code': 'Ok', 'routes': [{'geometry': {'coordinates': [[42.6822, 37.1447], [42.6855, 37.144]]}}]}

    def get(url, **kwargs):
        seen['url'] = url
        return Answer()

    monkeypatch.setattr(zos.httpx, 'get', get)
    path = REAL_ROAD_PATH([CASTLE, BAZAAR])
    assert seen['url'].endswith('/route/v1/driving/42.682200,37.144700;42.685500,37.144000')
    assert path == [[37.1447, 42.6822], [37.144, 42.6855]]

    def down(url, **kwargs):
        raise zos.httpx.ConnectError('down')

    monkeypatch.setattr(zos.httpx, 'get', down)
    assert REAL_ROAD_PATH([CASTLE, BAZAAR]) is None

    def old_tls(url, **kwargs):
        raise zos.httpx.ConnectError('[SSL: SSLV3_ALERT_HANDSHAKE_FAILURE]')

    monkeypatch.setattr(zos.httpx, 'get', old_tls)
    monkeypatch.setattr(zos, 'road_answer_by_curl', lambda url: Answer.json())
    assert REAL_ROAD_PATH([CASTLE, BAZAAR]) == [[37.1447, 42.6822], [37.144, 42.6855]]


def test_live_map_includes_saved_bus_routes_without_running_buses(client, boss):
    _, viewer = office_account(client, boss, 'viewer', 'mapviewer', ['map'])
    made = client.post('/api/zos/bus-lines', headers=boss, json={
        'name': 'Map line', 'stations': [HOSPITAL, DELAL], 'status': 'stopped',
    })
    assert made.status_code == 201, made.text
    # Map permission suffices; bus administration remains restricted.
    assert client.get('/api/zos/bus-lines', headers=viewer).status_code == 403
    response = client.get('/api/zos/cars', headers=viewer)
    assert response.status_code == 200
    data = response.json()
    assert data['cars'] == []
    assert data['bus_lines'][0]['id'] == made.json()['id']
    assert data['bus_lines'][0]['stations'] == [HOSPITAL, DELAL]
    client.delete(f"/api/zos/bus-lines/{made.json()['id']}", headers=boss)
    assert client.get('/api/zos/cars', headers=viewer).json()['bus_lines'] == []


def test_bus_return_route_is_saved_validated_and_routed_separately(client, boss, monkeypatch):
    asked = []
    def roads(stations):
        asked.append(stations)
        return [[s['lat'], s['lng']] for s in stations]
    monkeypatch.setattr(zos, 'road_path', roads)
    outgoing = [CASTLE, BAZAAR, UNIVERSITY]
    returning = [UNIVERSITY, HOSPITAL, CASTLE]
    body = {'name': 'Two directions', 'stations': outgoing, 'return_stations': returning}
    response = client.post('/api/zos/bus-lines', headers=boss, json=body)
    assert response.status_code == 201, response.text
    made = response.json()
    assert asked == [outgoing, returning]
    assert made['going'] == outgoing and made['coming_back'] == returning
    assert made['return_stations'] == returning
    assert made['road_back'][1] == [HOSPITAL['lat'], HOSPITAL['lng']]
    path = f"/api/zos/bus-lines/{made['id']}"
    # Changing only the return route recalculates its roads and survives a new GET.
    changed = [UNIVERSITY, DELAL, CASTLE]
    edited = client.put(path, headers=boss, json={**body, 'return_stations': changed})
    assert edited.status_code == 200
    assert asked[-1] == changed
    assert client.get('/api/zos/bus-lines', headers=boss).json()['lines'][0]['coming_back'] == changed
    assert client.get('/api/zos/cars', headers=boss).json()['bus_lines'][0]['return_stations'] == changed
    public = client.get('/api/zos/customer/bus-lines', headers=customer(client)).json()['lines'][0]
    assert public['coming_back'] == changed
    # Older clients that omit the return route must not erase it.
    response = client.put(path, headers=boss, json={'name': 'Renamed', 'stations': outgoing})
    assert response.json()['coming_back'] == changed
    for invalid in ([CASTLE], [], [UNIVERSITY, {'name': 'Far', 'lat': 36.19, 'lng': 44.01}]):
        assert client.put(path, headers=boss, json={**body, 'return_stations': invalid}).status_code == 422
    assert client.get('/api/zos/bus-lines', headers=boss).json()['lines'][0]['coming_back'] == changed


def test_return_route_migration_preserves_legacy_stations(tmp_path):
    import importlib.util
    from sqlalchemy import create_engine, text
    from alembic.migration import MigrationContext
    from alembic.operations import Operations
    from pathlib import Path
    spec = importlib.util.spec_from_file_location('return_stations_migration', Path(__file__).resolve().parents[1] / 'database/versions/f3b5d7e9a1c2_zos_return_stations.py')
    migration = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(migration)
    engine = create_engine('sqlite:///' + str(tmp_path / 'old.sqlite'))
    with engine.begin() as connection:
        connection.execute(text('CREATE TABLE zos_bus_line (id INTEGER PRIMARY KEY, stations JSON)'))
        connection.execute(text("INSERT INTO zos_bus_line (id, stations) VALUES (1, '[]')"))
        with Operations.context(MigrationContext.configure(connection)):
            migration.upgrade()
            migration.upgrade()
        assert connection.execute(text('SELECT stations, return_stations FROM zos_bus_line')).one() == ('[]', None)
    engine.dispose()


def test_bus_route_preview_follows_roads_without_saving(client, boss, monkeypatch):
    asked = []
    road = [[CASTLE['lat'], CASTLE['lng']], [37.145, 42.683], [BAZAAR['lat'], BAZAAR['lng']]]
    def find(stations):
        asked.append(stations)
        return road
    monkeypatch.setattr(zos, 'road_path', find)
    path = '/api/zos/bus-lines/preview-route'
    points = [{key: station[key] for key in ('lat', 'lng')} for station in (CASTLE, BAZAAR)]
    assert client.post(path, json={'points': points}).status_code == 401
    _, viewer = office_account(client, boss, 'viewer', 'routeviewer', ['buses'])
    assert client.post(path, headers=viewer, json={'points': points}).status_code == 403
    assert not asked
    response = client.post(path, headers=boss, json={'points': points})
    assert response.status_code == 200 and response.json()['path'] == road
    assert asked == [points]
    assert client.get('/api/zos/bus-lines', headers=boss).json()['lines'] == []
    for invalid in ([], points[:1], points * 31, [points[0], {'lat': 36.19, 'lng': 44.01}]):
        assert client.post(path, headers=boss, json={'points': invalid}).status_code == 422
    assert len(asked) == 1
    monkeypatch.setattr(zos, 'road_path', lambda stations: None)
    assert client.post(path, headers=boss, json={'points': points}).status_code == 502
    assert client.get('/api/zos/bus-lines', headers=boss).json()['lines'] == []


def test_a_new_manager_can_create_apps_with_no_transport_permissions(client, boss):
    r = client.post('/api/zos/staff', headers=boss, json={
        'name': 'Hawre', 'username': 'hawre', 'password': 'first-pass-1', 'role': 'manager'})
    assert r.status_code == 201 and r.json()['permissions'] == []
    token = bearer(client.post('/api/zos/login', json={'username': 'hawre', 'password': 'first-pass-1'}).json()['token'])
    client.post('/api/zos/password', headers=token, json={'current': 'first-pass-1', 'password': 'second-pass-2'})
    me = client.get('/api/zos/me', headers=token).json()
    assert me['permissions'] == [] and me['kss_apps'] is True
    for path in ['/api/zos/cars', '/api/zos/orders', '/api/zos/drivers', '/api/zos/prices']:
        assert client.get(path, headers=token).status_code == 403, path
    # Assigning an existing app keeps the manager's access to KSS Apps.
    client.put('/api/zos/kss/apps/manage', headers=boss, json={'apps': [
        {'id': 'airlink-company', 'mode': 'built-in'}, {'id': 'zos', 'mode': 'built-in'},
        {'id': 'shop', 'mode': 'items', 'name': {'en': 'Shop', 'ku': '', 'ckb': '', 'ar': ''}}]})
    client.put('/api/zos/kss/apps/managers', headers=boss, json={'managers': {r.json()['id']: ['shop']}})
    assert client.get('/api/zos/me', headers=token).json()['kss_apps'] is True
    assert client.get('/api/zos/me', headers=boss).json()['kss_apps'] is True


def test_driver_turns_gps_off_and_on(client, boss):
    driver_id, token = ready_driver(client, boss)
    cars = {c['id']: c for c in client.get('/api/zos/cars', headers=boss).json()['cars']}
    assert cars[driver_id]['status'] == 'free'
    assert client.post('/api/zos/driver/location/stop', headers=token).status_code == 200
    cars = {c['id']: c for c in client.get('/api/zos/cars', headers=boss).json()['cars']}
    assert cars[driver_id]['status'] == 'stopped'  # hidden from orders
    assert client.post('/api/zos/driver/location', headers=token, json=CENTRE).status_code == 200
    cars = {c['id']: c for c in client.get('/api/zos/cars', headers=boss).json()['cars']}
    assert cars[driver_id]['status'] == 'free'
    assert client.post('/api/zos/driver/location/stop').status_code == 401


def test_drivers_page_adds_a_bus_driver(client, boss):
    bus = client.post('/api/zos/buses', headers=boss, json={'number': 'B-7', 'plate': 'P7'}).json()
    _, manager = office_account(client, boss, 'manager', 'manager', permissions=['drivers', 'add_drivers'])
    _, looker = office_account(client, boss, 'manager', 'looker', permissions=['drivers'])
    assert [b['id'] for b in client.get('/api/zos/bus-drivers/buses', headers=manager).json()['buses']] == [bus['id']]
    assert client.get('/api/zos/bus-drivers/buses', headers=looker).status_code == 403
    body = {'name': 'Bus Ali', 'username': 'bus-ali', 'password': 'first-pass-1', 'bus_id': bus['id']}
    assert client.post('/api/zos/bus-drivers', headers=looker, json=body).status_code == 403
    assert client.post('/api/zos/bus-drivers', headers=manager, json={**body, 'bus_id': 'missing'}).status_code == 422
    made = client.post('/api/zos/bus-drivers', headers=manager, json=body)
    assert made.status_code == 201, made.text
    assert made.json()['role'] == 'bus_driver' and made.json()['bus_id'] == bus['id'] and made.json()['permissions'] == []
    assert client.post('/api/zos/bus-drivers', headers=manager, json=body).status_code == 409
    login = client.post('/api/zos/login', json={'username': 'bus-ali', 'password': 'first-pass-1'})
    assert login.status_code == 200 and login.json()['staff']['role'] == 'bus_driver'
