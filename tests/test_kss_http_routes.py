import importlib.util
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('kss_http_routes', ROOT / 'deployment/kss_http_routes.py')
routes = importlib.util.module_from_spec(spec)
spec.loader.exec_module(routes)

# The public-IP HTTP adapter as installed on 9 December 2026, before KSS.
ADAPTER = ''.join(line for line in (ROOT / 'deployment/examples/public-http/airlink-public-dashboard-http.conf')
                  .read_text().splitlines(keepends=True) if 'kss' not in line.lower())
assert 'location = /airlink {' in ADAPTER
CLIENT_ROUTES = (ROOT / 'deployment/examples/public-http/airlink-client-public-routes.conf').read_text()
STOCK = (ROOT / 'deployment/nginx.conf').read_text()


def fake_nginx(tmp_path, files, test_ok=True):
    """An `nginx` that dumps the given files for -T and answers -t."""
    script = tmp_path / 'nginx'
    dump = ''.join(f"echo '# configuration file {f}:'; cat '{f}'; " for f in files)
    script.write_text(f"#!/bin/sh\nif [ \"$1\" = -T ]; then {dump}exit 0; fi\nexit {0 if test_ok else 1}\n")
    script.chmod(0o755)
    return str(script)


def setup(tmp_path, monkeypatch):
    monkeypatch.setattr(routes, 'BACKUPS', tmp_path / 'backups')
    adapter = tmp_path / 'airlink-public-dashboard-http.conf'
    adapter.write_text(ADAPTER)
    client = tmp_path / 'airlink-client-public-routes.conf'
    client.write_text(CLIENT_ROUTES)
    stock = tmp_path / 'airlink'
    stock.write_text(STOCK)
    return adapter, client, stock


def test_update_adds_kss_pages_to_the_airlink_only_http_site_once(tmp_path, monkeypatch):
    adapter, client, stock = setup(tmp_path, monkeypatch)
    nginx = fake_nginx(tmp_path, [stock, adapter, client])
    assert routes.run(nginx) == f'added to {adapter}'
    text = adapter.read_text()
    assert text.count(routes.MARKER) == 1
    for path in ('/KSS', '/KSS/manage', '/KSS/office', '/kss/customer', '/KSS/customer/airlink-company', '/KSS/driver', '/KSS/bus', '/ZOS', '/zos/driver'):
        assert f'    location = {path} {{ try_files /index.html =404; }}\n' in text
    assert text.count('location = ') == len(routes.PREFIXES) * len(routes.PARTS) + len(routes.EXTRA) + ADAPTER.count('location = ')
    # Nothing else changes, and the other sites stay as they were.
    assert text.replace(routes.kss_lines('    '), '') == ADAPTER
    assert client.read_text() == CLIENT_ROUTES and stock.read_text() == STOCK
    assert len(list((tmp_path / 'backups').rglob('*'))) == 2
    # Running again (the next update) changes nothing.
    assert routes.run(nginx) == 'unchanged'
    assert adapter.read_text() == text


def test_a_rejected_change_is_put_back(tmp_path, monkeypatch):
    adapter, _, stock = setup(tmp_path, monkeypatch)
    assert routes.run(fake_nginx(tmp_path, [stock, adapter], test_ok=False)) == 'restored: nginx rejected the change'
    assert adapter.read_text() == ADAPTER


def test_missing_nginx_is_skipped(tmp_path):
    assert routes.run(str(tmp_path / 'no-nginx')).startswith('skipped')


def test_commented_or_other_sites_are_left_alone():
    commented = 'server {\n    # location = /airlink { try_files /index.html =404; }\n    location / { try_files $uri =404; }\n}\n'
    assert routes.add_routes(commented) == commented
    two = ADAPTER + '\nserver {\n    listen 8091;\n    location = /airlink { try_files /index.html =404; }\n}\n'
    assert routes.add_routes(two).count(routes.MARKER) == 2


def test_update_package_runs_it_without_failing_the_install():
    script = (ROOT / 'os/updates/build-package.sh').read_text()
    line = '/opt/airlink/venv/bin/python /opt/airlink/deployment/kss_http_routes.py || true'
    assert line in script
    assert script.index('dashboard_https.py') < script.index(line) < script.index('  nginx -t')


def test_a_site_changed_by_an_older_update_gets_the_new_pages(tmp_path, monkeypatch):
    adapter, client, stock = setup(tmp_path, monkeypatch)
    # As 0.1.61 left it: the KSS pages without the admin panel.
    old = routes.add_routes(ADAPTER)
    old = '\n'.join(line for line in old.splitlines() if 'admin' not in line and 'manage' not in line) + '\n'
    adapter.write_text(old)
    nginx = fake_nginx(tmp_path, [stock, adapter, client])
    assert routes.run(nginx) == f'added to {adapter}'
    text = adapter.read_text()
    for path in ('/KSS/manage', '/kss/manage', '/ZOS/manage', '/admin', '/KSS/admin', '/kss/admin', '/ZOS/admin'):
        assert text.count(f'location = {path} {{ try_files /index.html =404; }}') == 1, path
    assert text.count(routes.MARKER) == 1
    assert routes.run(nginx) == 'unchanged'
