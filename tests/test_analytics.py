import json
import math
import time
from datetime import timedelta
import numpy as np
import pytest
from redis.exceptions import ConnectionError
from airlink import api, analytics_cache
from airlink.analytics_engine import Engine, cpu_aggregate, readings
from airlink.analytics_worker import Worker, numeric
from airlink.db import SessionLocal
from airlink.models import Metric, now
from test_api import user, tower, device


def test_reference_missing_values_window_and_hour_boundaries():
    e = Engine('cpu')
    e.append([[0, 3600, 1, 10, 20, 25, 50], [0, 3601, 0, 30, float('nan'), 75, 100],
              [1, 7200, float('nan'), 0, 0, 0, 0], [0, 3599, 1, 999, 999, 1, 1],
              [0, 7201, 1, 999, 999, 1, 1]])
    out = e.aggregate(2, 3600, 7200)
    d = readings(out[0].sum(axis=0))
    assert (d['rows'], d['observations'], d['successes']) == (2, 2, 1)
    assert d['rx_bps'] == {'count': 2, 'mean': 20, 'stddev': 10}
    assert d['tx_bps']['count'] == 1
    assert readings(out[1].sum(axis=0))['observations'] == 0
    assert out[0, 1, 0] == 2 and out[1, 2, 0] == 1


def test_bounds_expiration_and_bad_identity():
    e = Engine('cpu', max_rows=2)
    e.append([[0, 1, 1, 0, 0, 0, 0]])
    e.append([[0, 2, 1, 0, 0, 0, 0]])
    with pytest.raises(MemoryError):
        e.append([[0, 3, 1, 0, 0, 0, 0]])
    e.expire(2)
    assert e.rows == 1
    with pytest.raises(ValueError):
        e.aggregate(0, 0, 3)


def test_cuda_error_falls_back_to_exact_cpu(monkeypatch):
    e = Engine('cpu')
    e.append([[0, 1, 1, 10, 20, 30, 40]])
    e.cp = object()
    e.choice = 'cuda'
    monkeypatch.setattr(e, '_gpu', lambda *args: (_ for _ in ()).throw(RuntimeError('device lost')))
    np.testing.assert_array_equal(e.aggregate(1, 0, 2), cpu_aggregate(e.chunks, 1, 0, 2))
    assert e.last['backend'] == 'cpu' and e.last['cuda_available'] is False
    assert 'device lost' in e.reason


def test_numeric_projection_preserves_missing_and_real_zeros():
    row = (1, 'dev', now(), False, {'1': {'rx_bps': 0, 'tx_bps': -1},
        '2': {'rx_bps': 50, 'tx_bps': 'bad'}}, None, float('inf'))
    value = numeric(row, 4)
    assert value[0] == 4 and value[2] == 0 and value[3] == 50
    assert all(math.isnan(v) for v in value[4:])


def test_worker_incremental_dedup_scoping_and_cache_fallback(client, owner, monkeypatch):
    monkeypatch.setenv('AIRLINK_ANALYTICS_BACKEND', 'cpu')
    mid, manager = user(client, owner, 'manager')
    first = device(client, owner, tower(client, owner, manager=mid))
    private = device(client, owner, tower(client, owner, name='Private'), '192.0.2.2')
    with SessionLocal() as db:
        db.add_all([Metric(device_id=first, collected_at=now()-timedelta(seconds=60),
            values={'icmp_up': True, 'interfaces': {'1': {'rx_bps': 100}}}),
            Metric(device_id=private, collected_at=now()-timedelta(seconds=60), values={'icmp_up': False})])
        db.commit()
    worker = Worker()
    worker.cache = api.cache
    worker.tick()
    worker.tick()
    assert worker.engine.rows == 2
    response = client.get('/api/analytics', headers=manager)
    assert response.status_code == 200, response.text
    assert list(response.json()['devices']) == [first]
    assert client.get('/api/analytics?device_id='+private, headers=manager).status_code == 404
    assert client.get('/api/analytics').status_code in (401, 403)
    summary = client.get('/api/dashboard', headers=manager).json()
    assert summary['sample_count'] == 1 and summary['availability_24h'] == 100
    assert summary['analytics_as_of'] is not None
    assert client.get('/api/system/acceleration', headers=owner).json()['backend'] == 'cpu'
    # Cache staleness never replaces authoritative measurements with zero.
    api.cache.hset(analytics_cache.KEY, '_meta', json.dumps({'version':1, 'as_of':time.time()-100}))
    summary = client.get('/api/dashboard', headers=manager).json()
    assert summary['sample_count'] == 1 and summary['availability_24h'] == 100
    assert summary['analytics_as_of'] is None
    assert client.get('/api/analytics', headers=manager).status_code == 503


def test_cache_unavailable_malformed_and_missing_device(client):
    assert analytics_cache.read(api.cache, ['missing']) is None
    api.cache.hset(analytics_cache.KEY, '_meta', '{bad')
    assert analytics_cache.read(api.cache, []) is None
    class Offline:
        def hmget(self, *args): raise ConnectionError('offline')
    assert analytics_cache.read(Offline(), []) is None


def test_restricted_viewer_cannot_read_analytics(client, owner):
    _, viewer = user(client, owner, 'viewer')
    client.put('/api/access-roles/builtin:viewer', headers=owner,
        json={'name':'Limited', 'sections':['alerts'], 'editable_sections':[], 'deletable_sections':[]})
    assert client.get('/api/analytics', headers=viewer).status_code == 403
