from datetime import datetime, timedelta, timezone

from airlink import kss_orders
from test_kss_orders import ORDERS, shop
from test_zos import boss, customer, office_account, ready_driver


def order_setup(client, boss):
    people = shop(client, boss)
    me = customer(client)
    made = client.post(ORDERS, headers=me, json={
        'app_id': 'shop', 'lines': [{'item_id': people['cake'], 'quantity': 1}],
    }).json()['orders'][0]
    return people, me, f"{ORDERS}/manage/{made['id']}", f"{ORDERS}/mine/{made['id']}"


def test_accept_with_time_then_update_counts_from_server_time_and_requires_done(client, boss, monkeypatch):
    people, me, office, mine = order_setup(client, boss)
    at = datetime(2027, 1, 1, 12, tzinfo=timezone.utc)
    monkeypatch.setattr(kss_orders, 'now', lambda: at)
    accepted = client.post(office + '/accept', headers=people['bob'], json={
        'preparation_minutes': 30, 'note': 'Preparing your order.',
    })
    assert accepted.status_code == 200, accepted.text
    ready = (at + timedelta(minutes=30)).isoformat()
    assert accepted.json()['preparation'] == {'minutes': 30, 'ready_at': ready}
    assert accepted.json()['messages'][0]['text'] == 'Preparing your order.'
    at += timedelta(minutes=10)
    seen = client.get(mine, headers=me).json()
    assert seen['server_time'] == at.isoformat()
    assert (datetime.fromisoformat(seen['preparation']['ready_at']) - at).total_seconds() == 1200
    assert client.get(ORDERS + '/mine', headers=me).json()['orders'][0]['preparation'] == seen['preparation']
    changed = client.post(office + '/preparation', headers=people['bob'], json={
        'preparation_minutes': 45, 'expected_ready_at': ready,
    })
    assert changed.status_code == 200, changed.text
    assert changed.json()['preparation']['ready_at'] == (at + timedelta(minutes=45)).isoformat()
    # A stale manager must not overwrite a newer estimate.
    assert client.post(office + '/preparation', headers=boss, json={
        'preparation_minutes': 15, 'expected_ready_at': ready,
    }).status_code == 409
    at += timedelta(hours=2)
    assert client.get(mine, headers=me).json()['status'] == 'accepted'
    assert client.post(office + '/done', headers=people['bob'], json={}).json()['status'] == 'done'
    assert client.get(mine, headers=me).json()['status'] == 'done'
    assert client.post(office + '/preparation', headers=people['bob'], json={
        'preparation_minutes': 30, 'expected_ready_at': changed.json()['preparation']['ready_at'],
    }).status_code == 409


def test_only_order_managers_can_set_time_and_inputs_are_bounded(client, boss):
    people, me, office, mine = order_setup(client, boss)
    _, viewer = office_account(client, boss, 'viewer', 'prep-viewer')
    body = {'preparation_minutes': 30}
    assert client.post(office + '/preparation', json=body).status_code == 401
    for headers in (people['cara'], people['ali'], viewer):
        assert client.post(office + '/preparation', headers=headers, json=body).status_code == 404
    assert client.post(office + '/preparation', headers=me, json=body).status_code in (401, 403)
    assert client.post(office + '/preparation', headers=people['bob'], json=body).status_code == 409
    for value in (0, -1, 1441, 2.5, True, '30'):
        assert client.post(office + '/accept', headers=people['bob'], json={
            'preparation_minutes': value,
        }).status_code == 422
    # Existing acceptance requests without a timer still work.
    assert client.post(office + '/accept', headers=people['bob'], json={}).json()['preparation'] is None
    for value in (None, 0, -1, 1441, 2.5, True, '30'):
        assert client.post(office + '/preparation', headers=people['bob'], json={
            'preparation_minutes': value,
        }).status_code == 422
    assert client.post(office + '/preparation', headers=people['bob'], json={
        **body, 'expected_ready_at': '2027-01-01T12:00:00',
    }).status_code == 422
    accepted = client.post(office + '/preparation', headers=people['bob'], json=body)
    assert accepted.status_code == 200
    assert client.get(mine, headers=me).json()['preparation'] == accepted.json()['preparation']


def test_preparation_and_courier_updates_preserve_each_other_and_contact(client, boss):
    people, me, office, mine = order_setup(client, boss)
    accepted = client.post(office + '/accept', headers=boss, json={'preparation_minutes': 30}).json()
    driver_id, _ = ready_driver(client, boss)
    assigned = client.post(office + '/courier', headers=boss, json={'driver_id': driver_id, 'estimated_minutes': 20})
    assert assigned.status_code == 200, assigned.text
    assert assigned.json()['preparation'] == accepted['preparation']
    updated = client.post(office + '/preparation', headers=people['bob'], json={
        'preparation_minutes': 15, 'expected_ready_at': accepted['preparation']['ready_at'],
    })
    assert updated.status_code == 200
    assert updated.json()['contact']['driver_id'] == driver_id
    assert updated.json()['contact']['estimated_minutes'] == 20
    assert updated.json()['contact']['phone'] == accepted['contact']['phone']
    assert updated.json()['total_iqd'] == accepted['total_iqd']
    assert updated.json()['lines'] == accepted['lines']


def test_cancelled_and_refused_orders_cannot_get_a_preparation_time(client, boss):
    people, me, office, mine = order_setup(client, boss)
    assert client.post(mine + '/cancel', headers=me).status_code == 200
    assert client.post(office + '/preparation', headers=boss, json={'preparation_minutes': 30}).status_code == 409
    made = client.post(ORDERS, headers=me, json={
        'app_id': 'shop', 'lines': [{'item_id': people['tea'], 'quantity': 1}],
    }).json()['orders'][0]
    path = f"{ORDERS}/manage/{made['id']}"
    # Item-assigned managers retain their existing order access as well.
    accepted = client.post(path + '/accept', headers=people['ali'], json={'preparation_minutes': 15})
    assert accepted.status_code == 200
    assert client.post(path + '/refuse', headers=people['ali'], json={}).status_code == 200
    assert client.post(path + '/preparation', headers=people['ali'], json={
        'preparation_minutes': 30, 'expected_ready_at': accepted.json()['preparation']['ready_at'],
    }).status_code == 409
