"""Fixed AirLink service restarts, serialized with appliance maintenance."""
import fcntl
import re
import subprocess
import sys
import time
import uuid
from contextlib import contextmanager
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from updates import update

ROOT = Path('/var/lib/airlink-system/service-restarts')
SERVICES = {'monitor': ('airlink-monitor.service', 'Monitoring'),
            'api': ('airlink-api.service', 'API and dashboard'),
            'alerts': ('airlink-alerts.service', 'Alerts')}
TARGETS = {key: (value[0],) for key, value in SERVICES.items()}
TARGETS['all'] = tuple(value[0] for value in SERVICES.values())
PENDING = {'queued', 'running'}


def supported():
    return sys.platform == 'linux' and Path('/run/systemd/system').is_dir()


def job_path(request_id):
    if not isinstance(request_id, str) or not re.fullmatch('[a-f0-9]{32}', request_id):
        raise ValueError('Invalid restart request identifier')
    return ROOT / (request_id + '.json')


def latest():
    request_id = update.read(ROOT / 'latest.json', {}).get('id')
    return update.read(job_path(request_id), {}) if request_id else {}


def service_states():
    units = [value[0] for value in SERVICES.values()]
    result = subprocess.run(['systemctl', 'show', '--no-pager',
        '--property=Id,LoadState,ActiveState,SubState,InvocationID', *units],
        capture_output=True, text=True, check=True, timeout=5)
    states = {}
    for block in result.stdout.strip().split('\n\n'):
        fields = dict(line.split('=', 1) for line in block.splitlines() if '=' in line)
        if fields.get('Id') in units:
            states[fields['Id']] = fields
    return states


def status(request_id=None):
    if not supported():
        return {'supported': False, 'services': [], 'operation': {}, 'busy': False,
                'reason': 'Service restarts are available on the installed AirLink Linux OS.'}
    states = service_states()
    current = latest()
    operation = update.read(job_path(request_id), {}) if request_id else current
    if operation.get('status') in PENDING and time.time() - operation.get('requested_at', 0) > 180:
        operation = {**operation, 'status': 'unconfirmed',
                     'error': 'Restart completion was not confirmed. Check the service status.'}
    busy = current.get('status') in PENDING and time.time() - current.get('requested_at', 0) <= 180
    return {'supported': True, 'busy': busy, 'operation': operation,
            'services': [{'key': key, 'name': label, 'unit': unit,
                          'state': states.get(unit, {}).get('ActiveState', 'unknown'),
                          'loaded': states.get(unit, {}).get('LoadState') == 'loaded'}
                         for key, (unit, label) in SERVICES.items()]}


@contextmanager
def maintenance():
    update.ROOT.mkdir(parents=True, exist_ok=True, mode=0o700)
    with (update.ROOT / 'lock').open('a') as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise ValueError('Another maintenance operation is active. Close the system terminal or wait for it to finish.') from None
        update.guard_pc_updates()
        if update.read(update.ROOT / 'state.json', {}).get('status') in {'queued', 'installing', 'failed'}:
            raise ValueError('An active or failed installation requires review before restarting services')
        if update.restart_status().get('pending'):
            raise ValueError('A system restart is already pending')
        yield


def restart(payload):
    target = payload.get('target')
    if target not in TARGETS or payload.get('confirm') is not True:
        raise ValueError('Choose an allowed service and confirm its restart')
    request_id = payload.get('request_id') or uuid.uuid4().hex
    path = job_path(request_id)
    if not supported():
        raise ValueError('Service restarts require the installed AirLink Linux OS')
    ROOT.mkdir(parents=True, exist_ok=True, mode=0o700)
    with maintenance():
        previous = update.read(path, {})
        if previous:
            if previous.get('target') != target:
                raise ValueError('Restart request identifier was already used for another target')
            return previous
        current = latest()
        if current.get('status') in PENDING and time.time() - current.get('requested_at', 0) <= 180:
            raise ValueError('A service restart is already in progress')
        states = service_states()
        if any(states.get(unit, {}).get('LoadState') != 'loaded' for unit in TARGETS[target]):
            raise ValueError('A selected AirLink service is not installed')
        job = {'id': request_id, 'target': target, 'status': 'queued', 'requested_at': time.time()}
        update.atomic(path, job)
        update.atomic(ROOT / 'latest.json', {'id': request_id})
        try:
            subprocess.run(['systemd-run', '--unit=airlink-service-restart-' + request_id,
                '--on-active=5s', '--collect', '--property=Type=oneshot',
                '--property=TimeoutStartSec=120s', '/usr/bin/python3', str(Path(__file__).resolve()),
                '--run', request_id], check=True, capture_output=True, text=True, timeout=5)
        except Exception:
            update.atomic(path, {**job, 'status': 'failed', 'error': 'Could not schedule the service restart.'})
            raise
        return job


def run_job(request_id):
    path = job_path(request_id)
    job = update.read(path, {})
    if not job or job.get('status') != 'queued':
        return
    try:
        with maintenance():
            # Recheck after obtaining the lock; never replay a completed job.
            job = update.read(path, {})
            if job.get('status') != 'queued':
                return
            if latest().get('id') != request_id:
                raise ValueError('A newer restart request replaced this job')
            target = job.get('target')
            if target not in TARGETS:
                raise ValueError('Invalid service restart target')
            before = service_states()
            update.atomic(path, {**job, 'status': 'running'})
            subprocess.run(['systemctl', 'restart', *TARGETS[target]], check=True,
                           capture_output=True, text=True, timeout=90)
            after = service_states()
            for unit in TARGETS[target]:
                new = after.get(unit, {})
                if (new.get('ActiveState') != 'active' or not new.get('InvocationID') or
                        new['InvocationID'] == before.get(unit, {}).get('InvocationID')):
                    raise ValueError('Restart could not be verified for ' + unit)
            update.atomic(path, {**job, 'status': 'completed', 'finished_at': time.time()})
    except Exception as exc:
        # Fixed error descriptions avoid returning arbitrary command output.
        detail = str(exc) if isinstance(exc, ValueError) else 'Service restart failed. Review the service journal.'
        update.atomic(path, {**job, 'status': 'failed', 'finished_at': time.time(), 'error': detail})


def action(name, payload=None):
    payload = payload or {}
    if name == 'status':
        return status(payload.get('request_id'))
    if name == 'restart':
        return restart(payload)
    raise ValueError('Unknown service operation')


if __name__ == '__main__':
    if len(sys.argv) != 3 or sys.argv[1] != '--run':
        raise SystemExit('Expected a service restart job identifier')
    run_job(sys.argv[2])
