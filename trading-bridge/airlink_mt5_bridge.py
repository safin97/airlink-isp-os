"""AirLink MT5 bridge: lets the AirLink server use a MetaTrader 5 terminal on Windows.

Run it on the Windows PC or VPS where MetaTrader 5 is installed:

    py -m pip install MetaTrader5 cryptography
    py airlink_mt5_bridge.py

On first start it creates a private HTTPS certificate and a bridge key in
%LOCALAPPDATA%\\AirLinkMT5Bridge and prints the three values to paste into
AirLink > Trading: bridge address, bridge key and certificate fingerprint.

Safety rules enforced here, whatever the server asks:
* only gold symbols (XAUUSD with any broker suffix, or GOLD) can be traded;
* every new order must carry a stop-loss and a take-profit on the correct side;
* only positions opened with AirLink's magic number can be closed;
* every request needs the bridge key; MT5 passwords are kept in memory only.
"""
import argparse
import datetime
import hashlib
import hmac
import ipaddress
import json
import os
import re
import secrets
import socket
import ssl
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer

VERSION = '1'
MAX_BODY = 64 * 1024
SYMBOL = re.compile(r'^(XAUUSD[A-Za-z0-9._#-]{0,8}|GOLD[A-Za-z0-9._#-]{0,8})$')
TIMEFRAMES = ('M1', 'M5', 'M15', 'M30', 'H1', 'H4', 'D1')
TRADE_MODES = {0: 'demo', 1: 'contest', 2: 'real'}


class BridgeError(Exception):
    def __init__(self, message, status=400):
        super().__init__(message)
        self.status = status


def number(value, name, low=None, high=None):
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        raise BridgeError(name + ' must be a number')
    value = float(value)
    if value != value or value in (float('inf'), float('-inf')):
        raise BridgeError(name + ' must be a number')
    if (low is not None and value < low) or (high is not None and value > high):
        raise BridgeError(name + ' is out of range')
    return value


def integer(value, name, low, high):
    if isinstance(value, bool) or not isinstance(value, int) or not low <= value <= high:
        raise BridgeError(name + ' is out of range')
    return value


def symbol_name(value):
    if not isinstance(value, str) or not SYMBOL.match(value):
        raise BridgeError('Only XAUUSD (gold) can be used')
    return value


class Bridge:
    """MT5 calls. `mt5` is the MetaTrader5 module, or a test double with the same names."""

    def __init__(self, mt5):
        self.mt5 = mt5
        self.login_number = None

    def error(self, text):
        code = self.mt5.last_error() if hasattr(self.mt5, 'last_error') else None
        return BridgeError('%s (MT5 says: %s)' % (text, code) if code else text, 502)

    def account(self, expected=None):
        info = self.mt5.account_info()
        if info is None:
            raise BridgeError('MT5 is not logged in', 409)
        if expected is not None and int(info.login) != int(expected):
            raise BridgeError('MT5 is logged in to a different account', 409)
        return {'login': int(info.login), 'server': str(info.server), 'name': str(info.name),
                'currency': str(info.currency), 'mode': TRADE_MODES.get(int(info.trade_mode), 'real'),
                'balance': float(info.balance), 'equity': float(info.equity), 'profit': float(info.profit),
                'margin_free': float(info.margin_free), 'leverage': int(info.leverage)}

    def login(self, data):
        login = integer(data.get('login'), 'MT5 login', 1, 10 ** 12)
        password = data.get('password')
        server = data.get('server')
        if not isinstance(password, str) or not 0 < len(password) <= 128:
            raise BridgeError('Enter the MT5 password')
        if not isinstance(server, str) or not 0 < len(server) <= 128:
            raise BridgeError('Enter the MT5 server name')
        self.mt5.shutdown()
        if not self.mt5.initialize(login=login, password=password, server=server, timeout=60000):
            raise self.error('MT5 login failed. Check the login, password and server')
        self.login_number = login
        return self.account(login)

    def symbol(self, name):
        name = symbol_name(name)
        if not self.mt5.symbol_select(name, True):
            raise self.error('This MT5 account has no symbol ' + name)
        info = self.mt5.symbol_info(name)
        if info is None:
            raise self.error('Symbol information is unavailable for ' + name)
        return info

    def tick(self, data):
        name = symbol_name(data.get('symbol'))
        info = self.symbol(name)
        tick = self.mt5.symbol_info_tick(name)
        if tick is None:
            raise self.error('No price for ' + name)
        return {'symbol': name, 'bid': float(tick.bid), 'ask': float(tick.ask), 'time': int(tick.time),
                'digits': int(info.digits), 'volume_min': float(info.volume_min),
                'volume_max': float(info.volume_max), 'volume_step': float(info.volume_step)}

    def candles(self, data):
        name = symbol_name(data.get('symbol'))
        frame = data.get('timeframe')
        if frame not in TIMEFRAMES:
            raise BridgeError('Unknown timeframe')
        count = integer(data.get('count'), 'Candle count', 3, 1000)
        self.symbol(name)
        rates = self.mt5.copy_rates_from_pos(name, getattr(self.mt5, 'TIMEFRAME_' + frame), 0, count)
        if rates is None:
            raise self.error('No candles for ' + name)
        return {'candles': [{'time': int(r['time']), 'open': float(r['open']), 'high': float(r['high']),
                             'low': float(r['low']), 'close': float(r['close'])} for r in rates]}

    def positions(self, data):
        name = symbol_name(data.get('symbol'))
        rows = self.mt5.positions_get(symbol=name) or ()
        return {'positions': [{'ticket': int(p.ticket), 'side': 'buy' if int(p.type) == 0 else 'sell',
                               'volume': float(p.volume), 'price_open': float(p.price_open),
                               'sl': float(p.sl), 'tp': float(p.tp), 'profit': float(p.profit),
                               'swap': float(p.swap), 'magic': int(p.magic), 'time': int(p.time)}
                              for p in rows]}

    def deals(self, data):
        since = integer(data.get('since'), 'Start time', 0, 2 ** 40)
        magic = integer(data.get('magic'), 'Magic number', 1, 2 ** 31 - 1)
        start = datetime.datetime.fromtimestamp(since, datetime.timezone.utc)
        end = datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(days=1)
        rows = self.mt5.history_deals_get(start, end)
        if rows is None:
            raise self.error('Trade history is unavailable')
        result = 0.0
        for deal in rows:
            if int(deal.magic) == magic:
                result += float(deal.profit) + float(deal.commission) + float(deal.swap) + float(getattr(deal, 'fee', 0))
        return {'result': result}

    def filling(self, info):
        mode = int(getattr(info, 'filling_mode', 0))
        if mode & 1:
            return self.mt5.ORDER_FILLING_FOK
        if mode & 2:
            return self.mt5.ORDER_FILLING_IOC
        return self.mt5.ORDER_FILLING_RETURN

    def send(self, request):
        result = self.mt5.order_send(request)
        if result is None or int(result.retcode) != int(self.mt5.TRADE_RETCODE_DONE):
            detail = getattr(result, 'comment', '') if result is not None else ''
            raise self.error('MT5 refused the order' + (': ' + str(detail) if detail else ''))
        return {'order': int(getattr(result, 'order', 0)), 'deal': int(getattr(result, 'deal', 0)),
                'price': float(getattr(result, 'price', 0) or 0)}

    def order(self, data):
        self.account(data.get('login'))
        name = symbol_name(data.get('symbol'))
        side = data.get('side')
        if side not in ('buy', 'sell'):
            raise BridgeError('Side must be buy or sell')
        info = self.symbol(name)
        volume = number(data.get('volume'), 'Lot size', float(info.volume_min), float(info.volume_max))
        steps = round(volume / float(info.volume_step))
        if abs(steps * float(info.volume_step) - volume) > 1e-9:
            raise BridgeError('Lot size must be a multiple of %s' % info.volume_step)
        sl = number(data.get('sl'), 'Stop-loss', 0.000001)
        tp = number(data.get('tp'), 'Take-profit', 0.000001)
        magic = integer(data.get('magic'), 'Magic number', 1, 2 ** 31 - 1)
        tick = self.mt5.symbol_info_tick(name)
        if tick is None:
            raise self.error('No price for ' + name)
        price = float(tick.ask if side == 'buy' else tick.bid)
        gap = float(getattr(info, 'trade_stops_level', 0)) * float(info.point)
        if side == 'buy' and not (sl < price - gap and tp > price + gap):
            raise BridgeError('A buy needs its stop-loss below and take-profit above the price')
        if side == 'sell' and not (sl > price + gap and tp < price - gap):
            raise BridgeError('A sell needs its stop-loss above and take-profit below the price')
        digits = int(info.digits)
        return self.send({
            'action': self.mt5.TRADE_ACTION_DEAL, 'symbol': name, 'volume': volume,
            'type': self.mt5.ORDER_TYPE_BUY if side == 'buy' else self.mt5.ORDER_TYPE_SELL,
            'price': price, 'sl': round(sl, digits), 'tp': round(tp, digits), 'deviation': 30,
            'magic': magic, 'comment': 'AirLink bot', 'type_time': self.mt5.ORDER_TIME_GTC,
            'type_filling': self.filling(info)})

    def close(self, data):
        self.account(data.get('login'))
        ticket = integer(data.get('ticket'), 'Ticket', 1, 2 ** 63 - 1)
        magic = integer(data.get('magic'), 'Magic number', 1, 2 ** 31 - 1)
        rows = self.mt5.positions_get(ticket=ticket) or ()
        if not rows:
            raise BridgeError('This trade is already closed', 404)
        position = rows[0]
        if int(position.magic) != magic:
            raise BridgeError('Only trades opened by the AirLink bot can be closed', 403)
        name = symbol_name(str(position.symbol))
        info = self.symbol(name)
        tick = self.mt5.symbol_info_tick(name)
        if tick is None:
            raise self.error('No price for ' + name)
        buy = int(position.type) == 0
        return self.send({
            'action': self.mt5.TRADE_ACTION_DEAL, 'symbol': name, 'volume': float(position.volume),
            'type': self.mt5.ORDER_TYPE_SELL if buy else self.mt5.ORDER_TYPE_BUY, 'position': ticket,
            'price': float(tick.bid if buy else tick.ask), 'deviation': 30, 'magic': magic,
            'comment': 'AirLink close', 'type_time': self.mt5.ORDER_TIME_GTC,
            'type_filling': self.filling(info)})

    def handle(self, path, data):
        routes = {'/status': lambda d: {'version': VERSION, 'account': self.account()},
                  '/login': self.login, '/account': lambda d: self.account(d.get('login')),
                  '/tick': self.tick, '/candles': self.candles, '/positions': self.positions,
                  '/deals': self.deals, '/order': self.order, '/close': self.close}
        if path not in routes:
            raise BridgeError('Not found', 404)
        return routes[path](data)


def make_handler(bridge, key):
    class Handler(BaseHTTPRequestHandler):
        server_version = 'AirLinkMT5Bridge/' + VERSION
        sys_version = ''

        def reply(self, status, body):
            data = json.dumps(body).encode()
            self.send_response(status)
            self.send_header('Content-Type', 'application/json')
            self.send_header('Content-Length', str(len(data)))
            self.send_header('Cache-Control', 'no-store')
            self.end_headers()
            self.wfile.write(data)

        def do_POST(self):
            supplied = self.headers.get('Authorization', '')
            if not hmac.compare_digest(supplied.encode(), ('Bearer ' + key).encode()):
                return self.reply(401, {'error': 'Wrong bridge key'})
            try:
                length = int(self.headers.get('Content-Length', '0'))
            except ValueError:
                length = -1
            if not 0 <= length <= MAX_BODY:
                return self.reply(413, {'error': 'Request too large'})
            try:
                data = json.loads(self.rfile.read(length) or b'{}')
                if not isinstance(data, dict):
                    raise ValueError()
            except ValueError:
                return self.reply(400, {'error': 'Invalid request'})
            try:
                self.reply(200, bridge.handle(self.path, data))
            except BridgeError as exc:
                self.reply(exc.status, {'error': str(exc)})
            except Exception as exc:  # Keep the bridge alive; never echo request data.
                self.reply(500, {'error': 'Bridge error: ' + type(exc).__name__})

        def do_GET(self):
            self.reply(405, {'error': 'Use POST'})

        def log_message(self, form, *args):
            # Log the path and status only; bodies may carry passwords.
            sys.stderr.write('%s %s\n' % (self.log_date_time_string(), form % args))

    return Handler


def state_dir():
    base = os.environ.get('LOCALAPPDATA') or os.path.expanduser('~')
    path = os.path.join(base, 'AirLinkMT5Bridge')
    os.makedirs(path, exist_ok=True)
    return path


def bridge_key(folder):
    path = os.path.join(folder, 'bridge-key.txt')
    if not os.path.exists(path):
        with open(path, 'w') as handle:
            handle.write(secrets.token_urlsafe(32))
    with open(path) as handle:
        key = handle.read().strip()
    if len(key) < 32:
        raise SystemExit('The bridge key file is damaged. Delete %s and start again.' % path)
    return key


def certificate(folder):
    cert_path, key_path = os.path.join(folder, 'bridge-cert.pem'), os.path.join(folder, 'bridge-key.pem')
    if not (os.path.exists(cert_path) and os.path.exists(key_path)):
        from cryptography import x509
        from cryptography.hazmat.primitives import hashes, serialization
        from cryptography.hazmat.primitives.asymmetric import ec
        from cryptography.x509.oid import NameOID
        key = ec.generate_private_key(ec.SECP256R1())
        name = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, 'AirLink MT5 bridge')])
        start = datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(days=1)
        cert = (x509.CertificateBuilder().subject_name(name).issuer_name(name).public_key(key.public_key())
                .serial_number(x509.random_serial_number()).not_valid_before(start)
                .not_valid_after(start + datetime.timedelta(days=3650))
                .sign(key, hashes.SHA256()))
        with open(key_path, 'wb') as handle:
            handle.write(key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8,
                                           serialization.NoEncryption()))
        with open(cert_path, 'wb') as handle:
            handle.write(cert.public_bytes(serialization.Encoding.PEM))
    with open(cert_path) as handle:
        der = ssl.PEM_cert_to_DER_cert(handle.read())
    return cert_path, key_path, hashlib.sha256(der).hexdigest()


def local_address():
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as probe:
            probe.connect(('192.0.2.1', 9))
            return probe.getsockname()[0]
    except OSError:
        return '127.0.0.1'


def main():
    parser = argparse.ArgumentParser(description='AirLink MT5 bridge')
    parser.add_argument('--host', default='0.0.0.0', help='Address to listen on (default: all)')
    parser.add_argument('--port', type=int, default=8765)
    args = parser.parse_args()
    ipaddress.ip_address(args.host)
    import MetaTrader5 as mt5
    folder = state_dir()
    key = bridge_key(folder)
    cert_path, key_path, fingerprint = certificate(folder)
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.minimum_version = ssl.TLSVersion.TLSv1_2
    context.load_cert_chain(cert_path, key_path)
    server = HTTPServer((args.host, args.port), make_handler(Bridge(mt5), key))
    server.socket = context.wrap_socket(server.socket, server_side=True)
    host = local_address() if args.host == '0.0.0.0' else args.host
    print('AirLink MT5 bridge is running. Keep MetaTrader 5 open on this PC.')
    print('Paste these into AirLink > Trading:')
    print('  Bridge address:          https://%s:%d' % (host, args.port))
    print('  Bridge key:              %s' % key)
    print('  Certificate fingerprint: %s' % fingerprint)
    print('Keep the bridge key private. Press Ctrl+C to stop.')
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        mt5.shutdown()


if __name__ == '__main__':
    main()
