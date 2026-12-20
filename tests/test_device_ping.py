"""Ping from a customer device: MikroTik REST/API and Ubiquiti SSH."""
import asyncio
import json
import os
import socket
import subprocess
import threading

import httpx
import paramiko
import pytest
from airlink import device_ping, online_device, routeros_native
from airlink.device_management import ManagementError
from test_api import user
from test_online_device import MANUAL, PATH, setup_login

KEY = paramiko.RSAKey.generate(2048)
WEB = {'transport': 'web', 'protocol': 'https'}
BODY = {**MANUAL, 'host': '8.8.8.8', 'vendor': 'MikroTik', 'connection': WEB}
CONFIG = {'api_username': 'reader', 'api_password': 'device-secret', 'protocol': 'https', 'verify_tls': True}
DONE = {'host': '8.8.8.8', 'address': '8.8.8.8', 'sent': 4, 'received': 4, 'loss_percent': 0,
        'min_ms': 1, 'max_ms': 1, 'avg_ms': 1, 'times_ms': [1, 1, 1, 1]}


@pytest.mark.parametrize('value,expected', [
    ('8.8.8.8', '8.8.8.8'), (' 192.168.1.1 ', '192.168.1.1'), ('2001:4860:4860::8888', '2001:4860:4860::8888'),
    ('Google.com', 'google.com'), ('dns.google.', 'dns.google'), ('router', 'router'),
    ('', None), ('8.8.8', None), ('999.1.1.1', None), ('0.0.0.0', None), ('224.0.0.1', None),
    ('-c', None), ('a;reboot', None), ('$(reboot)', None), ('a b', None), ('a\nreboot', None),
    ('http://google.com', None), ('a..b', None), ('fe80::1%eth0', None), ('x' * 64 + '.com', None)])
def test_only_addresses_and_dns_names_are_accepted(value, expected):
    assert device_ping.valid_host(value) == expected


@pytest.mark.parametrize('value,expected', [('12ms', 12), ('12ms345us', 12.345), ('1s20ms', 1020),
                                            ('890us', .89), ('', None), (None, None), ('fast', None)])
def test_routeros_durations(value, expected):
    assert device_ping.milliseconds(value) == expected


def routeros_rest(request):
    if request.url.path == '/':
        assert 'authorization' not in request.headers
        return httpx.Response(200, text='RouterOS')
    body = json.loads(request.read())
    if request.url.path == '/rest/resolve':
        assert body == {'domain-name': 'google.com'}
        return httpx.Response(200, json=[{'ret': '142.250.1.1'}])
    assert request.url.path == '/rest/ping' and body['count'] == '4'
    target = body['address']
    return httpx.Response(200, json=[
        {'seq': '0', 'host': target, 'time': '10ms'}, {'seq': '1', 'host': target, 'status': 'timeout'},
        {'seq': '2', 'host': '10.0.0.1', 'time': '5ms', 'status': 'host unreachable'},
        {'seq': '3', 'host': target, 'time': '20ms500us'}])


@pytest.mark.parametrize('host,address', [('8.8.8.8', '8.8.8.8'), ('google.com', '142.250.1.1')])
def test_mikrotik_rest_ping_counts_only_real_replies(host, address):
    result = asyncio.run(device_ping.rest('10.2.3.4', CONFIG, host, httpx.MockTransport(routeros_rest)))
    assert result == {'host': host, 'address': address, 'sent': 4, 'received': 2, 'loss_percent': 50,
                      'min_ms': 10, 'max_ms': 20.5, 'avg_ms': 15.25, 'times_ms': [10, None, None, 20.5]}


def test_rest_password_is_not_sent_to_another_device():
    def handler(request):
        assert request.url.path == '/' and 'authorization' not in request.headers
        return httpx.Response(200, text='Some other router')
    with pytest.raises(ManagementError):
        asyncio.run(device_ping.rest('10.2.3.4', CONFIG, '8.8.8.8', httpx.MockTransport(handler)))


def test_rest_rejected_login_and_missing_permission():
    for status, error in ((401, PermissionError), (403, ManagementError), (500, ManagementError)):
        def handler(request):
            return httpx.Response(200, text='MikroTik') if request.url.path == '/' else httpx.Response(status)
        with pytest.raises(error):
            asyncio.run(device_ping.rest('10.2.3.4', CONFIG, '8.8.8.8', httpx.MockTransport(handler)))


def native_device(replies):
    """A RouterOS API device on a real local socket."""
    seen = []

    async def run(host):
        async def handle(reader, writer):
            connection = routeros_native.Connection('', {})
            connection.reader = reader
            try:
                while True:
                    sentence = []
                    while True:
                        item = await connection.read_word()
                        if not item:
                            break
                        sentence.append(item)
                    seen.append(sentence)
                    for answer in replies.get(sentence[0], [['!done']]):
                        writer.write(b''.join(map(routeros_native.word, answer)) + b'\0')
                    await writer.drain()
            except (asyncio.IncompleteReadError, ConnectionError):
                writer.close()
        server = await asyncio.start_server(handle, '127.0.0.1', 0)
        try:
            return await device_ping.native('127.0.0.1', {
                **CONFIG, 'transport': 'routeros', 'port': server.sockets[0].getsockname()[1]}, host)
        finally:
            server.close()
    return run, seen


def test_mikrotik_api_ping_by_name():
    run, seen = native_device({
        '/resolve': [['!done', '=ret=142.250.1.1']],
        '/ping': [['!re', f'=seq={n}', '=host=142.250.1.1', f'=time={n + 1}ms'] for n in range(4)] + [['!done']]})
    result = asyncio.run(run('google.com'))
    assert (result['address'], result['received'], result['avg_ms']) == ('142.250.1.1', 4, 2.5)
    assert seen[-1] == ['/ping', '=address=142.250.1.1', '=count=4']


def test_mikrotik_api_without_resolve_or_test_permission():
    denied = [['!trap', '=message=not enough permissions (9)'], ['!done']]
    run, seen = native_device({'/resolve': denied, '/ping': denied})
    with pytest.raises(ManagementError, match='test permission'):
        asyncio.run(run('google.com'))
    assert seen[-1] == ['/ping', '=address=google.com', '=count=4']


class Server(paramiko.ServerInterface):
    def __init__(self, env):
        self.env, self.passwords = env, []

    def check_auth_password(self, username, password):
        self.passwords.append(password)
        return paramiko.AUTH_SUCCESSFUL if password == 'device-secret' else paramiko.AUTH_FAILED

    def get_allowed_auths(self, username):
        return 'password'

    def check_channel_request(self, kind, chanid):
        return paramiko.OPEN_SUCCEEDED

    def check_channel_exec_request(self, channel, command):
        def run():
            content = b''
            while True:
                part = channel.recv(1024)
                if not part:
                    break
                content += part
            done = subprocess.run(['/bin/sh', '-c', command.decode()], input=content, env=self.env,
                                  stdout=subprocess.PIPE, timeout=10)
            channel.sendall(done.stdout)
            channel.send_exit_status(done.returncode)
            channel.close()
        threading.Thread(target=run, daemon=True).start()
        return True


@pytest.fixture
def ubiquiti(tmp_path):
    """A real SSH server whose ping program records its exact arguments."""
    arguments = tmp_path / 'arguments'
    program = tmp_path / 'ping'

    def start(output, code=0):
        (tmp_path / 'output').write_text(output)
        program.write_text(f'#!/bin/sh\nprintf "%s\\n" "$@" > "{arguments}"\ncat "{tmp_path}/output"\nexit {code}\n')
        program.chmod(0o755)
        listener = socket.create_server(('127.0.0.1', 0))
        server = Server({'PATH': f'{tmp_path}:{os.environ["PATH"]}'})

        def accept():
            while True:
                try:
                    connection, _ = listener.accept()
                except OSError:
                    return
                transport = paramiko.Transport(connection)
                transport.add_server_key(KEY)
                try:
                    transport.start_server(server=server)
                except (paramiko.SSHException, EOFError, OSError):
                    pass
        threading.Thread(target=accept, daemon=True).start()
        listeners.append(listener)
        return server, {**CONFIG, 'port': listener.getsockname()[1]}
    listeners = []
    yield start, arguments
    for listener in listeners:
        listener.close()


REPLY = '''PING google.com (142.250.1.1): 56 data bytes
64 bytes from 142.250.1.1: seq=0 ttl=117 time=12.5 ms
64 bytes from 142.250.1.1: seq=2 ttl=117 time=14.5 ms

--- google.com ping statistics ---
4 packets transmitted, 2 packets received, 50% packet loss
round-trip min/avg/max = 12.5/13.5/14.5 ms
'''


def test_ubiquiti_ping_trusts_key_first_then_logs_in(ubiquiti):
    start, arguments = ubiquiti
    server, config = start(REPLY)
    trust = device_ping.airos('127.0.0.1', config, 'google.com')
    assert trust['requires_trust'] is True and server.passwords == [] and not arguments.exists()
    pinned = {**config, 'ssh_fingerprint': trust['ssh_fingerprint']}
    result = device_ping.airos('127.0.0.1', pinned, 'google.com')
    assert result == {'host': 'google.com', 'address': '142.250.1.1', 'sent': 4, 'received': 2, 'loss_percent': 50,
                      'min_ms': 12.5, 'max_ms': 14.5, 'avg_ms': 13.5, 'times_ms': [12.5, None, 14.5, None]}
    assert arguments.read_text().splitlines() == ['-c', '4', 'google.com']
    # Even a value that skipped validation stays one argument, never a command.
    device_ping.airos('127.0.0.1', pinned, '$(id); reboot "`id`')
    assert arguments.read_text().splitlines() == ['-c', '4', '$(id); reboot "`id`']
    with pytest.raises(PermissionError):
        device_ping.airos('127.0.0.1', {**pinned, 'api_password': 'wrong'}, '8.8.8.8')
    sent = len(server.passwords)
    with pytest.raises(ManagementError) as changed:
        device_ping.airos('127.0.0.1', {**config, 'ssh_fingerprint': 'SHA256:' + 'A' * 43}, '8.8.8.8')
    assert changed.value.status == 409 and len(server.passwords) == sent


@pytest.mark.parametrize('output,code,message', [
    ("ping: bad address 'nope.example'\n", 1, 'DNS name'), ('ping: sendto: Network is unreachable\n', 1, 'route')])
def test_ubiquiti_ping_errors(ubiquiti, output, code, message):
    _, config = ubiquiti[0](output, code)
    key = device_ping.airos('127.0.0.1', config, 'nope.example')['ssh_fingerprint']
    with pytest.raises(ManagementError, match=message):
        device_ping.airos('127.0.0.1', {**config, 'ssh_fingerprint': key}, 'nope.example')


def test_no_reply_is_a_result_not_an_error():
    raw = b'PING 10.9.9.9 (10.9.9.9): 56 data bytes\n\n4 packets transmitted, 0 packets received, 100% packet loss\n'
    result = device_ping.airos_summary('10.9.9.9', raw)
    assert (result['received'], result['loss_percent'], result['avg_ms']) == (0, 100, None)


def test_ping_route_access_choice_and_audit(client, owner, monkeypatch):
    setup_login(client, owner, monkeypatch)
    calls = []

    def fake(name):
        async def run(address, config, host):
            calls.append((name, address, config['port'], config['ssh_fingerprint'], host, config['api_password']))
            return {**DONE, 'host': host}
        return run
    monkeypatch.setattr(device_ping, 'rest', fake('rest'))
    monkeypatch.setattr(device_ping, 'native', fake('native'))
    monkeypatch.setattr(device_ping, 'airos', lambda address, config, host: calls.append(
        ('ssh', address, config['port'], config['ssh_fingerprint'], host, config['api_password'])) or DONE)
    send = lambda headers=owner, **change: client.post(PATH + '/ping', headers=headers, json={**BODY, **change})
    result = send()
    assert result.status_code == 200, result.text
    assert result.json() == DONE
    key, password = 'SHA256:' + 'A' * 43, MANUAL['login']['password']
    assert send(host='Google.com', connection={'transport': 'routeros', 'port': 8799}).status_code == 200
    # The web port of a Ubiquiti device is never used for SSH.
    assert send(vendor='Ubiquiti', connection={**WEB, 'port': 8443}, ssh_fingerprint=key).status_code == 200
    assert calls == [('rest', '10.2.3.4', None, None, '8.8.8.8', password),
                     ('native', '10.2.3.4', 8799, None, 'google.com', password),
                     ('ssh', '10.2.3.4', None, key, '8.8.8.8', password)]
    for change, status in (({'host': '8.8.8.8; reboot'}, 422), ({'host': ''}, 422), ({'session_id': 'stale'}, 409),
                           ({'ip_address': '10.2.3.9'}, 409), ({'vendor': 'Tenda'}, 422),
                           ({'connection': {'transport': 'airos_ssh'}}, 409),
                           ({'vendor': 'Ubiquiti', 'connection': {'transport': 'routeros'}}, 409)):
        assert send(**change).status_code == status, change
    assert send(headers={}).status_code == 401
    mid, manager = user(client, owner, 'manager', 'ping-reader')
    client.put('/api/integrations/sas4', headers=manager,
               json={'username': 'radius-reader', 'password': 'sas-secret'}).raise_for_status()
    for sections, status in ((['isp_card'], 403), (['online_device_login'], 403),
                             (['isp_card', 'online_device_login'], 200)):
        client.put('/api/users/' + mid + '/sections', headers=owner,
                   json={'sections': sections, 'editable_sections': []}).raise_for_status()
        assert send(headers=manager).status_code == status
    assert len(calls) == 4
    from airlink.db import SessionLocal
    from airlink.models import AuditLog
    with SessionLocal() as db:
        assert db.query(AuditLog).filter_by(action='online_device.ping', target='10.2.3.4').count() == 4


def test_one_ping_at_a_time_and_errors_hide_credentials(client, owner, monkeypatch):
    from airlink import api
    setup_login(client, owner, monkeypatch)
    lock = api.cache.lock('online-device-ping:10.2.3.4', timeout=40)
    assert lock.acquire(blocking=False)
    assert client.post(PATH + '/ping', headers=owner, json=BODY).status_code == 409
    lock.release()
    for error, status in ((PermissionError(), 502), (ManagementError('No route', 422), 422),
                          (asyncio.TimeoutError(), 504), (OSError('private'), 502)):
        async def fail(*args):
            raise error
        monkeypatch.setattr(online_device.device_ping, 'rest', fail)
        result = client.post(PATH + '/ping', headers=owner, json=BODY)
        assert result.status_code == status
        assert 'private' not in result.text and MANUAL['login']['password'] not in result.text
