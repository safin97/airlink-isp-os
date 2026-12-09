import importlib.util
from pathlib import Path
import subprocess

import pytest

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('client_http', ROOT / 'deployment/enable_client_http.py')
http = importlib.util.module_from_spec(spec)
spec.loader.exec_module(http)


def test_http_opt_in_is_reversible_and_keeps_https_proxy_unchanged():
    source = (ROOT / 'deployment/nginx.conf').read_text()
    block = (ROOT / 'deployment/nginx-client-http.conf').read_text()
    result = http.web_config(source, block, True)
    assert result.split('    listen 443 ssl', 1)[1] == source.split('    listen 443 ssl', 1)[1]
    assert 'location /api/ { return 403; }' in result
    assert 'location /api/client/ {' in result
    assert 'proxy_set_header X-Forwarded-For $remote_addr;' in block
    assert http.web_config(result, block, True) == result
    assert http.web_config(result, block, False) == source
    with pytest.raises(ValueError, match='Custom HTTP'):
        http.web_config(source.replace('return 301', 'return 308'), block, True)


def test_env_preserves_staff_cookie_setting_and_other_values():
    source = 'SECRET=example\nAIRLINK_SECURE_COOKIES=true\nAIRLINK_CLIENT_HTTP_ENABLED=false\n'
    changed = http.environment(source, True)
    assert 'SECRET=example\nAIRLINK_SECURE_COOKIES=true\n' in changed
    assert changed.count('AIRLINK_CLIENT_HTTP_ENABLED=') == 1
    assert changed.endswith('AIRLINK_CLIENT_HTTP_ENABLED=true\n')
    assert http.environment(changed, True) == changed
    assert http.environment(changed, False) == source


def test_dashboard_http_template_keeps_https_and_supports_live_updates():
    source = (ROOT / 'deployment/nginx.conf').read_text()
    block = (ROOT / 'deployment/nginx-dashboard-http.conf').read_text()
    changed = http.web_config(source, block, True)
    assert changed.split('    listen 443 ssl', 1)[1] == source.split('    listen 443 ssl', 1)[1]
    assert 'location /api/ { return 403; }' not in block
    assert 'proxy_set_header Upgrade $http_upgrade;' in block
    assert 'try_files $uri $uri/ /index.html;' in block
    assert http.web_config(changed, block, False) == source
    env = http.environment('AIRLINK_SECURE_COOKIES=true\n', True, dashboard=True)
    assert 'AIRLINK_DASHBOARD_HTTP_ENABLED=true\n' in env
    assert 'AIRLINK_CLIENT_HTTP_ENABLED=true\n' in env
    assert 'AIRLINK_SECURE_COOKIES=true\n' in env
    assert http.environment(env, True, dashboard=True) == env
    assert 'AIRLINK_DASHBOARD_HTTP_ENABLED=false\n' in http.environment(env, False)


@pytest.mark.parametrize('failure', ['nginx', 'airlink-api'])
def test_failed_install_restores_both_configs(tmp_path, failure):
    web, env = tmp_path / 'nginx', tmp_path / 'env'
    web.write_text('original-web')
    env.write_text('original-env')
    env.chmod(0o600)
    calls = []
    def run(command, check):
        calls.append(command)
        if check and failure in command:
            raise subprocess.CalledProcessError(1, command)
    with pytest.raises(subprocess.CalledProcessError):
        http.apply(web, env, 'new-web', 'new-env', run)
    assert web.read_text() == 'original-web'
    assert env.read_text() == 'original-env'
    assert env.stat().st_mode & 0o777 == 0o600
    assert calls[-1] == ['systemctl', 'reload', 'nginx']
