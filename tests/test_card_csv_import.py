"""CSV imports preserve PIN text, permissions and atomicity."""
import pytest
from sqlalchemy import select, func
from airlink import card_system
from airlink.db import SessionLocal
from airlink.models import SavedRechargeCard, AuditLog
from airlink.security import cipher
from test_api import user


def send(client, owner, text, preview=False, **extra):
    return client.post('/api/card-system/import' + ('/preview' if preview else ''),
                       headers=owner, json={'csv_text': text, **extra})


def test_preview_import_and_retry_keep_pins_encrypted_and_metadata(client, owner):
    existing = client.post('/api/card-system', headers=owner, json={'pin': '000042', 'label': 'Original'}).json()
    text = '\ufeffpin,label\r\n000042,Changed\r\n000007,"First, card"\r\n000007,Duplicate\r\n000008,کارت\r\n\r\n'
    assert send(client, owner, text, True).json() == {'total': 4, 'ready': 2, 'duplicates': 2}
    assert client.get('/api/card-system', headers=owner).json()['total'] == 1
    response = send(client, owner, text, profile_id=3, price_iqd='17500.50')
    assert response.status_code == 200
    assert response.json() == {'total': 4, 'imported': 2, 'duplicates': 2}
    assert '000007' not in response.text
    with SessionLocal() as db:
        cards = db.scalars(select(SavedRechargeCard)).all()
        original = db.get(SavedRechargeCard, existing['id'])
        assert original.label == 'Original' and original.profile_id is None
        imported = [c for c in cards if c.id != original.id]
        assert {cipher().decrypt(c.encrypted_pin.encode()).decode() for c in imported} == {'000007', '000008'}
        assert {c.label for c in imported} == {'First, card', 'کارت'}
        assert all(c.profile_id == 3 and c.price_iqd == '17500.50' for c in imported)
        assert all(c.encrypted_pin not in ('000007', '000008') for c in imported)
        logs = db.scalars(select(AuditLog).where(AuditLog.action == 'card_system.import')).all()
        assert len(logs) == 1 and '000007' not in str(logs[0].target)
    assert send(client, owner, text).json() == {'total': 4, 'imported': 0, 'duplicates': 4}


@pytest.mark.parametrize('text', [
    'label\nSecret', 'pin,pin\nSecret,Other', 'pin,unexpected\nSecret,Other',
    'pin,label\nVALID,First\n,Empty', 'pin\nVALID\n"unterminated',
    'pin\nVALID\nBAD\x00PIN', 'pin,label\nVALID,First\nSecret,too,many',
    'pin\n' + 'S' * 129, 'pin,label\nSecret,' + 'L' * 121, 'pin\n\n',
])
def test_invalid_csv_is_atomic_and_does_not_echo_pin(client, owner, text):
    for preview in (True, False):
        response = send(client, owner, text, preview)
        assert response.status_code == 422
        assert 'Secret' not in response.text and 'VALID' not in response.text
    assert client.get('/api/card-system', headers=owner).json()['total'] == 0


def test_size_row_and_profile_limits(client, owner):
    for text in ('pin\n' + '\n'.join(str(i) for i in range(5001)), 'pin\n' + 'x' * 1048576,
                 'pin\n' + 'ک' * 600000):
        assert send(client, owner, text).status_code == 422
    assert send(client, owner, 'pin\n00005', profile_id=3).status_code == 422
    assert send(client, owner, 'pin\n00005', profile_id=3, price_iqd='-1').status_code == 422
    assert client.get('/api/card-system', headers=owner).json()['total'] == 0


def test_import_requires_edit_and_scopes_duplicates_to_account(client, owner):
    mid, manager = user(client, owner, 'manager', 'csv-manager')
    payload = {'sections': ['card_system'], 'editable_sections': [], 'deletable_sections': []}
    assert client.put('/api/users/' + mid + '/sections', headers=owner, json=payload).status_code == 200
    for preview in (True, False):
        assert send(client, manager, 'pin\n000007', preview).status_code == 403
    payload['editable_sections'] = ['card_system']
    assert client.put('/api/users/' + mid + '/sections', headers=owner, json=payload).status_code == 200
    assert send(client, owner, 'pin\n000007').json()['imported'] == 1
    assert send(client, manager, 'pin\n000007', True).json()['ready'] == 1
    assert send(client, manager, 'pin\n000007').json()['imported'] == 1
    assert client.get('/api/card-system', headers=manager).json()['total'] == 1
    assert client.post('/api/card-system/import', json={'csv_text': 'pin\n000007'}).status_code in (401, 403)


def test_import_rechecks_duplicates_after_preview(client, owner):
    assert send(client, owner, 'pin\n000005', True).json()['ready'] == 1
    client.post('/api/card-system', headers=owner, json={'pin': '000005'})
    assert send(client, owner, 'pin\n000005').json()['duplicates'] == 1


def test_later_batch_failure_rolls_back_all_rows(client, owner, monkeypatch):
    real_cipher = cipher()
    class FailLater:
        count = 0
        def encrypt(self, data):
            self.count += 1
            if self.count == 102:
                raise RuntimeError('Synthetic encryption failure')
            return real_cipher.encrypt(data)
    monkeypatch.setattr(card_system, 'cipher', FailLater)
    with pytest.raises(RuntimeError, match='Synthetic encryption failure'):
        send(client, owner, 'pin\n' + '\n'.join(f'PIN-{i:05}' for i in range(150)))
    with SessionLocal() as db:
        assert db.scalar(select(func.count()).select_from(SavedRechargeCard)) == 0
        assert not db.scalar(select(AuditLog.id).where(AuditLog.action == 'card_system.import'))


def test_multi_batch_import(client, owner):
    response = send(client, owner, 'pin\n' + '\n'.join(f'000{i:04}' for i in range(501)))
    assert response.json() == {'total': 501, 'imported': 501, 'duplicates': 0}
    assert client.get('/api/card-system', headers=owner).json()['total'] == 501
