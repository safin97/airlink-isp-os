"""Network waits must not reserve database connections for the expanded scheduler."""
import asyncio
from contextlib import contextmanager

import fakeredis
import pytest
from sqlalchemy import select

from airlink.db import SessionLocal
from airlink.models import Device, Metric
from monitoring import worker


@pytest.mark.parametrize('change', [None, 'address', 'disabled'])
def test_poll_releases_database_during_probes_and_rechecks_inventory(client, owner, monkeypatch, change):
    tower = client.post('/api/towers', headers=owner, json={
        'name': 'North', 'api_enabled': True, 'api_username': 'monitor',
        'api_password': 'test-secret'}).json()['id']
    profile = client.post('/api/snmp-profiles/discovery-public', headers=owner,
                          json={'version': '2c'}).json()['id']
    did = client.post('/api/devices', headers=owner, json={
        'tower_id': tower, 'name': 'Radio', 'ip_address': '192.0.2.1',
        'snmp_profile_id': profile}).json()['id']
    active = []
    calls = []

    @contextmanager
    def session():
        with SessionLocal() as db:
            active.append(db)
            try:
                yield db
            finally:
                active.remove(db)

    async def ping(*args, **kwargs):
        assert not active
        calls.append('ping')
        if change:
            with SessionLocal() as db:
                row = db.get(Device, did)
                if change == 'address':
                    row.ip_address = '192.0.2.2'
                else:
                    row.enabled = False
                db.commit()
        return True

    async def snmp(*args, **kwargs):
        assert not active
        calls.append('snmp')
        return {'snmp_up': True}

    async def api(*args, **kwargs):
        assert not active
        calls.append('api')
        return {}

    monkeypatch.setattr(worker, 'SessionLocal', session)
    monkeypatch.setattr(worker, 'cache', fakeredis.FakeRedis())
    monkeypatch.setattr(worker, 'ping', ping)
    monkeypatch.setattr(worker, 'collect', snmp)
    monkeypatch.setattr(worker, 'collect_api', api)

    async def run():
        await worker.poll(did, asyncio.Semaphore(1))

    asyncio.run(run())
    assert calls == ['ping', 'snmp', 'api']
    assert not active
    with SessionLocal() as db:
        row = db.get(Device, did)
        readings = list(db.scalars(select(Metric).where(Metric.device_id == did)))
        if change:
            assert row.last_poll is None and readings == []
        else:
            assert row.status == 'online' and row.last_poll is not None
            assert len(readings) == 1
            assert readings[0].values['icmp_up'] is True
            assert readings[0].values['snmp_up'] is True
            assert readings[0].values['api_up'] is True
