from io import BytesIO
from uuid import uuid4
from PIL import Image
from test_zos import boss, customer, office_account
from test_kss_ads import words

ROOT = '/api/zos/kss/superapp'


def picture(client, boss, color=(0, 90, 220, 0)):
    output = BytesIO()
    Image.new('RGBA', (2400, 600), color).save(output, format='PNG')
    response = client.post(ROOT + '/assets', headers=boss,
                           files={'files': ('shortcut.png', output.getvalue(), 'image/png')})
    assert response.status_code == 201, response.text
    return response.json()['image']


def test_owner_shortcut_logos_upload_publish_preserve_replace_and_remove(client, boss):
    first, second = picture(client, boss), picture(client, boss, (20, 180, 90, 180))
    downloaded = client.get(first)
    assert downloaded.headers['content-type'] == 'image/webp'
    with Image.open(BytesIO(downloaded.content)) as image:
        assert image.size == (1600, 400)
        assert image.getpixel((0, 0))[3] == 0
    config = client.get(ROOT + '/manage', headers=boss).json()
    config['shortcuts'] = [{'id': 'wallet', 'name': words('Wallet'), 'action': 'wallet', 'icon_image': first}]
    config['popular'] = ['wallet']
    saved = client.put(ROOT + '/manage', headers=boss, json=config)
    assert saved.status_code == 200, saved.text
    assert client.get(ROOT + '/config').json()['shortcuts'][0]['icon_image'] == first
    # A previous owner app version must not discard uploaded artwork.
    data = saved.json()
    data['shortcuts'][0].pop('icon_image')
    saved = client.put(ROOT + '/manage', headers=boss, json=data)
    assert saved.status_code == 200
    assert saved.json()['shortcuts'][0]['icon_image'] == first
    for replacement in (second, ''):
        data = saved.json()
        data['shortcuts'][0]['icon_image'] = replacement
        saved = client.put(ROOT + '/manage', headers=boss, json=data)
        assert saved.status_code == 200, saved.text
        assert client.get(ROOT + '/config').json()['shortcuts'][0]['icon_image'] == replacement
    assert client.get(first).status_code == 200


def test_shortcut_logo_upload_and_publish_require_owner(client, boss):
    _, manager = office_account(client, boss, 'manager', 'shortcut-logo-manager')
    _, viewer = office_account(client, boss, 'viewer', 'shortcut-logo-viewer')
    consumer = customer(client)
    config = client.get(ROOT + '/manage', headers=boss).json()
    bad_image = {'files': ('bad.png', b'not an image', 'image/png')}
    for headers in ({}, consumer, manager, viewer):
        assert client.post(ROOT + '/assets', headers=headers, files=bad_image).status_code in (401, 403)
        assert client.put(ROOT + '/manage', headers=headers, json=config).status_code in (401, 403)
    assert client.post(ROOT + '/assets', headers=boss, files=bad_image).status_code == 422
    assert client.post(ROOT + '/assets', headers=boss,
                       files={'files': ('large.png', b'x' * (8 * 1024 * 1024 + 1), 'image/png')}).status_code == 413


def test_untrusted_or_missing_shortcut_logo_cannot_be_published(client, boss):
    original = client.get(ROOT + '/manage', headers=boss).json()
    for image in ('https://example.com/logo.png', 'data:image/png;base64,x', '/api/zos/airlink/assets/' + str(uuid4())):
        response = client.put(ROOT + '/manage', headers=boss, json={
            **original, 'shortcuts': [{'id': 'wallet', 'name': words('Wallet'), 'action': 'wallet', 'icon_image': image}],
            'popular': [],
        })
        assert response.status_code == 422
        assert client.get(ROOT + '/manage', headers=boss).json() == original
