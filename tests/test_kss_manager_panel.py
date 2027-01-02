from datetime import timedelta

from airlink.db import SessionLocal
from airlink.models import KssOrder, now
from test_kss_ads import words
from test_kss_apps import APPS, app_list
from test_kss_orders import ORDERS, shop
from test_zos import boss, customer, office_account


def test_owner_customizes_each_shop_and_only_assigned_manager_receives_it(client, boss):
    client.put(APPS + '/manage', headers=boss, json=app_list(
        {'id': 'shop', 'name': words('Shop'), 'mode': 'items'},
        {'id': 'cafe', 'name': words('Cafe'), 'mode': 'items'}))
    staff, manager = office_account(client, boss, 'manager', 'panel-manager')
    _, other = office_account(client, boss, 'manager', 'panel-other')
    client.put(APPS + '/managers', headers=boss, json={'managers': {staff: ['shop']}})
    path = APPS + '/shop/panel'
    before = client.get(path, headers=boss).json()
    assert before['version'] == 0 and 'orders' in before['modules']
    for headers, status in [(None, 401), (manager, 403), (other, 403), (customer(client), 401)]:
        assert client.get(path, headers=headers).status_code == status
        assert client.put(path, headers=headers, json=before).status_code == status
    updated = {**before, 'modules': ['orders', 'items'], 'title': words('Morning team'),
               'message': words('Check new orders first.'), 'accent': 'teal'}
    response = client.put(path, headers=boss, json=updated)
    assert response.status_code == 200, response.text
    assert response.json()['version'] == 1
    mine = client.get(APPS + '/mine', headers=manager).json()['apps']
    assert len(mine) == 1 and mine[0]['id'] == 'shop'
    assert mine[0]['panel'] == {**updated, 'version': 1}
    assert client.get(APPS + '/mine', headers=other).json()['apps'] == []
    assert client.get(APPS + '/cafe/panel', headers=boss).json() == before
    assert 'panel' not in next(a for a in client.get(APPS).json()['apps'] if a['id'] == 'shop')
    assert client.put(path, headers=boss, json=updated).status_code == 409
    # Empty modules are an intentional layout choice, not a fallback to defaults.
    assert client.put(path, headers=boss, json={**updated, 'version': 1, 'modules': []}).status_code == 200
    assert client.get(APPS + '/mine', headers=manager).json()['apps'][0]['panel']['modules'] == []


def test_panel_validation_and_item_scope_cannot_grant_app_permissions(client, boss):
    s = shop(client, boss)
    path = APPS + '/shop/panel'
    for bad in [{'modules': ['orders', 'orders']}, {'modules': ['accounts']}, {'accent': 'white'},
                {'version': -1}, {'title': {'en': 'Only English'}}, {'permissions': ['owner']}]:
        assert client.put(path, headers=boss, json=bad).status_code == 422
    assert client.put(APPS + '/missing/panel', headers=boss, json={}).status_code == 404
    section = next(a['id'] for a in client.get(APPS + '/manage', headers=boss).json()['apps'] if a['mode'] == 'section')
    assert client.put(f'{APPS}/{section}/panel', headers=boss, json={}).status_code == 404
    assert client.put(path, headers=boss, json={'modules': ['shop', 'services', 'items']}).status_code == 200
    app = client.get(APPS + '/mine', headers=s['ali']).json()['apps'][0]
    assert app['scope'] == 'items'
    assert client.get(APPS + '/shop/manage', headers=s['ali']).status_code == 403
    assert client.get(APPS + '/cafe/items/manage', headers=s['ali']).status_code == 403


def test_manager_inbox_filters_before_limit_and_never_leaks_other_shops(client, boss):
    s = shop(client, boss)
    me = customer(client)
    order = client.post(ORDERS, headers=me, json={'app_id': 'shop', 'lines': [
        {'item_id': s['tea'], 'quantity': 1}]}).json()['orders'][0]
    # Simulate a busy unrelated shop after this manager received an order.
    with SessionLocal() as db:
        for i in range(510):
            db.add(KssOrder(app_id='cafe', status='new', lines=[], managers=[], contact={},
                            created_at=now() + timedelta(seconds=i + 1)))
        db.commit()
    for suffix in ('', '?app_id=shop'):
        rows = client.get(ORDERS + '/manage' + suffix, headers=s['ali']).json()['orders']
        assert [r['id'] for r in rows] == [order['id']]
    assert client.get(ORDERS + '/manage?app_id=cafe', headers=s['ali']).json()['orders'] == []
    assert client.get(ORDERS + '/manage?app_id=shop', headers=s['cara']).json()['orders'] == []
    assert len(client.get(ORDERS + '/manage?app_id=cafe', headers=boss).json()['orders']) == 200
    assert client.post(f"{ORDERS}/manage/{order['id']}/accept", headers=s['ali'],
                       json={'preparation_minutes': 30}).json()['status'] == 'accepted'
