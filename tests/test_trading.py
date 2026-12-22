import importlib.util
import json
import ssl
import threading
from http.server import HTTPServer
from pathlib import Path
from types import SimpleNamespace

import pytest

from airlink import trading
from airlink.db import SessionLocal
from airlink.models import TradingAccount
from airlink.security import cipher

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('mt5_bridge', ROOT / 'trading-bridge/airlink_mt5_bridge.py')
mt5_bridge = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mt5_bridge)
PASSWORD = 'AirLink-Testing-Password-428!'


class FakeMT5:
    """The parts of the MetaTrader5 module the bridge uses."""
    TIMEFRAME_M15 = 15
    TRADE_ACTION_DEAL = 1
    ORDER_TYPE_BUY, ORDER_TYPE_SELL = 0, 1
    ORDER_TIME_GTC = 0
    ORDER_FILLING_FOK, ORDER_FILLING_IOC, ORDER_FILLING_RETURN = 0, 1, 2
    TRADE_RETCODE_DONE = 10009

    def __init__(self, mode=0):
        self.logged_in, self.mode, self.sent, self.positions = None, mode, [], []

    def last_error(self):
        return (1, 'fake')

    def shutdown(self):
        self.logged_in = None

    def initialize(self, login, password, server, timeout):
        if password != 'mt5-secret':
            return False
        self.logged_in = login
        return True

    def account_info(self):
        if self.logged_in is None:
            return None
        return SimpleNamespace(login=self.logged_in, server='Demo-Server', name='Owner', currency='USD',
                               trade_mode=self.mode, balance=1000.0, equity=990.0, profit=-10.0,
                               margin_free=900.0, leverage=100)

    def symbol_select(self, name, enable):
        return name.startswith('XAUUSD')

    def symbol_info(self, name):
        return SimpleNamespace(digits=2, volume_min=0.01, volume_max=50.0, volume_step=0.01, point=0.01,
                               trade_stops_level=10, filling_mode=2)

    def symbol_info_tick(self, name):
        return SimpleNamespace(bid=2000.0, ask=2000.3, time=1)

    def copy_rates_from_pos(self, name, frame, start, count):
        return [{'time': i * 900, 'open': 1, 'high': 1, 'low': 1, 'close': 1} for i in range(count)]

    def positions_get(self, symbol=None, ticket=None):
        return tuple(p for p in self.positions if ticket is None or p.ticket == ticket)

    def history_deals_get(self, start, end):
        return (SimpleNamespace(magic=trading.MAGIC, profit=-5.0, commission=-1.0, swap=0.0, fee=0.0),
                SimpleNamespace(magic=1, profit=-500.0, commission=0.0, swap=0.0))

    def order_send(self, request):
        self.sent.append(request)
        return SimpleNamespace(retcode=10009, order=77, deal=78, price=request['price'], comment='done')


def test_bridge_refuses_unsafe_orders():
    mt5 = FakeMT5()
    bridge = mt5_bridge.Bridge(mt5)
    bridge.login({'login': 5, 'password': 'mt5-secret', 'server': 'Demo'})
    order = {'login': 5, 'symbol': 'XAUUSD', 'side': 'buy', 'volume': 0.01, 'sl': 1990.0, 'tp': 2010.0,
             'magic': trading.MAGIC}
    assert bridge.order(order)['order'] == 77
    sent = mt5.sent[-1]
    assert sent['sl'] == 1990.0 and sent['tp'] == 2010.0 and sent['magic'] == trading.MAGIC
    for bad in ({'symbol': 'EURUSD'}, {'sl': 2005.0}, {'tp': 1995.0}, {'sl': None}, {'volume': 0.015},
                {'volume': 99}, {'side': 'hold'}, {'login': 6}):
        with pytest.raises(mt5_bridge.BridgeError):
            bridge.order({**order, **bad})
    with pytest.raises(mt5_bridge.BridgeError, match='stop-loss above'):
        bridge.order({**order, 'side': 'sell'})
    assert len(mt5.sent) == 1
    mt5.positions = [SimpleNamespace(ticket=9, magic=1, symbol='XAUUSD', type=0, volume=1.0)]
    with pytest.raises(mt5_bridge.BridgeError, match='AirLink bot'):
        bridge.close({'login': 5, 'ticket': 9, 'magic': trading.MAGIC})
    assert bridge.deals({'since': 0, 'magic': trading.MAGIC})['result'] == -6.0


def test_bridge_login_failure_and_password_not_echoed():
    bridge = mt5_bridge.Bridge(FakeMT5())
    with pytest.raises(mt5_bridge.BridgeError) as error:
        bridge.login({'login': 5, 'password': 'wrong-secret', 'server': 'Demo'})
    assert 'wrong-secret' not in str(error.value)
    with pytest.raises(mt5_bridge.BridgeError, match='not logged in'):
        bridge.account()


@pytest.fixture
def https_bridge(tmp_path):
    mt5 = FakeMT5()
    cert, key, fingerprint = mt5_bridge.certificate(str(tmp_path))
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(cert, key)
    server = HTTPServer(('127.0.0.1', 0), mt5_bridge.make_handler(mt5_bridge.Bridge(mt5), 'k' * 43))
    server.socket = context.wrap_socket(server.socket, server_side=True)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    yield SimpleNamespace(url='https://127.0.0.1:%d' % server.server_port, fingerprint=fingerprint, mt5=mt5)
    server.shutdown()
    server.server_close()


def test_server_reaches_bridge_only_with_pinned_certificate_and_key(https_bridge):
    good = trading.Bridge(https_bridge.url, 'k' * 43, https_bridge.fingerprint)
    info = good.call('/login', {'login': 5, 'password': 'mt5-secret', 'server': 'Demo'})
    assert info['mode'] == 'demo' and info['login'] == 5
    with pytest.raises(trading.BridgeError, match='certificate changed'):
        trading.Bridge(https_bridge.url, 'k' * 43, '0' * 64).call('/account', {})
    with pytest.raises(trading.BridgeError, match='Wrong bridge key'):
        trading.Bridge(https_bridge.url, 'x' * 43, https_bridge.fingerprint).call('/account', {})
    with pytest.raises(trading.BridgeError, match='Only XAUUSD'):
        good.call('/tick', {'symbol': 'BTCUSD'})


def test_moving_average_cross():
    assert trading.cross([5, 5, 5, 5, 1, 12], 2, 4) == 'buy'
    assert trading.cross([5, 5, 5, 5, 9, -2], 2, 4) == 'sell'
    assert trading.cross([5, 5, 5, 5, 5, 5], 2, 4) is None
    assert trading.cross([1, 2], 2, 4) is None


class FakeBridge:
    def __init__(self, closes, mode='demo', positions=(), closed_today=0.0):
        self.closes, self.mode, self.positions, self.closed_today = list(closes), mode, list(positions), closed_today
        self.calls = []

    def call(self, path, payload=None, timeout=20):
        self.calls.append((path, payload))
        if path == '/account':
            return {'login': 5, 'mode': self.mode}
        if path == '/candles':
            closes = self.closes + [0]  # Forming candle, ignored by the bot.
            return {'candles': [{'time': (i + 1) * 900, 'close': c} for i, c in enumerate(closes)]}
        if path == '/positions':
            return {'positions': self.positions}
        if path == '/deals':
            return {'result': self.closed_today}
        if path == '/tick':
            return {'bid': 2000.0, 'ask': 2000.5, 'digits': 2}
        if path in ('/order', '/close'):
            return {'order': 1}
        raise AssertionError(path)

    def sent(self, path):
        return [payload for name, payload in self.calls if name == path]


def bot_row(**changes):
    config = {**trading.DEFAULT_CONFIG, 'fast': 2, 'slow': 4, 'lot': 0.05, 'max_lot': 0.05,
              'stop_loss': 5.0, 'take_profit': 10.0, 'daily_loss_limit': 50.0}
    return SimpleNamespace(**{'config': config, 'state': {'last_candle': 900, 'log': []}, 'allow_real': False,
                              'mt5_login': 5, **changes})


BUY = [5, 5, 5, 5, 1, 12]


def test_bot_opens_one_trade_with_stop_loss_on_a_new_cross():
    bridge, row = FakeBridge(BUY), bot_row()
    state = trading.run_bot(row, bridge)
    (order,) = bridge.sent('/order')
    assert order['side'] == 'buy' and order['volume'] == 0.05 and order['magic'] == trading.MAGIC
    assert order['sl'] == 1995.5 and order['tp'] == 2010.5
    assert state['last_candle'] == 6 * 900
    row.state = state
    trading.run_bot(row, bridge)  # Same candle again: no second trade.
    assert len(bridge.sent('/order')) == 1


def test_bot_waits_for_a_new_candle_after_start():
    bridge, row = FakeBridge(BUY), bot_row(state={'last_candle': None, 'log': []})
    state = trading.run_bot(row, bridge)
    assert not bridge.sent('/order') and state['last_candle'] == 6 * 900


def test_bot_obeys_limits():
    mine = {'ticket': 3, 'side': 'buy', 'magic': trading.MAGIC, 'profit': 0.0}
    bridge = FakeBridge(BUY, positions=[mine])
    trading.run_bot(bot_row(), bridge)
    assert not bridge.sent('/order')  # Max open trades reached.
    bridge = FakeBridge(BUY, closed_today=-50.0)
    state = trading.run_bot(bot_row(), bridge)
    assert not bridge.sent('/order') and state['status'] == 'daily_limit'
    assert state['halted_day'] == trading.day_start().date().isoformat()
    bridge = FakeBridge(BUY, mode='real')
    state = trading.run_bot(bot_row(), bridge)
    assert not bridge.sent('/order') and not bridge.sent('/candles') and state['status'] == 'real_blocked'
    bridge = FakeBridge(BUY, mode='contest')
    trading.run_bot(bot_row(), bridge)
    assert not bridge.sent('/order')
    bridge = FakeBridge(BUY, mode='real')
    trading.run_bot(bot_row(allow_real=True), bridge)
    assert len(bridge.sent('/order')) == 1


def test_bot_closes_opposite_trades_but_not_manual_ones():
    positions = [{'ticket': 3, 'side': 'sell', 'magic': trading.MAGIC, 'profit': 1.0},
                 {'ticket': 4, 'side': 'sell', 'magic': 1, 'profit': 1.0}]
    bridge = FakeBridge(BUY, positions=positions)
    trading.run_bot(bot_row(), bridge)
    assert [p['ticket'] for p in bridge.sent('/close')] == [3]
    assert len(bridge.sent('/order')) == 1


def test_bot_reports_bridge_problems_once():
    class Down(FakeBridge):
        def call(self, path, payload=None, timeout=20):
            raise trading.BridgeError('Cannot reach the MT5 bridge.')
    row = bot_row()
    row.state = trading.run_bot(row, Down([]))
    row.state = trading.run_bot(row, Down([]))
    assert row.state['status'] == 'error' and len(row.state['log']) == 1


def owner_password_headers(client, owner):
    return owner


def connect(client, headers, monkeypatch, mode='demo'):
    calls = []

    def call(self, path, payload=None, timeout=20):
        calls.append((path, payload))
        if path in ('/login', '/account'):
            return {'login': 5, 'mode': mode, 'balance': 1000.0}
        if path == '/tick':
            return {'bid': 2000.0, 'ask': 2000.5}
        if path == '/positions':
            return {'positions': [{'ticket': 3, 'side': 'buy', 'magic': trading.MAGIC, 'profit': 2.0},
                                  {'ticket': 4, 'side': 'buy', 'magic': 1, 'profit': 2.0}]}
        if path == '/deals':
            return {'result': -1.0}
        if path == '/close':
            return {'order': 9}
        raise AssertionError(path)
    monkeypatch.setattr(trading.Bridge, 'call', call)
    body = {'bridge_url': 'https://192.0.2.10:8765', 'bridge_key': 'b' * 43,
            'bridge_fingerprint': 'AB:' * 31 + 'AB', 'mt5_login': 5, 'mt5_password': 'mt5-secret',
            'mt5_server': 'Broker-Demo'}
    response = client.put('/api/trading/connection', headers=headers, json=body)
    return response, calls, body


def test_trading_is_owner_only(client, owner):
    from test_sas4 import user
    _, manager = user(client, owner, 'manager', 'trading-manager')
    for method, path in (('get', ''), ('get', '/overview'), ('put', '/connection'), ('post', '/bot/start'),
                         ('post', '/real-trading'), ('post', '/close-all'), ('put', '/bot')):
        kwargs = {} if method == 'get' else {'json': {}}
        assert getattr(client, method)('/api/trading' + path, headers=manager, **kwargs).status_code == 403
    assert client.get('/api/trading').status_code == 401


def test_connection_is_saved_encrypted_and_never_returned(client, owner, monkeypatch):
    response, calls, body = connect(client, owner, monkeypatch)
    assert response.status_code == 200, response.text
    data = response.json()
    assert data['bridge_fingerprint'] == 'ab' * 32 and data['bot_enabled'] is False
    assert 'mt5-secret' not in json.dumps(data) and 'b' * 43 not in json.dumps(data)
    with SessionLocal() as db:
        row = db.get(TradingAccount, 1)
        assert 'mt5-secret' not in row.encrypted_mt5_password
        assert cipher().decrypt(row.encrypted_mt5_password.encode()).decode() == 'mt5-secret'
    for bad in ({'bridge_url': 'http://192.0.2.10:8765'}, {'bridge_url': 'https://u:p@host:1'},
                {'bridge_fingerprint': 'zz'}, {'mt5_login': 0}):
        assert client.put('/api/trading/connection', headers=owner, json={**body, **bad}).status_code == 422
    # Changing account without its password is refused.
    keep = {k: v for k, v in body.items() if k not in ('mt5_password', 'bridge_key')}
    assert client.put('/api/trading/connection', headers=owner, json={**keep, 'mt5_login': 6}).status_code == 422
    assert client.put('/api/trading/connection', headers=owner, json=keep).status_code == 200


def test_bot_settings_validation(client, owner, monkeypatch):
    connect(client, owner, monkeypatch)
    good = {**trading.DEFAULT_CONFIG}
    assert client.put('/api/trading/bot', headers=owner, json=good).status_code == 200
    for bad in ({'fast': 21, 'slow': 9}, {'lot': 0.02, 'max_lot': 0.01}, {'symbol': 'BTCUSD'},
                {'stop_loss': 0}, {'timeframe': 'M2'}, {'daily_loss_limit': -1}):
        assert client.put('/api/trading/bot', headers=owner, json={**good, **bad}).status_code == 422


def test_real_money_needs_owner_password(client, owner, monkeypatch):
    connect(client, owner, monkeypatch, mode='real')
    assert client.post('/api/trading/bot/start', headers=owner).status_code == 409
    assert client.post('/api/trading/real-trading', headers=owner,
                       json={'enable': True, 'password': 'wrong'}).status_code == 403
    assert client.post('/api/trading/real-trading', headers=owner,
                       json={'enable': True, 'password': PASSWORD}).json()['allow_real'] is True
    started = client.post('/api/trading/bot/start', headers=owner)
    assert started.status_code == 200 and started.json()['bot_enabled'] is True
    stopped = client.post('/api/trading/bot/stop', headers=owner).json()
    assert stopped['bot_enabled'] is False


def test_overview_and_close_all_touch_only_bot_trades(client, owner, monkeypatch):
    _, calls, _ = connect(client, owner, monkeypatch)
    data = client.get('/api/trading/overview', headers=owner).json()
    assert data['online'] is True and data['today_result'] == 1.0 and data['money_allowed'] is True
    result = client.post('/api/trading/close-all', headers=owner).json()
    assert result['closed'] == 1
    assert [payload['ticket'] for path, payload in calls if path == '/close'] == [3]


def test_overview_reports_offline_bridge(client, owner, monkeypatch):
    connect(client, owner, monkeypatch)

    def down(self, path, payload=None, timeout=20):
        raise trading.BridgeError('Cannot reach the MT5 bridge.')
    monkeypatch.setattr(trading.Bridge, 'call', down)
    data = client.get('/api/trading/overview', headers=owner).json()
    assert data['online'] is False and 'Cannot reach' in data['error']


def test_migration_matches_model():
    import sqlalchemy as sa
    from alembic.migration import MigrationContext
    from alembic.operations import Operations
    spec = importlib.util.spec_from_file_location(
        'trading_migration', ROOT / 'database/versions/d71f0a6b2c19_trading_account.py')
    migration = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(migration)
    engine = sa.create_engine('sqlite://')
    with engine.begin() as connection:
        with Operations.context(MigrationContext.configure(connection)):
            migration.upgrade()
            migration.upgrade()  # Safe to run twice.
        columns = {c['name'] for c in sa.inspect(connection).get_columns('trading_account')}
    assert columns == {c.name for c in TradingAccount.__table__.columns}


def test_airos_pin_is_enforced_by_the_sync_client(tmp_path):
    """The airOS login pin must reject a second, different certificate."""
    import httpx
    from airlink import device_tls
    servers = []
    for name in ('one', 'two'):
        folder = tmp_path / name
        folder.mkdir()
        cert, key, _ = mt5_bridge.certificate(str(folder))
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.load_cert_chain(cert, key)
        server = HTTPServer(('127.0.0.1', 0), mt5_bridge.make_handler(mt5_bridge.Bridge(FakeMT5()), 'k' * 43))
        server.socket = context.wrap_socket(server.socket, server_side=True)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        servers.append(server)
    try:
        pinned = device_tls.pinned_context()
        with httpx.Client(verify=pinned) as client:
            assert client.get('https://127.0.0.1:%d/' % servers[0].server_port).status_code == 405
        with httpx.Client(verify=pinned) as client, pytest.raises(httpx.HTTPError):
            client.get('https://127.0.0.1:%d/' % servers[1].server_port)
    finally:
        for server in servers:
            server.shutdown()
            server.server_close()
