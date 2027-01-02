from test_zos import boss, office_account, customer
from airlink.db import SessionLocal
from airlink.models import KssCustomerProfile
from test_kss_apps import app_list
from test_kss_ads import words

ROOT = '/api/zos/kss/superapp'
APPS = '/api/zos/kss/apps'


def setup(client, boss):
    response = client.put(APPS + '/manage', headers=boss, json=app_list(
        {'id': 'shop', 'mode': 'items', 'name': words('Shop')},
        {'id': 'disabled', 'mode': 'soon', 'hidden': True}))
    assert response.status_code == 200
    return client.get(ROOT + '/manage', headers=boss).json()


def test_owner_controls_home_without_changing_catalog_or_permissions(client, boss):
    config = setup(client, boss)
    original = client.get(APPS).json()
    assert config['home_visibility'] == {}
    choices = {'section-airlink-company': False, 'airlink-company': False, 'shop': True, 'disabled': True}
    response = client.put(ROOT + '/manage', headers=boss, json={**config, 'home_visibility': choices})
    assert response.status_code == 200, response.text
    assert response.json()['home_visibility'] == choices
    assert client.get(ROOT + '/manage', headers=boss).json()['home_visibility'] == choices
    public = client.get(ROOT + '/config')
    assert public.headers['cache-control'] == 'no-store'
    assert public.json()['home_visibility'] == choices
    assert all(s['app_id'] not in ('airlink-company', 'section-airlink-company') for s in public.json()['shortcuts'])
    assert client.get(APPS).json() == original
    assert not any(a['id'] == 'disabled' for a in original['apps'])
    _, manager = office_account(client, boss, 'manager', 'home-manager')
    assert client.put(ROOT + '/manage', headers=manager, json=response.json()).status_code == 403
    assert client.put(ROOT + '/manage', json=response.json()).status_code == 401
    assert client.put(ROOT + '/manage', headers=boss, json=config).status_code == 409
    restored = {**response.json(), 'home_visibility': {}}
    assert client.put(ROOT + '/manage', headers=boss, json=restored).status_code == 200
    assert any(s['app_id'] == 'section-airlink-company' for s in client.get(ROOT + '/config').json()['shortcuts'])


def test_home_choices_validate_targets_and_booleans_and_preserve_older_clients(client, boss):
    config = setup(client, boss)
    for choices in ({'missing': True}, {'shop': 'false'}, {'shop': 1}):
        assert client.put(ROOT + '/manage', headers=boss, json={**config, 'home_visibility': choices}).status_code == 422
    saved = client.put(ROOT + '/manage', headers=boss, json={**config, 'home_visibility': {'shop': False}}).json()
    saved.pop('home_visibility')
    response = client.put(ROOT + '/manage', headers=boss, json=saved)
    assert response.status_code == 200
    assert response.json()['home_visibility'] == {'shop': False}
    apps = client.get(APPS + '/manage', headers=boss).json()
    apps['apps'] = [a for a in apps['apps'] if a['id'] not in ('shop', 'section-shop')]
    assert client.put(APPS + '/manage', headers=boss, json=apps).status_code == 200
    assert client.get(ROOT + '/manage', headers=boss).json()['home_visibility'] == {}


def test_customers_cannot_edit_home_but_keep_personal_display_preferences(client, boss):
    config = setup(client, boss)
    token = customer(client)
    user = client.get(ROOT + '/me', headers=token).json()
    assert client.put(ROOT + '/manage', headers=token, json=config).status_code in (401, 403)
    assert client.put(ROOT + '/preferences', headers=token,
                      json={'shortcuts': ['wallet'], 'version': user['version']}).status_code == 403
    assert client.get(ROOT + '/me', headers=token).json()['preferences'] == {}
    # Historical choices, including deleted shortcuts, must not block language,
    # theme, favorites or balance privacy changes after the editor is removed.
    with SessionLocal() as db:
        profile = db.get(KssCustomerProfile, user['id'])
        profile.preferences = {'shortcuts': ['retired-shortcut']}
        db.commit()
    body = {'version': user['version'], 'shortcuts': ['retired-shortcut'],
            'language': 'ar', 'appearance': 'night', 'favorites': ['shop'], 'hide_balance': True}
    response = client.put(ROOT + '/preferences', headers=token, json=body)
    assert response.status_code == 200, response.text
    assert response.json()['preferences']['language'] == 'ar'
    assert response.json()['preferences']['favorites'] == ['shop']
    assert response.json()['preferences']['hide_balance'] is True
    body['version'] = response.json()['version']
    body.pop('shortcuts')
    response = client.put(ROOT + '/preferences', headers=token, json=body)
    assert response.status_code == 200
    assert response.json()['preferences']['shortcuts'] == ['retired-shortcut']
    assert client.get(ROOT + '/manage', headers=boss).json() == config
