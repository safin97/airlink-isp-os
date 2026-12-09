import importlib.util
from pathlib import Path
from cryptography import x509
from cryptography.hazmat.primitives import serialization
from cryptography.x509.oid import NameOID

spec=importlib.util.spec_from_file_location('dashboard_https',Path(__file__).resolve().parents[1]/'deployment/dashboard_https.py')
https=importlib.util.module_from_spec(spec);spec.loader.exec_module(https)


def test_local_ip_certificate_idempotent_and_preserves_key(tmp_path):
    assert https.ensure_certificate(tmp_path,{'127.0.0.1','192.168.10.2'})=='local-IP certificate updated'
    private=(tmp_path/'tls.key').read_bytes()
    certificate=(tmp_path/'tls.crt').read_bytes()
    parsed=x509.load_pem_x509_certificate(certificate)
    names=parsed.extensions.get_extension_for_class(x509.SubjectAlternativeName).value
    assert '192.168.10.2' in [str(ip) for ip in names.get_values_for_type(x509.IPAddress)]
    assert (tmp_path/'tls.key').stat().st_mode & 0o777 == 0o600
    assert https.ensure_certificate(tmp_path,{'192.168.10.2'})=='certificate already current'
    assert (tmp_path/'tls.crt').read_bytes()==certificate
    assert https.ensure_certificate(tmp_path,{'192.168.20.2'})=='local-IP certificate updated'
    assert (tmp_path/'tls.key').read_bytes()==private


def test_operator_certificate_is_preserved(tmp_path,monkeypatch):
    original=https.SUBJECT
    monkeypatch.setattr(https,'SUBJECT',x509.Name([x509.NameAttribute(NameOID.COMMON_NAME,'dashboard.example.com')]))
    https.ensure_certificate(tmp_path,{'192.168.10.2'})
    certificate=(tmp_path/'tls.crt').read_bytes()
    monkeypatch.setattr(https,'SUBJECT',original)
    assert https.ensure_certificate(tmp_path,{'192.168.20.2'})=='custom certificate preserved'
    assert (tmp_path/'tls.crt').read_bytes()==certificate


def test_cache_policy_preserves_existing_https_configuration(tmp_path):
    path=tmp_path/'airlink'
    path.write_text('server {\n    ssl_certificate /custom/domain.crt;\n    root /opt/airlink/frontend/build/web;\n}\n')
    assert https.refresh_web_config(path)
    assert 'ssl_certificate /custom/domain.crt;' in path.read_text()
    assert 'no-cache, max-age=0, must-revalidate' in path.read_text()
    assert not https.refresh_web_config(path)


def test_removed_oauth_callback_is_not_installed(tmp_path):
    path = tmp_path/'airlink'
    path.write_text('server {\n    ssl_certificate /custom/domain.crt;\n    root /opt/airlink/frontend/build/web;\n    location /api/ {\n        proxy_pass http://127.0.0.1:8000;\n    }\n}\n')
    assert https.refresh_web_config(path)
    content = path.read_text()
    assert 'google-drive' not in content
    assert 'ssl_certificate /custom/domain.crt;' in content
    assert not https.refresh_web_config(path)


def test_old_google_callback_removed_without_changing_main_proxy(tmp_path):
    path = tmp_path/'airlink'
    path.write_text('server {\n    location = /api/backups/google-drive/callback {\n        access_log off;\n        proxy_pass http://127.0.0.1:8000;\n    }\n    location /api/ { proxy_pass http://127.0.0.1:8000; }\n}\n')
    assert https.refresh_web_config(path)
    assert 'google-drive' not in path.read_text()
    assert 'location /api/ { proxy_pass http://127.0.0.1:8000; }' in path.read_text()
    assert not https.refresh_web_config(path)


def test_static_compression_migrates_stock_config_without_changing_api(tmp_path):
    root = Path(__file__).resolve().parents[1]
    expected = (root / 'deployment/nginx.conf').read_text()
    start = expected.index('    location / {')
    end = expected.index('    location /api/ {', start)
    legacy = expected[:start] + '    location / { try_files $uri $uri/ /index.html; }\n' + expected[end:]
    path = tmp_path / 'airlink'
    path.write_text(legacy)
    assert https.refresh_web_config(path)
    assert path.read_text() == expected
    assert not https.refresh_web_config(path)


def test_http_compression_preserves_client_api_and_staff_denial(tmp_path):
    root = Path(__file__).resolve().parents[1]
    expected = (root / 'deployment/nginx-client-http.conf').read_text()
    start = expected.index('    location / {')
    legacy = expected[:start] + '    location / { try_files $uri =404; }\n}\n'
    path = tmp_path / 'airlink'
    path.write_text(legacy)
    assert https.refresh_web_config(path)
    assert path.read_text() == expected
    assert not https.refresh_web_config(path)


def test_custom_static_location_is_preserved(tmp_path):
    source = ('server {\n    root /opt/airlink/frontend/build/web;\n'
              '    add_header Cache-Control "no-cache";\n'
              '    location / { proxy_pass http://custom; gzip off; }\n}\n')
    path = tmp_path / 'airlink'
    path.write_text(source)
    assert not https.refresh_web_config(path)
    assert path.read_text() == source


def test_url_migration_updates_both_protocols_without_changing_proxy_or_tls(tmp_path):
    root = Path(__file__).resolve().parents[1]
    source = (root/'deployment/nginx-dashboard-http.conf').read_text() + (root/'deployment/nginx.conf').read_text()
    legacy = source.replace(https.PORTAL_ROUTES, '')
    path = tmp_path/'airlink'; path.write_text(legacy)
    assert https.refresh_web_config(path)
    assert path.read_text() == source
    assert path.read_text().count('location = /client { return 302 /$is_args$args; }') == 2
    assert not https.refresh_web_config(path)


def test_customer_only_http_root_and_legacy_alias_migration(tmp_path):
    root = Path(__file__).resolve().parents[1]
    expected = (root/'deployment/nginx-client-http.conf').read_text()
    start = expected.index('    location = / {')
    end = expected.index('    location /api/client/ {')
    legacy = (expected[:start] + '    location = / { return 302 /client; }\n'
        '    location = /client { try_files /index.html =404; }\n'
        '    location = /client/ { return 302 /client; }\n' + expected[end:])
    path = tmp_path/'airlink'; path.write_text(legacy)
    assert https.refresh_web_config(path)
    assert path.read_text() == expected
    assert not https.refresh_web_config(path)


def test_release_refresh_preserves_live_public_http_routes(tmp_path):
    root = Path(__file__).resolve().parents[1]
    source = (root / 'deployment/examples/public-http/airlink.conf').read_text()
    path = tmp_path / 'airlink'
    path.write_text(source)
    assert not https.refresh_web_config(path)
    assert path.read_text() == source
