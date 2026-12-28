import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zos/zos.dart';

class EmptyFeed implements ZosLiveFeed {
  @override
  Stream<ZosFeedUpdate> cars() => const Stream.empty();
}

/// A small ZOS server in memory: orders and cars, with send and cancel.
class FakeServer {
  final calls = <String>[];
  String? refuseWith;
  bool down = false;
  final orders = <Map<String, dynamic>>[
    order(1, 'new', 'Zakho Hospital', 'Delal Road', suggested: 'b'),
    order(2, 'sent', 'Zakho Castle', 'Ibrahim Khalil', driver: 'c'),
    order(3, 'accepted', 'Zakho University', 'Bazaar', driver: 'd'),
    order(4, 'done', 'Bazaar', 'Hospital', driver: 'a'),
  ];
  final cars = <Map<String, dynamic>>[
    car('a', 'Omar', 'free', 37.1500, 42.6900),
    car('b', 'Sara', 'free', 37.1461, 42.6701),
    car('c', 'Karim', 'free', 37.1300, 42.6800),
    car('d', 'Lina', 'on_trip', 37.1400, 42.6800),
    car('e', 'Adam', 'stopped', 37.1460, 42.6700),
  ];

  static Map<String, dynamic> order(
    int id,
    String status,
    String from,
    String to, {
    String? driver,
    String? suggested,
  }) => {
    'id': id,
    'status': status,
    'customer_name': 'Ali',
    'customer_phone': '07700000201',
    'pickup': {'name': from, 'lat': 37.1460, 'lng': 42.6700},
    'destination': {'name': to, 'lat': 37.1390, 'lng': 42.6900},
    'km': 1.9,
    'price': 3000,
    'currency': 'IQD',
    'driver_id': driver,
    if (driver != null) 'driver': {'name': names[driver]},
    if (suggested != null)
      'suggested_driver': {'id': suggested, 'name': names[suggested]},
    'created_at': '2026-12-24T09:05:00Z',
  };

  static const names = {'a': 'Omar', 'b': 'Sara', 'c': 'Karim', 'd': 'Lina'};

  static Map<String, dynamic> car(
    String id,
    String name,
    String status,
    double lat,
    double lng,
  ) => {
    'id': id,
    'driver_name': name,
    'plate': 'TX $id',
    'status': status,
    'lat': lat,
    'lng': lng,
  };

  Future<dynamic> call(String path, {String method = 'GET', Object? body}) {
    calls.add('$method $path${body == null ? '' : ' $body'}');
    if (down) return Future.error(Exception('offline'));
    if (path == '/zos/orders') return Future.value({'orders': orders});
    if (path == '/zos/cars') return Future.value({'cars': cars});
    final match = RegExp(r'^/zos/orders/(\d+)/(send|cancel)$').firstMatch(path);
    if (match == null) return Future.error(Exception('Not found'));
    if (refuseWith != null) return Future.error(Exception(refuseWith));
    final row = orders.firstWhere((o) => o['id'] == int.parse(match[1]!));
    if (match[2] == 'send') {
      final id = (body as Map)['driver_id'] as String;
      row
        ..['status'] = 'sent'
        ..['driver_id'] = id
        ..['driver'] = {'name': names[id]};
    } else {
      row['status'] = 'cancelled';
    }
    return Future.value(row);
  }
}

Future<FakeServer> openOrders(
  WidgetTester tester, {
  ZosLanguage language = ZosLanguage.english,
}) async {
  tester.view.physicalSize = const Size(1440, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final server = FakeServer();
  await tester.pumpWidget(
    MaterialApp(
      home: ZosApp(feed: EmptyFeed(), call: server.call, language: language),
    ),
  );
  await tester.tap(find.byKey(const ValueKey('zos-page-orders')));
  await tester.pump();
  await tester.pump();
  return server;
}

void main() {
  testWidgets('orders show pickup, destination, km, price and state', (
    tester,
  ) async {
    await openOrders(tester);
    expect(find.text('Taxi orders'), findsOneWidget);
    expect(find.text('New orders  2'), findsOneWidget);
    expect(find.text('On a trip  1'), findsOneWidget);
    expect(find.text('Finished  1'), findsOneWidget);
    expect(find.text('Zakho Hospital'), findsOneWidget);
    expect(find.text('to Delal Road'), findsOneWidget);
    expect(find.text('1.9 km · 3,000 IQD'), findsNWidgets(4));
    expect(find.text('Waiting for Karim to accept'), findsOneWidget);
    expect(find.text('Lina is on the way'), findsOneWidget);
    expect(find.text('Done · Omar'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('send car uses the suggested free car, or the one picked', (
    tester,
  ) async {
    final server = await openOrders(tester);
    // Karim already has order 2, so order 1 can choose Sara or Omar only.
    final pick = find.byKey(const ValueKey('zos-car-pick-1'));
    expect(
      find.descendant(of: pick, matching: find.textContaining('Sara')),
      findsOneWidget,
    );
    await tester.tap(pick);
    await tester.pumpAndSettle();
    expect(find.textContaining('Karim ·'), findsNothing); // has order 2
    expect(find.textContaining('Lina ·'), findsNothing); // on a trip
    expect(find.textContaining('Adam ·'), findsNothing); // stopped
    await tester.tap(find.textContaining('Omar ·').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('zos-send-1')));
    await tester.pump();
    await tester.pump();
    expect(server.calls, contains('POST /zos/orders/1/send {driver_id: a}'));
    expect(find.text('Waiting for Omar to accept'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a refused send shows the reason', (tester) async {
    final server = await openOrders(tester);
    server.refuseWith = 'This car is not free now';
    await tester.tap(find.byKey(const ValueKey('zos-send-1')));
    await tester.pump();
    await tester.pump();
    expect(
      find.text('Could not send the car: This car is not free now'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('cancel asks first', (tester) async {
    final server = await openOrders(tester);
    await tester.tap(find.byKey(const ValueKey('zos-cancel-1')));
    await tester.pumpAndSettle();
    expect(find.text('Cancel order 1?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('zos-cancel-keep')));
    await tester.pumpAndSettle();
    expect(server.calls.where((c) => c.contains('cancel')), isEmpty);
    await tester.tap(find.byKey(const ValueKey('zos-cancel-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('zos-cancel-yes')));
    await tester.pumpAndSettle();
    expect(server.calls, contains('POST /zos/orders/1/cancel'));
    expect(find.text('Cancelled'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('no free car and a lost server are said plainly', (tester) async {
    final server = await openOrders(tester);
    for (final car in server.cars) {
      car['status'] = 'stopped';
    }
    server.down = true;
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(
      find.text('Could not read the orders. Trying again…'),
      findsOneWidget,
    );
    server.down = false;
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(find.byKey(const ValueKey('zos-orders-status')), findsNothing);
    expect(find.text('No free car now'), findsNWidgets(2));
    expect(find.byKey(const ValueKey('zos-send-1')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Badini and Arabic read right to left', (tester) async {
    for (final (language, title) in [
      (ZosLanguage.badini, 'داخوازیێن تاکسیێ'),
      (ZosLanguage.arabic, 'طلبات التاكسي'),
    ]) {
      await openOrders(tester, language: language);
      expect(find.text(title), findsOneWidget);
      expect(
        Directionality.of(tester.element(find.text(title))),
        TextDirection.rtl,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('orders fit a narrow screen', (tester) async {
    tester.view.physicalSize = const Size(700, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final server = FakeServer();
    await tester.pumpWidget(
      MaterialApp(
        home: ZosApp(feed: EmptyFeed(), call: server.call),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('zos-page-orders')));
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('zos-send-1')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
