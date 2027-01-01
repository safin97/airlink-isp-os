from test_zos import boss, customer, HOSPITAL, DELAL, no_road_service
from test_kss_apps import app_list

APPS = '/api/zos/kss/apps'
SHELL = '/api/zos/kss/superapp'


def test_taxiu_favorites_and_visits_respect_transport_visibility(client, boss):
    result = client.put(APPS + '/manage', headers=boss, json=app_list())
    assert result.status_code == 200, result.text
    me = customer(client)
    user = client.get(SHELL + '/me', headers=me).json()
    preference = {'favorites': ['kss-taxi'], 'shortcuts': [], 'version': user['version']}
    saved = client.put(SHELL + '/preferences', headers=me, json=preference)
    assert saved.status_code == 200, saved.text
    assert saved.json()['preferences']['favorites'] == ['kss-taxi']
    assert client.post(SHELL + '/visits/kss-taxi', headers=me).status_code == 200
    assert client.get(SHELL + '/me', headers=customer(client, '07701230001')).json()['preferences'] == {}
    cfg = client.get(APPS + '/manage', headers=boss).json()
    cfg['apps'] = [{**a, 'hidden': True} if a['id'] == 'section-zos' else a for a in cfg['apps']]
    assert client.put(APPS + '/manage', headers=boss, json={'apps': cfg['apps'], 'version': cfg['version']}).status_code == 200
    assert client.post(SHELL + '/visits/kss-taxi', headers=me).status_code == 404
    assert client.put(SHELL + '/preferences', headers=me, json={**preference, 'version': saved.json()['version']}).status_code == 422


def test_recent_trip_locations_are_authenticated_and_customer_scoped(client, boss):
    assert client.put(APPS + '/manage', headers=boss, json=app_list()).status_code == 200
    me, other = customer(client), customer(client, '07701230001')
    created = client.post('/api/zos/customer/orders', headers=me, json={'pickup': HOSPITAL, 'destination': DELAL, 'mini_app': True, 'category': 'standard'})
    assert created.status_code == 201, created.text
    endpoint = '/api/zos/customer/history'
    assert client.get(endpoint).status_code == 401
    assert client.get(endpoint, headers=other).json()['orders'] == []
    rows = client.get(endpoint, headers=me).json()['orders']
    assert len(rows) == 1
    assert rows[0]['pickup'] == HOSPITAL
    assert rows[0]['destination'] == DELAL
