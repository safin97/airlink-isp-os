import logging
import time
from datetime import timedelta
from sqlalchemy import select, delete
from airlink.db import SessionLocal
from airlink.models import Device, Metric, Alert, now
from airlink.security import aware
from airlink.availability import status_fresh
from .worker import cache
from airlink import telegram


def evaluate(db, device, metric):
    stamp = now()
    fresh = status_fresh(device, stamp)
    telemetry_fresh = bool(device.last_poll and metric and metric.collected_at and
                           (stamp - aware(metric.collected_at)).total_seconds() < device.poll_interval * 3 + 30)
    conditions = {
        "unreachable": (bool(fresh and device.status == "offline"), "critical", "Device failed its availability threshold"),
        "cpu_high": (bool(telemetry_fresh and metric.values.get("cpu_percent", 0) >= device.cpu_threshold), "warning", "CPU usage exceeds configured threshold"),
        "snmp_failed": (bool(telemetry_fresh and metric.values.get("snmp_up") is False), "warning", "SNMP polling failed"),
        "stale": (bool(not fresh or (device.last_availability_check and not telemetry_fresh)), "warning", "Monitoring data is stale or has not arrived"),
    }
    for kind, (active, severity, message) in conditions.items():
        alert = db.scalar(select(Alert).where(Alert.device_id == device.id, Alert.kind == kind, Alert.resolved_at.is_(None)))
        if active and not alert:
            alert = Alert(device_id=device.id, kind=kind, severity=severity, message=message)
            db.add(alert)
            telegram.enqueue(db, alert, device)
        elif not active and alert:
            alert.resolved_at = now()
            if fresh and device.status == 'online' and (kind in ('unreachable', 'stale') or telemetry_fresh):
                telegram.enqueue(db, alert, device, recovered=True)


def main():
    logging.basicConfig(level=logging.INFO)
    retention_at = 0
    while True:
        lock = cache.lock("alerts:leader", timeout=120, blocking=False)
        try:
            if lock.acquire(blocking=False):
                with SessionLocal() as db:
                    for device in db.scalars(select(Device).where(Device.enabled.is_(True))):
                        metric = db.scalar(select(Metric).where(Metric.device_id == device.id).order_by(Metric.collected_at.desc()).limit(1))
                        evaluate(db, device, metric)
                    if time.time() - retention_at > 3600:
                        db.execute(delete(Metric).where(Metric.collected_at < now() - timedelta(days=30)))
                        retention_at = time.time()
                    db.commit()
                    telegram.dispatch(db)
                cache.set("health:alerts", str(time.time()), ex=90)
        except Exception:
            logging.exception("Alert iteration failed")
        finally:
            if lock.owned():
                lock.release()
        time.sleep(15)


if __name__ == "__main__":
    main()
