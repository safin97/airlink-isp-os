from datetime import timedelta
from airlink import deye_grid
from airlink.db import SessionLocal
from airlink.models import DeyeConnection, DeyeGridHistory, DeyeGridPeriod, now
from test_deye import CONFIG, PATH, cloud
from test_api import user


def recorder(db, owner_id, base, station='123'):
    def record(seconds, state='up', sample_seconds=None):
        stamp = base + timedelta(seconds=seconds if sample_seconds is None else sample_seconds)
        result = deye_grid.record(db, owner_id, station,
            {'state': state, 'observed_at': stamp.isoformat()}, base + timedelta(seconds=seconds))
        db.commit()
        return result
    return record


def test_periods_record_restoration_outage_and_confirmed_durations_across_sessions(client, owner, cloud):
    client.put(PATH, headers=owner, json=CONFIG)
    base = now()
    with SessionLocal() as db:
        owner_id = db.query(DeyeConnection).one().user_id
        record = recorder(db, owner_id, base)
        assert record(0)['current_uptime_seconds'] == 0
        assert record(30)['current_uptime_seconds'] == 30
        assert record(60, sample_seconds=30)['current_uptime_seconds'] == 30
        assert record(90, 'down')['current_uptime_seconds'] == 0
        assert record(120, 'down')['current_outage_seconds'] == 30
        assert record(150)['current_uptime_seconds'] == 0
        assert record(180)['current_uptime_seconds'] == 30
    with SessionLocal() as db:
        result = deye_grid.periods(db, owner_id, '123', current=base + timedelta(seconds=180))
        rows = result['items']
        assert [r['state'] for r in rows] == ['up', 'down', 'up']
        assert [r['confirmed_seconds'] for r in rows] == [30, 30, 30]
        assert rows[0]['ongoing'] and rows[0]['ended_at'] is None
        assert rows[1]['started_at'] == (base + timedelta(seconds=90)).isoformat()
        assert rows[1]['ended_at'] == (base + timedelta(seconds=150)).isoformat()
        assert rows[2]['ended_at'] == rows[1]['started_at']


def test_gap_and_stale_history_do_not_extend_outage_or_uptime(client, owner, cloud):
    client.put(PATH, headers=owner, json=CONFIG)
    base = now()
    with SessionLocal() as db:
        owner_id = db.query(DeyeConnection).one().user_id
        record = recorder(db, owner_id, base)
        record(0, 'down')
        record(30, 'down')
        stale = deye_grid.periods(db, owner_id, '123', current=base + timedelta(seconds=200))['items'][0]
        assert stale['monitoring_interrupted'] and not stale['ongoing']
        assert stale['ended_at'] == (base + timedelta(seconds=30)).isoformat()
        assert stale['confirmed_seconds'] == 30
        record(300, 'down')
        record(330, 'down')
        record(360, 'unknown')
        record(390, 'unknown')
        record(420)
        final = record(450)
        assert final['current_uptime_seconds'] == 30
        rows = deye_grid.periods(db, owner_id, '123', current=base + timedelta(seconds=450))['items']
        assert [r['state'] for r in rows] == ['up', 'down', 'down']
        assert [r['confirmed_seconds'] for r in rows] == [30, 30, 30]
        assert rows[2]['ended_at'] == (base + timedelta(seconds=30)).isoformat()
        assert rows[1]['started_at'] == (base + timedelta(seconds=300)).isoformat()
        assert db.query(DeyeGridPeriod).filter_by(state='unknown').count() == 0
        history = db.get(DeyeGridHistory, (owner_id, '123')).history
        assert deye_grid.public(history, base + timedelta(seconds=600))['current_uptime_seconds'] is None


def test_legacy_totals_do_not_fabricate_old_periods(client, owner, cloud):
    client.put(PATH, headers=owner, json=CONFIG)
    base = now()
    with SessionLocal() as db:
        owner_id = db.query(DeyeConnection).one().user_id
        db.add(DeyeGridHistory(user_id=owner_id, station_id='123', history={
            'started_at': (base - timedelta(days=5)).isoformat(), 'poll_at': base.isoformat(),
            'sample_at': base.isoformat(), 'state': 'up', 'eligible': True,
            'tracking_from': base.isoformat(),
            'up_seconds': 1000, 'down_seconds': 60}))
        db.commit()
        record = recorder(db, owner_id, base)
        result = record(30)
        assert result['uptime_seconds'] == 1030 and result['downtime_seconds'] == 60
        assert result['current_uptime_seconds'] == 0
        assert record(60)['current_uptime_seconds'] == 30
        rows = deye_grid.periods(db, owner_id, '123')['items']
        assert len(rows) == 1 and rows[0]['started_at'] == (base + timedelta(seconds=30)).isoformat()


def test_missing_readings_do_not_create_periods_or_restorations(client, owner, cloud):
    client.put(PATH, headers=owner, json=CONFIG)
    base = now()
    with SessionLocal() as db:
        owner_id = db.query(DeyeConnection).one().user_id
        record = recorder(db, owner_id, base)
        record(0, 'unknown')
        record(30, 'unknown')
        assert db.query(DeyeGridPeriod).count() == 0
        record(60, 'down')
        record(90, 'down')
        result = record(120, 'unknown')
        assert result['downtime_seconds'] == 30 and result['uptime_seconds'] == 0
        assert result['checked_at'] == (base + timedelta(seconds=120)).isoformat()
        assert db.query(DeyeGridPeriod).count() == 1
        period = db.query(DeyeGridPeriod).one()
        from airlink.security import aware
        assert aware(period.ended_at) == base + timedelta(seconds=90)
        assert 'active_period' not in db.get(DeyeGridHistory, (owner_id, '123')).history
        record(150, 'up')
        assert db.query(DeyeGridPeriod).count() == 2
        assert db.query(DeyeGridPeriod).filter_by(state='unknown').count() == 0


def test_delayed_samples_do_not_backfill_before_new_period_tracking(client, owner, cloud):
    client.put(PATH, headers=owner, json=CONFIG)
    base = now()
    with SessionLocal() as db:
        owner_id = db.query(DeyeConnection).one().user_id
        db.add(DeyeGridHistory(user_id=owner_id, station_id='123', history={
            'started_at': base.isoformat(), 'poll_at': base.isoformat(),
            'sample_at': base.isoformat(), 'tracking_from': base.isoformat(),
            'state': 'up', 'eligible': True, 'up_seconds': 1000}))
        db.commit()
        record = recorder(db, owner_id, base)
        record(30, sample_seconds=0)
        assert record(60, sample_seconds=20)['current_uptime_seconds'] == 0
        assert record(90, sample_seconds=50)['current_uptime_seconds'] == 20
        assert db.query(DeyeGridPeriod).one().confirmed_seconds == 20


def test_history_api_paginates_without_cloud_calls_and_enforces_sharing(client, owner, cloud):
    client.put(PATH, headers=owner, json=CONFIG)
    base = now()
    with SessionLocal() as db:
        owner_id = db.query(DeyeConnection).one().user_id
        record = recorder(db, owner_id, base)
        for i in range(28):
            record(i * 10, 'unknown')
            record(i * 10 + 1, 'up' if i % 2 else 'down')
    calls = len(cloud)
    url = PATH + '/stations/123/grid-history'
    first = client.get(url, headers=owner)
    assert first.status_code == 200
    assert len(first.json()['items']) == 25 and first.json()['has_more']
    second = client.get(url + '?page=2', headers=owner).json()
    assert len(second['items']) == 3 and not second['has_more']
    assert all(row['state'] in ('up', 'down') for row in first.json()['items'] + second['items'])
    assert not {r['id'] for r in first.json()['items']} & {r['id'] for r in second['items']}
    assert len(cloud) == calls
    assert client.get(PATH + '/stations/999/grid-history', headers=owner).json()['items'] == []
    assert client.get(url + '?page=0', headers=owner).status_code == 422
    assert client.get(PATH + '/stations/invalid/grid-history', headers=owner).status_code == 422
    viewer_id, viewer = user(client, owner, 'viewer', 'grid-viewer')
    assert client.get(url, headers=viewer).status_code == 403
    client.put(PATH + '/sharing/' + viewer_id, headers=owner, json={'enabled': True})
    assert client.get(url, headers=viewer).json()['items'] == first.json()['items']
    client.put(PATH + '/sharing/' + viewer_id, headers=owner, json={'enabled': False})
    assert client.get(url, headers=viewer).status_code == 403
    _, other = user(client, owner, 'owner', 'other-grid-owner')
    client.put(PATH, headers=other, json={**CONFIG, 'account': 'other@example.invalid'})
    assert client.get(url, headers=other).json()['items'] == []
    client.cookies.clear()
    assert client.get(url).status_code == 401


def test_periods_clear_with_account_change_and_disconnect(client, owner, cloud):
    client.put(PATH, headers=owner, json=CONFIG)
    with SessionLocal() as db:
        owner_id = db.query(DeyeConnection).one().user_id
        recorder(db, owner_id, now())(0)
    client.put(PATH, headers=owner, json=CONFIG)
    with SessionLocal() as db:
        assert db.query(DeyeGridPeriod).count() == 1
    client.put(PATH, headers=owner, json={**CONFIG, 'account': 'changed@example.invalid'})
    with SessionLocal() as db:
        assert db.query(DeyeGridPeriod).count() == 0
        recorder(db, owner_id, now())(0, 'down')
    client.delete(PATH, headers=owner)
    with SessionLocal() as db:
        assert db.query(DeyeGridPeriod).count() == 0


def test_period_migration_preserves_saved_totals_and_cascades(tmp_path):
    import importlib.util
    from pathlib import Path
    from sqlalchemy import create_engine, text, inspect
    from alembic.migration import MigrationContext
    from alembic.operations import Operations
    engine = create_engine('sqlite:///' + str(tmp_path / 'grid-periods.sqlite'))
    with engine.begin() as connection:
        connection.execute(text('PRAGMA foreign_keys=ON'))
        connection.execute(text('CREATE TABLE deye_grid_history (user_id VARCHAR(36), station_id VARCHAR(20), history JSON, PRIMARY KEY (user_id, station_id))'))
        connection.execute(text('INSERT INTO deye_grid_history VALUES (:owner, :station, :history)'),
                           {'owner': 'owner', 'station': '123', 'history': '{"up_seconds":1000}'})
        spec = importlib.util.spec_from_file_location('period_migration', Path(__file__).resolve().parents[1] /
            'database/versions/a09cd825a436_deye_grid_periods.py')
        migration = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(migration)
        migration.op = Operations(MigrationContext.configure(connection))
        migration.upgrade()
        assert 'deye_grid_periods' in inspect(connection).get_table_names()
        assert connection.execute(text('SELECT history FROM deye_grid_history')).scalar() == '{"up_seconds":1000}'
        connection.execute(text("INSERT INTO deye_grid_periods VALUES ('event', 'owner', '123', 'up', CURRENT_TIMESTAMP, NULL, CURRENT_TIMESTAMP, 0)"))
        connection.execute(text("DELETE FROM deye_grid_history WHERE user_id='owner'"))
        assert connection.execute(text('SELECT COUNT(*) FROM deye_grid_periods')).scalar() == 0
        migration.downgrade()
        assert 'deye_grid_history' in inspect(connection).get_table_names()
    engine.dispose()
