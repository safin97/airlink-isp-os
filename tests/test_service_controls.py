import fcntl
import subprocess
from types import SimpleNamespace
from unittest.mock import Mock

import pytest
from airlink import api
from airlink.db import SessionLocal
from airlink.models import AuditLog
from console import service_controls as controls
from sqlalchemy import select
from test_api import user


def test_service_restart_owner_api_confirmation_and_audit(client, owner, monkeypatch):
    calls = []
    monkeypatch.setattr(api, 'broker', lambda action, payload=None:
                        calls.append((action, payload)) or {'status': 'queued', 'id': 'a'*32})
    assert client.get('/api/system/services').status_code == 401
    assert client.get('/api/system/services', headers=owner).status_code == 200
    calls.clear()
    for body in ({'target': 'all', 'confirm': False}, {'target': 'all', 'confirm': 'true'},
                 {'target': 'sshd', 'confirm': True}, {'target': 'all', 'confirm': True, 'command': 'reboot'}):
        assert client.post('/api/system/services/restart', headers=owner, json=body).status_code == 422
    assert calls == []
    response = client.post('/api/system/services/restart', headers=owner,
        json={'target': 'all', 'confirm': True, 'request_id': 'a'*32})
    assert response.status_code == 202 and response.json()['status'] == 'queued'
    assert calls == [('services.restart', {'target': 'all', 'confirm': True, 'request_id': 'a'*32})]
    with SessionLocal() as db:
        log = db.scalar(select(AuditLog).where(AuditLog.action == 'system.services.restart_requested'))
        assert log.target == 'all'
    client.get('/api/system/services?request_id=' + 'a'*32, headers=owner)
    assert calls[-1] == ('services.status', {'request_id': 'a'*32})


@pytest.mark.parametrize('role', ['manager', 'technician', 'viewer'])
def test_restart_controls_cannot_be_delegated(client, owner, monkeypatch, role):
    _, headers = user(client, owner, role)
    monkeypatch.setattr(api, 'broker', lambda *args, **kwargs: pytest.fail('Non-owner reached controller'))
    assert client.get('/api/system/services', headers=headers).status_code == 403
    assert client.post('/api/system/services/restart', headers=headers,
                       json={'target': 'monitor', 'confirm': True}).status_code == 403


@pytest.fixture
def appliance(tmp_path, monkeypatch):
    monkeypatch.setattr(controls, 'ROOT', tmp_path / 'services')
    monkeypatch.setattr(controls.update, 'ROOT', tmp_path / 'updates')
    monkeypatch.setattr(controls, 'supported', lambda: True)
    monkeypatch.setattr(controls.update, 'guard_pc_updates', lambda: None)
    monkeypatch.setattr(controls.update, 'restart_status', lambda: {'pending': False})
    states = {unit: {'LoadState': 'loaded', 'ActiveState': 'active', 'InvocationID': 'before'}
              for unit, _ in controls.SERVICES.values()}
    monkeypatch.setattr(controls, 'service_states', lambda: {key: dict(value) for key, value in states.items()})
    calls = []
    def run(args, **kwargs):
        calls.append(args)
        if args[:2] == ['systemctl', 'restart']:
            for unit in args[2:]:
                states[unit]['InvocationID'] = 'after'
        return SimpleNamespace(stdout='', returncode=0)
    monkeypatch.setattr(controls.subprocess, 'run', run)
    return states, calls


def request(target='all', id='a'*32):
    return controls.restart({'target': target, 'confirm': True, 'request_id': id})


@pytest.mark.parametrize('payload', [{}, {'target': 'all', 'confirm': 'true'},
    {'target': 'nginx', 'confirm': True}, {'target': 'api; reboot', 'confirm': True},
    {'target': 'all', 'confirm': True, 'request_id': '../../etc/passwd'}])
def test_controller_rejects_unconfirmed_or_unlisted_commands(appliance, payload):
    with pytest.raises(ValueError):
        controls.restart(payload)
    assert appliance[1] == []


@pytest.mark.parametrize('target', ['monitor', 'api', 'alerts', 'all'])
def test_restart_is_deferred_idempotent_and_verified(appliance, target):
    _, calls = appliance
    job = request(target)
    assert job['status'] == 'queued'
    assert calls[0][0] == 'systemd-run' and '--on-active=5s' in calls[0]
    assert calls[0][-2:] == ['--run', 'a'*32]
    assert request(target) == job and len(calls) == 1
    with pytest.raises(ValueError, match='already in progress'):
        request(target, id='b'*32)
    controls.run_job(job['id'])
    assert calls[1] == ['systemctl', 'restart', *controls.TARGETS[target]]
    result = controls.status(job['id'])
    assert result['operation']['status'] == 'completed' and not result['busy']
    controls.run_job(job['id'])
    request(target)
    assert len(calls) == 2  # Retry cannot restart a completed request again.


@pytest.mark.parametrize('state', ['queued', 'installing', 'failed'])
def test_active_or_failed_update_blocks_restart(appliance, state):
    controls.update.atomic(controls.update.ROOT / 'state.json', {'status': state})
    with pytest.raises(ValueError, match='installation'):
        request()
    assert appliance[1] == []


def test_shared_maintenance_lock_and_pending_reboot_block_restart(appliance, monkeypatch):
    controls.update.ROOT.mkdir()
    with (controls.update.ROOT / 'lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        with pytest.raises(ValueError, match='maintenance'):
            request()
    monkeypatch.setattr(controls.update, 'restart_status', lambda: {'pending': True})
    with pytest.raises(ValueError, match='system restart'):
        request()
    assert appliance[1] == []


def test_job_rechecks_guards_after_delayed_request(appliance):
    job = request()
    controls.update.atomic(controls.update.ROOT / 'state.json', {'status': 'installing'})
    controls.run_job(job['id'])
    assert len(appliance[1]) == 1
    assert controls.status()['operation']['status'] == 'failed'


def test_failed_restart_and_unchanged_invocation_never_report_success(appliance, monkeypatch):
    job = request('api')
    monkeypatch.setattr(controls.subprocess, 'run', Mock(return_value=SimpleNamespace(stdout='')))
    controls.run_job(job['id'])
    assert controls.status()['operation']['status'] == 'failed'
    assert 'could not be verified' in controls.status()['operation']['error']
    job = request('api', id='b'*32)
    monkeypatch.setattr(controls.subprocess, 'run', Mock(side_effect=subprocess.TimeoutExpired('systemctl', 90)))
    controls.run_job(job['id'])
    assert controls.status()['operation']['status'] == 'failed'


def test_schedule_failure_can_be_retried_with_a_new_request(appliance, monkeypatch):
    run = controls.subprocess.run
    monkeypatch.setattr(controls.subprocess, 'run', Mock(side_effect=OSError('missing systemd-run')))
    with pytest.raises(OSError):
        request()
    assert controls.status()['operation']['status'] == 'failed'
    monkeypatch.setattr(controls.subprocess, 'run', run)
    assert request(id='b'*32)['status'] == 'queued'


def test_status_unavailable_on_local_preview_and_missing_units_block_restart(appliance, monkeypatch):
    appliance[0]['airlink-monitor.service']['LoadState'] = 'not-found'
    with pytest.raises(ValueError, match='not installed'):
        request('monitor')
    monkeypatch.setattr(controls, 'supported', lambda: False)
    assert controls.status()['supported'] is False
    with pytest.raises(ValueError, match='installed AirLink'):
        request()
    assert appliance[1] == []


def test_status_reads_only_fixed_units(monkeypatch):
    stdout = '\n\n'.join('Id=' + unit + '\nLoadState=loaded\nActiveState=active\nInvocationID=id'
                         for unit, _ in controls.SERVICES.values())
    run = Mock(return_value=SimpleNamespace(stdout=stdout))
    monkeypatch.setattr(controls.subprocess, 'run', run)
    states = controls.service_states()
    assert set(states) == set(controls.TARGETS['all'])
    assert run.call_args.args[0][-3:] == list(controls.TARGETS['all'])
