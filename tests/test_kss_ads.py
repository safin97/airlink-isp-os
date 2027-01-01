from datetime import timedelta
from io import BytesIO
from PIL import Image
from airlink import kss_ads
from airlink.models import now
from test_zos import boss, office_account

PATH = '/api/zos/kss/ads/manage'


def words(en, **other):
    return {'en': en, 'ku': other.get('ku', ''), 'ckb': other.get('ckb', ''), 'ar': other.get('ar', '')}


def ad(title='Fast internet', **extra):
    return {'title': words(title), 'text': words('Call us today'), **extra}


def picture(client, boss):
    data = BytesIO(); Image.new('RGB', (40, 20), (200, 20, 10)).save(data, format='PNG')
    result = client.post('/api/zos/airlink/assets', headers=boss,
                         files={'files': ('ad.png', data.getvalue(), 'image/png')})
    assert result.status_code == 201
    return result.json()['image']


def test_only_the_owner_manages_and_anyone_reads(client, boss):
    assert client.get(PATH).status_code == 401
    assert client.put(PATH, json={'ads': [ad()]}).status_code == 401
    _, manager = office_account(client, boss, 'manager', 'ads-manager')
    assert client.get(PATH, headers=manager).status_code == 403
    assert client.put(PATH, headers=manager, json={'ads': [ad()]}).status_code == 403
    image = picture(client, boss)
    saved = client.put(PATH, headers=boss, json={'ads': [ad(image=image, app='transport')], 'seconds_per_ad': 10})
    assert saved.status_code == 200, saved.text
    assert saved.json()['version'] == 1 and saved.json()['ads'][0]['id']
    public = client.get('/api/zos/kss/ads')
    assert public.status_code == 200 and public.headers['cache-control'] == 'no-store'
    data = public.json()
    assert data['seconds_per_ad'] == 10
    assert data['ads'] == [{'id': saved.json()['ads'][0]['id'], 'title': words('Fast internet'),
                            'text': words('Call us today'), 'image': image, 'app': 'transport'}]


def test_version_protects_against_overwriting(client, boss):
    assert client.put(PATH, headers=boss, json={'ads': [ad()], 'version': 0}).status_code == 200
    assert client.put(PATH, headers=boss, json={'ads': [], 'version': 0}).status_code == 409
    current = client.get(PATH, headers=boss).json()
    kept = current['ads'][0]
    again = client.put(PATH, headers=boss, json={'ads': [kept], 'version': current['version']})
    assert again.status_code == 200 and again.json()['ads'][0]['id'] == kept['id']


def test_bad_input_is_refused(client, boss):
    for bad in [ad(title=''), ad(image='https://example.com/x.png'), ad(app='bank'),
                ad(starts_at='2026-12-01T10:00:00'),
                ad(starts_at='2026-12-02T10:00:00Z', expires_at='2026-12-01T10:00:00Z'),
                {**ad(), 'title': {'en': 'x'}}, {**ad(), 'extra': 1}]:
        assert client.put(PATH, headers=boss, json={'ads': [bad]}).status_code == 422, bad
    missing = '/api/zos/airlink/assets/00000000-0000-4000-8000-000000000000'
    assert client.put(PATH, headers=boss, json={'ads': [ad(image=missing)]}).status_code == 422
    assert client.put(PATH, headers=boss, json={'ads': [ad()], 'seconds_per_ad': 2}).status_code == 422
    assert client.get('/api/zos/kss/ads').json()['ads'] == []


def test_hidden_scheduled_and_expired_ads_stay_off_screen(client, boss, monkeypatch):
    instant = now()
    soon = (instant + timedelta(hours=1)).isoformat()
    later = (instant + timedelta(hours=2)).isoformat()
    body = {'ads': [ad('Hidden', enabled=False), ad('Showing'),
                    ad('Scheduled', starts_at=soon, expires_at=later)]}
    assert client.put(PATH, headers=boss, json=body).status_code == 200
    monkeypatch.setattr(kss_ads, 'now', lambda: instant)
    assert [a['title']['en'] for a in client.get('/api/zos/kss/ads').json()['ads']] == ['Showing']
    monkeypatch.setattr(kss_ads, 'now', lambda: instant + timedelta(minutes=90))
    assert [a['title']['en'] for a in client.get('/api/zos/kss/ads').json()['ads']] == ['Showing', 'Scheduled']
    monkeypatch.setattr(kss_ads, 'now', lambda: instant + timedelta(hours=3))
    assert [a['title']['en'] for a in client.get('/api/zos/kss/ads').json()['ads']] == ['Showing']
