import asyncio
from datetime import timedelta
from unittest.mock import AsyncMock

import fakeredis
import pytest
from airlink import api, device_telemetry
from airlink.db import SessionLocal
from airlink.models import Device, DeviceTelemetrySnapshot, now
from airlink.vendor_identity import identify_vendor, merge_vendor
from monitoring import airfiber, snmp, worker
from test_api import tower


@pytest.mark.parametrize('model', ['AF60-LR', 'AF-5X', 'AF-4X'])
@pytest.mark.parametrize('vendor', ['auto', 'ubiquiti_airfiber'])
def test_airfiber_snmp_signal_name_and_eth0(monkeypatch, model, vendor):
    af60 = model == 'AF60-LR'
    tables = {
        snmp.TABLES['if_name']: {'1': 'eth0', '2': 'eth1'},
        snmp.TABLES['if_type']: {'1': 6, '2': 6},
        snmp.TABLES['if_status']: {'1': 1, '2': 1},
        snmp.TABLES['if_speed_mbps']: {'1': 1000, '2': 100},
        airfiber.AF60_SSID if af60 else airfiber.LINK_NAME: {'1': 'Tower A to Tower B'},
        airfiber.AF60_SIGNAL if af60 else airfiber.RX_POWER[0]: {'1': -61},
    }
    if not af60:
        tables.update({airfiber.RX_POWER[1]: {'1': -64}, airfiber.RX_VALID[0]: {'1': 1},
                       airfiber.RX_VALID[1]: {'1': 1}, airfiber.RADIO_STATE: {'1': 1}})
    requested = []
    async def read(engine, auth, target, oid, textual=False):
        requested.append(oid)
        return tables.get(oid, {})
    replies = [(None, 0, 0, [(snmp.UPTIME, 20000)])]
    if vendor == 'auto':
        replies.append((None, 0, 0, [('oid', '1.3.6.1.4.1.41112'), ('descr', model)]))
    replies.append((None, 0, 0, [(snmp.SYS_NAME, model + ' North')]))
    monkeypatch.setattr(snmp, 'read_table', read)
    monkeypatch.setattr(snmp, 'get_cmd', AsyncMock(side_effect=replies))
    monkeypatch.setattr(snmp.UdpTransportTarget, 'create', AsyncMock(return_value=object()))
    values = asyncio.run(snmp.collect('192.0.2.1', {'version': '2c', 'community': 'test'}, 0, vendor=vendor))
    assert values['device_name'] == model + ' North'
    assert values['signal_dbm'] == (-61 if af60 else -64)
    assert values['wireless_ssids'] == ['Tower A to Tower B']
    readings = device_telemetry.readings(values, 'ubiquiti_airfiber')
    assert {'name': 'eth0', 'speed_mbps': 1000} in readings['ethernet_links']
    assert '1.3.6.1.4.1.41112.1.3.1.1.15' not in requested  # Never read encryption keys.
    assert snmp.WIRELESS_TABLES['ubiquiti']['signal_dbm'] not in requested


@pytest.mark.parametrize('value,expected', [('1000 Mbps-Full',1000), ('100 Mbps Full Duplex',100),
    ('10 Mb/s-Half',10), ('Auto',None), ('down',None), ('1000',None), ('1200 Mbps',None)])
def test_airfiber_operational_speed_parser(value, expected):
    assert airfiber.ethernet_speed(value) == expected


def test_airfiber_invalid_signal_and_vendor_speed_fallback():
    tables = {airfiber.RX_POWER[0]: {'1': -65}, airfiber.RX_VALID[0]: {'1': 2},
              airfiber.RX_POWER[1]: {'1': 0}, airfiber.ETH_STATE: {'1': 1},
              airfiber.ETH_INFO: {'1': '1000 Mbps-Full'}}
    async def read(oid, textual=False): return tables.get(oid, {})
    result = asyncio.run(airfiber.collect(read, {}))
    assert 'signal_dbm' not in result
    assert result['ethernet_links'] == [{'name': 'eth0', 'speed_mbps': 1000}]
    tables[airfiber.ETH_STATE]['1'] = 0
    assert 'ethernet_links' not in asyncio.run(airfiber.collect(read, {}))
    tables[airfiber.ETH_STATE]['1'] = 1
    assert 'ethernet_links' not in asyncio.run(airfiber.collect(read, {
        '1': {'name': 'eth0', 'type': 6, 'status': 2}}))


@pytest.mark.parametrize('model', ['AF60-LR', 'AF-5X', 'AF-4X'])
def test_airfiber_detection_and_identity(model):
    assert identify_vendor(description=model) == 'ubiquiti_airfiber'
    assert identify_vendor('1.3.6.1.4.1.41112.1.11', '') == 'ubiquiti_airfiber'
    assert identify_vendor('1.3.6.1.4.1.41112.1.3.1', '') == 'ubiquiti_airfiber'
    assert identify_vendor('1.3.6.1.4.1.14988.1', model) == 'mikrotik'
    assert merge_vendor('ubiquiti_airfiber', 'ubiquiti') == 'ubiquiti_airfiber'


@pytest.mark.parametrize('vendor', ['mikrotik', 'mikrotik_ccr', 'ubiquiti', 'ubiquiti_m5', 'ubiquiti_airfiber', 'generic'])
def test_snmp_name_sync_and_last_readings_survive_outage(client, owner, monkeypatch, vendor):
    tid = tower(client, owner)
    profile = client.post('/api/snmp-profiles/discovery-public', headers=owner,
                          json={'version': '2c'}).json()['id']
    response = client.post('/api/devices', headers=owner, json={'name': 'Initial name',
        'tower_id': tid, 'ip_address': '192.0.2.1', 'vendor': vendor, 'snmp_profile_id': profile})
    response.raise_for_status()
    did = response.json()['id']
    clock = now()
    monkeypatch.setattr(worker, 'now', lambda: clock)
    monkeypatch.setattr(api, 'now', lambda: clock)
    monkeypatch.setattr(worker, 'cache', fakeredis.FakeRedis())
    monkeypatch.setattr(worker, 'ping', AsyncMock(return_value=False))
    values = {'snmp_up': True, 'device_name': 'North radio', 'detected_vendor': 'ubiquiti_airfiber',
              'wireless_ssids': ['Backhaul'], 'signal_dbm': -62, 'interfaces': {
                  '1': {'name': 'eth0', 'type': 6, 'status': 1, 'speed_mbps': 1000},
                  '2': {'name': 'ether1', 'type': 6, 'status': 1, 'speed_mbps': 100}}}
    probe = AsyncMock(return_value=values)
    monkeypatch.setattr(worker, 'collect', probe)
    def poll():
        nonlocal clock
        clock += timedelta(seconds=60)
        async def run():
            await worker.poll(did, asyncio.Semaphore(1))
        asyncio.run(run())
        return client.get('/api/devices', headers=owner).json()[0]
    first = poll()
    assert first['name'] == 'North radio'
    if vendor in ('generic', 'ubiquiti_airfiber'):
        assert first['ethernet_auto']['name'] == 'eth0'
        assert first['ethernet_auto']['speed_mbps'] == 1000
    values['device_name'] = 'Renamed radio'
    assert poll()['name'] == 'Renamed radio'
    values['device_name'] = '  '
    assert poll()['name'] == 'Renamed radio'
    # Losing eth0 must not make Automatic display the management port's speed.
    values['interfaces']['1']['status'] = 2
    changed = poll()
    if vendor in ('generic', 'ubiquiti_airfiber'):
        assert changed['ethernet_auto']['name'] == 'eth0' and changed['ethernet_auto']['stale']
    probe.side_effect = RuntimeError('Timeout')
    for _ in range(3): last = poll()
    assert last['name'] == 'Renamed radio'
    assert last['telemetry']['signal_dbm'] == -62 and last['telemetry']['wireless_ssids'] == ['Backhaul']
    assert 'signal_dbm' in last['telemetry_stale_fields']


@pytest.mark.parametrize('reported', ['   ', 'bad\nname', None])
def test_empty_or_unsupported_snmp_identity_does_not_supply_a_name(monkeypatch, reported):
    from pysnmp.proto.rfc1905 import NoSuchInstance
    async def empty(*args, **kwargs): return {}
    monkeypatch.setattr(snmp, 'read_table', empty)
    monkeypatch.setattr(snmp.UdpTransportTarget, 'create', AsyncMock(return_value=object()))
    monkeypatch.setattr(snmp, 'get_cmd', AsyncMock(side_effect=[
        (None, 0, 0, [(snmp.UPTIME, 100)]),
        (None, 0, 0, [(snmp.SYS_NAME, reported if reported is not None else NoSuchInstance())])]))
    result = asyncio.run(snmp.collect('192.0.2.1', {'version': '1', 'community': 'test'}, 0, vendor='mikrotik'))
    assert 'device_name' not in result and result['snmp_up'] is True


def test_af60_device_name_fallback_and_radio_down():
    tables = {airfiber.AF60_NAME: {'0': 'AF60 roof'}, airfiber.LINK_NAME: {'1': 'Backhaul'},
              airfiber.RX_POWER[0]: {'1': -61}, airfiber.RX_VALID[0]: {'1': 1},
              airfiber.RADIO_STATE: {'1': 0}}
    async def read(oid, textual=False): return tables.get(oid, {})
    result = asyncio.run(airfiber.collect(read, {}, name_missing=True))
    assert result['device_name'] == 'AF60 roof'
    assert result['wireless_ssids'] == ['Backhaul']
    assert 'signal_dbm' not in result
