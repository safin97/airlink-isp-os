import asyncio
from datetime import timedelta
from types import SimpleNamespace
from unittest.mock import AsyncMock

import fakeredis
import pytest
from sqlalchemy import select

from airlink import api
from airlink.db import SessionLocal
from airlink.models import Device, DeviceOutage, Metric, now
from airlink.security import aware, cipher
from monitoring import worker
from test_api import tower, device


def setup_device(client, owner, monkeypatch):
    did = device(client, owner, tower(client, owner))
    monkeypatch.setattr(worker, 'cache', fakeredis.FakeRedis())
    clock = [now()]
    monkeypatch.setattr(worker, 'now', lambda: clock[0])
    monkeypatch.setattr(api, 'now', lambda: clock[0])
    return did, clock


async def check(did):
    await worker.poll_availability(did, asyncio.Semaphore(1))


def test_fast_offline_threshold_and_immediate_recovery_without_telemetry(client, owner, monkeypatch):
    did, clock = setup_device(client, owner, monkeypatch)
    probe = AsyncMock(return_value=True)
    monkeypatch.setattr(worker, 'availability_probe', probe)
    asyncio.run(check(did))
    assert client.get('/api/devices', headers=owner).json()[0]['status'] == 'online'
    start = clock[0] + timedelta(seconds=10)
    probe.return_value = False
    for i in range(3):
        clock[0] = start + timedelta(seconds=i * 10)
        asyncio.run(check(did))
        row = client.get('/api/devices', headers=owner).json()[0]
        assert row['status'] == ('offline' if i == 2 else 'online')
        assert row['last_poll'] is None  # A ping never fabricates telemetry freshness.
        assert row['failures'] == i + 1
    probe.return_value = True
    clock[0] += timedelta(seconds=10)
    asyncio.run(check(did))
    for path in ['devices', 'towers']:
        assert client.get('/api/' + path, headers=owner).json()[0]['status'] == 'online'
    assert client.get('/api/dashboard', headers=owner).json()['online'] == 1
    with SessionLocal() as db:
        row = db.get(Device, did)
        assert row.failures == 0 and row.down_since is None
        assert aware(row.last_success) == clock[0]
        outages = list(db.scalars(select(DeviceOutage).where(DeviceOutage.device_id == did)))
        assert len(outages) == 1
        assert aware(outages[0].started_at) == start
        assert aware(outages[0].ended_at) == clock[0]
        assert list(db.scalars(select(Metric))) == []
    asyncio.run(check(did))
    with SessionLocal() as db:
        assert len(list(db.scalars(select(DeviceOutage)))) == 1


def test_fast_status_expires_independently_of_long_telemetry_interval(client, owner, monkeypatch):
    did, clock = setup_device(client, owner, monkeypatch)
    monkeypatch.setattr(worker, 'availability_probe', AsyncMock(return_value=True))
    with SessionLocal() as db:
        db.get(Device, did).poll_interval = 3600
        db.commit()
    asyncio.run(check(did))
    clock[0] += timedelta(seconds=61)
    assert client.get('/api/devices', headers=owner).json()[0]['status'] == 'offline'
    assert client.get('/api/towers', headers=owner).json()[0]['status'] == 'offline'


@pytest.mark.parametrize('up', [True, False])
def test_slow_poll_cannot_overwrite_newer_availability(client, owner, monkeypatch, up):
    did, clock = setup_device(client, owner, monkeypatch)
    monkeypatch.setattr(worker, 'availability_probe', AsyncMock(return_value=up))
    with SessionLocal() as db:
        db.get(Device, did).failure_threshold = 1
        db.commit()

    async def run():
        started, release = asyncio.Event(), asyncio.Event()
        async def ping(*args, **kwargs):
            started.set()
            await release.wait()
            return not up
        monkeypatch.setattr(worker, 'ping', ping)
        slow = asyncio.create_task(worker.poll(did, asyncio.Semaphore(1)))
        await started.wait()
        clock[0] += timedelta(seconds=1)
        await check(did)
        release.set()
        clock[0] += timedelta(seconds=1)
        await slow
    asyncio.run(run())
    with SessionLocal() as db:
        row = db.get(Device, did)
        assert row.status == ('online' if up else 'offline')
        assert row.failures == (0 if up else 1)
        assert row.last_poll is not None
        assert row.last_availability_check is not None


@pytest.mark.parametrize('change', ['address', 'disable', 'delete'])
def test_fast_check_discards_configuration_changes(client, owner, monkeypatch, change):
    did, _ = setup_device(client, owner, monkeypatch)
    async def probe(*args):
        with SessionLocal() as db:
            row = db.get(Device, did)
            if change == 'address':
                row.ip_address = '192.0.2.222'
            elif change == 'disable':
                row.enabled = False
            else:
                db.delete(row)
            db.commit()
        return True
    monkeypatch.setattr(worker, 'availability_probe', probe)
    asyncio.run(check(did))
    with SessionLocal() as db:
        row = db.get(Device, did)
        assert row is None or (row.last_availability_check is None and row.status == 'unknown')


def test_probe_error_does_not_claim_device_failure(client, owner, monkeypatch):
    did, _ = setup_device(client, owner, monkeypatch)
    monkeypatch.setattr(worker, 'availability_probe', AsyncMock(side_effect=OSError('ping missing')))
    asyncio.run(check(did))
    with SessionLocal() as db:
        row = db.get(Device, did)
        assert row.last_availability_check is None and row.failures == 0
    assert not worker.cache.exists('availability:' + did)


@pytest.mark.parametrize('source', ['ping', 'snmp', 'tcp', 'none'])
def test_probe_uses_short_ping_then_bounded_fallbacks(monkeypatch, source):
    row = SimpleNamespace(id='radio', ip_address='192.0.2.1')
    ping = AsyncMock(return_value=source == 'ping')
    snmp = AsyncMock(return_value=source == 'snmp')
    tcp = AsyncMock(return_value=source == 'tcp')
    monkeypatch.setattr(worker, 'ping', ping)
    monkeypatch.setattr(worker, 'snmp_reachable', snmp)
    monkeypatch.setattr(worker, 'tcp_reachable', tcp)
    encrypted = cipher().encrypt(b'{"version":"2c","community":"public"}').decode()
    result = asyncio.run(worker.availability_probe(row, encrypted,
        {'enabled': True, 'protocol': 'http', 'port': 8080}))
    assert result == (source != 'none')
    ping.assert_awaited_once_with('192.0.2.1', 0, timeout=1)
    if source == 'ping':
        snmp.assert_not_awaited()
        tcp.assert_not_awaited()
    else:
        snmp.assert_awaited_once()
        tcp.assert_awaited_once_with('192.0.2.1', 8080)


def test_probe_cancellation_cleans_up_network_tasks(monkeypatch):
    monkeypatch.setattr(worker, 'ping', AsyncMock(return_value=False))
    async def run():
        entered = asyncio.Event()
        stopped = asyncio.Event()
        async def tcp(*args):
            entered.set()
            try:
                await asyncio.Event().wait()
            finally:
                stopped.set()
        monkeypatch.setattr(worker, 'tcp_reachable', tcp)
        task = asyncio.create_task(worker.availability_probe(
            SimpleNamespace(ip_address='192.0.2.1'), None, {'enabled': True}))
        await entered.wait()
        task.cancel()
        with pytest.raises(asyncio.CancelledError):
            await task
        assert stopped.is_set()
        assert asyncio.all_tasks() == {asyncio.current_task()}
    asyncio.run(run())


def test_fresh_ping_does_not_refresh_old_snmp_or_cpu_readings(client, owner, monkeypatch):
    from monitoring import alerts
    from airlink.models import Alert
    did, clock = setup_device(client, owner, monkeypatch)
    monkeypatch.setattr(alerts, 'now', lambda: clock[0])
    profile = client.post('/api/snmp-profiles/discovery-public', headers=owner,
                          json={'version': '2c'}).json()['id']
    with SessionLocal() as db:
        row = db.get(Device, did)
        row.snmp_profile_id = profile
        row.last_poll = clock[0] - timedelta(minutes=10)
        db.add(Metric(device_id=did, collected_at=row.last_poll,
                      values={'snmp_up': True, 'cpu_percent': 99}))
        db.commit()
    monkeypatch.setattr(worker, 'availability_probe', AsyncMock(return_value=True))
    asyncio.run(check(did))
    row = client.get('/api/devices', headers=owner).json()[0]
    assert row['status'] == 'online' and row['snmp_status'] == 'stale'
    with SessionLocal() as db:
        alerts.evaluate(db, db.get(Device, did), db.scalar(select(Metric)))
        db.commit()
        assert [a.kind for a in db.scalars(select(Alert))] == ['stale']


def test_edit_resets_availability_for_changed_address(client, owner, monkeypatch):
    did, _ = setup_device(client, owner, monkeypatch)
    monkeypatch.setattr(worker, 'availability_probe', AsyncMock(return_value=True))
    asyncio.run(check(did))
    with SessionLocal() as db:
        row = db.get(Device, did)
        data = {'tower_id': row.tower_id, 'name': row.name, 'ip_address': '192.0.2.222'}
    response = client.put('/api/devices/' + did, headers=owner, json=data)
    assert response.status_code == 200
    assert response.json()['last_availability_check'] is None
    assert response.json()['status'] == 'offline'


def test_additive_migration_preserves_inventory_and_supports_preadded_column(tmp_path):
    import importlib.util
    from pathlib import Path
    from alembic.migration import MigrationContext
    from alembic.operations import Operations
    from sqlalchemy import create_engine, inspect, text
    path = Path(__file__).resolve().parents[1] / 'database/versions/b32e647ea923_fast_availability.py'
    spec = importlib.util.spec_from_file_location('fast_availability_migration', path)
    migration = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(migration)
    engine = create_engine('sqlite:///' + str(tmp_path / 'upgrade.sqlite'))
    with engine.begin() as connection:
        connection.execute(text('CREATE TABLE devices (id TEXT PRIMARY KEY, status TEXT)'))
        connection.execute(text("INSERT INTO devices VALUES ('radio', 'online')"))
        with Operations.context(MigrationContext.configure(connection)):
            migration.upgrade()
            migration.upgrade()
        assert 'last_availability_check' in {column['name'] for column in inspect(connection).get_columns('devices')}
        assert connection.execute(text('SELECT status, last_availability_check FROM devices')).one() == ('online', None)
    engine.dispose()


def test_quick_snmp_probe_reads_one_oid_and_closes_on_cancel(monkeypatch):
    from monitoring import snmp
    from unittest.mock import Mock
    engine = Mock()
    monkeypatch.setattr(snmp, 'SnmpEngine', Mock(return_value=engine))
    target = AsyncMock(return_value=object())
    monkeypatch.setattr(snmp.UdpTransportTarget, 'create', target)
    get = AsyncMock(return_value=(None, 0, 0, [(snmp.UPTIME, 100)]))
    monkeypatch.setattr(snmp, 'get_cmd', get)
    monkeypatch.setattr(snmp, 'read_table', AsyncMock(side_effect=AssertionError('No telemetry walks')))
    assert asyncio.run(snmp.reachable('192.0.2.1', {'version': '2c', 'community': 'public'}))
    target.assert_awaited_once_with(('192.0.2.1', 161), timeout=1, retries=0)
    assert get.await_count == 1
    engine.close_dispatcher.assert_called_once()

    async def run():
        started = asyncio.Event()
        async def request(*args, **kwargs):
            started.set()
            await asyncio.Event().wait()
        monkeypatch.setattr(snmp, 'get_cmd', request)
        task = asyncio.create_task(snmp.reachable('192.0.2.1', {'version': '2c', 'community': 'public'}))
        await started.wait()
        task.cancel()
        with pytest.raises(asyncio.CancelledError):
            await task
        assert engine.close_dispatcher.call_count == 2
    asyncio.run(run())
