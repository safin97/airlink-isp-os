"""Read-only DB ingestion, resident CUDA/NumPy analytics, atomic Redis publication."""
import json
import logging
import math
import os
import signal
import threading
import time
from datetime import datetime, timezone

import numpy as np
from redis import Redis
from sqlalchemy import select, text

from .analytics_engine import Engine, readings, FIELDS, HOURS
from .analytics_cache import KEY, STATUS_KEY, MAX_AGE
from .config import settings
from .db import SessionLocal
from .models import Device, Metric

log = logging.getLogger(__name__)


def number(value):
    if isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value) and 0 <= value <= 1e15:
        return float(value)
    return float('nan')


def numeric(row, ordinal):
    _, _, stamp, icmp, interfaces, cpu, memory = row
    if stamp.tzinfo is None:
        stamp = stamp.replace(tzinfo=timezone.utc)
    traffic = []
    interfaces = interfaces if isinstance(interfaces, dict) else {}
    for direction in ('rx', 'tx'):
        values = [number(i.get(direction + '_bps')) for i in interfaces.values() if isinstance(i, dict)]
        values = [v for v in values if math.isfinite(v)]
        traffic.append(sum(values) if values else float('nan'))
    return [ordinal, stamp.timestamp(), float(icmp) if isinstance(icmp, bool) else float('nan'),
            *traffic, number(cpu), number(memory)]


class Worker:
    def __init__(self):
        self.engine = None
        self.ids, self.seen, self.latest = {}, {}, {}
        self.last_ingest = self.last_rebuild = 0
        self.cache = Redis.from_url(settings.redis_url, decode_responses=True,
                                   socket_connect_timeout=2, socket_timeout=2)
        self.stop = threading.Event()

    def reset(self):
        self.engine = Engine(os.getenv('AIRLINK_ANALYTICS_BACKEND', 'auto'),
            int(os.getenv('AIRLINK_GPU_MEMORY_MIB', '1024')),
            int(os.getenv('AIRLINK_ANALYTICS_MAX_ROWS', '4000000')))
        self.ids, self.seen, self.latest = {}, {}, {}
        self.last_ingest = 0

    def ingest(self, stamp):
        cutoff = stamp - 86400
        self.engine.expire(cutoff)
        self.seen = {key: ts for key, ts in self.seen.items() if ts >= cutoff}
        since = max(cutoff, self.last_ingest - 300)
        started = time.perf_counter()
        with SessionLocal() as db:
            if db.bind.dialect.name == 'postgresql':
                db.execute(text('SET TRANSACTION READ ONLY'))
                db.execute(text("SET LOCAL statement_timeout = '60s'"))
            inventory = db.scalars(select(Device.id)).all()
            for device in inventory:
                if device not in self.ids:
                    self.ids[device] = len(self.ids)
            if len(self.ids) > 50000:
                raise MemoryError('Analytics inventory limit exceeded')
            fields = Metric.values
            query = select(Metric.id, Metric.device_id, Metric.collected_at,
                fields['icmp_up'].as_boolean(), fields['interfaces'], fields['cpu_percent'], fields['memory_percent']).where(
                    Metric.collected_at >= datetime.fromtimestamp(since, timezone.utc),
                    Metric.collected_at <= datetime.fromtimestamp(stamp, timezone.utc))
            batch = []
            for row in db.execute(query.execution_options(yield_per=4096)):
                if row.id in self.seen or row.device_id not in self.ids:
                    continue
                values = numeric(row, self.ids[row.device_id])
                self.seen[row.id] = values[1]
                if values[1] >= self.latest.get(row.device_id, [0, 0])[1]:
                    self.latest[row.device_id] = values
                batch.append(values)
                if len(batch) == 8192:
                    self.engine.append(batch)
                    batch = []
            self.engine.append(batch)
        self.last_ingest = stamp
        return inventory, (time.perf_counter() - started) * 1000

    def tick(self):
        self.cache.ping()  # do not scan history when results cannot be published
        started = time.perf_counter()
        stamp = time.time()
        # Periodic authoritative reload reconciles late commits, retention and restores.
        if self.engine is None or stamp - self.last_rebuild >= 900:
            self.reset()
            self.last_rebuild = stamp
        inventory, ingest_ms = self.ingest(stamp)
        aggregate = self.engine.aggregate(len(self.ids), stamp - 86400, stamp)
        payload = {}
        for device in inventory:
            values = aggregate[self.ids[device]]
            result = readings(values.sum(axis=0))
            result['hours'] = []
            for hour in range(int((stamp - 86400) // 3600), int(stamp // 3600) + 1):
                bucket = readings(values[hour % HOURS])
                if bucket['rows']:
                    result['hours'].append({'timestamp': hour * 3600, **bucket})
            result['anomalies'] = []
            latest = self.latest.get(device)
            if latest and stamp - latest[1] < 300:
                for k, field in enumerate(FIELDS):
                    value, baseline = latest[k + 3], result[field]
                    sd = baseline['stddev']
                    if baseline['count'] >= 30 and sd and math.isfinite(value):
                        score = (value - baseline['mean']) / sd
                        if score >= 3:
                            result['anomalies'].append({'field': field, 'z_score': round(score, 3),
                                'value': value, 'observed_at': latest[1], 'method': '24h_population_z_score'})
            payload[device] = json.dumps(result, allow_nan=False, separators=(',', ':'))
            payload['availability:' + device] = json.dumps([result['observations'], result['successes']])
        meta = {'version': 1, 'as_of': stamp, 'window_seconds': 86400,
                'backend': self.engine.last['backend']}
        status = {**self.engine.last, 'status': 'ready', 'observed_at': time.time(),
                  'as_of': stamp, 'ingest_ms': ingest_ms,
                  'cycle_ms': (time.perf_counter() - started) * 1000}
        payload['_meta'] = json.dumps(meta)
        with self.cache.pipeline(transaction=True) as pipe:
            pipe.delete(KEY)
            pipe.hset(KEY, mapping=payload)
            pipe.expire(KEY, MAX_AGE)
            pipe.set(STATUS_KEY, json.dumps(status, allow_nan=False), ex=MAX_AGE)
            pipe.execute()
        log.info('analytics backend=%s rows=%d compute_ms=%.2f ingest_ms=%.2f',
                 status['backend'], self.engine.rows, status['compute_ms'], ingest_ms)
        return status

    def run(self):
        while not self.stop.is_set():
            try:
                self.tick()
            except Exception as exc:
                log.exception('Analytics unavailable; API retains SQL fallback')
                self.engine = None
                try:
                    with self.cache.pipeline(transaction=True) as pipe:
                        pipe.delete(KEY)
                        pipe.set(STATUS_KEY, json.dumps({'status': 'unavailable', 'backend': 'sql',
                            'observed_at': time.time(), 'fallback_reason': type(exc).__name__}), ex=MAX_AGE)
                        pipe.execute()
                except Exception:
                    log.warning('Analytics status cache unavailable')
            self.stop.wait(max(5, int(os.getenv('AIRLINK_ANALYTICS_INTERVAL', '15'))))


def main():
    logging.basicConfig(level=logging.INFO)
    worker = Worker()
    for signum in (signal.SIGTERM, signal.SIGINT):
        signal.signal(signum, lambda *_: worker.stop.set())
    worker.run()


if __name__ == '__main__':
    main()
