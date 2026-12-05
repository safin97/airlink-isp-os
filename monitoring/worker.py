import asyncio
import json
import logging
import time
import sys
from sqlalchemy import select, delete
from redis import Redis
from airlink.config import settings
from airlink.db import SessionLocal
from airlink.models import Device, DeviceOutage, SNMPProfile, Metric, Interface, Alert, now
from airlink.security import aware, cipher
from .snmp import collect, interface_rate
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
                # Total network budget stays below the 120-second polling lock.
                try:
                    icmp_up = await asyncio.wait_for(ping(device.ip_address, device.retries,
                        timeout=device.connection_timeout), timeout=30)
                except asyncio.TimeoutError:
                    icmp_up = False
                values = {"icmp_up": icmp_up}
                if device.snmp_profile_id:
                    profile = db.get(SNMPProfile, device.snmp_profile_id)
                    try:
                        credentials = json.loads(cipher().decrypt(profile.encrypted_credentials.encode()))
                        values.update(await asyncio.wait_for(collect(device.ip_address, credentials, device.retries, vendor="auto" if device.vendor == "generic" else device.vendor, timeout=device.connection_timeout), timeout=45))
                    except Exception:
                        values.update(snmp_up=False, snmp_error="SNMP unavailable; check version, credentials, ACL and supported MIBs")
                api_config = tower_configuration(db, device.tower_id)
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
                # Discard results if configuration was changed or device deleted during network I/O.
                original = (device.ip_address, device.tower_id, device.snmp_profile_id, device.vendor,
                            device.connection_timeout, device.poll_interval, device.retries)
                db.expire_all()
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
                if up:
                    if device.status == 'offline' and device.down_since is not None:
                        # Save the completed outage atomically with the recovery sample.
                        # Brief failures below the configured threshold are not outages.
                        start = aware(device.down_since)
                        db.add(DeviceOutage(device_id=device_id, started_at=start,
                                            ended_at=max(timestamp, start)))
                    device.down_since = None
                elif device.down_since is None or device.failures == 0 or device.last_poll is None:
                    # Count from the first observed failure, including threshold checks.
                    device.down_since = timestamp
                device.last_poll = timestamp
                device.failures = 0 if up else device.failures + 1
                if up:
                    device.status = "online"
                    device.last_success = timestamp
                elif device.failures >= device.failure_threshold:
                    device.status = "offline"
                db.add(Metric(device_id=device_id, collected_at=timestamp, values=values))
                db.commit()
        except Exception:
            log.exception("Poll failed for device %s", device_id)
        finally:
            if lock.owned():
                lock.release()


async def poll_devices(device_ids, semaphore):
    """Report scheduler readiness while bounded network probes are in flight."""
    tasks = [asyncio.create_task(poll(device_id, semaphore)) for device_id in device_ids]
    pending = set(tasks)
    try:
        while True:
            # Readiness means the scheduler, database and Redis are responsive;
            # device availability is recorded separately by each completed poll.
            with SessionLocal() as db:
                db.execute(select(1))
            cache.set("health:monitor", str(time.time()), ex=180)
            if not pending:
                return
            done, pending = await asyncio.wait(pending, timeout=5)
            for task in done:
                task.result()
    finally:
        for task in tasks:
            if not task.done():
                task.cancel()
        await asyncio.gather(*tasks, return_exceptions=True)


async def main():
    settings.validate()
    semaphore = asyncio.Semaphore(8)
    while True:
        try:
            with SessionLocal() as db:
                ids = [d.id for d in db.scalars(select(Device).where(Device.enabled.is_(True)))
                       if not d.last_poll or (now() - aware(d.last_poll)).total_seconds() >= d.poll_interval]
            await poll_devices(ids, semaphore)
        except Exception:
            log.exception("Monitoring iteration failed")
        await asyncio.sleep(5)


if __name__ == "__main__":
    logging.basicConfig(level=logging.INFO)
    asyncio.run(main())
