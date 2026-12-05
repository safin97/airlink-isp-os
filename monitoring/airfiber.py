"""Read selected Ubiquiti AF60 and classic airFiber objects, never configuration keys.

Vendor-authored UI-AF60-MIB (20211005) and UBNT-AirFIBER-MIB (20140527);
source links and OID meanings are in docs/MONITORING.md.
"""
import re
from airlink.vendor_identity import device_name

AF60_SSID = '1.3.6.1.4.1.41112.1.11.1.1.4'
AF60_SIGNAL = '1.3.6.1.4.1.41112.1.11.1.3.1.3'
AF60_NAME = '1.3.6.1.4.1.41112.1.11.1.2.3'
LINK_NAME = '1.3.6.1.4.1.41112.1.3.1.1.14'
RX_POWER = ['1.3.6.1.4.1.41112.1.3.2.1.11', '1.3.6.1.4.1.41112.1.3.2.1.14']
RX_VALID = ['1.3.6.1.4.1.41112.1.3.2.1.12', '1.3.6.1.4.1.41112.1.3.2.1.15']
RADIO_STATE = '1.3.6.1.4.1.41112.1.3.2.1.26'
ETH_STATE = '1.3.6.1.4.1.41112.1.3.2.1.27'
ETH_INFO = '1.3.6.1.4.1.41112.1.3.2.1.43'


def signal(value):
    return isinstance(value, (int, float)) and not isinstance(value, bool) and -150 <= value < 0


def ethernet_speed(value):
    if not isinstance(value, str):
        return None
    # This is the operational link-info string, not configured speed or RF capacity.
    match = re.fullmatch(r'\s*(10|100|1000)\s*(?:Mbps|Mb/s)(?:\s*[-,]?\s*(?:Full|Half)(?:[- ]Duplex)?)?\s*', value, re.I)
    return int(match[1]) if match else None


async def collect(read, interfaces, name_missing=False):
    values = {}
    names = await read(AF60_SSID, textual=True)
    measured = await read(AF60_SIGNAL)
    valid = {index: value for index, value in measured.items() if signal(value)}
    if not names:
        names = await read(LINK_NAME, textual=True)
    names = sorted({name for value in names.values() if (name := device_name(value))})
    if names:
        values['wireless'] = {'ssid': {str(i): name for i, name in enumerate(names)}}
        values['wireless_ssids'] = names
    if not valid:
        states = await read(RADIO_STATE)
        for chain, (power_oid, valid_oid) in enumerate(zip(RX_POWER, RX_VALID)):
            powers, flags = await read(power_oid), await read(valid_oid)
            for index, value in powers.items():
                if signal(value) and flags.get(index, 1) == 1 and states.get(index, 1) == 1:
                    valid[f'{chain}:{index}'] = value
    if valid:
        values.setdefault('wireless', {})['signal_dbm'] = valid
        values['signal_dbm'] = min(valid.values())
    if name_missing:
        reported = {name for value in (await read(AF60_NAME, textual=True)).values()
                    if (name := device_name(value))}
        if len(reported) == 1:
            values['device_name'] = reported.pop()
    eth0 = next((p for p in interfaces.values() if str(p.get('name', '')).lower() == 'eth0'), None)
    if eth0 is None or (eth0.get('status') == 1 and not eth0.get('speed_mbps') and eth0.get('admin_status') != 2):
        states = await read(ETH_STATE)
        infos = await read(ETH_INFO, textual=True)
        speeds = {speed for index, value in infos.items()
                  if states.get(index) == 1 and (speed := ethernet_speed(value))}
        if len(speeds) == 1:
            # Retain other measured ports for the Ethernet selector. The automatic
            # airFiber display uses eth0 only and never borrows the management port.
            links = [{'name': p.get('name', i), 'speed_mbps': p['speed_mbps']}
                     for i, p in interfaces.items() if p.get('type') == 6 and p.get('status') == 1
                     and p.get('admin_status') != 2 and p.get('speed_mbps', 0) > 0]
            values['ethernet_links'] = [p for p in links if p['name'].lower() != 'eth0'] + [
                {'name': 'eth0', 'speed_mbps': speeds.pop()}]
    return values
