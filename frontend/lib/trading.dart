import 'dart:async';

import 'package:flutter/material.dart';

import 'api.dart';
import 'app_language.dart';

/// Owner-only XAUUSD trading through an MT5 terminal on a Windows bridge.
class TradingPage extends StatefulWidget {
  const TradingPage({super.key, required this.api});
  final Api api;
  @override
  State<TradingPage> createState() => _TradingPageState();
}

const tradingTimeframes = ['M1', 'M5', 'M15', 'M30', 'H1', 'H4', 'D1'];
const tradingRules = {
  'cross': 'Moving average cross',
  'trend_cross': 'Moving average cross with 200 trend filter',
  'breakout': 'Breakout of the last 20 candles',
  'rsi_pullback': 'RSI pullback in the 200 trend',
  'every_candle': 'Every candle: trade the last candle direction',
};
const tradingStops = {
  'fixed': 'Fixed distance',
  'atr': 'From candle size (ATR)',
};

class _TradingPageState extends State<TradingPage> {
  final fields = <String, TextEditingController>{
    for (final key in [
      'bridge_url',
      'bridge_key',
      'bridge_fingerprint',
      'mt5_login',
      'mt5_password',
      'mt5_server',
      'symbol',
      'fast',
      'slow',
      'lot',
      'max_lot',
      'max_open',
      'orders_per_signal',
      'stop_loss',
      'take_profit',
      'atr_stop',
      'atr_profit',
      'daily_loss_limit',
    ])
      key: TextEditingController(),
  };
  String timeframe = 'M15';
  String rule = 'cross';
  String stops = 'fixed';
  int formRevision = 0;
  Map<String, dynamic>? tested;
  bool testing = false;
  Map<String, dynamic> data = {};
  bool loading = true;
  bool busy = false;
  bool refreshing = false;
  String? error;
  String? notice;
  Timer? timer;
  final ownerPassword = TextEditingController();

  bool get configured => data['configured'] == true;
  Map<String, dynamic> get state =>
      Map<String, dynamic>.from(data['state'] as Map? ?? {});

  @override
  void initState() {
    super.initState();
    load();
    timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (configured && !busy && !refreshing) refresh();
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    ownerPassword.dispose();
    for (final controller in fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void fill(Map<String, dynamic> result) {
    data = result;
    for (final key in ['bridge_url', 'bridge_fingerprint', 'mt5_server']) {
      if (result[key] != null) fields[key]!.text = '${result[key]}';
    }
    if (result['mt5_login'] != null) {
      fields['mt5_login']!.text = '${result['mt5_login']}';
    }
    final config = Map<String, dynamic>.from(result['config'] as Map? ?? {});
    for (final entry in config.entries) {
      if (entry.key == 'timeframe') {
        timeframe = '${entry.value}';
      } else if (entry.key == 'rule') {
        rule = tradingRules.containsKey(entry.value)
            ? '${entry.value}'
            : 'cross';
      } else if (entry.key == 'stops') {
        stops = tradingStops.containsKey(entry.value)
            ? '${entry.value}'
            : 'fixed';
      } else if (fields.containsKey(entry.key)) {
        fields[entry.key]!.text = '${entry.value}';
      }
    }
  }

  Future<void> load() async {
    try {
      final result = Map<String, dynamic>.from(
        await widget.api.request('/trading'),
      );
      if (!mounted) return;
      setState(() => fill(result));
      if (configured) await refresh();
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> refresh() async {
    refreshing = true;
    try {
      final result = Map<String, dynamic>.from(
        await widget.api.request('/trading/overview'),
      );
      if (mounted) setState(() => data = {...data, ...result});
    } catch (_) {
      // Keep the last reading; the next refresh retries.
    } finally {
      refreshing = false;
    }
  }

  Future<void> run(
    String path, {
    String method = 'POST',
    Object? body,
    String? done,
  }) async {
    setState(() {
      busy = true;
      error = null;
      notice = null;
    });
    try {
      final result = Map<String, dynamic>.from(
        await widget.api.request(path, method: method, body: body),
      );
      if (!mounted) return;
      setState(() {
        data = {...data, ...result};
        notice = done;
        fields['bridge_key']!.clear();
        fields['mt5_password']!.clear();
      });
      await refresh();
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  num? read(String key) => num.tryParse(fields[key]!.text.trim());

  Future<void> saveConnection() => run(
    '/trading/connection',
    method: 'PUT',
    done: tr('Connected to MT5.'),
    body: {
      'bridge_url': fields['bridge_url']!.text.trim(),
      'bridge_fingerprint': fields['bridge_fingerprint']!.text.trim(),
      'mt5_login': int.tryParse(fields['mt5_login']!.text.trim()) ?? 0,
      'mt5_server': fields['mt5_server']!.text.trim(),
      if (fields['bridge_key']!.text.isNotEmpty)
        'bridge_key': fields['bridge_key']!.text.trim(),
      if (fields['mt5_password']!.text.isNotEmpty)
        'mt5_password': fields['mt5_password']!.text,
    },
  );

  Future<void> saveBot() => run(
    '/trading/bot',
    method: 'PUT',
    done: tr('Bot settings saved.'),
    body: {
      'symbol': fields['symbol']!.text.trim(),
      'rule': rule,
      'stops': stops,
      'timeframe': timeframe,
      for (final key in ['fast', 'slow', 'max_open', 'orders_per_signal'])
        key: read(key)?.toInt(),
      for (final key in [
        'lot',
        'max_lot',
        'stop_loss',
        'take_profit',
        'atr_stop',
        'atr_profit',
        'daily_loss_limit',
      ])
        key: read(key),
    },
  );

  Future<bool> confirm(String title, String text, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: AppText(title),
          content: AppText(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const AppText('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: AppText(action),
            ),
          ],
        ),
      ) ==
      true;

  Future<void> closeAll() async {
    if (await confirm(
      'Close all bot trades?',
      'Every open XAUUSD trade opened by the AirLink bot is closed now at the market price. Your own trades are not touched.',
      'Close all bot trades',
    )) {
      await run('/trading/close-all', done: tr('Bot trades closed.'));
    }
  }

  Future<void> realTrading(bool enable) async {
    if (!enable) {
      await run('/trading/real-trading', body: {'enable': false});
      return;
    }
    final password = ownerPassword..clear();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const AppText('Allow real-money trading?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppText(
              'The bot will place trades with real money on this MT5 account. Trading gold can lose money quickly, even with a stop-loss. Enter your AirLink owner password to confirm.',
            ),
            const SizedBox(height: 16),
            TextField(
              key: const ValueKey('trading-owner-password'),
              controller: password,
              obscureText: true,
              autofocus: true,
              decoration: InputDecoration(labelText: tr('Owner password')),
              onSubmitted: (_) => Navigator.pop(context, true),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const AppText('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xffb3262f),
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const AppText('Allow real money'),
          ),
        ],
      ),
    );
    final value = password.text;
    password.clear();
    if (ok == true) {
      await run(
        '/trading/real-trading',
        body: {'enable': true, 'password': value},
        done: tr('Real-money trading is on.'),
      );
    }
  }

  String money(Object? value) => value is num ? value.toStringAsFixed(2) : '—';

  String statusText() {
    if (data['bot_enabled'] != true) return tr('Stopped');
    return switch (state['status']) {
      'starting' => tr('Starting…'),
      'running' => tr('Running: waiting for the next signal'),
      'waiting' => tr('Waiting for enough candles'),
      'daily_limit' => tr('Paused until tomorrow: daily loss limit reached'),
      'real_blocked' => tr(
        'Paused: real-money account and real trading is off',
      ),
      'error' => '${tr('Problem')}: ${state['error'] ?? ''}',
      _ => tr('Running'),
    };
  }

  Widget card(String title, List<Widget> children, {Widget? trailing}) => Card(
    margin: const EdgeInsets.only(bottom: 16),
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              AppText(
                title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (trailing != null) trailing,
            ],
          ),
          const SizedBox(height: 16),
          ...children,
        ],
      ),
    ),
  );

  Widget field(
    String key,
    String label, {
    bool secret = false,
    bool number = false,
    String? help,
    double width = 220,
  }) => SizedBox(
    width: width,
    child: TextField(
      key: ValueKey('trading-$key'),
      controller: fields[key],
      obscureText: secret,
      enabled: !busy,
      keyboardType: number
          ? const TextInputType.numberWithOptions(decimal: true)
          : null,
      decoration: InputDecoration(labelText: tr(label), helperText: help),
    ),
  );

  Widget figure(String label, String value, {Color? color}) => SizedBox(
    width: 150,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppText(label, style: const TextStyle(fontSize: 13)),
        const SizedBox(height: 4),
        Text(
          value,
          textDirection: TextDirection.ltr,
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ],
    ),
  );

  Color? signColor(Object? value) => value is num && value != 0
      ? (value > 0 ? const Color(0xff137a43) : const Color(0xffb3262f))
      : null;

  Widget accountCard() {
    final account = Map<String, dynamic>.from(data['account'] as Map? ?? {});
    final price = Map<String, dynamic>.from(data['price'] as Map? ?? {});
    final real = account['mode'] != null && account['mode'] != 'demo';
    return card(
      'MT5 account',
      [
        if (data['online'] == false)
          AppText(
            '${tr('Bridge offline')}: ${data['error'] ?? ''}',
            style: const TextStyle(color: Color(0xffb3262f)),
          )
        else
          Wrap(
            spacing: 24,
            runSpacing: 16,
            children: [
              figure('Balance', money(account['balance'])),
              figure('Equity', money(account['equity'])),
              figure(
                'Open profit',
                money(account['profit']),
                color: signColor(account['profit']),
              ),
              figure(
                'Bot result today',
                money(data['today_result']),
                color: signColor(data['today_result']),
              ),
              figure('${price['symbol'] ?? 'XAUUSD'} bid', money(price['bid'])),
              figure('${price['symbol'] ?? 'XAUUSD'} ask', money(price['ask'])),
            ],
          ),
      ],
      trailing: account['mode'] == null
          ? null
          : Chip(
              label: Text(
                '${tr(real ? 'Real money' : 'Demo')} • ${account['login']} • ${account['currency'] ?? ''}',
              ),
              backgroundColor: real
                  ? const Color(0xffffe1e2)
                  : const Color(0xffdff3e6),
            ),
    );
  }

  Widget botCard() {
    final running = data['bot_enabled'] == true;
    return card('Gold bot', [
      AppText(
        'Rule: buy when the fast moving average crosses above the slow one, sell when it crosses below. One action per closed candle. Every trade gets a stop-loss and take-profit in MT5, so they still work if AirLink or the Windows PC goes offline.',
      ),
      const SizedBox(height: 16),
      Row(
        children: [
          Icon(
            running ? Icons.play_circle : Icons.pause_circle,
            color: running ? const Color(0xff137a43) : null,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              statusText(),
              key: const ValueKey('trading-status'),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
      const SizedBox(height: 16),
      Wrap(
        spacing: 12,
        runSpacing: 12,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          FilledButton.icon(
            key: const ValueKey('trading-start-stop'),
            style: running
                ? FilledButton.styleFrom(
                    backgroundColor: const Color(0xffb3262f),
                  )
                : null,
            onPressed: busy
                ? null
                : () =>
                      run(running ? '/trading/bot/stop' : '/trading/bot/start'),
            icon: Icon(running ? Icons.stop : Icons.play_arrow),
            label: AppText(running ? 'Stop bot' : 'Start bot'),
          ),
          OutlinedButton.icon(
            key: const ValueKey('trading-close-all'),
            onPressed: busy ? null : closeAll,
            icon: const Icon(Icons.close),
            label: const AppText('Close all bot trades'),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Switch(
                key: const ValueKey('trading-real-switch'),
                value: data['allow_real'] == true,
                onChanged: busy ? null : realTrading,
              ),
              const SizedBox(width: 6),
              const Flexible(child: AppText('Allow real money')),
            ],
          ),
        ],
      ),
    ]);
  }

  Future<void> runBacktest() async {
    setState(() {
      testing = true;
      error = null;
      notice = null;
    });
    try {
      final result = Map<String, dynamic>.from(
        await widget.api.request('/trading/backtest', method: 'POST'),
      );
      if (mounted) setState(() => tested = result);
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => testing = false);
    }
  }

  void useSettings(Map<String, dynamic> settings) => setState(() {
    for (final entry in settings.entries) {
      if (entry.key == 'timeframe') {
        timeframe = '${entry.value}';
      } else if (entry.key == 'rule') {
        rule = '${entry.value}';
      } else if (entry.key == 'stops') {
        stops = '${entry.value}';
      } else if (fields.containsKey(entry.key)) {
        fields[entry.key]!.text = '${entry.value}';
      }
    }
    formRevision++;
    notice = tr(
      'Settings filled in below. Press Save bot settings to use them.',
    );
  });

  String stopsLabel(Map settings) => settings['stops'] == 'atr'
      ? 'ATR × ${settings['atr_stop']} / × ${settings['atr_profit']}'
      : '\$${settings['stop_loss']} / \$${settings['take_profit']}';

  Widget backtestCard() {
    final results = (tested?['results'] as List? ?? [])
        .map((row) => Map<String, dynamic>.from(row as Map))
        .take(12)
        .toList();
    return card(
      'Test rules on past prices',
      [
        const AppText(
          'Replays every rule on your recent XAUUSD candles from MT5, for 0.01 lot, with the real spread. It only reads prices and never trades. Past results do not promise future profit.',
        ),
        const SizedBox(height: 12),
        if (tested != null && results.isEmpty)
          const AppText('No results. MT5 sent no candles.'),
        if (results.isNotEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columns: [
                for (final label in [
                  'Rule',
                  'Candles',
                  'Stop-loss / take-profit',
                  'Trades',
                  'Wins',
                  'Profit',
                  'Biggest drop',
                  '',
                ])
                  DataColumn(label: AppText(label)),
              ],
              rows: [
                for (final row in results)
                  DataRow(
                    cells: [
                      DataCell(
                        Text(
                          tr('${row['name']}') +
                              ({
                                    'cross',
                                    'trend_cross',
                                  }.contains((row['settings'] as Map)['rule'])
                                  ? '  ${(row['settings'] as Map)['fast']}/${(row['settings'] as Map)['slow']}'
                                  : ''),
                        ),
                      ),
                      DataCell(
                        Text('${(row['settings'] as Map)['timeframe']}'),
                      ),
                      DataCell(Text(stopsLabel(row['settings'] as Map))),
                      DataCell(Text('${row['trades']}')),
                      DataCell(Text('${row['win_rate']}%')),
                      DataCell(
                        Text(
                          money(row['profit']),
                          style: TextStyle(color: signColor(row['profit'])),
                        ),
                      ),
                      DataCell(Text(money(row['biggest_drop']))),
                      DataCell(
                        TextButton(
                          key: ValueKey('trading-use-${results.indexOf(row)}'),
                          onPressed: busy
                              ? null
                              : () => useSettings(
                                  Map<String, dynamic>.from(
                                    row['settings'] as Map,
                                  ),
                                ),
                          child: const AppText('Use these settings'),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
      ],
      trailing: FilledButton.tonal(
        key: const ValueKey('trading-backtest'),
        onPressed: busy || testing ? null : runBacktest,
        child: AppText(testing ? 'Testing…' : 'Test all rules'),
      ),
    );
  }

  Widget settingsCard() => card('Bot rules and safety limits', [
    Wrap(
      key: ValueKey('trading-form-$formRevision'),
      spacing: 16,
      runSpacing: 16,
      children: [
        SizedBox(
          width: 340,
          child: DropdownButtonFormField<String>(
            key: const ValueKey('trading-rule'),
            initialValue: rule,
            isExpanded: true,
            decoration: InputDecoration(labelText: tr('Trading rule')),
            items: [
              for (final item in tradingRules.entries)
                DropdownMenuItem(value: item.key, child: Text(tr(item.value))),
            ],
            onChanged: busy
                ? null
                : (value) => setState(() => rule = value ?? rule),
          ),
        ),
        field('symbol', 'Symbol', help: tr('XAUUSD, or your broker name')),
        SizedBox(
          width: 220,
          child: DropdownButtonFormField<String>(
            key: const ValueKey('trading-timeframe'),
            initialValue: timeframe,
            decoration: InputDecoration(labelText: tr('Candle size')),
            items: [
              for (final item in tradingTimeframes)
                DropdownMenuItem(value: item, child: Text(item)),
            ],
            onChanged: busy
                ? null
                : (value) => setState(() => timeframe = value ?? timeframe),
          ),
        ),
        field('fast', 'Fast average (candles)', number: true),
        field('slow', 'Slow average (candles)', number: true),
        field('lot', 'Lot size', number: true),
        field('max_lot', 'Maximum lot', number: true),
        field('max_open', 'Maximum open trades', number: true),
        field(
          'orders_per_signal',
          'Orders opened together',
          number: true,
          help: tr('Opened on one signal; when one closes, all close'),
        ),
        field(
          'stop_loss',
          'Stop-loss distance (USD price)',
          number: true,
          help: tr('5 means 5 dollars below a buy price'),
        ),
        field('take_profit', 'Take-profit distance (USD price)', number: true),
        SizedBox(
          width: 220,
          child: DropdownButtonFormField<String>(
            key: const ValueKey('trading-stops'),
            initialValue: stops,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: tr('Stop-loss and take-profit'),
            ),
            items: [
              for (final item in tradingStops.entries)
                DropdownMenuItem(value: item.key, child: Text(tr(item.value))),
            ],
            onChanged: busy
                ? null
                : (value) => setState(() => stops = value ?? stops),
          ),
        ),
        field(
          'atr_stop',
          'ATR stop-loss (times candle size)',
          number: true,
          help: tr('Used when ATR is chosen'),
        ),
        field(
          'atr_profit',
          'ATR take-profit (times candle size)',
          number: true,
        ),
        field(
          'daily_loss_limit',
          'Daily loss limit (account money)',
          number: true,
          help: tr('No new trades today after this loss'),
        ),
      ],
    ),
    const SizedBox(height: 16),
    Align(
      alignment: AlignmentDirectional.centerStart,
      child: FilledButton(
        key: const ValueKey('trading-save-bot'),
        onPressed: busy ? null : saveBot,
        child: const AppText('Save bot settings'),
      ),
    ),
  ]);

  Widget positionsCard() {
    final positions = (data['positions'] as List? ?? [])
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
    return card('Open trades', [
      if (positions.isEmpty)
        const AppText('No open XAUUSD trades.')
      else
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            columns: [
              for (final label in [
                'Ticket',
                'Side',
                'Lot',
                'Open price',
                'Stop-loss',
                'Take-profit',
                'Profit',
                'Opened by',
              ])
                DataColumn(label: AppText(label)),
            ],
            rows: [
              for (final row in positions)
                DataRow(
                  cells: [
                    DataCell(Text('${row['ticket']}')),
                    DataCell(AppText(row['side'] == 'buy' ? 'Buy' : 'Sell')),
                    DataCell(Text('${row['volume']}')),
                    DataCell(Text(money(row['price_open']))),
                    DataCell(Text(money(row['sl']))),
                    DataCell(Text(money(row['tp']))),
                    DataCell(
                      Text(
                        money(row['profit']),
                        style: TextStyle(color: signColor(row['profit'])),
                      ),
                    ),
                    DataCell(
                      AppText(
                        row['magic'] == data['magic'] ? 'AirLink bot' : 'Other',
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
    ]);
  }

  Widget activityCard() {
    final entries = (state['log'] as List? ?? [])
        .map((row) => Map<String, dynamic>.from(row as Map))
        .take(30);
    return card('Bot activity', [
      if (entries.isEmpty) const AppText('No activity yet.'),
      for (final entry in entries)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            '${DateTime.tryParse('${entry['at']}')?.toLocal().toString().split('.').first ?? ''}  ${entry['text']}',
            style: const TextStyle(fontSize: 13),
          ),
        ),
    ]);
  }

  Widget connectionCard() => card('MT5 connection', [
    const AppText(
      'Run airlink_mt5_bridge.py on the Windows PC where MetaTrader 5 is open. It shows the bridge address, key and fingerprint to paste here. Passwords are stored encrypted and never shown again.',
    ),
    const SizedBox(height: 16),
    Wrap(
      spacing: 16,
      runSpacing: 16,
      children: [
        field('bridge_url', 'Bridge address', width: 300),
        field(
          'bridge_key',
          'Bridge key',
          secret: true,
          width: 300,
          help: configured ? tr('Saved. Leave empty to keep it.') : null,
        ),
        field('bridge_fingerprint', 'Certificate fingerprint', width: 616),
        field('mt5_login', 'MT5 login number', number: true),
        field(
          'mt5_password',
          'MT5 password',
          secret: true,
          help: configured ? tr('Saved. Leave empty to keep it.') : null,
        ),
        field('mt5_server', 'MT5 server', help: tr('Example: ICMarkets-Demo')),
      ],
    ),
    const SizedBox(height: 16),
    Align(
      alignment: AlignmentDirectional.centerStart,
      child: FilledButton(
        key: const ValueKey('trading-connect'),
        onPressed: busy ? null : saveConnection,
        child: const AppText('Save and connect'),
      ),
    ),
  ]);

  @override
  Widget build(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());
    // The app shell provides the scroll view and padding.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const AppText(
                  'Trading',
                  style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                const AppText(
                  'XAUUSD (gold) on your MT5 account. Only the owner can see this page.',
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xfffff1d6),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const AppText(
                    'Trading gold can lose money quickly. The bot follows only your rule and limits; test it on a demo account first. Real-money accounts stay blocked until you allow them with your password.',
                    style: TextStyle(color: Color(0xff4a3000)),
                  ),
                ),
                const SizedBox(height: 16),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                if (notice != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(notice!),
                  ),
                if (busy) const LinearProgressIndicator(),
                if (configured) ...[
                  accountCard(),
                  botCard(),
                  positionsCard(),
                  backtestCard(),
                  settingsCard(),
                  activityCard(),
                ],
                connectionCard(),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
