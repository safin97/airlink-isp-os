"""Trading rules for the XAUUSD bot, and a backtest that replays them on past candles.

The live bot and the backtest use the same signal function, so a rule behaves the
same way in a test as it does with money. A signal is read on the last *closed*
candle; the trade opens at the next candle.
"""
RULES = ('cross', 'trend_cross', 'breakout', 'rsi_pullback', 'every_candle')
RULE_NAMES = {
    'cross': 'Moving average cross',
    'trend_cross': 'Moving average cross with 200 trend filter',
    'breakout': 'Breakout of the last 20 candles',
    'rsi_pullback': 'RSI pullback in the 200 trend',
    'every_candle': 'Every candle: trade the last candle direction',
}
TREND = 200
BREAKOUT = 20
RSI = 14
ATR = 14


def sma(values, length):
    return sum(values[-length:]) / length


def rsi(closes, length=RSI):
    changes = [b - a for a, b in zip(closes[-length - 1:-1], closes[-length:])]
    gain = sum(c for c in changes if c > 0) / length
    loss = -sum(c for c in changes if c < 0) / length
    if loss == 0:
        return 100.0 if gain > 0 else 50.0
    return 100 - 100 / (1 + gain / loss)


def atr(candles, length=ATR):
    ranges = []
    for before, candle in zip(candles[-length - 1:-1], candles[-length:]):
        ranges.append(max(candle['high'] - candle['low'], abs(candle['high'] - before['close']),
                          abs(candle['low'] - before['close'])))
    return sum(ranges) / length


def needed(config):
    """Closed candles a rule needs before it can give a signal."""
    rule = config.get('rule', 'cross')
    count = {'cross': config['slow'] + 1, 'trend_cross': max(config['slow'] + 1, TREND),
             'breakout': BREAKOUT + 2, 'rsi_pullback': max(TREND, RSI + 2), 'every_candle': 1}[rule]
    if config.get('stops') == 'atr':
        count = max(count, ATR + 1)
    return count


def cross(closes, fast, slow):
    """'buy' or 'sell' when the fast average crossed the slow one on the last closed candle."""
    if len(closes) < slow + 1:
        return None
    before = sma(closes[:-1], fast) - sma(closes[:-1], slow)
    after = sma(closes, fast) - sma(closes, slow)
    if before <= 0 < after:
        return 'buy'
    if before >= 0 > after:
        return 'sell'
    return None


def candle_direction(candle):
    """'buy' after a rising candle, 'sell' after a falling one, None when it closed where it opened."""
    if candle.get('open') is None or candle['close'] == candle['open']:
        return None
    return 'buy' if candle['close'] > candle['open'] else 'sell'


def signal(closed, config):
    """The rule's signal on the last closed candle: 'buy', 'sell' or None."""
    rule = config.get('rule', 'cross')
    if len(closed) < needed(config):
        return None
    closes = [c['close'] for c in closed]
    if rule == 'every_candle':
        return candle_direction(closed[-1])
    if rule == 'cross':
        return cross(closes, config['fast'], config['slow'])
    trend = 'buy' if closes[-1] > sma(closes, TREND) else 'sell'
    if rule == 'trend_cross':
        found = cross(closes, config['fast'], config['slow'])
        return found if found == trend else None
    if rule == 'breakout':
        high = max(c['high'] for c in closed[-BREAKOUT - 1:-1])
        low = min(c['low'] for c in closed[-BREAKOUT - 1:-1])
        high_before = max(c['high'] for c in closed[-BREAKOUT - 2:-2])
        low_before = min(c['low'] for c in closed[-BREAKOUT - 2:-2])
        if closes[-1] > high and closes[-2] <= high_before:
            return 'buy'
        if closes[-1] < low and closes[-2] >= low_before:
            return 'sell'
        return None
    if rule == 'rsi_pullback':
        now, before = rsi(closes), rsi(closes[:-1])
        if trend == 'buy' and before < 40 <= now:
            return 'buy'
        if trend == 'sell' and before > 60 >= now:
            return 'sell'
        return None
    raise ValueError('Unknown rule')


def distances(closed, config):
    """Stop-loss and take-profit distances in price, fixed or from the average candle range (ATR)."""
    if config.get('stops') == 'atr':
        size = atr(closed)
        return size * config['atr_stop'], size * config['atr_profit']
    return config['stop_loss'], config['take_profit']


def backtest(candles, config, spread):
    """Replay a rule on closed candles, one trade at a time, for 0.01 lot of gold.

    A trade opens at the next candle's open and pays the spread. When one candle
    touches both the stop-loss and the take-profit, the loss is counted: candles
    do not show which came first, and the careful answer is the worse one.
    Results are in price dollars, which is account money for 0.01 lot of a
    100-ounce contract.
    """
    trades, position = [], None
    start = needed(config)
    for index in range(start, len(candles)):
        candle = candles[index]
        if position is None:
            window = candles[max(0, index - start - 2):index]  # Enough for the rule, and fast.
            found = signal(window, config)
            if found is None:
                continue
            stop, profit = distances(window, config)
            if stop <= 0 or profit <= 0:
                continue
            # Candles are bid prices. A buy opens at the ask and closes at the bid; a sell
            # opens at the bid and closes at the ask. Either way the bid must travel the
            # spread further before a take-profit is reached.
            if found == 'buy':
                entry = candle['open'] + spread
                position = {'side': found, 'sl': entry - stop, 'tp': entry + profit}
            else:
                entry = candle['open']
                position = {'side': found, 'sl': entry + stop - spread, 'tp': entry - profit - spread}
            position.update(stop=stop, profit=profit)
        # The entry candle itself can already reach a level.
        side, sl, tp = position['side'], position['sl'], position['tp']
        hit_sl = candle['low'] <= sl if side == 'buy' else candle['high'] >= sl
        hit_tp = candle['high'] >= tp if side == 'buy' else candle['low'] <= tp
        if hit_sl:
            trades.append(-position['stop'])
            position = None
        elif hit_tp:
            trades.append(position['profit'])
            position = None
    return summary(trades, candles)


def summary(trades, candles):
    total, peak, drop, balance = 0.0, 0.0, 0.0, 0.0
    for result in trades:
        balance += result
        peak = max(peak, balance)
        drop = max(drop, peak - balance)
    total = balance
    wins = [t for t in trades if t > 0]
    losses = [t for t in trades if t <= 0]
    return {
        'trades': len(trades),
        'wins': len(wins),
        'win_rate': round(100 * len(wins) / len(trades), 1) if trades else 0.0,
        'profit': round(total, 2),
        'biggest_drop': round(drop, 2),
        'profit_factor': round(sum(wins) / -sum(losses), 2) if losses and sum(losses) < 0 else None,
        'from': candles[0]['time'] if candles else None,
        'to': candles[-1]['time'] if candles else None,
    }


TEST_TIMEFRAMES = ('M1', 'M5', 'M15', 'H1')


def variants(config):
    """The rule settings the backtest compares: every rule, with the owner's stops and with ATR stops."""
    pairs = []
    for pair in ((config['fast'], config['slow']), (9, 21)):
        if pair not in pairs:
            pairs.append(pair)
    stops = [{'stops': 'fixed', 'stop_loss': config['stop_loss'], 'take_profit': config['take_profit']},
             {'stops': 'atr', 'atr_stop': 1.5, 'atr_profit': 2.0},
             {'stops': 'atr', 'atr_stop': 1.0, 'atr_profit': 3.0}]
    for rule in RULES:
        for fast, slow in (pairs if rule in ('cross', 'trend_cross') else [(config['fast'], config['slow'])]):
            for stop in stops:
                yield {'rule': rule, 'fast': fast, 'slow': slow, 'stop_loss': config['stop_loss'],
                       'take_profit': config['take_profit'], 'atr_stop': config.get('atr_stop', 1.5),
                       'atr_profit': config.get('atr_profit', 2.0), **stop}
