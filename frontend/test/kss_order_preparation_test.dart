import 'dart:convert';
import 'package:airlink_isp_os/app_language.dart';
import 'package:airlink_isp_os/kss_orders.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zos/zos.dart';
import 'kss_orders_test.dart' show order, reply;

void main() {
  final server = DateTime.utc(2027, 1, 1, 12);
  Map<String, dynamic> preparation(int minutes, [DateTime? from]) => {
    'minutes': minutes,
    'ready_at': (from ?? server)
        .add(Duration(minutes: minutes))
        .toIso8601String(),
  };
  Map<String, dynamic> timed({
    int minutes = 30,
    DateTime? at,
    String status = 'accepted',
  }) => {
    ...order(status, []),
    'preparation': preparation(minutes),
    'server_time': (at ?? server).toIso8601String(),
  };
  ZosClient client(
    Future<http.Response> Function(http.Request) handler, {
    bool office = true,
  }) {
    final key = office ? 'zos.office' : 'zos.customer';
    return ZosClient(
      storageKey: key,
      store: MemoryStore()..write(key, 'saved'),
      client: MockClient(handler),
    );
  }

  for (final language in AppLanguage.values) {
    testWidgets(
      'manager accepts with 30 minutes and changes it in ${language.code}',
      (tester) async {
        tester.view.physicalSize = Size(
          language == AppLanguage.english ? 1280 : 320,
          900,
        );
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        appLanguage.value = language;
        addTearDown(() => appLanguage.value = AppLanguage.english);
        var current = <String, dynamic>{
          ...order('new', []),
          'server_time': server.toIso8601String(),
        };
        final sent = <String, Map<String, dynamic>>{};
        final api = client((r) async {
          if (r.method == 'POST') {
            final action = r.url.path.split('/').last;
            final body = Map<String, dynamic>.from(jsonDecode(r.body));
            sent[action] = body;
            current = {
              ...current,
              'status': action == 'done' ? 'done' : 'accepted',
              if (body['preparation_minutes'] != null)
                'preparation': preparation(body['preparation_minutes'] as int),
            };
          }
          return reply(current);
        });
        await tester.pumpWidget(
          MaterialApp(
            home: Directionality(
              textDirection: language.rtl
                  ? TextDirection.rtl
                  : TextDirection.ltr,
              child: KssOrderChat(
                client: api,
                orderId: 'o1',
                office: true,
                every: const Duration(days: 1),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('kss-order-accept')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('kss-order-preparation-30')),
        );
        await tester.tap(find.byKey(const ValueKey('kss-order-answer-ok')));
        await tester.pumpAndSettle();
        expect(sent['accept'], {'note': '', 'preparation_minutes': 30});
        expect(find.text('${tr('Time left')}: 30:00'), findsOneWidget);
        final change = find.byKey(const ValueKey('kss-order-preparation'));
        await tester.ensureVisible(change);
        await tester.tap(change);
        await tester.pumpAndSettle();
        final field = find.byKey(
          const ValueKey('kss-order-preparation-minutes'),
        );
        await tester.enterText(field, '0');
        await tester.tap(find.byKey(const ValueKey('kss-order-answer-ok')));
        await tester.pumpAndSettle();
        expect(
          find.text(tr('Enter a whole number from 1 to 1440 minutes.')),
          findsOneWidget,
        );
        expect(sent.containsKey('preparation'), isFalse);
        await tester.enterText(field, '20');
        await tester.tap(find.byKey(const ValueKey('kss-order-answer-ok')));
        await tester.pumpAndSettle();
        expect(sent['preparation'], {
          'note': '',
          'preparation_minutes': 20,
          'expected_ready_at': preparation(30)['ready_at'],
        });
        expect(find.text('${tr('Time left')}: 20:00'), findsOneWidget);
        final done = find.byKey(const ValueKey('kss-order-done'));
        await tester.ensureVisible(done);
        await tester.tap(done);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('kss-order-answer-ok')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('kss-order-countdown')), findsNothing);
        expect(
          find.byKey(const ValueKey('kss-order-status-done')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'countdown uses server time, survives rebuilds and shows overdue without finishing',
    (tester) async {
      var phone = DateTime.utc(2040, 2, 2);
      var row = timed();
      Widget view() => MaterialApp(
        home: Scaffold(
          body: KssOrderCountdown(order: row, now: () => phone),
        ),
      );
      await tester.pumpWidget(view());
      expect(find.text('Time left: 30:00'), findsOneWidget);
      phone = phone.add(const Duration(seconds: 5));
      await tester.pump(const Duration(seconds: 5));
      expect(find.text('Time left: 29:55'), findsOneWidget);
      await tester.pumpWidget(view());
      expect(find.text('Time left: 29:55'), findsOneWidget);
      row = timed(at: server.add(const Duration(minutes: 10)));
      await tester.pumpWidget(view());
      expect(find.text('Time left: 20:00'), findsOneWidget);
      phone = phone.add(const Duration(minutes: 21));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Preparation estimate has passed'), findsOneWidget);
      expect(
        find.text('Waiting for the manager to mark your order done.'),
        findsOneWidget,
      );
      expect(row['status'], 'accepted');
      row = {...row, 'status': 'done'};
      await tester.pumpWidget(view());
      expect(find.byKey(const ValueKey('kss-order-countdown')), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'customer gets manager estimates through automatic order refresh',
    (tester) async {
      var current = timed();
      var reads = 0;
      final api = client((r) async {
        expect(r.method, 'GET');
        expect(r.url.path, '/api/zos/kss/orders/mine/o1');
        reads++;
        return reply(current);
      }, office: false);
      await tester.pumpWidget(
        MaterialApp(
          home: KssOrderChat(client: api, orderId: 'o1', office: false),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Time left: 30:00'), findsOneWidget);
      expect(find.byKey(const ValueKey('kss-order-preparation')), findsNothing);
      current = timed(minutes: 15);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(reads, 2);
      expect(find.text('Time left: 15:00'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('My orders refreshes a new order into an accepted countdown', (
    tester,
  ) async {
    var current = order('new', []);
    final api = client(
      (r) async => reply({
        'orders': [current],
      }),
      office: false,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: KssMyOrders(client: api, appId: 'bakery', title: 'Bakery'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('kss-order-countdown')), findsNothing);
    current = timed();
    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();
    expect(find.text('Time left: 30:00'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
