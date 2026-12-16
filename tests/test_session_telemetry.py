from datetime import timedelta
from sqlalchemy import select, func
from airlink import sas4_sessions, session_telemetry as telemetry
from airlink.db import SessionLocal
from airlink.models import User, SAS4UserConnection, SAS4SessionTelemetry, now
from test_sas4_sessions import ROW
from test_api import user


def setup(client, owner):
    uid = client.get('/api/auth/me', headers=owner).json()['id']
    client.put('/api/integrations/sas4', headers=owner,
               json={'username': 'reader', 'password': 'secret'}).raise_for_status()
    row = {**sas4_sessions.history_record({**ROW, 'acctstoptime': None}, 'subscriber'),
           'signal_dbm': -61, 'ssid': 'North',
           'ethernet_links': [{'name': 'ether1', 'speed_mbps': 1000, 'password': 'PRIVATE'}],
           'telemetry_status': 'available', 'telemetry_collected_at': now().isoformat()}
    return uid, row


def test_retains_last_session_reading_and_survives_reconnect(client, owner):
    uid, row = setup(client, owner)
    with SessionLocal() as db:
        account = db.get(User, uid)
        telemetry.record_readings(db, account, [row])
        telemetry.record_readings(db, account, [{**row, 'telemetry_status': 'connecting', 'telemetry_refreshing': True}])
        assert db.scalar(select(func.count()).select_from(SAS4SessionTelemetry)) == 1
    with SessionLocal() as db:
        result = telemetry.attach_history(db, db.get(User, uid), {'sessions': [sas4_sessions.history_record(ROW, 'subscriber')]})
        saved = result['sessions'][0]
        assert saved['signal_dbm'] == -61 and saved['ssid'] == 'North'
        assert saved['ethernet_links'] == [{'name': 'ether1', 'speed_mbps': 1000}]
        assert saved['telemetry_collected_at'] and saved['session_state'] == 'ended'
        assert 'PRIVATE' not in str(result)


def test_isolated_by_account_credentials_and_exact_session(client, owner):
    uid, row = setup(client, owner)
    other_id, other = user(client, owner, 'manager')
    client.put('/api/integrations/sas4', headers=other, json={'username': 'reader', 'password': 'secret'})
    with SessionLocal() as db:
        account = db.get(User, uid)
        telemetry.record_readings(db, account, [row])
        for changed in [dict(row, username='other'), dict(row, accounting_id='92'),
                        dict(row, started_at='2026-12-17 10:00:00'), dict(row, ip_address='192.0.2.10'),
                        dict(row, mac_address='00:00:00:00:00:01')]:
            assert telemetry.attach_history(db, account, {'sessions': [changed]})['sessions'][0]['signal_dbm'] is None
        assert telemetry.attach_history(db, db.get(User, other_id), {'sessions': [dict(row)]})['sessions'][0]['ssid'] is None
        db.get(SAS4UserConnection, uid).encrypted_password = 'changed'
        db.commit()
        assert telemetry.attach_history(db, account, {'sessions': [dict(row)]})['sessions'][0]['ssid'] is None


def test_missing_stale_or_failed_readings_are_never_fabricated(client, owner):
    uid, row = setup(client, owner)
    with SessionLocal() as db:
        account = db.get(User, uid)
        for changes in [dict(accounting_id=None), dict(telemetry_status='failed'),
                        dict(telemetry_collected_at=(now()-timedelta(seconds=91)).isoformat()),
                        dict(telemetry_collected_at='invalid'),
                        dict(telemetry_stale_fields=['signal_dbm', 'ssid', 'ethernet_links'])]:
            telemetry.record_readings(db, account, [{**row, **changes}])
        assert db.scalar(select(func.count()).select_from(SAS4SessionTelemetry)) == 0
        telemetry.record_readings(db, account, [{**row, 'telemetry_stale_fields': ['signal_dbm']}])
        result = telemetry.attach_history(db, account, {'sessions': [dict(row)]})['sessions'][0]
        assert result['signal_dbm'] is None and result['ssid'] == 'North'


def test_history_endpoint_attaches_saved_readings_after_authorized_fetch(client, owner, monkeypatch):
    uid, row = setup(client, owner)
    with SessionLocal() as db:
        telemetry.record_readings(db, db.get(User, uid), [row])
    monkeypatch.setattr(sas4_sessions, 'fetch_history', lambda *args: {'sessions': [sas4_sessions.history_record(ROW, 'subscriber')]})
    result = client.get('/api/integrations/sas4/users/7/sessions?view=history', headers=owner)
    assert result.status_code == 200
    assert result.json()['sessions'][0]['ssid'] == 'North'


def test_migration_can_upgrade_existing_databases_and_local_created_table():
    import importlib.util
    from pathlib import Path
    from sqlalchemy import create_engine, inspect
    from alembic.migration import MigrationContext
    from alembic.operations import Operations
    path = Path(__file__).resolve().parents[1] / 'database/versions/c43f758fb034_session_telemetry.py'
    spec = importlib.util.spec_from_file_location('session_telemetry_migration', path)
    migration = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(migration)
    engine = create_engine('sqlite:///:memory:')
    with engine.begin() as connection:
        connection.exec_driver_sql('CREATE TABLE users (id VARCHAR(36) PRIMARY KEY)')
        with Operations.context(MigrationContext.configure(connection)):
            migration.upgrade()
            migration.upgrade()
            assert 'sas4_session_telemetry' in inspect(connection).get_table_names()
            migration.downgrade()
            assert 'sas4_session_telemetry' not in inspect(connection).get_table_names()
