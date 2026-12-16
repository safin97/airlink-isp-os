"""Bounded owner-selected resources for the analytics service only."""
import os
import re
import shlex
import subprocess
import tempfile
import time
from pathlib import Path

import psutil
from console.gpu import detect
from console.service_controls import maintenance, supported

UNIT = 'airlink-analytics.service'
ENV = Path('/etc/airlink/performance.env')
DROPIN = Path('/etc/systemd/system/airlink-analytics.service.d/90-airlink-performance.conf')
ENV_SOURCES = (Path('/etc/airlink/airlink.env'), Path('/etc/airlink/analytics.env'))
CUDA_RUNTIME = Path('/opt/airlink-cuda/venv/bin/python')
DEFAULTS = {'backend': 'auto', 'gpu_memory_mib': 1024, 'cpu_percent': 200,
            'ram_mib': 2048, 'interval_seconds': 15}
ENV_KEYS = {'backend': 'AIRLINK_ANALYTICS_BACKEND', 'gpu_memory_mib': 'AIRLINK_GPU_MEMORY_MIB',
            'interval_seconds': 'AIRLINK_ANALYTICS_INTERVAL'}


def command(*args, timeout=10):
    return subprocess.run(['systemctl', *args], capture_output=True, text=True,
                          check=True, timeout=timeout).stdout


def unit_state():
    output = command('show', UNIT, '--no-pager',
        '--property=LoadState,ActiveState,InvocationID,MainPID,CPUQuotaPerSecUSec,MemoryMax')
    return dict(line.split('=', 1) for line in output.splitlines() if '=' in line)


def cpu_quota(value):
    # systemctl formats CPUQuotaPerSecUSec as a duration, relative to one second.
    if not value or value == 'infinity':
        return None
    parts = re.findall(r'(\d+(?:\.\d+)?)\s*(min|ms|us|s|h)', value)
    if not parts:
        return None
    scale = {'h': 3600, 'min': 60, 's': 1, 'ms': .001, 'us': .000001}
    return round(sum(float(number) * scale[unit] for number, unit in parts) * 100)


def configuration(state):
    result = dict(DEFAULTS)
    for path in (*ENV_SOURCES, ENV):
        if not path.exists():
            continue
        for line in path.read_text().splitlines():
            key, sep, value = line.partition('=')
            if not sep or key.strip() not in ENV_KEYS.values():
                continue
            field = next(k for k, v in ENV_KEYS.items() if v == key.strip())
            try:
                parts = shlex.split(value, comments=True)
                result[field] = parts[0] if field == 'backend' else int(parts[0])
            except (ValueError, IndexError):
                raise ValueError('Existing analytics configuration needs review') from None
    if state:
        result['cpu_percent'] = cpu_quota(state.get('CPUQuotaPerSecUSec'))
        memory = state.get('MemoryMax', '')
        result['ram_mib'] = int(memory) // 1048576 if memory.isdigit() else None
    return result


def hardware():
    cores = psutil.cpu_count() or 1
    memory = psutil.virtual_memory().total // 1048576
    gpus = detect() if supported() else []
    gpu_ready = any(gpu.get('status') == 'ready' and gpu.get('vendor_id') == '0x10de'
                    for gpu in gpus)
    return {'logical_cpus': cores, 'ram_total_mib': memory,
            'cuda_ready': gpu_ready and CUDA_RUNTIME.is_file(),
            'cpu_max_percent': cores * 100,
            'ram_max_mib': max(512, min(65536, memory * 3 // 4)),
            'gpu_max_mib': 4096}


def status():
    available = supported()
    state = unit_state() if available else {}
    installed = state.get('LoadState') == 'loaded'
    return {'supported': available and installed, 'state': state.get('ActiveState', 'unavailable'),
            'settings': configuration(state), 'hardware': hardware(),
            'reason': None if available and installed else
                ('The analytics service is not installed on this AirLink PC.' if available else
                 'Resource limits apply on the installed AirLink Linux PC. The local preview shows the controls only.')}


def validate(payload, capacity):
    if not isinstance(payload, dict) or set(payload) != set(DEFAULTS):
        raise ValueError('Provide only the five analytics resource settings')
    if payload['backend'] not in ('auto', 'cpu', 'cuda'):
        raise ValueError('Choose Auto, CPU or CUDA analytics')
    for key, low, high in [('gpu_memory_mib', 64, 4096),
                           ('cpu_percent', 25, capacity['cpu_max_percent']),
                           ('ram_mib', 512, capacity['ram_max_mib']),
                           ('interval_seconds', 5, 60)]:
        if type(payload[key]) is not int or not low <= payload[key] <= high:
            raise ValueError(f'{key} must be a whole number between {low} and {high}')
    if payload['backend'] == 'cuda' and not capacity['cuda_ready']:
        raise ValueError('CUDA requires a working NVIDIA driver and the AirLink CUDA runtime')
    return dict(payload)


def write(path, content):
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, name = tempfile.mkstemp(prefix='.performance-', dir=path.parent)
    try:
        with os.fdopen(fd, 'wb') as stream:
            stream.write(content)
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(name, path)
    finally:
        Path(name).unlink(missing_ok=True)


def process_environment(pid):
    if not str(pid).isdigit() or int(pid) <= 0:
        return {}
    # Return only our three non-secret settings, never the full process environment.
    content = (Path('/proc') / str(pid) / 'environ').read_bytes()
    pairs = (item.split(b'=', 1) for item in content.split(b'\0') if b'=' in item)
    return {key.decode(): value.decode() for key, value in pairs
            if key.decode(errors='replace') in ENV_KEYS.values()}


def verify(state, settings, previous=None):
    if state.get('ActiveState') != 'active' or not state.get('InvocationID'):
        raise ValueError('Analytics service did not start')
    if previous and state['InvocationID'] == previous.get('InvocationID'):
        raise ValueError('Analytics service restart could not be verified')
    if (cpu_quota(state.get('CPUQuotaPerSecUSec')) != settings['cpu_percent'] or
            state.get('MemoryMax') != str(settings['ram_mib'] * 1048576)):
        raise ValueError('The requested CPU and RAM limits were not applied')
    env = process_environment(state.get('MainPID'))
    if any(env.get(key) != str(settings[field]) for field, key in ENV_KEYS.items()):
        raise ValueError('The analytics process did not receive the requested settings')


def verify_started(settings, previous):
    # Type=simple can report active before the executor has installed the
    # child's environment. Allow startup to finish, but verify the running
    # process and resource limits before reporting success.
    deadline = time.monotonic() + 8
    while True:
        try:
            verify(unit_state(), settings, previous)
            return
        except (OSError, ValueError):
            if time.monotonic() >= deadline:
                raise
            time.sleep(.2)


def apply(payload):
    if not supported():
        raise ValueError('Resource limits require the installed AirLink Linux OS')
    with maintenance():
        before = unit_state()
        if before.get('LoadState') != 'loaded':
            raise ValueError('The analytics service is not installed')
        values = validate(payload, hardware())
        # A repeated identical save does not restart a healthy service again.
        if configuration(before) == values:
            try:
                verify(before, values)
                return {**status(), 'applied': True}
            except (OSError, ValueError):
                pass
        backups = {path: path.read_bytes() if path.exists() else None for path in (ENV, DROPIN)}
        environment = ''.join(f'{key}={values[field]}\n' for field, key in ENV_KEYS.items())
        dropin = (f'[Service]\nEnvironmentFile={ENV}\n'
                  f'CPUQuota={values["cpu_percent"]}%\nMemoryMax={values["ram_mib"]}M\n')
        try:
            write(ENV, environment.encode())
            write(DROPIN, dropin.encode())
            command('daemon-reload')
            command('restart', UNIT, timeout=60)
            verify_started(values, before)
        except Exception as exc:
            try:
                for path, content in backups.items():
                    if content is None:
                        path.unlink(missing_ok=True)
                    else:
                        write(path, content)
                command('daemon-reload')
                command('restart' if before.get('ActiveState') == 'active' else 'stop', UNIT, timeout=60)
                restored = unit_state()
                if (restored.get('CPUQuotaPerSecUSec') != before.get('CPUQuotaPerSecUSec') or
                        restored.get('MemoryMax') != before.get('MemoryMax')):
                    raise ValueError('Previous resource limits were not restored')
                if before.get('ActiveState') == 'active' and restored.get('ActiveState') != 'active':
                    raise ValueError('Analytics did not recover')
            except Exception:
                raise ValueError('Performance settings failed. Recovery could not be verified; review the analytics service journal.') from None
            detail = str(exc) if isinstance(exc, ValueError) else 'Analytics settings could not be applied'
            raise ValueError(detail + '. Previous configuration restored.') from None
        return {**status(), 'applied': True}


def action(name, payload=None):
    if name == 'status':
        return status()
    if name == 'apply':
        return apply(payload)
    raise ValueError('Unknown performance operation')
