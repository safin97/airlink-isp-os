import 'dart:convert';

import 'package:airlink_isp_os/api.dart';
import 'package:airlink_isp_os/main.dart';
import 'package:airlink_isp_os/trading.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const config = {
  'symbol': 'XAUUSD',
  'timeframe': 'M15',
  'fast': 9,
  'orders_per_signal': 1,
  'slow': 21,
  'lot': 0.01,
  'max_lot': 0.01,
  'max_open': 1,
  'stop_loss': 5.0,
  'take_profit': 10.0,
  'daily_loss_limit': 50.0,
};

void main() {
  for (final role in ['owner', 'manager']) {
    testWidgets('Trading menu is shown only to the owner ($role)', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1440, 1700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final requests = <String>[];
      final user = {
        'role': role,
        'username': role,
        'sections': ['dashboard'],
      };
      final api = Api(
        client: MockClient((request) async {
          requests.add(request.url.path);
          if (request.url.path == '/api/auth/me') {
            return http.Response(jsonEncode(user), 200);
          }
          if (request.url.path == '/api/trading') {
            return http.Response(
              jsonEncode({'configured': false, 'config': config}),
              200,
            );
          }
          return http.Response(
            request.url.path == '/api/dashboard' ? '{}' : '[]',
            200,
          );
        }),
      )..user = user;
      await tester.pumpWidget(
        MaterialApp(
          home: Operations(api: api, logout: () async {}),
        ),
      );
      await tester.pumpAndSettle();
      final menu = find.widgetWithText(ListTile, 'Trading');
      if (role == 'manager') {
        expect(menu, findsNothing);
        expect(
          requests.where((path) => path.startsWith('/api/trading')),
          isEmpty,
        );
      } else {
        // The sidebar list is taller than the test screen; open it directly.
        tester.widget<ListTile>(menu).onTap!();
        await tester.pumpAndSettle();
        expect(find.text('MT5 connection'), findsOneWidget);
        expect(find.byKey(const ValueKey('trading-connect')), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final width in [360.0, 1280.0]) {
    testWidgets('connect, start the bot and confirm real money at $width', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(Size(width, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final sent = <String, Object?>{};
      var state = <String, dynamic>{
        'configured': false,
        'config': config,
        'bot_enabled': false,
        'allow_real': false,
        'state': {'log': []},
      };
      final api = Api(
        client: MockClient((request) async {
          final path = request.url.path.replaceFirst('/api', '');
          if (request.method != 'GET') {
            sent[path] = request.body.isEmpty ? null : jsonDecode(request.body);
          }
          switch (path) {
            case '/trading/connection':
              state = {
                ...state,
                'configured': true,
                'mt5_login': 5,
                'mt5_server': 'Broker-Real',
                'bridge_url': 'https://192.0.2.10:8765',
                'bridge_fingerprint': 'ab' * 32,
                'magic': 240917,
              };
            case '/trading/bot/start':
              if (state['allow_real'] != true) {
                return http.Response(
                  jsonEncode({'detail': 'This is a real-money account.'}),
                  409,
                );
              }
              state = {
                ...state,
                'bot_enabled': true,
                'state': {
                  'status': 'running',
                  'log': [
                    {'at': '2026-12-22T10:00:00Z', 'text': 'Bot started.'},
                  ],
                },
              };
            case '/trading/real-trading':
              state = {...state, 'allow_real': true};
          }
          if (path == '/trading/backtest') {
            return http.Response(
              jsonEncode({
                'spread': 0.22,
                'results': [
                  {
                    'name': 'Moving average cross with 200 trend filter',
                    'trades': 20,
                    'wins': 13,
                    'win_rate': 65.0,
                    'profit': 54.89,
                    'biggest_drop': 11.47,
                    'settings': {
                      'timeframe': 'M5',
                      'rule': 'trend_cross',
                      'fast': 9,
                      'slow': 21,
                      'stops': 'atr',
                      'atr_stop': 1.5,
                      'atr_profit': 2.0,
                      'stop_loss': 2.0,
                      'take_profit': 0.5,
                    },
                  },
                ],
              }),
              200,
            );
          }
          if (path == '/trading/overview') {
            return http.Response(
              jsonEncode({
                ...state,
                'online': true,
                'account': {
                  'login': 5,
                  'mode': 'real',
                  'currency': 'USD',
                  'balance': 1000.0,
                  'equity': 990.0,
                  'profit': -10.0,
                },
                'price': {'symbol': 'XAUUSD', 'bid': 2000.1, 'ask': 2000.4},
                'positions': [
                  {
                    'ticket': 3,
                    'side': 'buy',
                    'volume': 0.01,
                    'price_open': 1999.0,
                    'sl': 1994.0,
                    'tp': 2009.0,
                    'profit': 1.1,
                    'magic': 240917,
                  },
                ],
                'today_result': -2.5,
              }),
              200,
            );
          }
          return http.Response(jsonEncode(state), 200);
        }),
      )..user = {'role': 'owner', 'username': 'owner'};
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: TradingPage(api: api)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final (key, value) in [
        ('bridge_url', 'https://192.0.2.10:8765'),
        ('bridge_key', 'bridge-secret'),
        ('bridge_fingerprint', 'AB' * 32),
        ('mt5_login', '5'),
        ('mt5_password', 'mt5-secret'),
        ('mt5_server', 'Broker-Real'),
      ]) {
        await tester.enterText(find.byKey(ValueKey('trading-$key')), value);
      }
      await tester.ensureVisible(find.byKey(const ValueKey('trading-connect')));
      await tester.tap(find.byKey(const ValueKey('trading-connect')));
      await tester.pumpAndSettle();
      expect(sent['/trading/connection'], {
        'bridge_url': 'https://192.0.2.10:8765',
        'bridge_fingerprint': 'AB' * 32,
        'mt5_login': 5,
        'mt5_server': 'Broker-Real',
        'bridge_key': 'bridge-secret',
        'mt5_password': 'mt5-secret',
      });
      // Secrets are cleared from the screen once saved.
      expect(find.text('mt5-secret'), findsNothing);
      expect(find.text('Real money • 5 • USD'), findsOneWidget);
      expect(find.text('AirLink bot'), findsOneWidget);
      expect(find.text('-2.50'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const ValueKey('trading-start-stop')),
      );
      await tester.tap(find.byKey(const ValueKey('trading-start-stop')));
      await tester.pumpAndSettle();
      expect(find.text('This is a real-money account.'), findsOneWidget);
      expect(find.text('Stopped'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('trading-real-switch')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('trading-owner-password')),
        'owner-pass',
      );
      await tester.tap(find.text('Allow real money').last);
      await tester.pumpAndSettle();
      expect(sent['/trading/real-trading'], {
        'enable': true,
        'password': 'owner-pass',
      });
      await tester.ensureVisible(
        find.byKey(const ValueKey('trading-start-stop')),
      );
      await tester.tap(find.byKey(const ValueKey('trading-start-stop')));
      await tester.pumpAndSettle();
      expect(find.text('Running: waiting for the next signal'), findsOneWidget);
      expect(find.text('Stop bot'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const ValueKey('trading-close-all')),
      );
      await tester.tap(find.byKey(const ValueKey('trading-close-all')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(sent.containsKey('/trading/close-all'), isFalse);

      await tester.enterText(find.byKey(const ValueKey('trading-fast')), '5');
      expect((sent.containsKey('/trading/bot')), isFalse);
      await tester.ensureVisible(find.byKey(const ValueKey('trading-rule')));
      await tester.tap(find.byKey(const ValueKey('trading-rule')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.text('Every candle: trade the last candle direction').last,
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('trading-save-bot')),
      );
      await tester.tap(find.byKey(const ValueKey('trading-save-bot')));
      await tester.pumpAndSettle();
      expect((sent['/trading/bot'] as Map)['fast'], 5);
      expect((sent['/trading/bot'] as Map)['lot'], 0.01);
      expect((sent['/trading/bot'] as Map)['rule'], 'every_candle');
      expect((sent['/trading/bot'] as Map)['orders_per_signal'], 1);

      await tester.ensureVisible(
        find.byKey(const ValueKey('trading-backtest')),
      );
      await tester.tap(find.byKey(const ValueKey('trading-backtest')));
      await tester.pumpAndSettle();
      expect(find.textContaining('trend filter'), findsWidgets);
      expect(find.text('ATR × 1.5 / × 2.0'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('trading-use-0')));
      await tester.tap(find.byKey(const ValueKey('trading-use-0')));
      await tester.pumpAndSettle();
      expect(sent.containsKey('/trading/backtest'), isTrue);
      await tester.ensureVisible(
        find.byKey(const ValueKey('trading-save-bot')),
      );
      await tester.tap(find.byKey(const ValueKey('trading-save-bot')));
      await tester.pumpAndSettle();
      final used = sent['/trading/bot'] as Map;
      expect(
        [used['rule'], used['timeframe'], used['stops'], used['fast']],
        ['trend_cross', 'M5', 'atr', 9],
      );
      expect([used['atr_stop'], used['atr_profit']], [1.5, 2.0]);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
