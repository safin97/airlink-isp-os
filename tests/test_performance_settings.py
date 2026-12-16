from types import SimpleNamespace
import pytest
from sqlalchemy import select
from airlink import api
from airlink.db import SessionLocal
from airlink.models import AuditLog
from airlink.analytics_worker import Worker
from console import performance as controls
from test_api import user

VALUES = {'backend': 'auto', 'gpu_memory_mib': 512, 'cpu_percent': 150,
          'ram_mib': 1536, 'interval_seconds': 10}
CAPACITY = {'logical_cpus': 8, 'ram_total_mib': 8192, 'cuda_ready': True,
            'cpu_max_percent': 800, 'ram_max_mib': 6144, 'gpu_max_mib': 4096}


def test_owner_api_validates_and_audits(client, owner, monkeypatch):
    calls = []
    monkeypatch.setattr(api, 'broker', lambda action, payload=None:
                        calls.append((action, payload)) or {'applied': True})
    assert client.get('/api/system/performance').status_code == 401
    assert client.get('/api/system/performance', headers=owner).status_code == 200
    calls.clear()
    for changes in [{'cpu_percent': True}, {'gpu_memory_mib': '512'}, {'ram_mib': 1},
                    {'interval_seconds': 61}, {'backend': 'shell'}, {'command': 'reboot'}]:
        assert client.put('/api/system/performance', headers=owner,
                          json={**VALUES, **changes}).status_code == 422
    assert not calls
    response = client.put('/api/system/performance', headers=owner, json=VALUES)
    assert response.status_code == 200 and response.json()['applied'] is True
    assert calls == [('performance.apply', VALUES)]
    with SessionLocal() as db:
        assert db.scalar(select(AuditLog).where(AuditLog.action == 'system.performance.updated'))


@pytest.mark.parametrize('role', ['manager', 'technician', 'viewer'])
def test_resource_settings_are_owner_only(client, owner, monkeypatch, role):
    _, headers = user(client, owner, role)
    monkeypatch.setattr(api, 'broker', lambda *a: pytest.fail('Reached privileged controller'))
    assert client.get('/api/system/performance', headers=headers).status_code == 403
    assert client.put('/api/system/performance', headers=headers, json=VALUES).status_code == 403


@pytest.fixture
def appliance(tmp_path, monkeypatch):
    monkeypatch.setattr(controls, 'ENV', tmp_path / 'performance.env')
    monkeypatch.setattr(controls, 'DROPIN', tmp_path / 'performance.conf')
    monkeypatch.setattr(controls, 'ENV_SOURCES', ())
    monkeypatch.setattr(controls, 'supported', lambda: True)
    monkeypatch.setattr(controls, 'hardware', lambda: dict(CAPACITY))
    # Use the real shared maintenance guard with isolated update state.
    from console import service_controls
    monkeypatch.setattr(service_controls.update, 'ROOT', tmp_path / 'updates')
    monkeypatch.setattr(service_controls.update, 'guard_pc_updates', lambda: None)
    monkeypatch.setattr(service_controls.update, 'restart_status', lambda: {'pending': False})
    state = {'LoadState': 'loaded', 'ActiveState': 'active', 'InvocationID': 'before',
             'MainPID': '123', 'CPUQuotaPerSecUSec': '2s', 'MemoryMax': str(2048 * 1048576)}
    monkeypatch.setattr(controls, 'unit_state', lambda: dict(state))
    monkeypatch.setattr(controls, 'process_environment', lambda pid:
        dict(line.split('=', 1) for line in controls.ENV.read_text().splitlines())
        if controls.ENV.exists() else {})
    clock = [0.0]
    monkeypatch.setattr(controls.time, 'monotonic', lambda: clock[0])
    monkeypatch.setattr(controls.time, 'sleep', lambda seconds: clock.__setitem__(0, clock[0] + seconds))
    calls = []
    def command(*args, **kwargs):
        calls.append(args)
        if args == ('restart', controls.UNIT):
            state['InvocationID'] += '-new'
            if controls.DROPIN.exists():
                values = dict(line.split('=', 1) for line in controls.DROPIN.read_text().splitlines() if '=' in line)
                state['CPUQuotaPerSecUSec'] = str(int(values['CPUQuota'][:-1]) / 100) + 's'
                state['MemoryMax'] = str(int(values['MemoryMax'][:-1]) * 1048576)
            else:
                state.update(CPUQuotaPerSecUSec='2s', MemoryMax=str(2048 * 1048576))
        return ''
    monkeypatch.setattr(controls, 'command', command)
    return state, calls


def test_settings_persist_restart_only_analytics_and_verify(appliance):
    result = controls.apply(VALUES)
    assert result['applied'] is True and result['settings'] == VALUES
    assert appliance[1] == [('daemon-reload',), ('restart', 'airlink-analytics.service')]
    assert controls.ENV.read_text() == ('AIRLINK_ANALYTICS_BACKEND=auto\n'
        'AIRLINK_GPU_MEMORY_MIB=512\nAIRLINK_ANALYTICS_INTERVAL=10\n')
    assert 'CPUQuota=150%\nMemoryMax=1536M\n' in controls.DROPIN.read_text()
    assert controls.status()['settings'] == VALUES  # Next request reads persistent files.
    controls.apply(VALUES)
    assert len(appliance[1]) == 2  # Identical save is idempotent.


@pytest.mark.parametrize('changes', [{'gpu_memory_mib': 4097}, {'gpu_memory_mib': 63},
    {'gpu_memory_mib': True}, {'cpu_percent': 801}, {'ram_mib': 6145},
    {'interval_seconds': 4}, {'interval_seconds': 1.5}, {'backend': 'auto\nExecStart=reboot'},
    {'unit': 'sshd.service'}])
def test_controller_validates_untrusted_fields_and_hardware_limits(appliance, changes):
    with pytest.raises(ValueError):
        controls.apply({**VALUES, **changes})
    assert not appliance[1] and not controls.ENV.exists()


def test_missing_cuda_runtime_and_service_do_not_change_host(appliance, monkeypatch):
    monkeypatch.setattr(controls, 'hardware', lambda: {**CAPACITY, 'cuda_ready': False})
    with pytest.raises(ValueError, match='CUDA requires'):
        controls.apply({**VALUES, 'backend': 'cuda'})
    appliance[0]['LoadState'] = 'not-found'
    with pytest.raises(ValueError, match='not installed'):
        controls.apply(VALUES)
    assert not appliance[1]


@pytest.mark.parametrize('failure', ['restart', 'limits', 'environment', 'invocation'])
def test_failed_apply_restores_previous_files_and_service(appliance, monkeypatch, failure):
    original = controls.command
    def command(*args, **kwargs):
        result = original(*args, **kwargs)
        if args[0] == 'restart' and len(appliance[1]) == 2:
            if failure == 'restart':
                raise OSError('restart failed')
            if failure == 'limits':
                appliance[0]['MemoryMax'] = '1'
            if failure == 'invocation':
                appliance[0]['InvocationID'] = 'before'
        return result
    monkeypatch.setattr(controls, 'command', command)
    if failure == 'environment':
        monkeypatch.setattr(controls, 'process_environment', lambda pid: {})
    with pytest.raises(ValueError, match='Previous configuration restored'):
        controls.apply(VALUES)
    assert not controls.ENV.exists() and not controls.DROPIN.exists()
    assert appliance[1][-2:] == [('daemon-reload',), ('restart', controls.UNIT)]
    assert appliance[0]['MemoryMax'] == str(2048 * 1048576)


def test_existing_files_restored_and_recovery_failure_reported(appliance, monkeypatch):
    controls.ENV.write_text('AIRLINK_GPU_MEMORY_MIB=256\n')
    controls.DROPIN.write_text('[Service]\nCPUQuota=200%\nMemoryMax=2048M\n')
    previous = controls.ENV.read_bytes(), controls.DROPIN.read_bytes()
    monkeypatch.setattr(controls, 'command', lambda *a, **k: (_ for _ in ()).throw(OSError('failed')))
    with pytest.raises(ValueError, match='Recovery could not be verified'):
        controls.apply(VALUES)
    assert (controls.ENV.read_bytes(), controls.DROPIN.read_bytes()) == previous


def test_updates_block_resource_changes(appliance):
    from console import service_controls
    service_controls.update.atomic(service_controls.update.ROOT / 'state.json', {'status': 'installing'})
    with pytest.raises(ValueError, match='installation'):
        controls.apply(VALUES)
    assert not appliance[1]


def test_preview_reports_real_capacity_but_cannot_apply(monkeypatch):
    monkeypatch.setattr(controls, 'supported', lambda: False)
    monkeypatch.setattr(controls, 'ENV_SOURCES', ())
    result = controls.status()
    assert result['supported'] is False and result['hardware']['logical_cpus'] > 0
    with pytest.raises(ValueError, match='installed AirLink Linux OS'):
        controls.apply(VALUES)


def test_worker_consumes_gpu_memory_configuration(monkeypatch):
    monkeypatch.setenv('AIRLINK_ANALYTICS_BACKEND', 'cpu')
    monkeypatch.setenv('AIRLINK_GPU_MEMORY_MIB', '256')
    worker = Worker()
    worker.reset()
    assert worker.engine.mode == 'cpu'
    assert worker.engine.memory_limit == 256 * 1048576


@pytest.mark.parametrize('value,expected', [('2s', 200), ('250ms', 25), ('1s 500ms', 150),
                                         ('1min 2s', 6200), ('infinity', None)])
def test_systemd_cpu_quota_duration(value, expected):
    assert controls.cpu_quota(value) == expected


def test_startup_waits_until_executor_has_installed_environment(appliance, monkeypatch):
    actual = controls.process_environment
    seen = []
    def environment(pid):
        seen.append(pid)
        return {} if len(seen) < 3 else actual(pid)
    monkeypatch.setattr(controls, 'process_environment', environment)
    result = controls.apply(VALUES)
    assert result['applied'] is True and len(seen) == 3
    assert appliance[1] == [('daemon-reload',), ('restart', controls.UNIT)]


def test_startup_verification_timeout_is_bounded_and_rolls_back(appliance, monkeypatch):
    seen = []
    monkeypatch.setattr(controls, 'process_environment', lambda pid: seen.append(pid) or {})
    with pytest.raises(ValueError, match='Previous configuration restored'):
        controls.apply(VALUES)
    assert 40 <= len(seen) <= 42
    assert not controls.ENV.exists() and not controls.DROPIN.exists()
