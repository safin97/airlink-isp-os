from datetime import datetime, timedelta, timezone

from test_kss_ads import words
from test_kss_apps import APPS, app_list
from test_zos import boss, customer, office_account

ORDERS = '/api/zos/kss/orders'


def shop(client, boss):
    """A shop app: tea for Ali to run, cake on offer and a gift with no price for the app's people."""
    client.put(APPS + '/manage', headers=boss, json=app_list(
        {'id': 'shop', 'name': words('Shop'), 'mode': 'items'},
        {'id': 'cafe', 'name': words('Cafe'), 'mode': 'items'}))
    _, ali = office_account(client, boss, 'manager', 'item-ali')
    _, bob = office_account(client, boss, 'manager', 'app-bob')
    _, other = office_account(client, boss, 'manager', 'cafe-cara')
    ids = {s['username']: s['id'] for s in client.get('/api/zos/staff', headers=boss).json()['staff']}
    client.put(APPS + '/managers', headers=boss, json={'managers': {ids['app-bob']: ['shop'],
                                                                    ids['cafe-cara']: ['cafe']}})
    soon = (datetime.now(timezone.utc) + timedelta(days=3)).isoformat()
    saved = client.put(APPS + '/shop/items/manage', headers=boss, json={'items': [
        {'name': words('Tea'), 'price_iqd': 1500, 'managers': [ids['item-ali']]},
        {'name': words('Cake'), 'price_iqd': 5000, 'offer_price_iqd': 4000, 'offer_ends': soon},
        {'name': words('Gift')},
        {'name': words('Old'), 'price_iqd': 100, 'available': False}]})
    assert saved.status_code == 200, saved.text
    tea, cake, gift, old = [i['id'] for i in saved.json()['items']]
    return {'ali': ali, 'bob': bob, 'cara': other, 'tea': tea, 'cake': cake, 'gift': gift, 'old': old}


def test_a_basket_goes_to_the_people_of_its_items(client, boss):
    s = shop(client, boss)
    me = customer(client)
    body = {'app_id': 'shop', 'note': 'Before 5 pm', 'address': 'Duhok, near the bazaar',
            'lines': [{'item_id': s['tea'], 'quantity': 2}, {'item_id': s['cake'], 'quantity': 1},
                      {'item_id': s['tea'], 'quantity': 1}]}
    assert client.post(ORDERS, json=body).status_code == 401
    r = client.post(ORDERS, headers=me, json=body)
    assert r.status_code == 201, r.text
    orders = r.json()['orders']
    # Tea goes to Ali; the cake to the app's people. Prices come from the server, with the offer.
    by_item = {o['lines'][0]['item_id']: o for o in orders}
    assert by_item[s['tea']]['lines'][0]['quantity'] == 3 and by_item[s['tea']]['total_iqd'] == 4500
    assert by_item[s['cake']]['total_iqd'] == 4000 and by_item[s['cake']]['status'] == 'new'
    assert by_item[s['cake']]['contact'] == {'name': 'Ali', 'phone': '07701230000',
                                             'address': 'Duhok, near the bazaar'}

    def listed(headers):
        return {o['lines'][0]['item_id'] for o in client.get(ORDERS + '/manage', headers=headers).json()['orders']}
    assert listed(s['ali']) == {s['tea']}
    assert listed(s['bob']) == {s['tea'], s['cake']}
    assert listed(boss) == {s['tea'], s['cake']}
    assert listed(s['cara']) == set()
    tea_order, cake_order = by_item[s['tea']]['id'], by_item[s['cake']]['id']
    assert client.get(f'{ORDERS}/manage/{cake_order}', headers=s['ali']).status_code == 404
    assert client.post(f'{ORDERS}/manage/{cake_order}/accept', headers=s['cara'], json={}).status_code == 404
    other = customer(client, phone='07701239999')
    assert client.get(f'{ORDERS}/mine/{tea_order}', headers=other).status_code == 404


def test_accept_talk_and_finish(client, boss):
    s = shop(client, boss)
    me = customer(client)
    order = client.post(ORDERS, headers=me, json={'app_id': 'shop', 'lines': [
        {'item_id': s['tea'], 'quantity': 1}]}).json()['orders'][0]
    mine, office = f"{ORDERS}/mine/{order['id']}", f"{ORDERS}/manage/{order['id']}"
    assert client.get(ORDERS + '/manage', headers=s['ali']).json()['waiting'] == 1
    r = client.post(office + '/accept', headers=s['ali'], json={'note': 'Ready in 20 minutes.'})
    assert r.json()['status'] == 'accepted' and r.json()['messages'][0]['from'] == 'office'
    # The customer has one unread message, then reads it.
    assert client.get(ORDERS + '/mine', headers=me).json()['orders'][0]['unread'] == 1
    seen = client.get(mine, headers=me).json()
    assert seen['messages'][0]['text'] == 'Ready in 20 minutes.'
    assert client.get(ORDERS + '/mine', headers=me).json()['orders'][0]['unread'] == 0
    assert client.post(mine + '/messages', headers=me, json={'text': '   '}).status_code == 422
    r = client.post(mine + '/messages', headers=me, json={'text': 'Can I pick it up at 6?'})
    assert [m['from'] for m in r.json()['messages']] == ['office', 'customer']
    assert client.get(ORDERS + '/manage', headers=s['ali']).json()['orders'][0]['unread'] == 1
    chat = client.get(office, headers=s['bob']).json()
    assert chat['messages'][-1]['text'] == 'Can I pick it up at 6?' and chat['unread'] == 0
    client.post(office + '/messages', headers=s['bob'], json={'text': 'Yes.'})
    assert client.post(mine + '/cancel', headers=me).status_code == 409  # already accepted
    assert client.post(office + '/done', headers=s['ali'], json={}).json()['status'] == 'done'
    assert client.post(office + '/accept', headers=s['ali'], json={}).status_code == 409


def test_order_rules(client, boss):
    s = shop(client, boss)
    me = customer(client)

    def order(*lines, app='shop'):
        return client.post(ORDERS, headers=me, json={'app_id': app, 'lines': [
            {'item_id': i, 'quantity': q} for i, q in lines]})
    assert order((s['old'], 1)).status_code == 409          # not sold now
    assert order(('ghost', 1)).status_code == 409
    assert order((s['tea'], 0)).status_code == 422
    assert order((s['tea'], 100)).status_code == 422
    assert order((s['tea'], 1), app='flights').status_code == 404
    assert client.post(ORDERS, headers=me, json={'app_id': 'shop', 'lines': []}).status_code == 422
    # An item without a price makes an order without a total.
    gift = order((s['gift'], 1)).json()['orders'][0]
    assert gift['total_iqd'] is None and gift['lines'][0]['price_iqd'] is None
    # The customer cancels an order not answered yet; then nobody can write on it.
    r = client.post(f"{ORDERS}/mine/{gift['id']}/cancel", headers=me)
    assert r.json()['status'] == 'cancelled'
    assert client.post(f"{ORDERS}/mine/{gift['id']}/messages", headers=me, json={'text': 'hi'}).status_code == 409
    assert client.post(f"{ORDERS}/manage/{gift['id']}/accept", headers=boss, json={}).status_code == 409
    # The office refuses with a reason.
    tea = order((s['tea'], 1)).json()['orders'][0]
    refused = client.post(f"{ORDERS}/manage/{tea['id']}/refuse", headers=boss, json={'note': 'No tea today.'})
    assert refused.json()['status'] == 'refused' and refused.json()['messages'][0]['text'] == 'No tea today.'
    for _ in range(10):
        assert order((s['cake'], 1)).status_code == 201
    assert order((s['cake'], 1)).status_code == 429          # 10 waiting already


def test_photo_price_item_orders_keep_image_price_and_app_identity(client, boss):
    from test_kss_ads import picture
    client.put(APPS + '/manage', headers=boss, json=app_list(
        {'id': 'shop', 'name': words('Photo shop'), 'mode': 'items'}))
    image = picture(client, boss)
    made = client.post(APPS + '/shop/items/manage', headers=boss,
                       json={'item': {'images': [image], 'price_iqd': 1200}})
    assert made.status_code == 201, made.text
    item = made.json()['items'][0]
    me = customer(client)
    order = client.post(ORDERS, headers=me, json={'app_id': 'shop', 'lines': [
        {'item_id': item['id'], 'quantity': 2}]})
    assert order.status_code == 201, order.text
    saved = order.json()['orders'][0]
    assert saved['total_iqd'] == 2400
    assert saved['lines'][0]['image'] == image
    assert saved['lines'][0]['name']['en'].startswith('Photo shop · ')
