from io import BytesIO
from PIL import Image
from test_kss_ads import picture, words
from test_zos import boss, office_account

APPS = '/api/zos/kss/apps'


def builtins():
    return [{'id': 'airlink-company', 'mode': 'built-in'}, {'id': 'zos', 'mode': 'built-in'}]


def app_list(*extra):
    return {'apps': builtins() + list(extra)}


def test_only_the_owner_manages_apps_and_anyone_reads(client, boss):
    assert client.get(APPS).json() == {'apps': [], 'saved': False}
    assert client.get(APPS + '/manage').status_code == 401
    _, manager = office_account(client, boss, 'manager', 'apps-manager')
    assert client.get(APPS + '/manage', headers=manager).status_code == 403
    assert client.put(APPS + '/manage', headers=manager, json=app_list()).status_code == 403
    shop = {'name': words('Phone shop'), 'description': words('Phones & covers'), 'icon': 'phone',
            'color': 'teal', 'mode': 'items'}
    site = {'id': 'news', 'name': words('News'), 'mode': 'link', 'link': 'https://example.com/news'}
    hidden = {'id': 'restaurant', 'mode': 'soon', 'hidden': True}
    saved = client.put(APPS + '/manage', headers=boss, json=app_list(shop, site, hidden))
    assert saved.status_code == 200, saved.text
    apps = [a for a in saved.json()['apps'] if a['mode'] != 'section']
    assert apps[2]['id'].startswith('app-') and saved.json()['version'] == 1
    public = client.get(APPS)
    assert public.headers['cache-control'] == 'no-store'
    assert [a['id'] for a in public.json()['apps'] if a['mode'] != 'section'] == ['airlink-company', 'zos', apps[2]['id'], 'news']
    assert public.json()['saved'] is True


def test_app_list_rules(client, boss):
    bad = [
        {'apps': [{'id': 'zos', 'mode': 'built-in'}]},                      # AirLink Company deleted
        app_list({'id': 'shop', 'mode': 'built-in'}),                        # only two built-in apps
        app_list({'id': 'Shop!', 'mode': 'soon'}),
        app_list({'id': 'shop', 'mode': 'link', 'link': 'javascript:alert(1)'}),
        app_list({'id': 'shop', 'mode': 'soon', 'icon': 'skull'}),
        app_list({'id': 'shop', 'mode': 'soon', 'color': '#ff0000'}),
        app_list({'id': 'shop', 'mode': 'soon'}, {'id': 'shop', 'mode': 'soon'}),
        app_list({'mode': 'items'}),                                         # a new app needs a name
        {'apps': [{'id': 'airlink-company', 'mode': 'items'}, {'id': 'zos', 'mode': 'built-in'}]},
    ]
    for body in bad:
        assert client.put(APPS + '/manage', headers=boss, json=body).status_code == 422, body
    assert client.put(APPS + '/manage', headers=boss, json={**app_list(), 'version': 0}).status_code == 200
    assert client.put(APPS + '/manage', headers=boss, json={**app_list(), 'version': 0}).status_code == 409
    phone = app_list({'id': 'call', 'mode': 'link', 'link': 'tel:+9647501033002'})
    assert client.put(APPS + '/manage', headers=boss, json={**phone, 'version': 1}).status_code == 200


def test_owner_adds_items_and_customers_see_available_ones(client, boss):
    shop = {'id': 'pharmacy', 'name': words('Pharmacy'), 'mode': 'items'}
    assert client.put(APPS + '/manage', headers=boss, json=app_list(shop)).status_code == 200
    path = APPS + '/pharmacy/items'
    empty = client.get(path).json()
    assert empty['items'] == [] and empty['app']['id'] == 'pharmacy'
    assert empty['phone'] == empty['whatsapp'] == ''
    _, manager = office_account(client, boss, 'manager', 'items-manager')
    assert client.put(path + '/manage', headers=manager, json={'items': []}).status_code == 403
    image = picture(client, boss)
    body = {'items': [{'name': words('Vitamin C'), 'text': words('30 tablets'), 'price_iqd': 5000, 'image': image},
                      {'name': words('Old stock'), 'available': False}],
            'phone': '+9647501033002', 'whatsapp': '9647501033002'}
    saved = client.put(path + '/manage', headers=boss, json=body)
    assert saved.status_code == 200, saved.text
    public = client.get(path).json()
    assert [i['name']['en'] for i in public['items']] == ['Vitamin C']
    assert public['items'][0]['price_iqd'] == 5000 and public['items'][0]['image'] == image
    assert public['phone'] == '+9647501033002' and public['whatsapp'] == '9647501033002'
    # Version protection, and the owner sees hidden items too.
    assert client.put(path + '/manage', headers=boss, json={**body, 'version': 0}).status_code == 409
    assert len(client.get(path + '/manage', headers=boss).json()['items']) == 2


def test_item_rules_and_apps_without_items(client, boss):
    apps = app_list({'id': 'shop', 'mode': 'items'}, {'id': 'soon', 'mode': 'soon'})
    assert client.put(APPS + '/manage', headers=boss, json=apps).status_code == 200
    for bad in [{'items': [{'name': words('x'), 'price_iqd': -1}]},
                {'items': [{'name': words('x'), 'image': 'https://example.com/x.png'}]},
                {'items': [], 'phone': 'call me'}]:
        assert client.put(APPS + '/shop/items/manage', headers=boss, json=bad).status_code == 422, bad
    missing = '/api/zos/airlink/assets/00000000-0000-4000-8000-000000000000'
    assert client.put(APPS + '/shop/items/manage', headers=boss,
                      json={'items': [{'name': words('x'), 'image': missing}]}).status_code == 422
    # Unknown apps, and apps that are not item apps, show no items.
    assert client.put(APPS + '/ghost/items/manage', headers=boss, json={'items': []}).status_code == 404
    assert client.get(APPS + '/soon/items').status_code == 404
    assert client.get(APPS + '/ghost/items').status_code == 404


def test_items_have_photos_whatsapp_and_a_location(client, boss):
    client.put(APPS + '/manage', headers=boss, json=app_list({'id': 'shop', 'name': words('Shop'), 'mode': 'items'}))
    one, two = picture(client, boss), picture(client, boss)
    item = {'name': words('Cake'), 'images': [one, two], 'whatsapp': '+964 750 111 2222',
            'address': words('Zakho, main street'), 'lat': 37.1436, 'lng': 42.6869}
    saved = client.put(APPS + '/shop/items/manage', headers=boss, json={'items': [item]})
    assert saved.status_code == 200, saved.text
    shown = client.get(APPS + '/shop/items').json()['items'][0]
    assert shown['images'] == [one, two] and shown['image'] == one
    assert shown['whatsapp'] == '+964 750 111 2222' and shown['address']['en'] == 'Zakho, main street'
    assert (shown['lat'], shown['lng']) == (37.1436, 42.6869)
    # An item saved by an older page with one picture gets it as its only photo.
    version = saved.json()['version']
    old = client.put(APPS + '/shop/items/manage', headers=boss,
                     json={'items': [{'name': words('Bread'), 'image': one}], 'version': version})
    assert old.json()['items'][0]['images'] == [one]
    for bad in [{'images': [one, one]}, {'images': [one] * 0 + ['x']}, {'images': [one, two] * 5},
                {'whatsapp': 'call me'}, {'lat': 37.1}, {'lat': 99, 'lng': 42}]:
        body = {'items': [{'name': words('x'), **bad}], 'version': old.json()['version']}
        assert client.put(APPS + '/shop/items/manage', headers=boss, json=body).status_code == 422, bad


def test_items_can_have_an_offer_that_ends_by_itself(client, boss):
    client.put(APPS + '/manage', headers=boss, json=app_list({'id': 'shop', 'name': words('Shop'), 'mode': 'items'}))
    item = {'name': words('Cake'), 'price_iqd': 10000, 'offer_price_iqd': 8000,
            'offer_text': words('Weekend offer'), 'offer_ends': '2099-01-01T00:00:00Z'}
    ended = {'name': words('Bread'), 'price_iqd': 1000, 'offer_price_iqd': 500, 'offer_ends': '2020-01-01T00:00:00Z'}
    text_only = {'name': words('Tea'), 'offer_text': words('Buy 2, get 1 free')}
    saved = client.put(APPS + '/shop/items/manage', headers=boss, json={'items': [item, ended, text_only]})
    assert saved.status_code == 200, saved.text
    shown = {i['name']['en']: i for i in client.get(APPS + '/shop/items').json()['items']}
    assert shown['Cake']['offer_price_iqd'] == 8000 and shown['Cake']['offer_text']['en'] == 'Weekend offer'
    assert 'offer_price_iqd' not in shown['Bread'] and shown['Bread']['price_iqd'] == 1000
    assert shown['Tea']['offer_text']['en'] == 'Buy 2, get 1 free'
    # The owner still sees the ended offer, to change or remove it.
    managed = client.get(APPS + '/shop/items/manage', headers=boss).json()['items']
    assert managed[1]['offer_price_iqd'] == 500
    for bad in [{'offer_price_iqd': 500},                                  # no normal price
                {'price_iqd': 1000, 'offer_price_iqd': 1000},              # not lower
                {'offer_ends': '2099-01-01T00:00:00Z'},                    # an end with no offer
                {'price_iqd': 1000, 'offer_price_iqd': 5, 'offer_ends': '2099-01-01T00:00:00'}]:  # no time zone
        body = {'items': [{'name': words('x'), **bad}], 'version': saved.json()['version']}
        assert client.put(APPS + '/shop/items/manage', headers=boss, json=body).status_code == 422, bad


def test_owner_gives_apps_to_managers_who_edit_only_those_items(client, boss):
    client.put(APPS + '/manage', headers=boss, json=app_list(
        {'id': 'shop', 'name': words('Shop'), 'mode': 'items'},
        {'id': 'cafe', 'name': words('Cafe'), 'mode': 'items'},
        {'id': 'site', 'name': words('Site'), 'mode': 'link', 'link': 'https://example.com'}))
    staff = client.get('/api/zos/staff', headers=boss)
    _, manager = office_account(client, boss, 'manager', 'shop-manager')
    _, viewer = office_account(client, boss, 'viewer', 'shop-viewer')
    ids = {s['username']: s['id'] for s in client.get('/api/zos/staff', headers=boss).json()['staff']}
    assert staff.status_code == 200
    # Before the owner gives an app, the manager has none and cannot upload pictures.
    empty = client.get(APPS + '/mine', headers=manager).json()
    assert empty['owner'] is False and empty['apps'] == [] and empty['can_create'] is True
    assert client.get(APPS + '/shop/items/manage', headers=manager).status_code == 403
    image = BytesIO(); Image.new('RGB', (8, 8)).save(image, format='PNG')
    upload = {'files': ('a.png', image.getvalue(), 'image/png')}
    assert client.post('/api/zos/airlink/assets', headers=manager, files=upload).status_code == 403
    # Only the owner chooses; sections and unknown apps cannot be assigned.
    assert client.get(APPS + '/managers', headers=manager).status_code == 403
    for bad in [{ids['shop-viewer']: ['shop']}, {ids['shop-manager']: ['section-shop']}, {ids['shop-manager']: ['ghost']},
                {'nobody': ['shop']}, {ids['shop-manager']: ['shop', 'shop']}]:
        assert client.put(APPS + '/managers', headers=boss, json={'managers': bad}).status_code == 422, bad
    saved = client.put(APPS + '/managers', headers=boss, json={'managers': {ids['shop-manager']: ['shop']}})
    assert saved.status_code == 200 and saved.json()['managers'] == {ids['shop-manager']: ['shop']}
    assert client.put(APPS + '/managers', headers=boss, json={'managers': {}}).status_code == 409
    # The manager sees and edits the shop's items, not the cafe's, and not the app list.
    mine = client.get(APPS + '/mine', headers=manager).json()
    assert [a['id'] for a in mine['apps']] == ['shop']
    assert [a['id'] for a in client.get(APPS + '/mine', headers=boss).json()['apps']] == ['airlink-company', 'zos', 'shop', 'cafe', 'site']
    assert client.post('/api/zos/airlink/assets', headers=manager, files=upload).status_code == 201
    r = client.put(APPS + '/shop/items/manage', headers=manager, json={'items': [{'name': words('Tea')}]})
    assert r.status_code == 200, r.text
    assert [i['name']['en'] for i in client.get(APPS + '/shop/items').json()['items']] == ['Tea']
    assert client.put(APPS + '/cafe/items/manage', headers=manager, json={'items': []}).status_code == 403
    assert client.get(APPS + '/manage', headers=manager).status_code == 403
    assert client.get(APPS + '/shop/items/manage', headers=viewer).status_code == 403
    # Made a viewer, the account loses the app at once.
    client.put('/api/zos/staff/' + ids['shop-manager'], headers=boss, json={'role': 'viewer'})
    r = client.post('/api/zos/login', json={'username': 'shop-manager', 'password': 'second-pass-2'})
    assert client.get(APPS + '/shop/items/manage', headers={'Authorization': 'Bearer ' + r.json()['token']}).status_code == 403


def test_owner_chooses_managers_for_one_item(client, boss):
    client.put(APPS + '/manage', headers=boss, json=app_list({'id': 'shop', 'name': words('Shop'), 'mode': 'items'}))
    _, ali = office_account(client, boss, 'manager', 'item-ali')
    _, viewer = office_account(client, boss, 'viewer', 'item-viewer')
    ids = {s['username']: s['id'] for s in client.get('/api/zos/staff', headers=boss).json()['staff']}
    path = APPS + '/shop/items/manage'
    # Only manager accounts can be chosen for an item.
    bad = client.put(path, headers=boss, json={'items': [{'name': words('Tea'), 'managers': [ids['item-viewer']]}]})
    assert bad.status_code == 422
    saved = client.put(path, headers=boss, json={'items': [
        {'name': words('Tea'), 'managers': [ids['item-ali']]}, {'name': words('Cake')}], 'phone': '+964 750 1'})
    assert saved.status_code == 200, saved.text
    tea, cake = [i['id'] for i in saved.json()['items']]
    # Customers never see who manages an item.
    assert all('managers' not in i for i in client.get(APPS + '/shop/items').json()['items'])
    # Ali sees the app and only the tea, and edits only the tea.
    assert client.get(APPS + '/mine', headers=ali).json()['apps'][0]['scope'] == 'items'
    assert client.get(APPS + '/shop/manage', headers=ali).status_code == 403
    mine = client.get(path, headers=ali).json()
    assert mine['scope'] == 'items' and [i['id'] for i in mine['items']] == [tea]
    assert client.put(path, headers=ali, json={'items': [], 'version': mine['version']}).status_code == 403
    assert client.put(f'{path}/{cake}', headers=ali, json={'item': {'name': words('Mine')},
                                                          'version': mine['version']}).status_code == 403
    r = client.put(f'{path}/{tea}', headers=ali, json={'item': {'name': words('Green tea'), 'managers': []},
                                                       'version': mine['version']})
    assert r.status_code == 200, r.text
    assert [i['name']['en'] for i in r.json()['items']] == ['Green tea']
    everything = client.get(path, headers=boss).json()
    assert [i['name']['en'] for i in everything['items']] == ['Green tea', 'Cake']
    # Ali could not take himself off, and the app phone did not change.
    assert everything['items'][0]['managers'] == [ids['item-ali']] and everything['phone'] == '+964 750 1'
    assert client.put(f'{path}/{tea}', headers=ali, json={'item': {'name': words('x')},
                                                         'version': 0}).status_code == 409
    # Ali can upload pictures; the viewer cannot see the app.
    image = BytesIO(); Image.new('RGB', (8, 8)).save(image, format='PNG')
    upload = {'files': ('a.png', image.getvalue(), 'image/png')}
    assert client.post('/api/zos/airlink/assets', headers=ali, files=upload).status_code == 201
    assert client.get(APPS + '/mine', headers=viewer).json()['apps'] == []
    assert client.get(path, headers=viewer).status_code == 403
    # A manager of the whole app keeps the owner's choice when saving the list.
    _, bob = office_account(client, boss, 'manager', 'app-bob')
    ids = {s['username']: s['id'] for s in client.get('/api/zos/staff', headers=boss).json()['staff']}
    client.put(APPS + '/managers', headers=boss, json={'managers': {ids['app-bob']: ['shop']}})
    full = client.get(path, headers=bob).json()
    assert full['scope'] == 'app' and len(full['items']) == 2
    changed = [{**i, 'managers': [ids['app-bob']]} for i in full['items']]
    r = client.put(path, headers=bob, json={'items': changed, 'phone': '', 'whatsapp': '', 'version': full['version']})
    assert [i['managers'] for i in r.json()['items']] == [[ids['item-ali']], []]
    # The owner takes Ali off the tea: the app is gone from his list.
    items = client.get(path, headers=boss).json()
    items['items'][0]['managers'] = []
    client.put(path, headers=boss, json={k: items[k] for k in ('items', 'phone', 'whatsapp', 'version')})
    assert client.get(APPS + '/mine', headers=ali).json()['apps'] == []


def test_every_app_type_accepts_multiple_managers_with_scoped_editing(client, boss):
    catalog = client.put(APPS + '/manage', headers=boss, json=app_list(
        {'id': 'shop', 'name': words('Shop'), 'mode': 'items'},
        {'id': 'site', 'name': words('Website'), 'mode': 'link', 'link': 'https://example.com'},
        {'id': 'flights', 'name': words('Flights'), 'mode': 'flights'},
        {'id': 'later', 'name': words('Later'), 'mode': 'soon'},
        {'id': 'private', 'name': words('Private app'), 'mode': 'items'},
    )).json()
    ali_id, ali = office_account(client, boss, 'manager', 'all-app-ali', [])
    bob_id, bob = office_account(client, boss, 'manager', 'all-app-bob', [])
    _, viewer = office_account(client, boss, 'viewer', 'all-app-viewer')
    all_types = ['airlink-company', 'zos', 'shop', 'site', 'flights', 'later']
    grants = client.put(APPS + '/managers', headers=boss, json={
        'managers': {ali_id: all_types, bob_id: all_types},
    })
    assert grants.status_code == 200, grants.text
    for manager in [ali, bob]:
        mine = client.get(APPS + '/mine', headers=manager).json()['apps']
        assert [a['id'] for a in mine] == all_types
        assert all(a['scope'] == 'app' for a in mine)
        assert client.get('/api/zos/me', headers=manager).json()['kss_apps'] is True
        assert client.get('/api/zos/me', headers=manager).json()['permissions'] == []
    assert client.get(APPS + '/managers', headers=ali).status_code == 403
    assert client.get(APPS + '/private/manage', headers=ali).status_code == 403
    assert client.get(APPS + '/section-shop/manage', headers=ali).status_code == 404
    assert client.get(APPS + '/site/manage', headers=viewer).status_code == 403
    assert client.get(APPS + '/site/manage').status_code == 401

    def details(data, name):
        return {**{key: data['app'][key] for key in ['name', 'description', 'icon', 'color', 'link']},
                'name': words(name), 'version': data['version']}

    for app_id in all_types:
        path = APPS + '/' + app_id + '/manage'
        current = client.get(path, headers=ali).json()
        body = details(current, 'Updated ' + app_id)
        if app_id == 'site':
            body['link'] = 'https://example.com/updated'
        for field, value in [('mode', 'items'), ('parent', 'section-private'), ('hidden', True),
                             ('managers', [ali_id]), ('source_app', 'private')]:
            assert client.put(path, headers=ali, json={**body, field: value}).status_code == 422
        saved = client.put(path, headers=ali, json=body)
        assert saved.status_code == 200, saved.text
        assert saved.json()['app']['name']['en'] == 'Updated ' + app_id
        for key in ['id', 'mode', 'parent', 'hidden']:
            assert saved.json()['app'][key] == current['app'][key]
        assert client.put(path, headers=bob, json=body).status_code == 409
        if app_id != 'shop':
            assert client.put(APPS + '/' + app_id + '/items/manage', headers=ali,
                              json={'items': []}).status_code == 404
    after = client.get(APPS + '/manage', headers=boss).json()['apps']
    assert next(a for a in after if a['id'] == 'private') == next(a for a in catalog['apps'] if a['id'] == 'private')
    assert [a for a in after if a['mode'] == 'section'] == [a for a in catalog['apps'] if a['mode'] == 'section']
    current = client.get(APPS + '/site/manage', headers=ali).json()
    assert client.put(APPS + '/site/manage', headers=ali,
                      json={**details(current, 'Bad link'), 'link': 'javascript:alert(1)'}).status_code == 422
    assert client.put(APPS + '/private/manage', headers=ali,
                      json=details(current, 'Not mine')).status_code == 403

    # Removing an assignment takes effect on the next request, including an open editor.
    revoked = client.put(APPS + '/managers', headers=boss,
                         json={'managers': {bob_id: all_types}, 'version': grants.json()['version']})
    assert revoked.status_code == 200
    assert client.get(APPS + '/mine', headers=ali).json()['apps'] == []
    assert client.get(APPS + '/site/manage', headers=ali).status_code == 403
    assert client.put(APPS + '/site/manage', headers=ali,
                      json=details(current, 'Revoked')).status_code == 403
    assert client.get(APPS + '/site/manage', headers=bob).status_code == 200


def test_managers_create_apps_and_immediately_edit_their_own_content(client, boss):
    saved = client.put(APPS + '/manage', headers=boss, json=app_list(
        {'id': 'shop', 'name': words('Market'), 'mode': 'items'},
        {'id': 'secret-section', 'name': words('Hidden'), 'mode': 'section', 'hidden': True},
    )).json()
    manager_id, manager = office_account(client, boss, 'manager', 'creator', [])
    other_id, other = office_account(client, boss, 'manager', 'other-creator', [])
    _, viewer = office_account(client, boss, 'viewer', 'creator-viewer')
    grants = client.put(APPS + '/managers', headers=boss,
                        json={'managers': {other_id: ['shop']}}).json()
    mine = client.get(APPS + '/mine', headers=manager).json()
    assert mine['can_create'] is True and mine['apps'] == []
    assert {s['id'] for s in mine['sections']} == {'section-airlink-company', 'section-zos', 'section-shop'}
    assert client.get('/api/zos/me', headers=manager).json()['kss_apps'] is True
    assert client.get(APPS + '/mine', headers=viewer).json()['can_create'] is False
    assert client.get(APPS + '/mine', headers=viewer).json()['sections'] == []

    body = {'parent': 'section-shop', 'name': words('New market'), 'mode': 'items', 'icon': 'market'}
    assert client.post(APPS, json=body).status_code == 401
    assert client.post(APPS, headers=viewer, json=body).status_code == 403
    for extra in [{'parent': 'shop'}, {'parent': 'secret-section'}, {'parent': 'missing'},
                  {'id': 'airlink-company'}, {'mode': 'built-in'}, {'mode': 'section'},
                  {'managers': [other_id]}, {'hidden': True}, {'source_app': 'zos'},
                  {'name': words('')}, {'mode': 'link', 'link': 'javascript:alert(1)'}]:
        assert client.post(APPS, headers=manager, json={**body, **extra}).status_code == 422, extra
    created = client.post(APPS, headers=manager, json=body)
    assert created.status_code == 201, created.text
    app = created.json()['app']
    assert app['id'].startswith('app-') and app['parent'] == 'section-shop' and app['scope'] == 'app'
    after = client.get(APPS + '/managers', headers=boss).json()
    assert after == {'managers': {other_id: ['shop'], manager_id: [app['id']]}, 'version': grants['version'] + 1}
    mine = client.get(APPS + '/mine', headers=manager).json()['apps']
    assert [a['id'] for a in mine] == [app['id']]
    assert any(a['id'] == app['id'] for a in client.get(APPS).json()['apps'])
    path = APPS + '/' + app['id']
    current = client.get(path + '/manage', headers=manager).json()
    details = {key: current['app'][key] for key in ['name', 'description', 'icon', 'color', 'link']}
    edited = client.put(path + '/manage', headers=manager,
                        json={**details, 'name': words('My market'), 'version': current['version']})
    assert edited.status_code == 200
    assert client.get(path + '/manage', headers=other).status_code == 403
    assert client.get(APPS + '/shop/manage', headers=manager).status_code == 403
    assert client.put(path + '/items/manage', headers=manager,
                      json={'items': [{'name': words('Rice'), 'price_iqd': 1000}]}).status_code == 200
    assert client.get(path + '/items').json()['items'][0]['name']['en'] == 'Rice'
    assert client.put(APPS + '/manage', headers=manager, json=app_list()).status_code == 403
    original = {a['id']: a for a in saved['apps']}
    final = client.get(APPS + '/manage', headers=boss).json()['apps']
    assert all(a == original[a['id']] for a in final if a['id'] in original)
    # Other app content types can be created and are assigned the same way.
    for mode in ['link', 'flights', 'soon']:
        response = client.post(APPS, headers=manager, json={**body, 'mode': mode, 'link': 'https://example.com'})
        assert response.status_code == 201, response.text
        assert client.get(APPS + '/' + response.json()['app']['id'] + '/manage', headers=manager).status_code == 200


def test_manager_creation_rolls_back_if_assignment_conflicts(client, boss, monkeypatch):
    from fastapi import HTTPException
    from airlink import kss_apps
    client.put(APPS + '/manage', headers=boss, json=app_list({'id': 'shop', 'mode': 'items'}))
    _, manager = office_account(client, boss, 'manager', 'atomic-creator', [])
    before = client.get(APPS + '/manage', headers=boss).json()
    stage = kss_apps.stage_setting

    def conflict(db, key, previous, data):
        if key == kss_apps.KSS_MANAGERS_KEY:
            raise HTTPException(409, 'Concurrent assignment')
        return stage(db, key, previous, data)

    monkeypatch.setattr(kss_apps, 'stage_setting', conflict)
    response = client.post(APPS, headers=manager,
                           json={'name': words('Never published'), 'parent': 'section-shop'})
    assert response.status_code == 409
    assert client.get(APPS + '/manage', headers=boss).json() == before
    assert client.get(APPS + '/mine', headers=manager).json()['apps'] == []


def test_managers_add_and_edit_items_without_changing_other_assignments(client, boss):
    client.put(APPS + '/manage', headers=boss, json=app_list(
        {'id': 'shop', 'mode': 'items'}, {'id': 'other', 'mode': 'items'}))
    app_id, app_manager = office_account(client, boss, 'manager', 'whole-shop', [])
    item_id, item_manager = office_account(client, boss, 'manager', 'one-item', [])
    outsider_id, outsider = office_account(client, boss, 'manager', 'unassigned', [])
    _, viewer = office_account(client, boss, 'viewer', 'item-viewer')
    client.put(APPS + '/managers', headers=boss, json={'managers': {app_id: ['shop']}})
    path = APPS + '/shop/items/manage'
    before = client.put(path, headers=boss, json={'items': [
        {'name': words('Tea'), 'managers': [item_id]},
        {'name': words('Private cake'), 'managers': [outsider_id]},
    ], 'phone': '+9647500000', 'whatsapp': '+9647500001'}).json()
    tea, cake = before['items']
    body = {'item': {'name': words('Coffee'), 'price_iqd': 2000, 'managers': [outsider_id]}, 'version': before['version']}
    assert client.post(path, json=body).status_code == 401
    assert client.post(path, headers=viewer, json=body).status_code == 403
    assert client.post(APPS + '/other/items/manage', headers=app_manager, json=body).status_code == 403
    assert client.post(APPS + '/zos/items/manage', headers=app_manager, json=body).status_code == 404
    assert client.post(path, headers=item_manager, json={**body, 'item': {**body['item'], 'id': cake['id']}}).status_code == 422
    added = client.post(path, headers=item_manager, json=body)
    assert added.status_code == 201, added.text
    mine = added.json()
    coffee = next(i for i in mine['items'] if i['name']['en'] == 'Coffee')
    assert coffee['managers'] == [item_id] and coffee['price_iqd'] == 2000
    assert {i['id'] for i in mine['items']} == {tea['id'], coffee['id']}
    assert client.post(path, headers=app_manager, json=body).status_code == 409
    assert client.put(path + '/' + cake['id'], headers=item_manager,
                      json={'item': {'name': words('Not mine')}, 'version': mine['version']}).status_code == 403
    edited = client.put(path + '/' + coffee['id'], headers=item_manager,
                        json={'item': {**coffee, 'name': words('Iced coffee'), 'price_iqd': 3000,
                                       'managers': [app_id]}, 'version': mine['version']}).json()
    assert next(i for i in edited['items'] if i['id'] == coffee['id'])['managers'] == [item_id]
    # Whole-app managers add and edit items through the same individual endpoints.
    created = client.post(path, headers=app_manager, json={
        'item': {'name': words('Water'), 'managers': [outsider_id]}, 'version': edited['version']})
    assert created.status_code == 201
    water = next(i for i in created.json()['items'] if i['name']['en'] == 'Water')
    assert water['managers'] == []
    assert client.put(path + '/' + water['id'], headers=app_manager,
                      json={'item': {**water, 'name': words('Cold water')}, 'version': created.json()['version']}).status_code == 200
    all_items = client.get(path, headers=boss).json()
    assert all_items['items'][:2] == before['items']
    assert all_items['phone'] == before['phone'] and all_items['whatsapp'] == before['whatsapp']
    assert next(i for i in client.get(APPS + '/shop/items').json()['items'] if i['id'] == coffee['id'])['price_iqd'] == 3000
    # Revoking the app assignment also revokes access to items that manager created.
    grants = client.get(APPS + '/managers', headers=boss).json()
    client.put(APPS + '/managers', headers=boss, json={'managers': {}, 'version': grants['version']})
    assert client.post(path, headers=app_manager, json={**body, 'version': all_items['version']}).status_code == 403
    assert client.put(path + '/' + water['id'], headers=app_manager,
                      json={'item': water, 'version': all_items['version']}).status_code == 403


def test_apps_inside_an_app(client, boss):
    food = {'id': 'restaurants', 'name': words('Restaurants'), 'mode': 'items'}
    pizza = {'id': 'pizza', 'name': words('Pizza House'), 'mode': 'items', 'parent': 'restaurants'}
    menu = {'id': 'menu', 'name': words('Menu'), 'mode': 'link', 'link': 'https://example.com', 'parent': 'restaurants'}
    bad = [
        [food, {**pizza, 'parent': 'ghost'}],
        [food, {**pizza, 'parent': 'pizza'}],
        [food, pizza, {'id': 'slice', 'name': words('Slice'), 'mode': 'items', 'parent': 'pizza'}],  # one level
        [{**food, 'mode': 'soon'}, pizza],                                    # only inside an item app
        [food, {**pizza, 'mode': 'flights'}],
        [food, {**pizza, 'parent': 'zos'}],
    ]
    for apps in bad:
        assert client.put(APPS + '/manage', headers=boss, json=app_list(*apps)).status_code == 422, apps
    r = client.put(APPS + '/manage', headers=boss, json=app_list(food, pizza, menu))
    assert r.status_code == 200, r.text
    assert [a['parent'] for a in r.json()['apps']][-2:] == ['section-restaurants', 'section-restaurants']
    # The inside app has its own items, and orders work for it like any item app.
    saved = client.put(APPS + '/pizza/items/manage', headers=boss, json={'items': [
        {'name': words('Margherita'), 'price_iqd': 7000}], 'version': 0})
    assert saved.status_code == 200, saved.text
    assert client.get(APPS + '/pizza/items').json()['items'][0]['name']['en'] == 'Margherita'
    # The owner gives the restaurant to its manager, who sees only it.
    _, karwan = office_account(client, boss, 'manager', 'pizza-karwan')
    ids = {u['username']: u['id'] for u in client.get('/api/zos/staff', headers=boss).json()['staff']}
    given = client.put(APPS + '/managers', headers=boss, json={'managers': {ids['pizza-karwan']: ['pizza']}})
    assert given.status_code == 200, given.text
    assert [a['id'] for a in client.get(APPS + '/mine', headers=karwan).json()['apps']] == ['pizza']
    # Hiding the parent hides what is inside it.
    hidden = client.put(APPS + '/manage', headers=boss, json={
        **app_list({**food, 'hidden': True}, pizza, menu), 'version': 1})
    assert hidden.status_code == 200
    assert [a['id'] for a in client.get(APPS).json()['apps'] if a['mode'] != 'section'] == ['airlink-company', 'zos']


def test_sections_keep_app_items_permissions_and_existing_links(client, boss):
    saved = client.put(APPS + '/manage', headers=boss, json=app_list(
        {'id': 'market', 'name': words('Market'), 'mode': 'items'})).json()
    rows = saved['apps']
    sections = [a for a in rows if a['mode'] == 'section']
    assert len(sections) == 3
    assert {a['id'] for a in rows if a['mode'] != 'section'} == {'airlink-company', 'zos', 'market'}
    assert all(not a['parent'] for a in sections)
    assert next(a for a in rows if a['id'] == 'market')['parent'] == 'section-market'
    item = client.put(APPS + '/market/items/manage', headers=boss, json={
        'items': [{'name': words('Rice'), 'price_iqd': 5000}]}).json()['items'][0]
    # Move an app between sections without changing its ID or its items.
    changed = [{**a, 'parent': 'section-zos'} if a['id'] == 'market' else a for a in rows]
    response = client.put(APPS + '/manage', headers=boss, json={'apps': changed, 'version': saved['version']})
    assert response.status_code == 200, response.text
    assert client.get(APPS + '/market/items').json()['items'][0]['id'] == item['id']
    # Section nesting and assigning items to a section are rejected.
    bad = [{**a, 'parent': 'section-zos'} if a['id'] == 'section-market' else a for a in changed]
    assert client.put(APPS + '/manage', headers=boss, json={'apps': bad, 'version': 2}).status_code == 422
    assert client.put(APPS + '/section-market/items/manage', headers=boss, json={'items': []}).status_code == 404
    assert client.get(APPS + '/section-market/items/manage', headers=boss).status_code == 404
    assert client.get(APPS + '/section-market/items').status_code == 404
    hidden = [{**a, 'hidden': True} if a['id'] == 'section-zos' else a for a in changed]
    assert client.put(APPS + '/manage', headers=boss, json={'apps': hidden, 'version': 2}).status_code == 200
    public_ids = {a['id'] for a in client.get(APPS).json()['apps']}
    assert 'market' not in public_ids and 'zos' not in public_ids


def test_section_conversion_is_idempotent_and_handles_id_collisions():
    from airlink.kss_apps import section_catalog
    old = [{'id': 'shop', 'mode': 'items'}, {'id': 'section-shop', 'mode': 'items'}]
    new = section_catalog(old)
    assert len({a['id'] for a in new}) == len(new)
    assert section_catalog(new) == new
    assert {a['id'] for a in new if a['mode'] == 'items'} == {'shop', 'section-shop'}


def test_app_details_move_legacy_item_information_without_data_loss(client, boss):
    import json
    from airlink.db import SessionLocal
    from airlink.models import ZosSetting
    client.put(APPS + '/manage', headers=boss, json=app_list(
        {'id': 'shop', 'name': words('Shop'), 'mode': 'items'}))
    rows = [
        {'name': words('First'), 'text': words('Opening hours 9–5'), 'price_iqd': 3000,
         'address': words('Main street'), 'lat': 37.14, 'lng': 42.68, 'whatsapp': '+9647501111111'},
        {'name': words('Second'), 'text': words('Delivery available'), 'price_iqd': 4000,
         'address': words('Main street'), 'lat': 37.14, 'lng': 42.68, 'whatsapp': '+9647502222222'},
        {'name': words('Private stock'), 'text': words('Private notes'), 'available': False},
    ]
    original = client.put(APPS + '/shop/items/manage', headers=boss,
                          json={'items': rows, 'phone': '+9647503333333'}).json()
    with SessionLocal() as db:
        before = db.get(ZosSetting, 'kss_apps').value
    page = client.get(APPS + '/shop/items').json()
    app = page['app']
    assert app['phone'] == '+9647503333333'
    assert app['whatsapp'] == ''  # Different contacts are retained, not arbitrarily selected.
    assert app['address'] == words('Main street') and app['lat'] == 37.14
    for value in ['First', 'Second', 'Opening hours 9–5', 'Delivery available', '+9647501111111', '+9647502222222']:
        assert value in app['details']['en']
    assert 'Private' not in app['details']['en']
    with SessionLocal() as db:
        assert db.get(ZosSetting, 'kss_apps').value == before  # Reading never mutates.
    current = client.get(APPS + '/manage', headers=boss).json()
    assert client.put(APPS + '/manage', headers=boss, json=current).status_code == 200
    assert client.get(APPS + '/shop/items/manage', headers=boss).json()['items'] == original['items']
    # Clearing imported details is intentional and cannot re-import them next visit.
    current = client.get(APPS + '/shop/manage', headers=boss).json()
    updated = {k: current['app'][k] for k in ('name', 'description', 'icon', 'color', 'link')}
    updated.update(details=words(''), phone='', address=words(''), lat=None, lng=None, version=current['version'])
    assert client.put(APPS + '/shop/manage', headers=boss, json=updated).status_code == 200
    shown = client.get(APPS + '/shop/items').json()['app']
    assert shown['details'] == words('') and shown['phone'] == '' and shown['lat'] is None


def test_app_managers_edit_shared_business_details_with_validation(client, boss):
    client.put(APPS + '/manage', headers=boss, json=app_list(
        {'id': 'shop', 'name': words('Shop'), 'mode': 'items'}))
    mid, manager = office_account(client, boss, 'manager', 'details-manager')
    _, other = office_account(client, boss, 'manager', 'details-other')
    client.put(APPS + '/managers', headers=boss, json={'managers': {mid: ['shop']}})
    current = client.get(APPS + '/shop/manage', headers=manager).json()
    data = {'name': words('Shop'), 'description': words('Business'), 'details': words('Shared information'),
            'phone': '+9647503333333', 'whatsapp': '+9647504444444', 'address': words('Bazaar'),
            'lat': 37.14, 'lng': 42.68, 'offer_text': words('Free delivery'),
            'offer_ends': '2099-01-31T23:59:59Z', 'version': current['version']}
    for invalid in [{'phone': 'invalid'}, {'lat': 91}, {'lng': None}, {'address': {'en': 'Missing translations'}},
                    {'offer_ends': '2099-01-31T23:59:59'}, {'offer_text': words('')}]:
        assert client.put(APPS + '/shop/manage', headers=manager, json={**data, **invalid}).status_code == 422
    assert client.put(APPS + '/shop/manage', headers=other, json=data).status_code == 403
    saved = client.put(APPS + '/shop/manage', headers=manager, json=data)
    assert saved.status_code == 200, saved.text
    page = client.get(APPS + '/shop/items').json()
    assert page['app']['details'] == data['details'] and page['app']['offer_text'] == data['offer_text']
    assert page['phone'] == data['phone'] and page['whatsapp'] == data['whatsapp']
    assert client.put(APPS + '/shop/manage', headers=manager, json=data).status_code == 409
    # Dates expire the app's promotion automatically.
    data.update(version=saved.json()['version'], offer_ends='2020-01-01T00:00:00Z')
    assert client.put(APPS + '/shop/manage', headers=manager, json=data).status_code == 200
    assert 'offer_text' not in client.get(APPS + '/shop/items').json()['app']


def test_photo_price_only_items_keep_legacy_metadata_and_scoped_access(client, boss):
    client.put(APPS + '/manage', headers=boss, json=app_list(
        {'id': 'shop', 'name': words('Shop'), 'mode': 'items'}))
    mid, manager = office_account(client, boss, 'manager', 'photo-manager')
    image = picture(client, boss)
    old = {'name': words('Original'), 'text': words('Keep this'), 'price_iqd': 4000,
           'offer_price_iqd': 3000, 'offer_ends': '2099-01-31T23:59:59Z', 'managers': [mid]}
    saved = client.put(APPS + '/shop/items/manage', headers=boss, json={'items': [old]}).json()
    item = saved['items'][0]
    path = APPS + '/shop/items/manage/' + item['id']
    changed = client.put(path, headers=manager, json={'item': {'images': [image]}, 'version': 1})
    assert changed.status_code == 200, changed.text
    entry = changed.json()['items'][0]
    for key in old:
        assert entry[key] == item[key]
    assert entry['image'] == image
    changed = client.put(path, headers=manager, json={'item': {'price_iqd': 4000}, 'version': 2})
    assert changed.status_code == 200
    entry = changed.json()['items'][0]
    assert entry['price_iqd'] == 4000 and entry['offer_price_iqd'] is None
    assert entry['text'] == old['text'] and entry['managers'] == [mid] and entry['image'] == image
    made = client.post(APPS + '/shop/items/manage', headers=manager,
                       json={'item': {'price_iqd': 1500, 'images': [image]}, 'version': 3})
    assert made.status_code == 201, made.text
    new = made.json()['items'][-1]
    assert new['name'] == words('') and new['managers'] == [mid]
    assert client.get(APPS + '/shop/manage', headers=manager).status_code == 403
    shown = client.get(APPS + '/shop/items').json()['items'][-1]
    assert shown['name']['en'].startswith('Shop · ') and shown['image'] == image
