"""Ping from a customer device to an IP address or DNS name, after its login."""
import ipaddress
import json
import re
import socket
import threading

import httpx
import paramiko

from . import airos_management, device_api, routeros_native
from .device_management import ManagementError

COUNT = 4
UNAVAILABLE = ('The device could not run the ping. Check the address, the device DNS, '
               'and that its login has the RouterOS test permission.')


def valid_host(value):
    """Return a canonical IP address or DNS name; anything else is refused."""
    value = value.strip().rstrip('.')
    try:
        address = ipaddress.ip_address(value)
        if address.is_unspecified or address.is_multicast or '%' in value:
            return None
        return str(address)
    except ValueError:
        pass
    labels = value.split('.')
    if (len(value) > 253 or labels[-1].isdigit()
            or not all(re.fullmatch(r'[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?', label) for label in labels)):
        return None
    return value.lower()


def is_name(host):
    return not re.fullmatch(r'[0-9.]+|[0-9a-f:.]*:[0-9a-f:.]*', host)


def milliseconds(value):
    """RouterOS durations: 12ms, 1s20ms or 12ms345us."""
    if not isinstance(value, str) or not re.fullmatch(r'(?:\d+(?:us|ms|s))+', value):
        return None
    return round(sum(int(amount) * {'us': .001, 'ms': 1, 's': 1000}[unit]
                     for amount, unit in re.findall(r'(\d+)(us|ms|s)', value)), 3)


def summary(host, address, times, sent):
    """times holds one entry per packet: milliseconds, or None without a reply."""
    replies = [t for t in times if t is not None]
    return {'host': host, 'address': address, 'sent': sent, 'received': len(replies),
            'loss_percent': round(100 * (sent - len(replies)) / sent) if sent else 100,
            'min_ms': min(replies) if replies else None, 'max_ms': max(replies) if replies else None,
            'avg_ms': round(sum(replies) / len(replies), 3) if replies else None,
            'times_ms': times}


def routeros_summary(host, rows):
    rows = [row for row in rows if isinstance(row, dict) and 'seq' in row] if isinstance(rows, list) else []
    if not rows:
        raise ManagementError(UNAVAILABLE)
    # A router may answer "host unreachable" with a time; that is not a reply.
    times = [None if row.get('status') else milliseconds(row.get('time')) for row in rows[:COUNT]]
    address = next((row['host'] for row, t in zip(rows, times) if t is not None and row.get('host')), None)
    return summary(host, address, times, len(times))


async def routeros(host, run):
    """run(menu, values) executes one RouterOS command and returns None if refused."""
    target = host
    if is_name(host):
        answer = await run('resolve', {'domain-name': host})
        answer = answer[0] if isinstance(answer, list) and answer else answer
        # Some versions only resolve inside ping itself, so the name stays usable.
        target = valid_host(str(answer.get('ret') or '')) or host if isinstance(answer, dict) else host
    result = routeros_summary(host, await run('ping', {'address': target, 'count': str(COUNT)}))
    if result['address'] is None and target != host:
        result['address'] = target
    return result


async def native(address, config, host):
    async with routeros_native.Connection(address, config) as connection:
        async def run(menu, values):
            try:
                return await connection.command('/' + menu, values, timeout=10)
            except routeros_native.APIError:
                return None
        return await routeros(host, run)


async def rest(address, config, host, transport=None):
    from .online_device import branding
    name = '[' + address + ']' if ':' in address else address
    schemes = ['https', 'http'] if config.get('protocol') == 'both' else [config.get('protocol', 'https')]
    auth = httpx.BasicAuth(config['api_username'], config['api_password'])
    for scheme in schemes:
        base = scheme + '://' + name + (':' + str(config['port']) if config.get('port') else '')
        async with httpx.AsyncClient(timeout=httpx.Timeout(10, connect=2), follow_redirects=False,
                trust_env=False, verify=config.get('verify_tls', True), transport=transport) as client:
            try:
                page, _ = await branding(client, base)
            except (httpx.HTTPError, ValueError):
                continue
            if 'mikrotik' not in page and 'routeros' not in page:
                continue  # The password is sent only to a recognized RouterOS page.

            async def run(menu, values):
                status, raw = await device_api.request(client, 'POST', base + '/rest/' + menu, auth=auth, json=values)
                if status == 401:
                    raise PermissionError('Device login rejected')
                return json.loads(raw) if status == 200 else None
            return await routeros(host, run)
    raise ManagementError('The MikroTik web API did not answer. Reconnect and try again.')


def airos_summary(host, raw):
    text = raw.decode('utf-8', errors='replace')
    if re.search(r'bad address|unknown host', text, re.I):
        raise ManagementError('The device could not find this DNS name. Check the name and the device DNS.', 422)
    sent = re.search(r'(\d+) packets transmitted', text)
    if not sent or not int(sent[1]):
        raise ManagementError('The device could not run the ping. Check that it has a route to this address.')
    times = [None] * min(int(sent[1]), COUNT)
    for index, (seq, value) in enumerate(re.findall(r'seq=(\d+)\b.*?time=([\d.]+) ?ms', text)):
        position = int(seq) if int(seq) < len(times) else index
        if position < len(times):
            times[position] = float(value)
    address = re.search(r'^PING \S+ \(([0-9a-fA-F:.]+)\)', text, re.M)
    return summary(host, address[1] if address else None, times, len(times))


def airos(address, config, host):
    client = paramiko.SSHClient()
    client.set_missing_host_key_policy(airos_management.PinnedKey(config.get('ssh_fingerprint')))
    deadline = threading.Timer(26, client.close)
    deadline.daemon = True
    deadline.start()
    try:
        client.connect(address, port=config.get('port') or 22,
            username=config['api_username'], password=config['api_password'],
            allow_agent=False, look_for_keys=False, timeout=4, banner_timeout=4, auth_timeout=4)
        # The host is data on standard input, never part of the shell command.
        raw = airos_management.execute(
            client, 'read -r host; ping -c ' + str(COUNT) + ' "$host" 2>&1 || true', host.encode() + b'\n', timeout=18)
        return airos_summary(host, raw)
    except airos_management.TrustRequired as exc:
        return {'requires_trust': True, 'ssh_fingerprint': exc.fingerprint}
    except paramiko.AuthenticationException:
        raise PermissionError('Device login rejected') from None
    except TimeoutError:
        raise ManagementError('The ping took too long. Try again.', 504) from None
    except (paramiko.SSHException, socket.timeout, OSError, EOFError):
        raise ManagementError('Ping on Ubiquiti needs SSH. Enable the SSH server on the device and try again.') from None
    finally:
        deadline.cancel()
        client.close()
