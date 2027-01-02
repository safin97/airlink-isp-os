import json
import pytest
from fastapi import HTTPException
from airlink import kss_maps as maps
from airlink.db import SessionLocal
from airlink.models import ZosSetting

ROOT = '/api/zos/maps'
FEATURE = {'geometry': {'type': 'Point', 'coordinates': [42.682, 37.144]},
           'properties': {'name': 'Zakho', 'city': 'Zakho', 'country': 'Iraq'}}


def test_public_map_config_requires_no_key_and_old_google_routes_are_removed(client):
    response = client.get(ROOT + '/config')
    assert response.status_code == 200
    assert response.json()['provider'] == 'OpenStreetMap'
    assert response.json()['tile_url'] == 'https://tile.openstreetmap.org/{z}/{x}/{y}.png'
    assert response.json()['requires_api_key'] is False
    for path in ['/connection', '/browser-connection', '/browser-config', '/session', '/viewport', '/tiles/1/1/1']:
        assert client.get(ROOT + path).status_code == 404
    assert 'google' not in response.text.lower()


def test_search_real_coordinates_cache_and_global_throttle(client, monkeypatch):
    calls = []
    def provider(params):
        calls.append(params)
        return [FEATURE]
    monkeypatch.setattr(maps, 'photon', provider)
    response = client.get(ROOT + '/search', params={'q': '  Zakho  ', 'lat': 37.144123, 'lng': 42.682123})
    assert response.status_code == 200
    assert response.json()['places'] == [{'name': 'Zakho', 'address': 'Zakho, Iraq', 'lat': 37.144, 'lng': 42.682}]
    assert calls == [{'q': 'Zakho', 'lat': 37.144, 'lon': 42.682, 'limit': 6}]
    assert client.get(ROOT + '/search?q=zakho').json() == response.json()
    assert len(calls) == 1
    other = client.get(ROOT + '/search?q=Duhok')
    assert other.status_code == 429 and other.headers['retry-after'] == '2'
    assert len(calls) == 1
    with SessionLocal() as db:
        assert all(len(row.key) <= 40 for row in db.query(ZosSetting))
        usage = db.get(ZosSetting, maps.GATE_KEY)
        data = json.loads(usage.value); data['last'] -= 2
        usage.value = json.dumps(data); db.commit()
    assert client.get(ROOT + '/search?q=Duhok').status_code == 200
    assert len(calls) == 2


def test_daily_limit_does_not_block_cached_places(client, monkeypatch):
    monkeypatch.setattr(maps, 'DAILY_LIMIT', 1)
    monkeypatch.setattr(maps, 'photon', lambda params: [FEATURE])
    assert client.get(ROOT + '/search?q=Zakho').status_code == 200
    with SessionLocal() as db:
        row = db.get(ZosSetting, maps.GATE_KEY); saved = json.loads(row.value); saved['last'] -= 2
        row.value = json.dumps(saved); db.commit()
    assert client.get(ROOT + '/search?q=Duhok').status_code == 429
    assert client.get(ROOT + '/search?q=Zakho').status_code == 200


def test_search_validates_input_before_provider(client, monkeypatch):
    monkeypatch.setattr(maps, 'photon', lambda _: pytest.fail('Invalid query called provider'))
    for query in ['q=ab', 'q=' + 'x' * 121, 'q=hello&lat=91', 'q=hello&lng=181', 'q=hello&lat=nan', 'q=hello&lng=inf', 'q=%20%20%20']:
        assert client.get(ROOT + '/search?' + query).status_code == 422


def test_invalid_provider_results_never_invent_places():
    data = [None, {}, {'geometry': {'type': 'Point', 'coordinates': [200, 100]}, 'properties': {'name':'Bad'}},
            {'geometry': {'type': 'Point', 'coordinates': [42, 37]}, 'properties': []},
            {'geometry': {'type': 'Point', 'coordinates': [42, 37]}, 'properties': None},
            {'geometry': {'type':'Point','coordinates':[float('nan'), 37]}, 'properties': {'name':'Bad'}},
            {'geometry': {'type':'Point','coordinates':[42, 37]}, 'properties': {}}, FEATURE, FEATURE]
    assert maps.places(data) == [{'name':'Zakho','address':'Zakho, Iraq','lat':37.144,'lng':42.682}]


def test_provider_failure_is_not_cached(client, monkeypatch):
    def failed(_):
        raise HTTPException(502, 'Address search is unavailable.')
    monkeypatch.setattr(maps, 'photon', failed)
    assert client.get(ROOT + '/search?q=Zakho').status_code == 502
    with SessionLocal() as db:
        assert not list(db.query(ZosSetting).filter(ZosSetting.key.startswith(maps.CACHE_PREFIX)))


def test_provider_is_identified_bounded_and_uses_only_configured_service(monkeypatch):
    seen = []
    class Response:
        def __enter__(self): return self
        def __exit__(self, *_): pass
        def read(self, maximum):
            assert maximum == 1024 * 1024 + 1
            return json.dumps({'features':[FEATURE]}).encode()
    class Opener:
        def open(self, request, timeout):
            assert request.full_url.startswith('https://photon.komoot.io/api/?')
            assert request.get_header('User-agent') == maps.USER_AGENT
            assert timeout == 10
            seen.append(request)
            return Response()
    monkeypatch.setattr(maps, 'build_opener', lambda _: Opener())
    assert maps.photon({'q':'Zakho'}) == [FEATURE]
    assert len(seen) == 1
