"""Owner-only XAUUSD trading through an MT5 terminal on a Windows bridge.

The bot follows one of the rules in trading_rules on closed candles, and obeys
fixed safety limits: a stop-loss and take-profit on every trade, a maximum lot
and number of open trades, a daily loss limit, and demo accounts only until
the owner turns on real money with their password.
"""
import hashlib
import logging
import re
import ssl
import threading
from datetime import datetime
from typing import Literal, Optional
from urllib.parse import urlsplit

import httpx
from cryptography.fernet import InvalidToken
from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, ConfigDict, Field, SecretStr, field_validator, model_validator

from .db import SessionLocal, get_db
from .models import TradingAccount, audit, now
from .security import cipher, current_user, verify_password
from .trading_rules import (RULE_NAMES, RULES, TEST_TIMEFRAMES, backtest, candle_direction, cross,  # noqa: F401
                            distances, needed, signal, sma, variants)

log = logging.getLogger(__name__)
router = APIRouter(prefix='/api/trading', tags=['Trading'])
MAGIC = 240917  # Marks trades opened by the AirLink bot in MT5.
TIMEFRAMES = ('M1', 'M5', 'M15', 'M30', 'H1', 'H4', 'D1')
TICK_SECONDS = 10
LOG_SIZE = 100
SYMBOL = r'^(XAUUSD[A-Za-z0-9._#-]{0,8}|GOLD[A-Za-z0-9._#-]{0,8})$'
DEFAULT_CONFIG = {'rule': 'cross', 'stops': 'fixed', 'atr_stop': 1.5, 'atr_profit': 2.0, 'symbol': 'XAUUSD', 'timeframe': 'M15', 'fast': 9, 'slow': 21, 'lot': 0.01,
                  'max_lot': 0.01, 'max_open': 1, 'orders_per_signal': 1, 'stop_loss': 5.0, 'take_profit': 10.0,
                  'daily_loss_limit': 50.0}
RULE_LOG = {'cross': 'Moving averages crossed', 'trend_cross': 'Moving averages crossed with the trend',
            'breakout': 'Price broke out of the last 20 candles', 'rsi_pullback': 'RSI pullback in the trend'}
lock = threading.RLock()


def trading_owner(user=Depends(current_user)):
    # Trading moves money: it is never delegated through access roles.
    if user.role != 'owner':
        raise HTTPException(403, 'Only the owner can use Trading')
    return user


class BridgeError(Exception):
    pass


def pinned_context(expected):
    """TLS context that accepts only the bridge certificate with this SHA-256 fingerprint.

    Both TLS layers are checked: blocking sockets (used by httpx's sync client)
    and memory objects (used by async clients).
    """
    def check(connection):
        certificate = connection.getpeercert(True)
        if not certificate or hashlib.sha256(certificate).hexdigest() != expected:
            raise ssl.SSLError('Bridge certificate does not match the saved fingerprint')

    class PinnedSocket(ssl.SSLSocket):
        def do_handshake(self, *args, **kwargs):
            super().do_handshake(*args, **kwargs)
            check(self)

    class PinnedObject(ssl.SSLObject):
        def do_handshake(self):
            super().do_handshake()
            check(self)

    context = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
    context.check_hostname = False
    context.verify_mode = ssl.CERT_NONE  # Identity comes from the pinned fingerprint above.
    context.minimum_version = ssl.TLSVersion.TLSv1_2
    context.sslsocket_class = PinnedSocket
    context.sslobject_class = PinnedObject
    return context


class Bridge:
    def __init__(self, url, key, fingerprint, transport=None):
        self.url, self.key, self.fingerprint, self.transport = url.rstrip('/'), key, fingerprint, transport

    def call(self, path, payload=None, timeout=20):
        try:
            with httpx.Client(verify=pinned_context(self.fingerprint), timeout=httpx.Timeout(timeout, connect=5),
                              follow_redirects=False, trust_env=False, transport=self.transport) as client:
                response = client.post(self.url + path, json=payload or {},
                                       headers={'Authorization': 'Bearer ' + self.key})
        except httpx.HTTPError as exc:
            if 'fingerprint' in str(exc):
                raise BridgeError('The bridge certificate changed. Check the fingerprint shown by the bridge.') from None
            raise BridgeError('Cannot reach the MT5 bridge. Check that the Windows PC and bridge are running.') from None
        try:
            body = response.json()
        except ValueError:
            body = None
        if not isinstance(body, dict):
            raise BridgeError('The MT5 bridge sent an invalid answer.')
        if response.status_code == 401:
            raise BridgeError('Wrong bridge key.')
        if response.status_code != 200:
            message = body.get('error')
            raise BridgeError(message[:300] if isinstance(message, str) else 'The MT5 bridge refused the request.')
        return body


def bridge_for(row, transport=None):
    try:
        key = cipher().decrypt(row.encrypted_bridge_key.encode()).decode()
    except InvalidToken:
        raise BridgeError('Saved trading keys cannot be decrypted. Save the connection again.') from None
    return Bridge(row.bridge_url, key, row.bridge_fingerprint, transport)


def mt5_password(row):
    try:
        return cipher().decrypt(row.encrypted_mt5_password.encode()).decode()
    except InvalidToken:
        raise BridgeError('Saved trading keys cannot be decrypted. Save the connection again.') from None


def account(row, bridge):
    """Account summary, logging the terminal in again when MT5 dropped the session."""
    try:
        return bridge.call('/account', {'login': row.mt5_login})
    except BridgeError as exc:
        if 'not logged in' not in str(exc) and 'different account' not in str(exc):
            raise
    return bridge.call('/login', {'login': row.mt5_login, 'password': mt5_password(row),
                                  'server': row.mt5_server}, timeout=75)


def day_start(moment=None):
    moment = (moment or datetime.now()).astimezone()
    return moment.replace(hour=0, minute=0, second=0, microsecond=0)


def remember(state, text):
    entry = {'at': now().isoformat(), 'text': text}
    state['log'] = ([entry] + list(state.get('log', [])))[:LOG_SIZE]
    log.info('Trading bot: %s', text)


def close_broken_groups(row, bridge, config, state):
    """When one order of a group has closed, close the rest of that group too."""
    groups = dict(state.get('groups') or {})
    if not groups:
        return
    positions = bridge.call('/positions', {'symbol': config['symbol']})['positions']
    open_tickets = {str(p['ticket']) for p in positions if p['magic'] == MAGIC}
    for key, tickets in list(groups.items()):
        if not isinstance(tickets, list):  # Unknown older format: forget it, never guess.
            del groups[key]
            continue
        left = [t for t in tickets if t in open_tickets]
        if left and len(left) == len(tickets):
            continue
        failed = []
        for ticket in left:
            try:
                bridge.call('/close', {'login': row.mt5_login, 'ticket': int(ticket), 'magic': MAGIC})
            except BridgeError:
                failed.append(ticket)
        if len(left) > len(failed):
            remember(state, 'One order of a group closed, so the other %d closed together with it.'
                     % (len(left) - len(failed)))
        if failed:
            groups[key] = failed  # Try these again on the next step.
        else:
            del groups[key]
    state['groups'] = groups


def money_allowed(row, info):
    return info.get('mode') == 'demo' or row.allow_real


def today_result(bridge, positions):
    closed = bridge.call('/deals', {'since': int(day_start().timestamp()), 'magic': MAGIC})['result']
    floating = sum(p['profit'] + p.get('swap', 0) for p in positions if p['magic'] == MAGIC)
    return float(closed) + float(floating)


def run_bot(row, bridge):
    """One bot step. Changes row.state; the caller commits."""
    config, state = {**DEFAULT_CONFIG, **row.config}, dict(row.state or {})
    try:
        info = account(row, bridge)
        if not money_allowed(row, info):
            if state.get('status') != 'real_blocked':
                remember(state, 'Paused: this is a real-money account and real trading is off.')
            state['status'] = 'real_blocked'
            return state
        today = day_start().date().isoformat()
        close_broken_groups(row, bridge, config, state)
        if state.get('halted_day') == today:
            state['status'] = 'daily_limit'
            return state
        candles = bridge.call('/candles', {'symbol': config['symbol'], 'timeframe': config['timeframe'],
                                           'count': needed(config) + 3})['candles']
        closed = candles[:-1]  # The last candle is still forming.
        if len(closed) < needed(config):
            state['status'] = 'waiting'
            return state
        last = closed[-1]['time']
        state['status'] = 'running'
        if state.get('last_candle') is None or last <= state['last_candle']:
            state['last_candle'] = max(last, state.get('last_candle') or 0)
            return state
        state['last_candle'] = last
        every_candle = config.get('rule') == 'every_candle'
        side = signal(closed, config)
        if side is None:
            return state
        if not every_candle:
            remember(state, '%s: %s signal.' % (RULE_LOG.get(config.get('rule'), 'Signal'), side))
        stop, profit = distances(closed, config)
        if stop <= 0 or profit <= 0:
            remember(state, 'Skipped: the candles are too flat to set a stop-loss and take-profit.')
            return state
        positions = bridge.call('/positions', {'symbol': config['symbol']})['positions']
        mine = [p for p in positions if p['magic'] == MAGIC]
        if not every_candle:
            # Every-candle trades close only by their own take-profit or stop-loss.
            for position in [p for p in mine if p['side'] != side]:
                bridge.call('/close', {'login': row.mt5_login, 'ticket': position['ticket'], 'magic': MAGIC})
                remember(state, 'Closed %s trade %s on the opposite signal.' % (position['side'], position['ticket']))
            mine = [p for p in mine if p['side'] == side]
        if today_result(bridge, bridge.call('/positions', {'symbol': config['symbol']})['positions']) <= -config['daily_loss_limit']:
            state['halted_day'], state['status'] = today, 'daily_limit'
            remember(state, 'Daily loss limit reached. No new trades until tomorrow.')
            return state
        count = max(1, int(config.get('orders_per_signal') or 1))
        if len(mine) + count > config['max_open']:
            if not every_candle:  # Every candle would repeat this line.
                remember(state, 'Skipped: %d open bot trade(s); %d more would pass the maximum of %d.'
                         % (len(mine), count, config['max_open']))
            return state
        lot = min(config['lot'], config['max_lot'])
        direction = 1 if side == 'buy' else -1
        orders, failure, entry, digits = [], None, None, 2
        for _ in range(count):
            try:
                # Each order takes its levels from the price at that moment, so a fast market
                # cannot leave a later order with its take-profit already passed.
                price = bridge.call('/tick', {'symbol': config['symbol']})
                digits = int(price.get('digits', 2))
                entry = price['ask'] if side == 'buy' else price['bid']
                result = bridge.call('/order', {
                    'login': row.mt5_login, 'symbol': config['symbol'], 'side': side, 'volume': lot,
                    'sl': round(entry - direction * stop, digits),
                    'tp': round(entry + direction * profit, digits), 'magic': MAGIC})
            except BridgeError as exc:
                failure = exc
                break
            orders.append(str(result.get('order')))
        if orders:
            if count > 1:
                groups = dict(state.get('groups') or {})
                groups[orders[0]] = orders
                state['groups'] = groups
                remember(state, 'Opened %d %s orders of %.2f lot together, each with stop-loss and '
                         'take-profit; they close together (orders %s).'
                         % (len(orders), side, lot, ', '.join(orders)))
            else:
                remember(state, 'Opened %s %.2f lot at about %s with stop-loss and take-profit (order %s).'
                         % (side, lot, round(entry, digits), orders[0]))
        if failure is not None:
            if orders:
                remember(state, 'Only %d of %d orders opened.' % (len(orders), count))
            raise failure
    except BridgeError as exc:
        if state.get('error') != str(exc):
            remember(state, 'Problem: %s' % exc)
        state['status'], state['error'] = 'error', str(exc)
        return state
    state.pop('error', None)
    return state


class BotService:
    def __init__(self):
        self.stop_event = threading.Event()
        self.thread = None

    def start(self):
        if self.thread and self.thread.is_alive():
            return
        self.stop_event.clear()
        self.thread = threading.Thread(target=self.run, name='airlink-trading', daemon=True)
        self.thread.start()

    def stop(self):
        self.stop_event.set()
        if self.thread:
            self.thread.join(timeout=5)

    def step(self):
        with lock, SessionLocal() as db:
            row = db.get(TradingAccount, 1)
            if row is None or not row.bot_enabled:
                return
            state = run_bot(row, bridge_for(row))
            row.state = state
            db.commit()

    def run(self):
        while not self.stop_event.wait(TICK_SECONDS):
            try:
                self.step()
            except Exception:
                log.exception('Trading bot step failed')


service = BotService()


class ConnectionInput(BaseModel):
    model_config = ConfigDict(extra='forbid')
    bridge_url: str = Field(min_length=10, max_length=255)
    bridge_key: Optional[SecretStr] = Field(default=None, max_length=200)
    bridge_fingerprint: str = Field(min_length=64, max_length=95)
    mt5_login: int = Field(ge=1, le=10 ** 12)
    mt5_password: Optional[SecretStr] = Field(default=None, max_length=128)
    mt5_server: str = Field(min_length=1, max_length=128)

    @field_validator('bridge_url')
    @classmethod
    def url(cls, value):
        parts = urlsplit(value.strip())
        if parts.scheme != 'https' or not parts.hostname or parts.username or parts.password \
                or parts.query or parts.fragment or parts.path not in ('', '/'):
            raise ValueError('Enter the bridge address shown by the bridge, like https://192.168.1.20:8765')
        return value.strip().rstrip('/')

    @field_validator('bridge_fingerprint')
    @classmethod
    def fingerprint(cls, value):
        value = value.strip().lower().replace(':', '')
        if not re.fullmatch(r'[0-9a-f]{64}', value):
            raise ValueError('Enter the 64-character certificate fingerprint shown by the bridge')
        return value

    @field_validator('mt5_server')
    @classmethod
    def server(cls, value):
        if not value.strip():
            raise ValueError('Enter the MT5 server name')
        return value.strip()


class BotInput(BaseModel):
    model_config = ConfigDict(extra='forbid')
    rule: Literal['cross', 'trend_cross', 'breakout', 'rsi_pullback', 'every_candle'] = 'cross'
    stops: Literal['fixed', 'atr'] = 'fixed'
    atr_stop: float = Field(default=1.5, ge=0.2, le=10)
    atr_profit: float = Field(default=2.0, ge=0.2, le=20)
    symbol: str = Field(pattern=SYMBOL)
    timeframe: Literal['M1', 'M5', 'M15', 'M30', 'H1', 'H4', 'D1']
    fast: int = Field(ge=2, le=200)
    slow: int = Field(ge=3, le=500)
    lot: float = Field(gt=0, le=100)
    max_lot: float = Field(gt=0, le=100)
    max_open: int = Field(ge=1, le=20)
    orders_per_signal: int = Field(default=1, ge=1, le=10)
    stop_loss: float = Field(gt=0, le=1000)
    take_profit: float = Field(gt=0, le=2000)
    daily_loss_limit: float = Field(gt=0, le=10 ** 9)

    @model_validator(mode='after')
    def limits(self):
        if self.fast >= self.slow:
            raise ValueError('The fast average must be shorter than the slow average')
        if self.lot > self.max_lot:
            raise ValueError('The lot size cannot be larger than the maximum lot')
        if self.orders_per_signal > self.max_open:
            raise ValueError('Orders opened together cannot be more than the maximum open trades')
        return self


class PasswordInput(BaseModel):
    model_config = ConfigDict(extra='forbid')
    enable: bool
    password: Optional[SecretStr] = Field(default=None, max_length=128)


def public(row):
    if row is None:
        return {'configured': False, 'config': DEFAULT_CONFIG, 'bot_enabled': False, 'allow_real': False,
                'state': {'log': []}}
    return {'configured': True, 'bridge_url': row.bridge_url, 'bridge_fingerprint': row.bridge_fingerprint,
            'has_bridge_key': True, 'mt5_login': row.mt5_login, 'mt5_server': row.mt5_server,
            'has_mt5_password': True, 'allow_real': row.allow_real, 'bot_enabled': row.bot_enabled,
            'config': {**DEFAULT_CONFIG, **row.config}, 'state': row.state or {'log': []}, 'magic': MAGIC}


def saved(db):
    row = db.get(TradingAccount, 1)
    if row is None:
        raise HTTPException(409, 'Connect the MT5 bridge first')
    return row


def bridge_failed(exc):
    return HTTPException(502, str(exc))


@router.get('')
def settings_view(user=Depends(trading_owner), db=Depends(get_db)):
    return public(db.get(TradingAccount, 1))


@router.put('/connection')
def save_connection(data: ConnectionInput, user=Depends(trading_owner), db=Depends(get_db)):
    with lock:
        row = db.get(TradingAccount, 1)
        key = data.bridge_key.get_secret_value() if data.bridge_key else None
        password = data.mt5_password.get_secret_value() if data.mt5_password else None
        if row is None and (not key or not password):
            raise HTTPException(422, 'Enter the bridge key and the MT5 password')
        if row is not None and not password and (data.mt5_login != row.mt5_login or data.mt5_server != row.mt5_server):
            raise HTTPException(422, 'Enter the MT5 password when changing the MT5 account')
        if row is not None and not key and (data.bridge_url != row.bridge_url or data.bridge_fingerprint != row.bridge_fingerprint):
            raise HTTPException(422, 'Enter the bridge key when changing the bridge')
        key = key or cipher().decrypt(row.encrypted_bridge_key.encode()).decode()
        password = password or mt5_password(row)
        try:
            info = Bridge(data.bridge_url, key, data.bridge_fingerprint).call(
                '/login', {'login': data.mt5_login, 'password': password, 'server': data.mt5_server}, timeout=75)
        except BridgeError as exc:
            raise bridge_failed(exc) from None
        changed_account = row is None or row.mt5_login != data.mt5_login or row.mt5_server != data.mt5_server
        if row is None:
            row = TradingAccount(id=1, config=dict(DEFAULT_CONFIG), state={'log': []})
            db.add(row)
        row.bridge_url, row.bridge_fingerprint = data.bridge_url, data.bridge_fingerprint
        row.encrypted_bridge_key = cipher().encrypt(key.encode()).decode()
        row.mt5_login, row.mt5_server = data.mt5_login, data.mt5_server
        row.encrypted_mt5_password = cipher().encrypt(password.encode()).decode()
        if changed_account:
            # A new account always starts with the bot off and real money off.
            row.allow_real, row.bot_enabled = False, False
            state = dict(row.state or {})
            remember(state, 'Connected MT5 account %s (%s).' % (info.get('login'), info.get('mode')))
            row.state = state
        row.updated_at = now()
        audit(db, user, 'trading.connect', str(data.mt5_login))
        db.commit()
        return {**public(row), 'account': info}


@router.get('/overview')
def overview(user=Depends(trading_owner), db=Depends(get_db)):
    row = saved(db)
    config = {**DEFAULT_CONFIG, **row.config}
    try:
        bridge = bridge_for(row)
        info = account(row, bridge)
        price = bridge.call('/tick', {'symbol': config['symbol']})
        positions = bridge.call('/positions', {'symbol': config['symbol']})['positions']
        result = today_result(bridge, positions)
    except BridgeError as exc:
        return {**public(row), 'online': False, 'error': str(exc)}
    return {**public(row), 'online': True, 'account': info, 'price': price, 'positions': positions,
            'today_result': result, 'money_allowed': money_allowed(row, info)}


@router.post('/backtest')
def run_backtest(user=Depends(trading_owner), db=Depends(get_db)):
    """Replay every rule on recent candles from MT5. Reads prices only: it never trades."""
    row = saved(db)
    config = {**DEFAULT_CONFIG, **row.config}
    try:
        bridge = bridge_for(row)
        price = bridge.call('/tick', {'symbol': config['symbol']})
        history = {frame: bridge.call('/candles', {'symbol': config['symbol'], 'timeframe': frame,
                                                   'count': 1000}, timeout=60)['candles'][:-1]
                   for frame in TEST_TIMEFRAMES}
    except BridgeError as exc:
        raise bridge_failed(exc)
    spread = max(0.0, float(price['ask']) - float(price['bid']))
    results = []
    for frame, candles in history.items():
        for variant in variants(config):
            result = backtest(candles, variant, spread)
            results.append({**result, 'name': RULE_NAMES[variant['rule']], 'settings': {'timeframe': frame, **variant}})
    # Ten trades or more first: a rule that traded twice proves nothing.
    results.sort(key=lambda r: (r['trades'] >= 10, r['profit']), reverse=True)
    audit(db, user, 'trading.backtest')
    db.commit()
    return {'spread': round(spread, 2), 'results': results}


@router.put('/bot')
def save_bot(data: BotInput, user=Depends(trading_owner), db=Depends(get_db)):
    with lock:
        row = saved(db)
        row.config = data.model_dump()
        state = dict(row.state or {})
        remember(state, 'Bot settings saved.')
        row.state = state
        audit(db, user, 'trading.bot_settings')
        db.commit()
        return public(row)


@router.post('/bot/start')
def start_bot(user=Depends(trading_owner), db=Depends(get_db)):
    with lock:
        row = saved(db)
        try:
            info = account(row, bridge_for(row))
        except BridgeError as exc:
            raise bridge_failed(exc) from None
        if not money_allowed(row, info):
            raise HTTPException(409, 'This is a real-money account. Turn on real trading first, or use a demo account.')
        state = dict(row.state or {})
        # Wait for the next crossing; never act on a crossing from before the start.
        state.update(last_candle=None, status='starting')
        state.pop('error', None)
        remember(state, 'Bot started on %s account %s.' % (info.get('mode'), info.get('login')))
        row.state, row.bot_enabled = state, True
        audit(db, user, 'trading.bot_start', str(row.mt5_login))
        db.commit()
        return public(row)


@router.post('/bot/stop')
def stop_bot(user=Depends(trading_owner), db=Depends(get_db)):
    with lock:
        row = saved(db)
        state = dict(row.state or {})
        state['status'] = 'stopped'
        remember(state, 'Bot stopped. Open trades keep their stop-loss and take-profit.')
        row.state, row.bot_enabled = state, False
        audit(db, user, 'trading.bot_stop')
        db.commit()
        return public(row)


@router.post('/real-trading')
def real_trading(data: PasswordInput, user=Depends(trading_owner), db=Depends(get_db)):
    from .api import limited
    with lock:
        row = saved(db)
        if data.enable:
            limited('trading-real:' + user.id, 5)
            if not data.password or not verify_password(data.password.get_secret_value(), user.password_hash):
                audit(db, user, 'trading.real_denied')
                db.commit()
                raise HTTPException(403, 'Incorrect owner password')
        state = dict(row.state or {})
        remember(state, 'Real-money trading turned %s.' % ('on' if data.enable else 'off'))
        row.allow_real, row.state = data.enable, state
        audit(db, user, 'trading.real_on' if data.enable else 'trading.real_off')
        db.commit()
        return public(row)


@router.post('/close-all')
def close_all(user=Depends(trading_owner), db=Depends(get_db)):
    with lock:
        row = saved(db)
        config = {**DEFAULT_CONFIG, **row.config}
        state, closed, failed = dict(row.state or {}), 0, []
        try:
            bridge = bridge_for(row)
            account(row, bridge)
            positions = bridge.call('/positions', {'symbol': config['symbol']})['positions']
        except BridgeError as exc:
            raise bridge_failed(exc) from None
        for position in [p for p in positions if p['magic'] == MAGIC]:
            try:
                bridge.call('/close', {'login': row.mt5_login, 'ticket': position['ticket'], 'magic': MAGIC})
                closed += 1
            except BridgeError as exc:
                failed.append('%s: %s' % (position['ticket'], exc))
        remember(state, 'Closed %d bot trade(s)%s.' % (closed, '; failed ' + '; '.join(failed) if failed else ''))
        row.state = state
        audit(db, user, 'trading.close_all')
        db.commit()
        return {**public(row), 'closed': closed, 'failed': failed}
