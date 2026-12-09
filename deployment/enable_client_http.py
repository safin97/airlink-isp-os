"""Opt in to HTTP for the client portal, optionally including the staff dashboard."""
import argparse
from datetime import datetime, timezone
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

DEFAULT_HTTP = '''server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;
    return 301 https://$host$request_uri;
}'''
SETTING = 'AIRLINK_CLIENT_HTTP_ENABLED'


def web_config(source, http_block, enabled):
    old, new = (DEFAULT_HTTP, http_block.strip()) if enabled else (http_block.strip(), DEFAULT_HTTP)
    if source.count(old) == 1:
        return source.replace(old, new, 1)
    if source.count(new) == 1:
        return source
    raise ValueError('Custom HTTP configuration found; review it manually. No changes made.')


def environment(source, enabled, dashboard=False):
    dashboard_setting = 'AIRLINK_DASHBOARD_HTTP_ENABLED'
    if dashboard or dashboard_setting in source:
        source = re.sub(r'(?m)^\s*(?:export\s+)?AIRLINK_DASHBOARD_HTTP_ENABLED\s*=.*\n?', '', source)
        source = source.rstrip('\n') + '\n' + dashboard_setting + '=' + str(enabled and dashboard).lower() + '\n'
    value = f'{SETTING}={str(enabled).lower()}\n'
    source = re.sub(r'(?m)^\s*(?:export\s+)?AIRLINK_CLIENT_HTTP_ENABLED\s*=.*\n?', '', source)
    return source.rstrip('\n') + '\n' + value


def write(path, content, mode):
    owner = path.stat()
    fd, name = tempfile.mkstemp(prefix='.client-http-', dir=path.parent)
    try:
        with os.fdopen(fd, 'w') as stream:
            os.fchown(stream.fileno(), owner.st_uid, owner.st_gid)
            os.fchmod(stream.fileno(), mode)
            stream.write(content)
            stream.flush()
            os.fsync(stream.fileno())
        Path(name).replace(path)
    finally:
        Path(name).unlink(missing_ok=True)


def apply(web_path, env_path, web_text, env_text, run):
    original_web, original_env = web_path.read_text(), env_path.read_text()
    web_mode, env_mode = web_path.stat().st_mode & 0o777, env_path.stat().st_mode & 0o777
    try:
        write(web_path, web_text, web_mode)
        run(['nginx', '-t'], check=True)
        write(env_path, env_text, env_mode)
        run(['systemctl', 'restart', 'airlink-api'], check=True)
        run(['systemctl', 'reload', 'nginx'], check=True)
    except BaseException:
        write(web_path, original_web, web_mode)
        write(env_path, original_env, env_mode)
        # Restore the previous serving configuration and API setting as well.
        run(['systemctl', 'restart', 'airlink-api'], check=False)
        run(['systemctl', 'reload', 'nginx'], check=False)
        raise


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--disable', action='store_true', help='Restore HTTP-to-HTTPS redirects')
    parser.add_argument('--dashboard', action='store_true', help='Also allow staff dashboard and APIs over unencrypted HTTP')
    args = parser.parse_args()
    if sys.platform != 'linux' or os.geteuid() != 0:
        parser.error('Run with sudo on the live AirLink Linux server, not on the Mac or MikroTik.')
    installed = Path('/opt/airlink/backend/airlink/config.py')
    if not installed.exists() or 'client_http_enabled' not in installed.read_text():
        parser.error('Deploy the updated AirLink backend with client_http_enabled support first.')
    if args.dashboard and 'dashboard_http_enabled' not in installed.read_text():
        parser.error('Deploy the backend with dashboard_http_enabled support first.')
    web_path = Path('/etc/nginx/sites-available/airlink').resolve(strict=True)
    env_path = Path('/etc/airlink/airlink.env').resolve(strict=True)
    client_block = Path(__file__).with_name('nginx-client-http.conf').read_text()
    dashboard_path = Path(__file__).with_name('nginx-dashboard-http.conf')
    dashboard_block = dashboard_path.read_text() if dashboard_path.exists() else ''
    if args.dashboard and not dashboard_block:
        parser.error('Dashboard HTTP template is missing.')
    http_block = dashboard_block if args.dashboard else client_block
    enabled = not args.disable
    source = web_path.read_text()
    for block in (client_block, dashboard_block):
        if block and source.count(block.strip()) == 1:
            source = web_config(source, block, False)
    web_text = web_config(source, http_block, enabled)
    env_text = environment(env_path.read_text(), enabled, dashboard=args.dashboard)
    subprocess.run(['nginx', '-t'], check=True)
    backup = Path('/var/backups/airlink-client-http') / datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')
    backup.mkdir(parents=True, mode=0o700)
    os.chmod(backup, 0o700)
    shutil.copy2(web_path, backup / 'nginx.conf')
    shutil.copy2(env_path, backup / 'airlink.env')
    os.chmod(backup / 'airlink.env', 0o600)
    apply(web_path, env_path, web_text, env_text, subprocess.run)
    print(('HTTP dashboard and client portal enabled; HTTPS remains available.' if args.dashboard else
           'HTTP client portal enabled; staff APIs remain HTTPS-only.') if enabled else 'HTTPS redirects restored.')
    print(f'Configuration backup: {backup}')
    print('Verify the portal from a browser before considering deployment complete.')


if __name__ == '__main__':
    main()
