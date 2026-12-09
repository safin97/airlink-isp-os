"""Owner-data backups preserve configuration and PIN safety, excluding history."""
import json
import os
from pathlib import Path
import sqlite3
import subprocess
import tarfile
import pytest
from sqlalchemy import create_engine, select, func
from airlink import local_backup
from airlink.db import Base, engine, SessionLocal
from airlink.models import (User, Metric, AccessRole, SavedRechargeCard, RechargePayment,
    RechargeCardReservation, SharedPinReservation, SAS4UserConnection)
from airlink.security import cipher
from recovery.backup_scope import EXCLUDED_DATA_TABLES
from test_api import user, tower, device


def test_scope_has_no_configuration_dependents_on_excluded_rows():
    excluded = set(EXCLUDED_DATA_TABLES)
    assert excluded <= set(Base.metadata.tables)
    for table in Base.metadata.sorted_tables:
        if table.name not in excluded:
            assert not {fk.column.table.name for fk in table.foreign_keys} & excluded, table.name
    assert not excluded & {'users','devices','manager_roles','access_roles','saved_recharge_cards',
        'recharge_payments','recharge_card_reservations','shared_pin_reservations','radius_card_reservations'}


def seed(client, owner):
    mid, _ = user(client, owner, 'manager', 'backup-manager')
    tid = tower(client, owner, manager=mid)
    did = device(client, owner, tid)
    with SessionLocal() as db:
        actor = db.scalar(select(User).where(User.role=='owner'))
        db.add(Metric(device_id=did,values={'history_marker':'EXCLUDE-HISTORY'}))
        db.add(AccessRole(name='Owner-custom-role',sections=['devices'],editable_sections=['devices'],deletable_sections=[]))
        secret=cipher().encrypt(b'backup-test-secret').decode()
        db.add(SAS4UserConnection(user_id=actor.id,username='configured-integration',encrypted_password=secret))
        card=SavedRechargeCard(user_id=actor.id,label='reserved-owner-pin',profile_id=97,price_iqd='20000',encrypted_pin=secret,pin_digest='a'*64)
        payment=RechargePayment(id='b'*32,user_id=actor.id,sas4_user_id=7,sas4_username='configured-integration',provider='fib',environment='sandbox',encrypted_credentials=secret,status='completed',amount='20000',currency='IQD',quote={})
        db.add_all([card,payment]);db.flush()
        db.add(RechargeCardReservation(card_id=card.id,payment_id=payment.id))
        db.add(SharedPinReservation(pin_digest='c'*64,payment_id=payment.id));db.commit()
    return counts(engine)


def counts(database):
    with database.connect() as conn:
        return {t.name:conn.scalar(select(func.count()).select_from(t)) for t in Base.metadata.sorted_tables}


def check_counts(before, after):
    for name, count in before.items():
        assert after[name] == (0 if name in EXCLUDED_DATA_TABLES else count), name
    assert after['users']==2 and after['devices']==1 and after['access_roles']==1
    assert after['saved_recharge_cards']==after['shared_pin_reservations']==1


@pytest.mark.skipif(engine.dialect.name!='sqlite',reason='Local SQLite backup')
def test_local_archive_excludes_history_without_modifying_source(client,owner,tmp_path):
    before=seed(client,owner)
    assert before['metrics'] and before['login_sessions'] and before['audit_logs']
    output=tmp_path/'backup.tar';local_backup.archive(output)
    with tarfile.open(output) as archive:
        meta=json.load(archive.extractfile('recovery.json'))
        assert meta['scope']=='owner-data-v1' and meta['payment_safety_state_retained']
        target=tmp_path/'restored.sqlite';target.write_bytes(archive.extractfile('database.sqlite').read())
    restored=create_engine('sqlite:///'+str(target))
    try:check_counts(before,counts(restored))
    finally:restored.dispose()
    with sqlite3.connect(target) as db:
        assert not db.execute('PRAGMA foreign_key_check').fetchall()
        assert db.execute('PRAGMA integrity_check').fetchone()==('ok',)
    assert b'EXCLUDE-HISTORY' not in target.read_bytes()
    assert counts(engine)==before


@pytest.mark.skipif(engine.dialect.name!='postgresql' or not os.getenv('AIRLINK_BACKUP_TEST_CONTAINER'),reason='Isolated PostgreSQL container required')
def test_appliance_owner_and_full_backup_roundtrip(client,owner):
    container=os.environ['AIRLINK_BACKUP_TEST_CONTAINER']
    assert container=='airlink-owner-backup-test'
    before=seed(client,owner)
    def run(*args):
        return subprocess.check_output(['docker','exec',container,*args],text=True).strip()
    for scope in ('owner','full'):
        path=run('bash','/opt/airlink/os/recovery/backup.sh',*(['--owner-data'] if scope=='owner' else []))
        database='restore_'+scope
        run('runuser','-u','postgres','--','createdb','-E','UTF8','-T','template0',database)
        run('bash','-c','runuser -u postgres -- pg_restore --exit-on-error --single-transaction -d "$1" < "$2"', '_', database, path+'/database.dump')
        restored=create_engine(engine.url.set(database=database))
        try:
            if scope=='owner':check_counts(before,counts(restored))
            else:assert counts(restored)==before
        finally:restored.dispose()
        names=run('tar','-tzf',path+'/configuration.tar.gz').splitlines()
        assert 'etc/airlink/airlink.env' in names
        assert 'etc/NetworkManager/system-connections/test.nmconnection' in names
        assert not any(name.startswith(('opt/','usr/','var/log/')) for name in names)
        if scope=='owner':
            manifest=json.loads(run('tar','-xOzf',path+'/configuration.tar.gz','backup-scope.json'))
            assert manifest['scope']=='owner-data-v1'
    assert counts(engine)==before


@pytest.mark.skipif(engine.dialect.name!='sqlite',reason='Local SQLite recovery')
def test_local_owner_configuration_roundtrip(client,owner,tmp_path,monkeypatch):
    from airlink.local_restore import LocalRestore
    from recovery.verified_archive import extract
    from airlink.config import settings
    root=tmp_path/'local';root.mkdir()
    (root/'mega-backups').mkdir()
    (root/'fib-card-manager.json').write_text('{"id":0,"name":"Shared stock","shared_stock":true}')
    (root/'client-portal-phone-only').write_text('true')
    (root/'mega-backups/settings.enc').write_bytes(b'encrypted-test-settings')
    monkeypatch.setenv('AIRLINK_LOCAL_CONFIG_DIR',str(root))
    archive=tmp_path/'settings.tar';local_backup.archive(archive)
    current=tmp_path/'current.sqlite'
    with sqlite3.connect(engine.url.database) as source,sqlite3.connect(current) as target:source.backup(target)
    restored=tmp_path/'unpacked';extract(archive,restored,local=True)
    (root/'fib-card-manager.json').write_text('{"id":559,"name":"old"}')
    (root/'client-portal-phone-password').write_text('remove-stale-value')
    local=LocalRestore(root/'mega-backups',current)
    local.stage(restored);local.apply_pending(settings.encryption_key)
    assert json.loads((root/'fib-card-manager.json').read_text())['shared_stock']
    assert (root/'client-portal-phone-only').read_text()=='true'
    assert (root/'mega-backups/settings.enc').read_bytes()==b'encrypted-test-settings'
    assert not (root/'client-portal-phone-password').exists()
    assert (root/'fib-card-manager.json').stat().st_mode & 0o777 == 0o600


def test_local_configuration_rejects_unrecognized_paths():
    from recovery.backup_scope import decode_local_configuration
    with pytest.raises(ValueError):decode_local_configuration({'../../escape':'ZXNjYXBl'})
