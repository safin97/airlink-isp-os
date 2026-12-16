from types import SimpleNamespace

import pytest

from updates import prefetch


@pytest.fixture
def prepared(monkeypatch, tmp_path):
    state = {'configured': True, 'operation_active': False,
             'state': {'status': 'installed'}, 'restart': {'pending': False}}
    release = {'version': '0.2.0', 'sequence': 60, 'size': 1000}
    actions = []
    monkeypatch.setattr(prefetch.update, 'ROOT', tmp_path)
    monkeypatch.setattr(prefetch.update, 'status', lambda: state)
    monkeypatch.setattr(prefetch.update, 'guard_pc_updates', lambda: None)
    monkeypatch.setattr(prefetch.shutil, 'disk_usage', lambda path: SimpleNamespace(free=10 * 1024 ** 3))
    def action(name, payload):
        actions.append((name, payload))
        assert name in {'check', 'download'}, 'Background preparation must never install or schedule'
        return release
    monkeypatch.setattr(prefetch.update, 'action', action)
    return state, release, actions


def test_prefetch_only_downloads_the_checked_release(prepared):
    _, release, actions = prepared
    result = prefetch.prepare()
    assert result == {'status': 'prepared', 'version': release['version'], 'sequence': 60}
    assert actions == [('check', {}), ('download', {'version': release['version'], 'sequence': 60})]


@pytest.mark.parametrize('condition', ['unconfigured', 'active', 'restart', 'queued', 'installing', 'failed'])
def test_prefetch_skips_untrusted_busy_and_recovery_states(prepared, condition):
    state, _, actions = prepared
    if condition == 'unconfigured': state['configured'] = False
    elif condition == 'active': state['operation_active'] = True
    elif condition == 'restart': state['restart']['pending'] = True
    else: state['state']['status'] = condition
    assert prefetch.prepare()['status'] == 'skipped'
    assert actions == []


def test_prefetch_does_not_download_current_release(prepared):
    _, release, actions = prepared
    release['up_to_date'] = True
    assert prefetch.prepare()['status'] == 'up_to_date'
    assert actions == [('check', {})]


def test_prefetch_reserves_backup_space(prepared, monkeypatch):
    _, _, actions = prepared
    monkeypatch.setattr(prefetch.shutil, 'disk_usage', lambda path: SimpleNamespace(free=100))
    assert prefetch.prepare()['status'] == 'skipped'
    assert actions == [('check', {})]


def test_prefetch_never_installs_when_an_owner_wins_the_lock(prepared, monkeypatch):
    _, release, actions = prepared
    def action(name, payload):
        actions.append((name, payload))
        if name == 'download': raise ValueError('An update operation is already in progress')
        assert name == 'check'
        return release
    monkeypatch.setattr(prefetch.update, 'action', action)
    with pytest.raises(ValueError, match='already in progress'):
        prefetch.prepare()
    assert [name for name, _ in actions] == ['check', 'download']
