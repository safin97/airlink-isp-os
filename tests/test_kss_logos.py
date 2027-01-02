from io import BytesIO

from PIL import Image

from test_kss_ads import words
from test_kss_apps import APPS, app_list
from test_zos import boss, office_account


def logo(client, headers, color=(0, 90, 220, 0)):
    image = BytesIO()
    Image.new('RGBA', (2400, 600), color).save(image, format='PNG')
    response = client.post(APPS + '/assets', headers=headers,
                           files={'files': ('logo.png', image.getvalue(), 'image/png')})
    assert response.status_code == 201, response.text
    return response.json()['image']


def test_section_and_app_logos_round_trip_replace_and_remove(client, boss):
    first, second = logo(client, boss), logo(client, boss, (0, 180, 90, 100))
    downloaded = client.get(first)
    assert downloaded.status_code == 200
    assert downloaded.headers['content-type'] == 'image/webp'
    with Image.open(BytesIO(downloaded.content)) as image:
        assert image.size == (1600, 400)
        assert image.getpixel((0, 0))[3] == 0
    saved = client.put(APPS + '/manage', headers=boss, json=app_list(
        {'id': 'section-food', 'mode': 'section', 'name': words('Food'), 'icon_image': first},
        {'id': 'bakery', 'mode': 'items', 'parent': 'section-food', 'name': words('Bakery'),
         'icon_image': second, 'cover_image': first},
    ))
    assert saved.status_code == 200, saved.text
    public = {a['id']: a for a in client.get(APPS).json()['apps']}
    assert public['section-food']['icon_image'] == first
    assert public['bakery']['icon_image'] == second
    data = saved.json()
    for app in data['apps']:
        if app['id'] == 'section-food':
            app['icon_image'] = second
        if app['id'] == 'bakery':
            app['icon_image'] = ''
    assert client.put(APPS + '/manage', headers=boss, json=data).status_code == 200
    public = {a['id']: a for a in client.get(APPS).json()['apps']}
    assert public['section-food']['icon_image'] == second
    assert public['bakery']['icon_image'] == ''
    assert public['bakery']['cover_image'] == first
    assert client.get(first).status_code == 200  # Shared artwork is not deleted.


def test_manager_can_upload_before_creating_app_but_edits_only_assigned_apps(client, boss):
    client.put(APPS + '/manage', headers=boss, json=app_list({'id': 'shop', 'mode': 'items'}))
    _, manager = office_account(client, boss, 'manager', 'logo-creator', [])
    _, other = office_account(client, boss, 'manager', 'logo-other', [])
    picture = logo(client, manager)
    response = client.post(APPS, headers=manager, json={
        'name': words('New shop'), 'parent': 'section-shop', 'icon_image': picture,
    })
    assert response.status_code == 201, response.text
    app = response.json()['app']
    path = APPS + '/' + app['id'] + '/manage'
    current = client.get(path, headers=manager).json()
    details = {k: app[k] for k in ('name', 'description', 'icon', 'color', 'link')}
    body = {**details, 'icon_image': '', 'version': current['version']}
    assert client.put(path, headers=other, json=body).status_code == 403
    assert client.put(APPS + '/section-shop/manage', headers=manager, json=body).status_code == 404
    assert client.put(APPS + '/shop/manage', headers=manager, json=body).status_code == 403
    changed = client.put(path, headers=manager, json=body)
    assert changed.status_code == 200
    assert changed.json()['app']['icon_image'] == ''


def test_artwork_upload_requires_staff_permission_and_valid_image(client, boss):
    _, viewer = office_account(client, boss, 'viewer', 'logo-viewer')
    files = {'files': ('logo.png', b'not an image', 'image/png')}
    assert client.post(APPS + '/assets', files=files).status_code == 401
    assert client.post(APPS + '/assets', headers=viewer, files=files).status_code == 403
    assert client.post(APPS + '/assets', headers=boss, files=files).status_code == 422
    assert client.post(APPS + '/assets', headers=boss,
                       files={'files': ('huge.png', b'x' * (8 * 1024 * 1024 + 1), 'image/png')}).status_code == 413


def test_missing_logo_rejected_during_creation_without_assignment_changes(client, boss):
    client.put(APPS + '/manage', headers=boss, json=app_list({'id': 'shop', 'mode': 'items'}))
    _, manager = office_account(client, boss, 'manager', 'logo-missing', [])
    before = client.get(APPS + '/manage', headers=boss).json()
    grants = client.get(APPS + '/managers', headers=boss).json()
    for key in ('icon_image', 'cover_image'):
        for missing in ('/api/zos/airlink/assets/' + '0' * 32, 'https://example.com/logo.png'):
            response = client.post(APPS, headers=manager, json={
                'name': words('Bad logo'), 'parent': 'section-shop', key: missing,
            })
            assert response.status_code == 422
    assert client.get(APPS + '/manage', headers=boss).json() == before
    assert client.get(APPS + '/managers', headers=boss).json() == grants
