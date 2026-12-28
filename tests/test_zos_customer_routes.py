import importlib.util
from pathlib import Path
from types import SimpleNamespace

import httpx
import pytest
import sqlalchemy as sa
from alembic.migration import MigrationContext
from alembic.operations import Operations

from airlink import zos
from airlink.db import SessionLocal
from airlink.models import ZosOrder
from test_zos import boss, customer, HOSPITAL, DELAL


def road(distance, duration, points):
    return {'distance': distance, 'duration': duration,
            'geometry': {'type': 'LineString', 'coordinates': [[lng, lat] for lat, lng in points]}}


FAST = [[37.146, 42.670], [37.15, 42.68], [37.139, 42.690]]
SHORT = [[37.146, 42.670], [37.141, 42.672], [37.139, 42.690]]
ANSWER = {'code': 'Ok', 'routes': [road(9000, 600, FAST), road(8000, 400, FAST), road(5000, 700, SHORT)]}


@pytest.fixture(autouse=True)
def routing(monkeypatch):
    zos._customer_road_routes.cache_clear()
    calls = []
    def get(url, **kwargs):
        calls.append((url, kwargs))
        return SimpleNamespace(status_code=200, json=lambda: ANSWER)
    monkeypatch.setattr(zos.httpx, 'get', get)
    yield calls
    zos._customer_road_routes.cache_clear()


def test_customer_selects_fastest_or_shortest_road_and_books_the_same_route(client, boss, routing):
    token = customer(client)
    trip = {'pickup': HOSPITAL, 'destination': DELAL}
    response = client.post('/api/zos/customer/quote', headers=token, json=trip)
    assert response.status_code == 200, response.text
    quote = response.json()
    assert quote['route']['path'] == FAST
    assert quote['route']['duration_s'] == 400 and quote['km'] == 8
    assert quote['price'] == zos.trip_price(8, zos.DEFAULT_PRICES)
    assert {q['route']['preference'] for q in quote['route_options']} == {'fastest', 'shortest'}
    shortest = client.post('/api/zos/customer/quote', headers=token, json={**trip, 'route_preference': 'shortest'}).json()
    assert shortest['route']['path'] == SHORT and shortest['km'] == 5
    assert shortest['route']['duration_s'] == 700
    made = client.post('/api/zos/customer/orders', headers=token,
                       json={**trip, 'route_preference': 'shortest', 'price': 1,
                             'road_route': {'path': FAST, 'distance_m': 1}})
    assert made.status_code == 201, made.text
    saved = made.json()
    assert saved['road_route'] == shortest['route']
    assert saved['price'] == shortest['price'] == 3500
    assert saved['km'] == 5
    assert client.get('/api/zos/customer/order', headers=token).json()['order']['road_route'] == shortest['route']
    with SessionLocal() as db:
        assert db.get(ZosOrder, saved['id']).road_route == shortest['route']
    assert len(routing) == 1  # preview, preference switch and booking reuse the road lookup
    url, args = routing[0]
    assert '42.670000,37.146000;42.690000,37.139000' in url
    assert args['params']['alternatives'] == 'true' and args['params']['radiuses'] == '500;500'


def test_customer_route_requires_login_valid_points_and_valid_preference(client, routing):
    trip = {'pickup': HOSPITAL, 'destination': DELAL}
    assert client.post('/api/zos/customer/quote', json=trip).status_code == 401
    token = customer(client)
    assert client.post('/api/zos/customer/quote', headers=token,
                       json={**trip, 'destination': {'lat': 0, 'lng': 0}}).status_code == 422
    assert client.post('/api/zos/customer/quote', headers=token,
                       json={**trip, 'route_preference': 'fake'}).status_code == 422
    assert routing == []


@pytest.mark.parametrize('answer', [None, {'code': 'NoRoute'}, {'code': 'Ok', 'routes': []},
    {'code': 'Ok', 'routes': [road(float('nan'), 1, FAST)]},
    {'code': 'Ok', 'routes': [road(1000, -1, FAST)]},
    {'code': 'Ok', 'routes': [road(1000, 100, [[91, 42], [37, 42]])]}])
def test_bad_or_missing_road_never_becomes_a_straight_line_fare(client, monkeypatch, answer):
    monkeypatch.setattr(zos.httpx, 'get', lambda *args, **kwargs: SimpleNamespace(status_code=200, json=lambda: answer))
    token = customer(client)
    trip = {'pickup': HOSPITAL, 'destination': DELAL}
    for path in ('quote', 'orders'):
        response = client.post('/api/zos/customer/' + path, headers=token, json=trip)
        assert response.status_code == 502, response.text
        assert 'road route' in response.json()['detail']
    assert client.get('/api/zos/customer/order', headers=token).json()['order'] is None


def test_failed_road_request_can_be_retried_and_one_available_route_serves_both_modes(client, monkeypatch):
    calls = []
    def get(*args, **kwargs):
        calls.append(1)
        if len(calls) == 1:
            raise httpx.ReadTimeout('timeout')
        return SimpleNamespace(status_code=200, json=lambda: {'code': 'Ok', 'routes': [ANSWER['routes'][1]]})
    monkeypatch.setattr(zos.httpx, 'get', get)
    token = customer(client)
    trip = {'pickup': HOSPITAL, 'destination': DELAL}
    assert client.post('/api/zos/customer/quote', headers=token, json=trip).status_code == 502
    response = client.post('/api/zos/customer/quote', headers=token, json=trip)
    assert response.status_code == 200
    options = response.json()['route_options']
    assert options[0]['route']['path'] == options[1]['route']['path'] == FAST
    assert len(calls) == 2


def test_trip_route_migration_preserves_old_fares():
    path = Path(__file__).resolve().parents[1] / 'database/versions/b5d7f9a1c3e4_zos_trip_roads.py'
    spec = importlib.util.spec_from_file_location('trip_roads_migration_test', path)
    migration = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(migration)
    engine = sa.create_engine('sqlite://')
    with engine.begin() as connection:
        connection.exec_driver_sql('CREATE TABLE zos_order (id INTEGER PRIMARY KEY, km FLOAT, price INTEGER)')
        connection.exec_driver_sql('INSERT INTO zos_order VALUES (1, 2.8, 3000)')
        with Operations.context(MigrationContext.configure(connection)):
            migration.upgrade()
            migration.upgrade()
            assert connection.exec_driver_sql('SELECT km, price, road_route FROM zos_order').one() == (2.8, 3000, None)
            migration.downgrade()
            assert connection.exec_driver_sql('SELECT km, price FROM zos_order').one() == (2.8, 3000)
    engine.dispose()
