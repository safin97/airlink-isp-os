import asyncio
import json
import logging
import time
import sys
from sqlalchemy import select
from redis import Redis
from airlink.config import settings
from airlink.db import SessionLocal
from airlink.models import Device, DeviceOutage, SNMPProfile, Metric, Interface, now
from airlink.security import aware, cipher
from .snmp import collect, interface_rate, reachable as snmp_reachable
from airlink.availability import CHECK_INTERVAL
from airlink.device_api import collect_api
from airlink.vendor_identity import merge_vendor, device_name
from airlink.tower_api import configuration as tower_configuration
from airlink.device_telemetry import remember

log = logging.getLogger("airlink.monitor")
cache = Redis.from_url(settings.redis_url, socket_connect_timeout=2, socket_timeout=2)


async def ping(address, retries, timeout=2):
    for _ in range(retries + 1):
        proc = await asyncio.create_subprocess_exec("ping", "-n", "-c", "1", "-W", str(timeout * 1000 if sys.platform == "darwin" else timeout), address,
                                                    stdout=asyncio.subprocess.DEVNULL, stderr=asyncio.subprocess.DEVNULL)
        try:
            await asyncio.wait_for(proc.wait(), timeout=timeout + 1)
        except asyncio.TimeoutError:
            pass
        finally:
            # Also reap the child when the overall ping budget cancels this task.
            if proc.returncode is None:
                try:
                    proc.kill()
                except ProcessLookupError:
                    pass
                await proc.wait()
        if proc.returncode == 0:
            return True
    return False


def record_status(db, device, up, timestamp):
    if up:
        if device.status == 'offline' and device.down_since is not None:
            # Save the completed outage atomically with the recovery sample.
            # Brief failures below the configured threshold are not outages.
            start = aware(device.down_since)
            db.add(DeviceOutage(device_id=device.id, started_at=start,
                                ended_at=max(timestamp, start)))
        device.down_since = None
    elif device.down_since is None or device.failures == 0 or (device.last_poll is None and device.last_availability_check is None):
        # Count from the first observed failure, including threshold checks.
        device.down_since = timestamp
    device.failures = 0 if up else device.failures + 1
    if up:
        device.status = "online"
        device.last_success = timestamp
    elif device.failures >= device.failure_threshold:
        device.status = "offline"


def device_configuration(device):
    return (device.ip_address, device.tower_id, device.snmp_profile_id, device.vendor,
            device.connection_timeout, device.poll_interval, device.retries, device.failure_threshold)


async def tcp_reachable(address, port):
    """A connection proves reachability, not API login or telemetry success."""
    _, writer = await asyncio.open_connection(address, port)
    try:
        return True
    finally:
        writer.close()
        await writer.wait_closed()


async def availability_probe(device, encrypted_credentials, api_config):
    # One short ping per check; consecutive failed checks use failure_threshold.
    try:
        if await asyncio.wait_for(ping(device.ip_address, 0, timeout=1), timeout=2):
            return True
    except asyncio.TimeoutError:
        pass
    probes = []
    if encrypted_credentials:
        try:
            credentials = json.loads(cipher().decrypt(encrypted_credentials.encode()))
            probes.append(snmp_reachable(device.ip_address, credentials, timeout=1))
        except Exception:
            log.warning("Availability SNMP credentials unavailable for device %s", device.id)
    if api_config['enabled']:
        port = api_config.get('port') or (80 if api_config.get('protocol') == 'http' else 443)
        probes.append(tcp_reachable(device.ip_address, port))
    if not probes:
        return False
    tasks = [asyncio.create_task(probe) for probe in probes]
    try:
        for result in asyncio.as_completed(tasks, timeout=2):
            try:
                if await result:
                    return True
            except Exception:
                continue
        return False
    finally:
        for task in tasks:
            task.cancel()
        await asyncio.gather(*tasks, return_exceptions=True)


async def poll_availability(device_id, semaphore):
    async with semaphore:
        lock = cache.lock('availability:' + device_id, timeout=15, blocking=False)
        if not lock.acquire(blocking=False):
            return
        try:
            with SessionLocal() as db:
                device = db.get(Device, device_id)
                if not device or not device.enabled:
                    return
                profile = db.get(SNMPProfile, device.snmp_profile_id) if device.snmp_profile_id else None
                encrypted_credentials = profile.encrypted_credentials if profile else None
                api_config = tower_configuration(db, device.tower_id)
            original = device_configuration(device)
            up = await asyncio.wait_for(availability_probe(device, encrypted_credentials, api_config), timeout=5)
            timestamp = now()
            with SessionLocal() as db:
                current = db.get(Device, device_id, with_for_update=True)
                if (not current or not current.enabled or device_configuration(current) != original or
                        tower_configuration(db, current.tower_id) != api_config):
                    return
                record_status(db, current, up, timestamp)
                current.last_availability_check = timestamp
                db.commit()
        except Exception:
            # Process/DB failures are not evidence that a device is offline.
            log.exception('Availability check failed for device %s', device_id)
        finally:
            if lock.owned():
                lock.release()


async def poll(device_id, semaphore):
    async with semaphore:
        lock = cache.lock("poll:" + device_id, timeout=120, blocking=False)
        if not lock.acquire(blocking=False):
            return
        try:
            with SessionLocal() as db:
                device = db.get(Device, device_id)
                if not device or not device.enabled:
                    return
                profile = db.get(SNMPProfile, device.snmp_profile_id) if device.snmp_profile_id else None
                encrypted_credentials = profile.encrypted_credentials if profile else None
                api_config = tower_configuration(db, device.tower_id)
            # Release the database connection before network waits. Detached
            # scalar inventory fields form this poll's configuration snapshot.
            original = (device.ip_address, device.tower_id, device.snmp_profile_id, device.vendor,
                        device.connection_timeout, device.poll_interval, device.retries)
            # Total network budget stays below the 120-second polling lock.
            try:
                icmp_up = await asyncio.wait_for(ping(device.ip_address, device.retries,
                    timeout=device.connection_timeout), timeout=30)
            except asyncio.TimeoutError:
                icmp_up = False
            values = {"icmp_up": icmp_up}
            if device.snmp_profile_id:
                try:
                    credentials = json.loads(cipher().decrypt(encrypted_credentials.encode()))
                    values.update(await asyncio.wait_for(collect(device.ip_address, credentials, device.retries, vendor="auto" if device.vendor == "generic" else device.vendor, timeout=device.connection_timeout), timeout=45))
                except Exception:
                    values.update(snmp_up=False, snmp_error="SNMP unavailable; check version, credentials, ACL and supported MIBs")
            if api_config['enabled']:
                try:
                    api_values = await asyncio.wait_for(collect_api(device.ip_address, api_config,
                        vendor=(device.vendor if device.vendor == 'mikrotik_ccr'
                                else values.get('detected_vendor', device.vendor)), inventory=True,
                        timeout=device.connection_timeout), timeout=30)
                    detected = merge_vendor(values.get('detected_vendor'), api_values.get('detected_vendor'))
                    if detected != 'generic':
                        api_values['detected_vendor'] = detected
                    # Empty API fields must not replace useful SNMP readings.
                    values.update({key: value for key, value in api_values.items()
                                   if value is not None and (value != [] or key == 'wireless_registrations') and
                                   (key != 'uptime_seconds' or key not in values)})
                    values.update(api_up=True, api_status='connected')
                except PermissionError:
                    values.update(api_up=False, api_status='authentication_failed')
                except Exception:
                    values.update(api_up=False, api_status='failed')
            timestamp = now()
            with SessionLocal() as db:
                # Discard readings for deleted, disabled or reconfigured devices.
                current = db.get(Device, device_id)
                if (not current or not current.enabled or
                    original != (current.ip_address, current.tower_id, current.snmp_profile_id, current.vendor,
                                 current.connection_timeout, current.poll_interval, current.retries) or
                    tower_configuration(db, current.tower_id) != api_config):
                    return
                device = current
                previous = db.scalar(select(Metric).where(Metric.device_id == device_id).order_by(Metric.collected_at.desc()).limit(1))
                if (device.vendor == 'generic' and previous and device.last_poll
                        and not values.get('snmp_up') and not values.get('api_up')):
                    for key in ('detected_vendor', 'vendor_detection_source'):
                        if key in previous.values:
                            values[key] = previous.values[key]
                if previous and "interfaces" in values:
                    elapsed = (timestamp - aware(previous.collected_at)).total_seconds()
                    rebooted = values.get("uptime_seconds", 0) < previous.values.get("uptime_seconds", 0)
                    for index, interface in values["interfaces"].items():
                        old = previous.values.get("interfaces", {}).get(index, {})
                        for direction in ("rx", "tx"):
                            rate = interface_rate(old, interface, direction, elapsed, rebooted)
                            if rate is not None:
                                interface[direction + "_bps"] = rate
                for index, interface in values.get("interfaces", {}).items():
                    obj = db.scalar(select(Interface).where(Interface.device_id == device_id, Interface.if_index == int(index)))
                    if not obj:
                        obj = Interface(device_id=device_id, if_index=int(index))
                        db.add(obj)
                    obj.name = interface.get("name", index)
                    obj.speed_mbps = interface.get("speed_mbps")
                    obj.oper_status = interface.get("status")
                up = values["icmp_up"] or values.get("snmp_up", False) or values.get("api_up", False)
                vendor = values.get('detected_vendor', device.vendor) if device.vendor == 'generic' else device.vendor
                reported_name = device_name(values.get('device_name'))
                if values.get('snmp_up') and reported_name and (
                        vendor in ('mikrotik', 'mikrotik_switch', 'mikrotik_ccr') or vendor.startswith('ubiquiti')):
                    device.name = reported_name
                remember(db, device, values, timestamp)
                # Fast availability owns transitions once it has started. A slow
                # collection must not overwrite a newer outage or recovery.
                if device.last_availability_check is None:
                    record_status(db, device, up, timestamp)
                device.last_poll = timestamp
                db.add(Metric(device_id=device_id, collected_at=timestamp, values=values))
                db.commit()
        except Exception:
            log.exception("Poll failed for device %s", device_id)
        finally:
            if lock.owned():
                lock.release()


async def monitor_devices(concurrency=32, availability=False):
    """Continuously fill free slots with the earliest due devices.

    A slow poll must not hold completed devices behind a whole-inventory batch.
    Bound network concurrency and retain Redis locks, and retry failed or
    discarded polls at their configured interval rather than in a busy loop.
    """
    semaphore = asyncio.Semaphore(concurrency)
    active = {}
    completed = {}
    started = {}
    try:
        while True:
            for device_id, task in list(active.items()):
                if not task.done():
                    continue
                del active[device_id]
                completed[device_id] = (started.pop(device_id), now().timestamp())
                try:
                    task.result()
                except asyncio.CancelledError:
                    pass
                except Exception:
                    log.exception("Scheduled poll failed for device %s", device_id)

            with SessionLocal() as db:
                checked = Device.last_availability_check if availability else Device.last_poll
                devices = db.execute(select(Device.id, checked.label('last_poll'), Device.poll_interval)
                                     .where(Device.enabled.is_(True))).all()
            # This is scheduler readiness, not proof that every device is fresh.
            cache.set("health:availability" if availability else "health:monitor", str(time.time()), ex=180)
            enabled = {device.id for device in devices}
            completed = {key: value for key, value in completed.items() if key in enabled}
            timestamp = now().timestamp()
            due = []
            for device in devices:
                if device.id in active:
                    continue
                last_check = aware(device.last_poll).timestamp() if device.last_poll else 0
                attempt = completed.get(device.id)
                if attempt and attempt[0] == (device.last_poll, device.poll_interval):
                    last_check = max(last_check, attempt[1])
                deadline = last_check + (CHECK_INTERVAL if availability else device.poll_interval)
                if deadline <= timestamp:
                    due.append((deadline, device.id))
            snapshots = {device.id: (device.last_poll, device.poll_interval) for device in devices}
            for _, device_id in sorted(due)[:max(0, concurrency - len(active))]:
                started[device_id] = snapshots[device_id]
                probe = poll_availability if availability else poll
                active[device_id] = asyncio.create_task(probe(device_id, semaphore))

            if active:
                await asyncio.wait(active.values(), timeout=1 if availability else 5,
                                   return_when=asyncio.FIRST_COMPLETED)
            else:
                await asyncio.sleep(1 if availability else 5)
    finally:
        for task in active.values():
            task.cancel()
        await asyncio.gather(*active.values(), return_exceptions=True)


async def main():
    settings.validate()
    while True:
        tasks = [asyncio.create_task(monitor_devices()),
                 asyncio.create_task(monitor_devices(concurrency=64, availability=True))]
        try:
            await asyncio.gather(*tasks)
        except Exception:
            log.exception("Monitoring iteration failed")
        finally:
            for task in tasks:
                task.cancel()
            await asyncio.gather(*tasks, return_exceptions=True)
        await asyncio.sleep(5)


if __name__ == "__main__":
    logging.basicConfig(level=logging.INFO)
    asyncio.run(main())
