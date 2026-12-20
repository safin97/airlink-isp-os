"""Device type for online users: login page first, then the session's MAC address."""
import asyncio
from types import SimpleNamespace

import httpx
import pytest
from airlink import customer_probes as probes
from airlink import device_api
from airlink.mac_vendors import MAKERS, PREFIXES, mac_vendor
from airlink.vendor_identity import VENDOR_LABELS

USER = SimpleNamespace(id='one')


def first(vendor):
    return PREFIXES[vendor].split()[0]


def test_airos_cookie_check_and_late_logo_identify_ubiquiti():
    seen = []

    def handler(request):
        seen.append(request.url.path)
        assert request.method == 'GET' and 'authorization' not in request.headers
        if request.url.path == '/login.cgi':
            return httpx.Response(200, text=' ' * 2800 + '<img src="/1/images/airos_logo.png">')
        if request.url.path == '/cookiechecker':
            return httpx.Response(302, headers={'location': '/'})
        done = '/cookiechecker' in seen
        return httpx.Response(302, headers={'location': '/login.cgi?uri=/' if done else '/cookiechecker?uri=/'})
    result = device_api.detect_vendor('192.0.2.1', {'allow_http': False}, httpx.MockTransport(handler))
    assert asyncio.run(result) == 'ubiquiti'
    assert seen == ['/', '/cookiechecker', '/', '/login.cgi']


def test_redirect_loops_and_later_external_redirects_stop():
    calls = []

    def loop(request):
        calls.append(request.url.host)
        return httpx.Response(302, headers={'location': '/again'})
    assert asyncio.run(device_api.detect_vendor('192.0.2.1', {'allow_http': False},
                                                httpx.MockTransport(loop))) == 'generic'
    assert len(calls) == 5

    def external(request):
        assert request.url.host == '192.0.2.1'
        return httpx.Response(302, text='MikroTik', headers={
            'location': '/next' if request.url.path == '/' else 'https://192.0.2.9/'})
    assert asyncio.run(device_api.detect_vendor('192.0.2.1', {'allow_http': False},
                                                httpx.MockTransport(external))) == 'generic'


def test_mac_prefixes_are_valid_and_belong_to_one_brand():
    prefixes = [p for group in PREFIXES.values() for p in group.split()]
    assert len(prefixes) == len(set(prefixes)) == len(MAKERS)
    assert all(len(p) == 6 and int(p, 16) & 0x030000 == 0 for p in prefixes)
    assert set(PREFIXES) <= set(VENDOR_LABELS)


@pytest.mark.parametrize('value', [None, '', 7, 'D4CA6D', 'zz:ca:6d:00:00:01', 'D6:CA:6D:00:00:01'])
def test_unusable_mac_addresses_stay_generic(value):
    assert mac_vendor(value) == 'generic'


@pytest.mark.parametrize('separator', [':', '-', ''])
def test_mac_formats(separator):
    value = first('tenda') + '00AB01'
    assert mac_vendor(separator.join(value[i:i + 2] for i in range(0, 12, 2)).lower()) == 'tenda'


def enrich(monkeypatch, mac, cached=None, **config):
    monkeypatch.setattr(probes, 'configuration', lambda *a: {**probes.DEFAULTS, **config})
    service = probes.ProbeService()
    service.pool = SimpleNamespace(submit=lambda method, key, *a: queued.append(key))
    queued = []

    def rows():
        return {'clients': [{'username': 'customer', 'session_id': 1, 'ip_address': '192.168.1.20',
                             'mac_address': mac}]}
    row = service.enrich(None, USER, rows())['clients'][0]
    if cached:
        service.pending.clear()
        service.cache[queued[0]] = (probes.time.monotonic(), cached)
        row = service.enrich(None, USER, rows())['clients'][0]
    return row


UNKNOWN = {'detected_vendor': 'generic', 'vendor_label': 'Unknown / Generic',
           'telemetry_status': 'credentials_required'}


@pytest.mark.parametrize('vendor,label,status', [
    ('mikrotik', 'MikroTik', 'credentials_required'), ('ubiquiti', 'Ubiquiti', 'credentials_required'),
    ('tplink', 'TP-Link', 'identity_only'), ('tenda', 'Tenda', 'identity_only')])
def test_silent_device_is_identified_by_mac(monkeypatch, vendor, label, status):
    mac = first(vendor) + '000001'
    waiting = enrich(monkeypatch, mac)
    assert (waiting['vendor_label'], waiting['telemetry_status']) == (label, 'connecting')
    row = enrich(monkeypatch, mac, UNKNOWN)
    assert row['detected_vendor'] == vendor and row['vendor_label'] == label
    assert row['telemetry_status'] == status and row['vendor_detection_source'] == 'MAC address'


def test_device_answer_wins_over_mac_and_disabled_checks_stay_off(monkeypatch):
    mac = first('tplink') + '000001'
    row = enrich(monkeypatch, mac, {'detected_vendor': 'mikrotik', 'vendor_label': 'MikroTik',
                                    'telemetry_status': 'identity_only'})
    assert row['vendor_label'] == 'MikroTik'
    assert enrich(monkeypatch, mac, enabled=False)['detected_vendor'] == 'generic'
