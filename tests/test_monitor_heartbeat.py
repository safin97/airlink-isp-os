import asyncio
from datetime import datetime, timedelta, timezone
from types import SimpleNamespace
from unittest.mock import MagicMock

import pytest

from monitoring import worker


def setup(monkeypatch, devices=()):
    database = MagicMock()
    cache = MagicMock()
    rows = list(devices)
    database.return_value.__enter__.return_value.execute.return_value.all.side_effect = lambda: list(rows)
    monkeypatch.setattr(worker, 'SessionLocal', database)
    monkeypatch.setattr(worker, 'cache', cache)
    clock = [datetime(2026, 12, 16, tzinfo=timezone.utc)]
    monkeypatch.setattr(worker, 'now', lambda: clock[0])
    original_wait, original_sleep = asyncio.wait, asyncio.sleep

    async def wait(tasks, timeout, return_when):
        assert timeout in (1, 5) and return_when == asyncio.FIRST_COMPLETED
        result = await original_wait(tasks, timeout=.001, return_when=return_when)
        clock[0] += timedelta(seconds=timeout)
        return result

    async def sleep(seconds):
        assert seconds in (1, 5)
        clock[0] += timedelta(seconds=seconds)
        await original_sleep(0)

    monkeypatch.setattr(worker.asyncio, 'wait', wait)
    monkeypatch.setattr(worker.asyncio, 'sleep', sleep)
    return database, cache, rows, clock


def device(id, interval=15, last_poll=None):
    return SimpleNamespace(id=id, poll_interval=interval, last_poll=last_poll)


async def stop(task):
    task.cancel()
    with pytest.raises(asyncio.CancelledError):
        await task
    assert asyncio.all_tasks() == {asyncio.current_task()}


def test_fast_device_repolled_while_slow_device_is_still_running(monkeypatch):
    database, cache, rows, clock = setup(monkeypatch, [device('fast'), device('slow')])

    async def scenario():
        repeated = asyncio.Event()
        slow_started = asyncio.Event()
        slow_stopped = asyncio.Event()
        fast_checks = []
        active = set()

        async def poll(id, semaphore):
            assert id not in active
            active.add(id)
            try:
                if id == 'slow':
                    slow_started.set()
                    await asyncio.Event().wait()
                else:
                    fast_checks.append(clock[0])
                    rows[0].last_poll = clock[0]
                    if len(fast_checks) == 2:
                        repeated.set()
            finally:
                active.remove(id)
                if id == 'slow':
                    slow_stopped.set()

        monkeypatch.setattr(worker, 'poll', poll)
        task = asyncio.create_task(worker.monitor_devices(concurrency=2))
        try:
            await asyncio.wait_for(repeated.wait(), timeout=1)
            assert slow_started.is_set() and not slow_stopped.is_set()
            assert (fast_checks[1] - fast_checks[0]).total_seconds() >= 15
            assert cache.set.call_count >= 3
        finally:
            await stop(task)
        assert slow_stopped.is_set()

    asyncio.run(scenario())
    assert database.return_value.__enter__.return_value.execute.call_count == cache.set.call_count


@pytest.mark.parametrize('concurrency,availability', [(8, False), (32, False), (64, True)])
def test_large_inventory_stays_bounded_and_heartbeats_continue(monkeypatch, concurrency, availability):
    _, cache, _, _ = setup(monkeypatch, [device(str(i)) for i in range(400)])

    async def scenario():
        ready = asyncio.Event()
        started, stopped = [], []

        async def poll(id, semaphore):
            started.append(id)
            try:
                await asyncio.Event().wait()
            finally:
                stopped.append(id)

        def heartbeat(key, value, ex):
            assert key == ('health:availability' if availability else 'health:monitor') and ex == 180
            if cache.set.call_count == 3:
                ready.set()

        cache.set.side_effect = heartbeat
        monkeypatch.setattr(worker, 'poll_availability' if availability else 'poll', poll)
        task = asyncio.create_task(worker.monitor_devices(concurrency=concurrency, availability=availability))
        try:
            await asyncio.wait_for(ready.wait(), timeout=1)
            assert len(started) == concurrency
            assert len(asyncio.all_tasks()) == concurrency + 2  # caller, scheduler, bounded polls
        finally:
            await stop(task)
        assert sorted(started) == sorted(stopped)

    asyncio.run(scenario())


def test_empty_inventory_heartbeat_then_new_device_is_polled(monkeypatch):
    _, cache, rows, _ = setup(monkeypatch)

    async def scenario():
        polled = asyncio.Event()

        def heartbeat(*args, **kwargs):
            if cache.set.call_count == 2:
                rows.append(device('new'))

        async def poll(id, semaphore):
            assert id == 'new'
            polled.set()

        cache.set.side_effect = heartbeat
        monkeypatch.setattr(worker, 'poll', poll)
        task = asyncio.create_task(worker.monitor_devices())
        try:
            await asyncio.wait_for(polled.wait(), timeout=1)
        finally:
            await stop(task)

    asyncio.run(scenario())


@pytest.mark.parametrize('failure', ['database', 'redis'])
def test_readiness_failure_cancels_inflight_polls(monkeypatch, failure):
    database, cache, _, _ = setup(monkeypatch, [device('a'), device('b')])

    async def scenario():
        stopped = []

        async def poll(id, semaphore):
            try:
                await asyncio.Event().wait()
            finally:
                stopped.append(id)

        error = RuntimeError('unavailable')
        if failure == 'database':
            session = database.return_value.__enter__.return_value
            session.execute.side_effect = [session.execute.return_value, error]
        else:
            cache.set.side_effect = [None, error]
        monkeypatch.setattr(worker, 'poll', poll)
        with pytest.raises(RuntimeError, match='unavailable'):
            await worker.monitor_devices()
        assert sorted(stopped) == ['a', 'b']
        assert asyncio.all_tasks() == {asyncio.current_task()}

    asyncio.run(scenario())


@pytest.mark.parametrize('raises', [True, False])
def test_failed_or_discarded_poll_waits_its_interval_and_does_not_starve_others(monkeypatch, raises):
    _, _, rows, clock = setup(monkeypatch, [device('a'), device('b'), device('c')])

    async def scenario():
        repeated = asyncio.Event()
        calls = []

        async def poll(id, semaphore):
            calls.append((id, clock[0]))
            if id == 'a':
                if sum(key == 'a' for key, _ in calls) == 2:
                    repeated.set()
                if raises:
                    raise RuntimeError('failed before commit')
                return  # configuration change or another process owns the lock
            next(row for row in rows if row.id == id).last_poll = clock[0]

        monkeypatch.setattr(worker, 'poll', poll)
        task = asyncio.create_task(worker.monitor_devices(concurrency=1))
        try:
            await asyncio.wait_for(repeated.wait(), timeout=1)
            assert [key for key, _ in calls[:3]] == ['a', 'b', 'c']
            attempts = [at for key, at in calls if key == 'a']
            assert (attempts[1] - attempts[0]).total_seconds() >= 15
        finally:
            await stop(task)

    asyncio.run(scenario())


def test_oldest_due_first_and_removed_device_not_scheduled(monkeypatch):
    old = datetime(2026, 12, 15, tzinfo=timezone.utc)
    _, _, rows, _ = setup(monkeypatch, [device('newer', last_poll=old + timedelta(hours=1)),
                                      device('oldest', last_poll=old), device('removed', last_poll=old)])

    async def scenario():
        finished = asyncio.Event()
        calls = []

        async def poll(id, semaphore):
            calls.append(id)
            if id == 'oldest':
                rows[:] = [row for row in rows if row.id != 'removed']
            else:
                finished.set()

        monkeypatch.setattr(worker, 'poll', poll)
        task = asyncio.create_task(worker.monitor_devices(concurrency=1))
        try:
            await asyncio.wait_for(finished.wait(), timeout=1)
            assert calls[:2] == ['oldest', 'newer']
            assert 'removed' not in calls
        finally:
            await stop(task)

    asyncio.run(scenario())


def test_configuration_reset_does_not_wait_for_previous_retry_interval(monkeypatch):
    old = datetime(2026, 12, 15, tzinfo=timezone.utc)
    _, cache, rows, _ = setup(monkeypatch, [device('a', interval=86400, last_poll=old)])

    async def scenario():
        repeated = asyncio.Event()
        calls = []

        async def poll(id, semaphore):
            calls.append(id)
            if len(calls) == 2:
                repeated.set()

        def heartbeat(*args, **kwargs):
            if cache.set.call_count == 3:
                rows[0].last_poll = None  # Device settings invalidate the old reading.

        monkeypatch.setattr(worker, 'poll', poll)
        cache.set.side_effect = heartbeat
        task = asyncio.create_task(worker.monitor_devices())
        try:
            await asyncio.wait_for(repeated.wait(), timeout=1)
            assert calls == ['a', 'a']
        finally:
            await stop(task)

    asyncio.run(scenario())


def test_availability_rechecks_without_waiting_for_long_telemetry_interval(monkeypatch):
    _, cache, rows, clock = setup(monkeypatch, [device('a', interval=3600)])

    async def scenario():
        repeated = asyncio.Event()
        times = []

        async def poll(id, semaphore):
            times.append(clock[0])
            rows[0].last_poll = clock[0]  # Mocked availability query column.
            if len(times) == 2:
                repeated.set()

        monkeypatch.setattr(worker, 'poll_availability', poll)
        task = asyncio.create_task(worker.monitor_devices(concurrency=64, availability=True))
        try:
            await asyncio.wait_for(repeated.wait(), timeout=1)
            assert 10 <= (times[1] - times[0]).total_seconds() <= 11
            assert cache.set.call_args.args[0] == 'health:availability'
        finally:
            await stop(task)

    asyncio.run(scenario())
