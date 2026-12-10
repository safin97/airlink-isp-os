import base64
import json
import fcntl
import threading
import time
from datetime import datetime, timedelta, timezone

import pytest
from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from updates import update


@pytest.fixture
def publisher(tmp_path, monkeypatch):
    root = tmp_path / 'updates'
    root.mkdir()
    monkeypatch.setattr(update, 'ROOT', root)
    monkeypatch.setattr(update, 'KEY', tmp_path / 'public.bin')
    monkeypatch.setattr(update, 'CONFIG', tmp_path / 'source.json')
    key = Ed25519PrivateKey.generate()
    update.KEY.write_bytes(key.public_key().public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw))
    update.CONFIG.write_text(json.dumps({'manifest_url': 'https://github.com/owner/repo/releases/latest/download/stable.json'}))
    meta = {'version': '0.2.0', 'sequence': 2, 'sha256': 'a' * 64, 'size': 100,
            'url': 'https://github.com/owner/repo/releases/download/v0.2.0/package.deb',
            'expires': (datetime.now(timezone.utc) + timedelta(days=30)).isoformat(),
            'release_notes': 'Test release', 'reboot_required': False}
    def publish(data=None):
        manifest = dict(meta if data is None else data)
        envelope = {'manifest': manifest, 'signature': base64.b64encode(key.sign(update.canonical(manifest))).decode()}
        def fetch(url, destination, limit, progress=None):
            destination.write_text(json.dumps(envelope))
        monkeypatch.setattr(update, 'download', fetch)
        return envelope
    return meta, publish


def test_check_current_release_is_up_to_date_but_install_replay_rejected(publisher):
    meta, publish = publisher
    publish()
    update.action('check', {})
    update.atomic(update.ROOT / 'installed.json', meta)
    assert update.action('check', {})['up_to_date'] is True
    assert update.status()['available'] is None
    assert update.status()['last_check']['up_to_date'] is True
    with pytest.raises(ValueError, match='replay/downgrade'):
        update.action('install', {})


def test_invalid_check_does_not_replace_trusted_manifest(publisher, monkeypatch):
    meta, publish = publisher
    envelope = publish()
    update.action('check', {})
    accepted = (update.ROOT / 'manifest.json').read_bytes()
    envelope['manifest']['sha256'] = 'b' * 64
    monkeypatch.setattr(update, 'download', lambda url, path, limit: path.write_text(json.dumps(envelope)))
    with pytest.raises(InvalidSignature):
        update.action('check', {})
    assert (update.ROOT / 'manifest.json').read_bytes() == accepted
    assert 'error' in update.status()['last_check']
    assert not (update.ROOT / 'candidate.json').exists()


def test_conflicting_same_sequence_and_lower_releases_rejected(publisher):
    meta, publish = publisher
    update.atomic(update.ROOT / 'installed.json', meta)
    publish({**meta, 'sha256': 'b' * 64})
    with pytest.raises(ValueError, match='conflicts'):
        update.action('check', {})
    publish({**meta, 'sequence': 1})
    with pytest.raises(ValueError, match='replay/downgrade'):
        update.action('check', {})


def test_release_is_pinned_for_all_mutating_actions(publisher, monkeypatch):
    meta, publish = publisher
    publish()
    update.action('check', {})
    def forbidden(*args, **kwargs):
        pytest.fail('Changed release must not download, verify or run commands')
    monkeypatch.setattr(update, 'download', forbidden)
    monkeypatch.setattr(update, 'verify_package', forbidden)
    monkeypatch.setattr(update.subprocess, 'run', forbidden)
    for action in ('download', 'verify', 'install', 'schedule'):
        with pytest.raises(ValueError, match='Release changed'):
            update.action(action, {'version': '0.1.0', 'sequence': 1})


def test_download_progress_and_failure_preserve_installation_state(publisher, monkeypatch):
    meta, publish = publisher
    publish()
    update.action('check', {})
    update.atomic(update.ROOT / 'state.json', {'status': 'failed', 'recovery_required': True})
    def download(url, path, limit, progress=None):
        progress(50, limit)
        assert update.status()['transfer']['received'] == 50
        path.write_bytes(b'x' * limit)
    monkeypatch.setattr(update, 'download', download)
    monkeypatch.setattr(update, 'verify_package', lambda meta: None)
    update.action('download', {'version': meta['version'], 'sequence': meta['sequence']})
    assert update.status()['transfer']['status'] == 'verified'
    assert update.status()['state']['status'] == 'failed'
    with pytest.raises(ValueError, match='local review'):
        update.action('install', {})
    def reject(meta):
        raise ValueError('Package digest mismatch')
    monkeypatch.setattr(update, 'verify_package', reject)
    with pytest.raises(ValueError, match='digest'):
        update.action('download', {})
    assert update.status()['transfer']['status'] == 'failed'
    assert update.status()['state']['recovery_required'] is True


def test_background_job_cannot_switch_release_after_owner_approval(publisher, monkeypatch):
    meta, publish = publisher
    publish()
    update.action('check', {})
    calls = []
    monkeypatch.setattr(update, 'verify_package', lambda meta: None)
    monkeypatch.setattr(update.subprocess, 'run', lambda command, **kwargs: calls.append(command))
    update.action('install', {'version': meta['version'], 'sequence': meta['sequence']})
    approved = update.read(update.ROOT / 'request.json', {})
    assert approved['sequence'] == 2 and approved['sha256'] == meta['sha256']
    assert len(calls) == 1
    changed = publish({**meta, 'version': '0.3.0', 'sequence': 3})
    with pytest.raises(ValueError, match='queued or running'):
        update.action('check', {})
    # Even an out-of-band file replacement cannot change the approved release.
    update.atomic(update.ROOT / 'manifest.json', changed)
    with pytest.raises(ValueError, match='changed after approval'):
        update.install()
    state = update.status()['state']
    assert state['status'] == 'rejected' and state['recovery_required'] is False
    assert len(calls) == 1  # No health command, stop, migration or install was run.


@pytest.mark.parametrize('fail', [False, True])
def test_async_download_holds_lock_after_request_and_reports_outcome(publisher, monkeypatch, fail):
    meta, publish = publisher
    publish()
    update.action('check', {})
    started, finish = threading.Event(), threading.Event()
    def fetch(url, path, limit, progress=None):
        progress(50, limit)
        started.set()
        assert finish.wait(5)
        if fail:
            raise TimeoutError('Download timed out')
        path.write_bytes(b'x' * limit)
    monkeypatch.setattr(update, 'download', fetch)
    monkeypatch.setattr(update, 'verify_package', lambda meta: None)
    try:
        result = update.action('download', {**meta, 'background': True})
        assert result['status'] == 'downloading'
        assert started.wait(2)
        assert update.status()['operation_active'] is True
        assert update.status()['transfer']['received'] == 50
        for name in ('check', 'download', 'verify', 'install', 'local.begin'):
            with pytest.raises(ValueError, match='already in progress') as exc:
                update.action(name, meta)
            assert 'Errno' not in str(exc.value)
    finally:
        finish.set()
        deadline = time.monotonic() + 5
        while update.operation_active() and time.monotonic() < deadline:
            time.sleep(.01)
    assert not update.operation_active()
    transfer = update.status()['transfer']
    assert transfer['status'] == ('failed' if fail else 'verified')
    assert transfer['sequence'] == meta['sequence']
    if fail:
        assert transfer['error'] == 'Download timed out'


def test_cached_download_revalidates_without_network(publisher, monkeypatch):
    meta, publish = publisher
    publish()
    update.action('check', {})
    (update.ROOT / 'package.deb').write_bytes(b'x' * meta['size'])
    checked = []
    monkeypatch.setattr(update, 'verify_package', lambda value: checked.append(value))
    monkeypatch.setattr(update, 'download', lambda *a, **k: pytest.fail('Must reuse verified bytes'))
    update.action('download', meta)
    assert checked == [meta]
    assert update.status()['transfer']['status'] == 'verified'


def test_stale_download_is_retryable_without_removing_lock(publisher):
    meta, _ = publisher
    update.atomic(update.ROOT / 'transfer.json', {**meta, 'status': 'downloading'})
    with open(update.ROOT / 'lock', 'w') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        assert update.status()['transfer']['status'] == 'downloading'
    state = update.status()
    assert state['operation_active'] is False
    assert state['transfer']['status'] == 'failed'
    assert 'interrupted' in state['transfer']['error']
    assert (update.ROOT / 'lock').exists()


def test_environment_preflight_failure_never_stops_services(publisher, monkeypatch):
    import subprocess
    meta, publish = publisher
    publish()
    update.action('check', {})
    monkeypatch.setattr(update, 'verify_package', lambda meta: None)
    calls = []
    def run(command, **kwargs):
        calls.append(command)
        raise subprocess.CalledProcessError(1, command)
    monkeypatch.setattr(update.subprocess, 'run', run)
    with pytest.raises(subprocess.CalledProcessError):
        update.install()
    assert len(calls) == 1
    assert calls[0][-2:] == ['/opt/airlink/deployment/runtime_environment.py', 'check']
    state = update.status()['state']
    assert state['status'] == 'rejected' and state['recovery_required'] is False
