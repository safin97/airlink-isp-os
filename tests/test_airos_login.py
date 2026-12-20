"""airOS login as seen on real devices: self-signed HTTPS and a cookie check."""
import asyncio
import datetime
import ssl
import httpx
import pytest
from airlink import airos_management, device_tls, online_device
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import rsa
from cryptography.x509.oid import NameOID

CONFIG = {'api_username': 'reader', 'api_password': 'device-secret', 'protocol': 'https', 'verify_tls': True}
STATUS = (b'{"host":{"devmodel":"NanoStation M5","fwversion":"XW.v6.3.6"},'
          b'"wireless":{"mode":"sta","signal":-61,"essid":"AirLink"},"interfaces":[]}')


def certificate(path):
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    name = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, 'UBNT')])
    now = datetime.datetime(2020, 1, 1)
    cert = (x509.CertificateBuilder().subject_name(name).issuer_name(name).public_key(key.public_key())
            .serial_number(x509.random_serial_number()).not_valid_before(now)
            .not_valid_after(now + datetime.timedelta(days=20000)).sign(key, hashes.SHA256()))
    path.write_bytes(cert.public_bytes(serialization.Encoding.PEM) + key.private_bytes(
        serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()))
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(path)
    return context


def serve(contexts, config, page='<title>airOS login</title> ubnt', password_ok=True):
    """Run one login against a local TLS device; contexts are used per connection."""
    requests = []

    async def run():
        async def handle(reader, writer):
            try:
                head = (await reader.readuntil(b'\r\n\r\n')).decode()
                method, path, _ = head.split('\r\n')[0].split(' ')
                length = next((int(line.split(':')[1]) for line in head.split('\r\n')
                               if line.lower().startswith('content-length')), 0)
                body = await reader.readexactly(length)
                requests.append((method, path, b'device-secret' in body))
                cookie = 'AIROS_TEST=session' in head
                extra, content, status = '', b'', '200 OK'
                if method == 'POST':
                    assert cookie
                    status = '302 Found' if password_ok else '200 OK'
                    extra = 'Location: /status.cgi\r\n' if password_ok else ''
                elif path == '/status.cgi':
                    status, content = ('200 OK', STATUS) if password_ok else ('302 Found', b'')
                elif path.startswith('/login.cgi'):
                    content = page.encode()
                else:
                    status = '302 Found'
                    checked = any(p.startswith('/cookiechecker') for _, p, _ in requests)
                    extra = ('Location: /\r\n' if path.startswith('/cookiechecker') else
                             'Location: /login.cgi?uri=/\r\n' if checked else
                             'Location: /cookiechecker?uri=/\r\nSet-Cookie: AIROS_TEST=session; Path=/\r\n')
                writer.write(f'HTTP/1.1 {status}\r\n{extra}Content-Length: {len(content)}\r\n'
                             'Connection: close\r\n\r\n'.encode() + content)
                await writer.drain()
            except (asyncio.IncompleteReadError, ConnectionError, ssl.SSLError):
                pass
            finally:
                writer.close()
        server = await asyncio.start_server(handle, '127.0.0.1', 0, ssl=contexts)
        port = server.sockets[0].getsockname()[1]
        try:
            return await online_device.collect_once('127.0.0.1', {**config, 'port': port})
        finally:
            server.close()
    try:
        return asyncio.run(run()), requests
    except Exception as exc:
        return exc, requests


def test_self_signed_airos_login_follows_cookie_check(tmp_path):
    result, requests = serve(certificate(tmp_path / 'a.pem'), {**CONFIG, 'allow_self_signed_airos': True})
    assert not isinstance(result, Exception), repr(result)
    assert result['detected_vendor'] == 'ubiquiti_m5'
    assert result['wireless'][0] == {'name': 'Wireless', 'ssid': 'AirLink', 'signal_dbm': -61}
    assert [r[:2] for r in requests] == [('GET', '/'), ('GET', '/cookiechecker?uri=/'), ('GET', '/'),
        ('GET', '/login.cgi?uri=/'), ('POST', '/login.cgi'), ('GET', '/status.cgi')]


def test_self_signed_is_refused_without_explicit_login(tmp_path):
    result, requests = serve(certificate(tmp_path / 'a.pem'), CONFIG)
    assert isinstance(result, RuntimeError) and requests == []


@pytest.mark.parametrize('page', ['MikroTik RouterOS', 'Some other device'])
def test_password_is_never_sent_to_other_self_signed_devices(tmp_path, page, monkeypatch):
    # Reached at / rather than airOS's own /login.cgi path.
    async def branding(client, base):
        await client.get(base + '/login.cgi')
        return page.lower(), '/'
    monkeypatch.setattr(online_device, 'branding', branding)
    result, requests = serve(certificate(tmp_path / 'a.pem'), {**CONFIG, 'allow_self_signed_airos': True}, page)
    assert isinstance(result, RuntimeError)
    assert requests and not any(secret for _, _, secret in requests)


def test_wrong_password_is_reported_as_rejected(tmp_path):
    result, requests = serve(certificate(tmp_path / 'a.pem'),
                             {**CONFIG, 'allow_self_signed_airos': True}, password_ok=False)
    assert isinstance(result, PermissionError)
    assert sum(method == 'POST' for method, _, _ in requests) == 1


def test_changed_certificate_stops_before_the_password(tmp_path):
    first, second = certificate(tmp_path / 'a.pem'), certificate(tmp_path / 'b.pem')

    async def run():
        async def handle(reader, writer):
            writer.close()
        servers = [await asyncio.start_server(handle, '127.0.0.1', 0, ssl=c) for c in (first, first, second)]
        pinned = device_tls.pinned_context()
        for server, trusted in zip(servers, (True, True, False)):
            port = server.sockets[0].getsockname()[1]
            if trusted:
                _, writer = await asyncio.open_connection('127.0.0.1', port, ssl=pinned)
                writer.close()
            else:
                with pytest.raises(ssl.SSLError):
                    await asyncio.open_connection('127.0.0.1', port, ssl=pinned)
            server.close()
    asyncio.run(run())


def test_airos8_authentication_endpoint():
    def respond(request):
        if request.url.path == '/':
            return httpx.Response(200, text='airOS')
        if request.url.path == '/login.cgi':
            return httpx.Response(404)
        if request.url.path == '/api/auth':
            assert request.read() == b'username=reader&password=device-secret'
            return httpx.Response(200, headers={'x-csrf-id': 'token', 'set-cookie': 'AIROS_X=1; Path=/'})
        assert request.headers['x-csrf-id'] == 'token' and request.headers['cookie'] == 'AIROS_X=1'
        return httpx.Response(200, content=STATUS.replace(b'NanoStation M5', b'LiteBeam 5AC'))
    result = asyncio.run(online_device.collect_once('10.2.3.4', CONFIG, httpx.MockTransport(respond)))
    assert result['detected_vendor'] == 'ubiquiti_ac'


def test_ssh_status_accepts_key_value_output():
    raw = (b'deviceName=Roof,deviceId=00:11,firmwareVersion=XW.ar934x.v6.3.6,platform=NanoStation M5\r\n'
           b'signal=-58\r\nfreq=5200\r\nuptime=3600\r\nlanSpeed=100Mbps-Full\r\nlanPlugged=1\r\n')
    values = {'radio.1.mode': 'managed', 'wireless.1.ssid': 'AirLink'}
    data = airos_management.status_values(raw, values)
    assert data['signal_dbm'] == -58 and data['wireless_ssids'] == ['AirLink']
    assert data['ethernet_links'] == [{'name': 'eth0', 'speed_mbps': 100}]
    assert data['uptime_seconds'] == 3600 and data['device_model'] == 'NanoStation M5'
    assert airos_management.status_values(raw, {**values, 'radio.1.mode': 'master'})['signal_dbm'] is None
