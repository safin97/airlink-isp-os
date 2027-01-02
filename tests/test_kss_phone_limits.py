import json
import math

from airlink import kss_whatsapp as wa
from airlink.db import SessionLocal
from airlink.models import ZosSetting
from test_zos import boss, office_account
from test_kss_whatsapp import provider, enable, enable_sms, MANAGE, INPUT, PHONE
from test_kss_manager_phone import create, BASE


def editable(data):
    return {k: v for k, v in data.items() if k not in ('checked', 'whatsapp_checked', 'token_saved')}


def test_owner_configures_phone_limit_and_old_clients_preserve_it(client, boss, provider):
    data = enable_sms(client, boss, enable(client, boss))
    assert data['phone_daily_limit'] == 5
    with SessionLocal() as db:
        secret_before = wa.config(db)['encrypted_token']
    response = client.put(MANAGE, headers=boss, json={**editable(data), 'phone_daily_limit': 20})
    assert response.status_code == 200
    saved = response.json()
    assert saved['phone_daily_limit'] == 20 and saved['checked'] and saved['whatsapp_checked']
    assert saved['enabled'] and saved['sms_enabled']
    assert client.get(MANAGE, headers=boss).json()['phone_daily_limit'] == 20
    for invalid in (0, 101):
        assert client.put(MANAGE, headers=boss,
                          json={**editable(saved), 'phone_daily_limit': invalid}).status_code == 422
    _, manager = office_account(client, boss, 'manager', 'limit-manager')
    assert client.put(MANAGE, headers=manager, json=editable(saved)).status_code == 403
    old = editable(saved)
    del old['phone_daily_limit']
    assert client.put(MANAGE, headers=boss, json=old).json()['phone_daily_limit'] == 20
    with SessionLocal() as db:
        assert wa.config(db)['encrypted_token'] == secret_before
    assert len(provider) == 1  # Only the mocked connection check; no messages.


def test_higher_limit_shared_between_manager_customer_sms_and_whatsapp(client, boss, provider, monkeypatch):
    data = enable_sms(client, boss, enable(client, boss))
    _, manager = create(client, boss)
    stamp = math.floor(wa.time.time() / 86400) * 86400 + 43200
    monkeypatch.setattr(wa.time, 'time', lambda: stamp)
    with SessionLocal() as db:
        db.add(ZosSetting(key=wa.GATE, value=json.dumps({
            'day': wa.time.strftime('%Y-%m-%d', wa.time.gmtime(stamp)), 'count': 5,
            'phones': {wa.digest(PHONE): {'last': stamp - 61, 'count': 5}}})))
        db.commit()
    blocked = client.post(BASE + '/start', headers=manager, json={'channel': 'sms', 'consent': True})
    assert blocked.status_code == 429 and 'Daily code limit for this phone' in blocked.json()['detail']
    assert blocked.headers['retry-after'] == '43200'
    assert len(provider) == 1
    assert client.put(MANAGE, headers=boss,
                      json={**editable(data), 'phone_daily_limit': 20}).status_code == 200
    for count in range(6, 21):
        channel = 'whatsapp' if count % 2 == 0 else 'sms'
        if count % 2 == 0:
            result = client.post(BASE + '/start', headers=manager, json={'channel': channel, 'consent': True})
        else:
            result = client.post('/api/zos/customer/phone/start', json={**INPUT, 'channel': channel})
        assert result.status_code == 202, result.text
        assert provider[-1][2]['Channel'] == channel
        if count == 6:
            calls = len(provider)
            cooldown = client.post('/api/zos/customer/phone/start', json={**INPUT, 'channel': 'sms'})
            assert cooldown.status_code == 429 and cooldown.headers['retry-after'] == '60'
            assert len(provider) == calls
        stamp += 61
    with SessionLocal() as db:
        gate = json.loads(db.get(ZosSetting, wa.GATE).value)
        assert gate['count'] == 20 and gate['phones'][wa.digest(PHONE)]['count'] == 20
    calls = len(provider)
    for channel in ('sms', 'whatsapp'):
        result = client.post(BASE + '/start', headers=manager, json={'channel': channel, 'consent': True})
        assert result.status_code == 429 and 'Daily code limit for this phone' in result.json()['detail']
        assert int(result.headers['retry-after']) == (math.floor(stamp / 86400) + 1) * 86400 - stamp
    assert len(provider) == calls
    stamp = (math.floor(stamp / 86400) + 1) * 86400
    result = client.post(BASE + '/start', headers=manager, json={'channel': 'sms', 'consent': True})
    assert result.status_code == 202, result.text
    with SessionLocal() as db:
        gate = json.loads(db.get(ZosSetting, wa.GATE).value)
        assert gate['count'] == 1 and gate['phones'][wa.digest(PHONE)]['count'] == 1


def test_total_daily_limit_still_blocks_and_reports_utc_reset(client, boss, provider, monkeypatch):
    data = enable(client, boss)
    assert client.put(MANAGE, headers=boss,
                      json={**editable(data), 'phone_daily_limit': 20, 'daily_limit': 1}).status_code == 200
    stamp = math.floor(wa.time.time() / 86400) * 86400 + 43200
    monkeypatch.setattr(wa.time, 'time', lambda: stamp)
    assert client.post('/api/zos/customer/phone/start', json=INPUT).status_code == 202
    calls = len(provider)
    result = client.post('/api/zos/customer/phone/start', json={**INPUT, 'phone': '+9647501111111'})
    assert result.status_code == 429
    assert result.json()['detail'] == 'Daily verification limit reached. Try again after 00:00 UTC.'
    assert result.headers['retry-after'] == '43200'
    assert len(provider) == calls
