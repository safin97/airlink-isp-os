"""Availability checks and full telemetry have independent freshness clocks."""
from .models import now
from .security import aware

CHECK_INTERVAL = 10
CHECK_FRESH_SECONDS = 60


def status_fresh(device, timestamp=None):
    if not device.enabled:
        return False
    timestamp = timestamp or now()
    checked = device.last_availability_check
    if checked is not None:
        return (timestamp - aware(checked)).total_seconds() <= CHECK_FRESH_SECONDS
    return bool(device.last_poll and
                (timestamp - aware(device.last_poll)).total_seconds() <= device.poll_interval * 3 + 30)
