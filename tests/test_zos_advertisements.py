import copy
from datetime import timedelta
from io import BytesIO
from PIL import Image
from airlink import zos_advertisements as ads
from airlink.airlink_offer_seed import DEFAULT_OFFER
from airlink.models import now
from test_zos import boss, office_account


def payload(**extra):
    return {**copy.deepcopy(DEFAULT_OFFER), 'enabled': True, 'claims_verified': True,
            'verification_note': 'Owner verified stock, terms and price', **extra}


def test_public_read_owner_only_management_and_no_staff_cookie_access(client, boss, owner):
    path = '/api/zos/airlink/advertisements'
    assert client.get(path).status_code == 401
    assert client.post(path, headers=owner, json=payload()).status_code == 401
    _, manager = office_account(client, boss, 'manager', 'offer-manager')
    assert client.post(path, headers=manager, json=payload()).status_code == 403
    response = client.post(path, headers=boss, json=payload())
    assert response.status_code == 201, response.text
    result = client.get('/api/zos/airlink/offers')
    assert result.status_code == 200 and result.headers['cache-control'] == 'no-store'
    data = result.json()
    assert len(data['offers']) == 1 and data['offers'][0]['price_iqd'] == 65000
    assert 'verification_note' not in data['offers'][0]
    assert data['contacts']['whatsapp'] == 'https://wa.me/9647501033002'


def test_edit_disable_delete_and_conflict_protection(client, boss):
    path = '/api/zos/airlink/advertisements'
    row = client.post(path, headers=boss, json=payload()).json()
    endpoint = path + '/' + row['id']
    updated = client.put(endpoint, headers=boss, json=payload(price_iqd=70000, version=row['version']))
    assert updated.status_code == 200
    assert client.get('/api/zos/airlink/offers').json()['offers'][0]['price_iqd'] == 70000
    assert client.put(endpoint, headers=boss, json=payload(version=row['version'])).status_code == 409
    assert client.delete(endpoint + '?version=1', headers=boss).status_code == 409
    disabled = client.put(endpoint, headers=boss, json=payload(enabled=False, version=2))
    assert disabled.status_code == 200
    assert client.get('/api/zos/airlink/offers').json()['offers'] == []
    assert client.delete(endpoint + '?version=3', headers=boss).status_code == 204
    assert client.get(path, headers=boss).json()['offers'] == []


def test_publication_requires_verified_claims_and_complete_locales(client, boss):
    path = '/api/zos/airlink/advertisements'
    for data in [payload(claims_verified=False), payload(verification_note=''),
                 payload(title={'en': 'Test', 'ku': '', 'ar': '', 'ckb': ''}),
                 payload(starts_at='2026-12-01T10:00:00')]:
        assert client.post(path, headers=boss, json=data).status_code == 422
    assert client.post(path, headers=boss, json=payload(enabled=False, claims_verified=False, verification_note='')).status_code == 201
    assert client.get('/api/zos/airlink/offers').json()['offers'] == []


def test_scheduled_start_and_expiry_are_server_enforced(client, boss, monkeypatch):
    instant = now()
    monkeypatch.setattr(ads, 'now', lambda: instant)
    start, end = instant + timedelta(minutes=5), instant + timedelta(hours=1)
    result = client.post('/api/zos/airlink/advertisements', headers=boss,
        json=payload(starts_at=start.isoformat(), expires_at=end.isoformat()))
    assert result.status_code == 201
    assert client.get('/api/zos/airlink/offers').json()['offers'] == []
    monkeypatch.setattr(ads, 'now', lambda: start)
    assert len(client.get('/api/zos/airlink/offers').json()['offers']) == 1
    monkeypatch.setattr(ads, 'now', lambda: end)
    assert client.get('/api/zos/airlink/offers').json()['offers'] == []


def test_image_upload_validates_decodes_and_serves_public_photography(client, boss):
    data = BytesIO(); Image.new('RGBA', (30, 20), (10, 20, 200, 80)).save(data, format='PNG')
    path = '/api/zos/airlink/assets'
    assert client.post(path, files={'files': ('x.png', data.getvalue(), 'image/png')}).status_code == 401
    assert client.post(path, headers=boss, files={'files': ('x.svg', b'<svg><script>alert(1)</script></svg>', 'image/svg+xml')}).status_code == 422
    result = client.post(path, headers=boss, files={'files': ('x.png', data.getvalue(), 'image/png')})
    assert result.status_code == 201
    image = client.get(result.json()['image'])
    assert image.headers['content-type'] == 'image/webp'
    assert Image.open(BytesIO(image.content)).size == (30, 20)
    body = payload(); body['items'][0]['image'] = result.json()['image']
    assert client.post('/api/zos/airlink/advertisements', headers=boss, json=body).status_code == 201
    body['items'][0]['image'] = 'https://untrusted.example/tracker.png'
    assert client.post('/api/zos/airlink/advertisements', headers=boss, json=body).status_code == 422


def package(**extra):
    blank = {'en': '', 'ku': '', 'ckb': '', 'ar': ''}
    return {'name': {'en': 'Pro', 'ku': 'Pro', 'ckb': 'Pro', 'ar': 'Pro'}, 'description': blank,
            'benefits': [], 'price_iqd': 32000, 'color': 'orange', 'icon': 'wifi', 'featured': True,
            'badge': {'en': 'Featured', 'ku': 'تایبەت', 'ckb': 'تایبەت', 'ar': 'مميّزة'},
            'enabled': True, 'sort': 2, **extra}


def test_seeded_packages_are_the_owner_prices_without_speeds(client):
    from airlink.airlink_offer_seed import seed_packages
    from airlink.db import SessionLocal
    with SessionLocal() as db:
        assert seed_packages(db) is True
        assert seed_packages(db) is False
    data = client.get('/api/zos/airlink/offers').json()
    cards = [(p['name']['en'], p['price_iqd'], p['color'], p['featured']) for p in data['packages']]
    assert cards == [('Basic', 20000, 'blue', False), ('Plus', 25000, 'green', False), ('Pro', 32000, 'orange', True),
                     ('Ultra', 40000, 'purple', False), ('Max', 50000, 'navy', False)]
    assert 'mbps' not in str(data['packages']).lower() and all(p['benefits'] == [] for p in data['packages'])
    assert 'enabled' not in data['packages'][0]


def test_owner_manages_packages_and_customers_see_changes(client, boss):
    path = '/api/zos/airlink/packages'
    assert client.get(path).status_code == 401
    _, manager = office_account(client, boss, 'manager', 'package-manager')
    assert client.post(path, headers=manager, json=package()).status_code == 403
    made = client.post(path, headers=boss, json=package())
    assert made.status_code == 201, made.text
    row = made.json()
    benefit = {'en': 'Free router setup', 'ku': '', 'ckb': '', 'ar': ''}
    edited = client.put(f"{path}/{row['id']}", headers=boss,
                        json=package(price_iqd=33000, benefits=[benefit], version=row['version']))
    assert edited.status_code == 200 and edited.json()['version'] == 2
    assert client.put(f"{path}/{row['id']}", headers=boss, json=package(version=1)).status_code == 409
    public = client.get('/api/zos/airlink/offers').json()['packages']
    assert public[0]['price_iqd'] == 33000 and public[0]['benefits'] == [benefit]
    client.put(f"{path}/{row['id']}", headers=boss, json=package(enabled=False, version=2))
    assert client.get('/api/zos/airlink/offers').json()['packages'] == []
    assert client.put(f"{path}/{row['id']}", headers=boss,
                      json=package(badge={'en': '', 'ku': '', 'ckb': '', 'ar': ''}, version=3)).status_code == 422
    assert client.post(path, headers=boss, json=package(color='pink')).status_code == 422
    assert client.delete(f"{path}/{row['id']}?version=1", headers=boss).status_code == 409
    assert client.delete(f"{path}/{row['id']}?version=3", headers=boss).status_code == 204


def test_owner_lists_covered_areas(client, boss):
    path = '/api/zos/airlink/coverage'
    assert client.put(path, json={'areas': []}).status_code == 401
    area = {'en': 'Zakho centre', 'ku': 'ناڤەندا زاخو', 'ckb': 'ناوەندی زاخۆ', 'ar': 'مركز زاخو'}
    note = {'en': 'More areas soon.', 'ku': '', 'ckb': '', 'ar': ''}
    saved = client.put(path, headers=boss, json={'areas': [area], 'note': note, 'version': 0})
    assert saved.status_code == 200 and saved.json()['version'] == 1
    assert client.put(path, headers=boss, json={'areas': [], 'version': 0}).status_code == 409
    public = client.get('/api/zos/airlink/offers').json()['coverage']
    assert public == {'areas': [area], 'note': note}


def test_packages_migration_adds_the_five_cards_and_renames_the_kit(client):
    import importlib.util
    from pathlib import Path
    from alembic.migration import MigrationContext
    from alembic.operations import Operations
    from sqlalchemy import inspect
    from airlink.airlink_offer_seed import DEFAULT_OFFER_ID, KIT_TITLE, OLD_KIT_TITLE, seed_default
    from airlink.db import SessionLocal, engine
    from airlink.models import ZosAdvertisement, ZosAirLinkPackage, ZosSetting
    path = Path(__file__).resolve().parents[1] / 'database/versions/b8e0a2c4d6f8_airlink_packages.py'
    spec = importlib.util.spec_from_file_location('packages_migration', path)
    migration = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(migration)
    with SessionLocal() as db:
        row = seed_default(db, confirmed=True)
        row.content = {**row.content, 'title': OLD_KIT_TITLE}
        db.commit()
    with engine.begin() as connection:
        migration.op = Operations(MigrationContext.configure(connection))
        migration.downgrade()
        migration.upgrade()
        columns = {c['name'] for c in inspect(connection).get_columns('zos_airlink_package')}
        assert columns == {c.name for c in ZosAirLinkPackage.__table__.columns}
    with SessionLocal() as db:
        names = [(p.content['name']['en'], p.price_iqd) for p in db.query(ZosAirLinkPackage).order_by(ZosAirLinkPackage.sort)]
        assert names == [('Basic', 20000), ('Plus', 25000), ('Pro', 32000), ('Ultra', 40000), ('Max', 50000)]
        assert db.get(ZosSetting, 'airlink_packages_seeded').value == '1'
        assert db.get(ZosAdvertisement, DEFAULT_OFFER_ID).content['title'] == KIT_TITLE


def test_airlink_os_owner_manages_the_same_packages(client, owner):
    from test_sas4 import user
    path = '/api/airlink-packages'
    assert client.get(path).status_code == 401
    _, manager = user(client, owner, 'manager', 'package-os-manager')
    assert client.get(path, headers=manager).status_code == 403
    assert client.post(path, headers=manager, json=package()).status_code == 403
    made = client.post(path, headers=owner, json=package(featured=False, badge={'en': '', 'ku': '', 'ckb': '', 'ar': ''}))
    assert made.status_code == 201, made.text
    row = made.json()
    edited = client.put(f"{path}/{row['id']}", headers=owner, json=package(price_iqd=35000, version=row['version']))
    assert edited.status_code == 200 and edited.json()['featured'] is True
    # The AirLink Company page and the subscriber app read the same list.
    public = client.get('/api/zos/airlink/offers').json()['packages']
    assert [(p['name']['en'], p['price_iqd']) for p in public] == [('Pro', 35000)]
    assert client.get(path, headers=owner).json()['packages'][0]['enabled'] is True
    assert client.delete(f"{path}/{row['id']}?version=2", headers=owner).status_code == 204
    assert client.get('/api/zos/airlink/offers').json()['packages'] == []


def test_kit_offer_migration_adds_the_offer_once_and_never_overwrites(client):
    import importlib.util
    from pathlib import Path
    from alembic.migration import MigrationContext
    from alembic.operations import Operations
    from airlink.airlink_offer_seed import DEFAULT_OFFER, DEFAULT_OFFER_ID, KIT_TITLE
    from airlink.db import SessionLocal, engine
    from airlink.models import ZosAdvertisement, ZosSetting
    path = Path(__file__).resolve().parents[1] / 'database/versions/c9e1f3a5b7d9_airlink_kit_offer.py'
    spec = importlib.util.spec_from_file_location('kit_offer_migration', path)
    migration = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(migration)
    # The released 0.1.61 step: the old title, and no cable picture yet.
    released = {**DEFAULT_OFFER, 'title': KIT_TITLE,
                'items': [{**i, 'image': ''} if i['unit'] == 'm' else i for i in DEFAULT_OFFER['items']]}
    assert migration.OFFER == released

    def upgrade():
        with engine.begin() as connection:
            migration.op = Operations(MigrationContext.configure(connection))
            migration.upgrade()

    # A server without the offer gets it, switched on, and the public page shows it.
    upgrade()
    offers = client.get('/api/zos/airlink/offers').json()['offers']
    assert [o['id'] for o in offers] == [DEFAULT_OFFER_ID]
    assert offers[0]['title']['en'] == 'Complete Internet Kit' and offers[0]['price_iqd'] == 65000
    with SessionLocal() as db:
        assert db.get(ZosSetting, 'airlink_offer_seeded').value == '1'
        # The owner edits it, then deletes it: running again never changes or restores it.
        row = db.get(ZosAdvertisement, DEFAULT_OFFER_ID)
        row.content = {**row.content, 'price_iqd': 60000}
        db.commit()
    upgrade()
    with SessionLocal() as db:
        assert db.get(ZosAdvertisement, DEFAULT_OFFER_ID).content['price_iqd'] == 60000
        db.delete(db.get(ZosAdvertisement, DEFAULT_OFFER_ID))
        db.commit()
    upgrade()
    assert client.get('/api/zos/airlink/offers').json()['offers'] == []


def test_offer_is_renamed_and_gets_the_cable_picture_unless_the_owner_changed_them(client):
    import importlib.util
    from pathlib import Path
    from alembic.migration import MigrationContext
    from alembic.operations import Operations
    from airlink.airlink_offer_seed import DEFAULT_OFFER_ID, KIT_TITLE, PACKAGE_TITLE, seed_default
    from airlink.db import SessionLocal, engine
    from airlink.models import ZosAdvertisement
    path = Path(__file__).resolve().parents[1] / 'database/versions/d2f4a6b8c0e1_airlink_package_offer_title.py'
    spec = importlib.util.spec_from_file_location('package_title_migration', path)
    migration = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(migration)
    assert migration.KIT_TITLE == KIT_TITLE and migration.PACKAGE_TITLE == PACKAGE_TITLE
    assert PACKAGE_TITLE == {'en': 'Complete Internet Package', 'ku': 'پاکێجا ئینتەرنێتێ یا تەمام',
                             'ckb': 'پاکێجی تەواوی ئینتەرنێت', 'ar': 'باقة الإنترنت المتكاملة'}

    def run(step):
        with engine.begin() as connection:
            migration.op = Operations(MigrationContext.configure(connection))
            step()

    with SessionLocal() as db:
        row = seed_default(db, confirmed=True)
        items = [{**i, 'image': ''} if i['unit'] == 'm' else i for i in row.content['items']]
        row.content = {**row.content, 'title': KIT_TITLE, 'items': items}
        db.commit()
    run(migration.upgrade)
    offer = client.get('/api/zos/airlink/offers').json()['offers'][0]
    assert offer['title'] == PACKAGE_TITLE and offer['price_iqd'] == 65000 and len(offer['items']) == 4
    assert [i['image'] for i in offer['items']] == ['asset:litebeam-m5.png', 'asset:tenda-f3.png',
                                                    'asset:ethernet-cable.png', '']
    run(migration.downgrade)
    with SessionLocal() as db:
        content = db.get(ZosAdvertisement, DEFAULT_OFFER_ID).content
        assert content['title'] == KIT_TITLE and content['items'][2]['image'] == ''
        # An owner's own title is never replaced.
        row = db.get(ZosAdvertisement, DEFAULT_OFFER_ID)
        row.content = {**row.content, 'title': {**KIT_TITLE, 'en': 'Winter Internet Offer'}}
        db.commit()
    run(migration.upgrade)
    with SessionLocal() as db:
        assert db.get(ZosAdvertisement, DEFAULT_OFFER_ID).content['title']['en'] == 'Winter Internet Offer'
