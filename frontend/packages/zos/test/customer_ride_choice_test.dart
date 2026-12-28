import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zos/zos.dart';
import 'package:zos/src/customer_bus_lines.dart';
import 'package:zos/src/customer_vehicle_map.dart';
import 'package:zos/src/strings.dart';

import 'helpers.dart';

FakeZos rideServer() => FakeZos(
  (method, path, body, token) => switch ('$method $path') {
    'GET /zos/customer/config' => (200, {'google_client_id': null}),
    'GET /zos/customer/me' => (
      200,
      {'id': 'c1', 'name': 'Safin', 'phone': '07501234567'},
    ),
    'POST /zos/customer/login' => (
      200,
      {
        'token': 'customer-session',
        'customer': {'id': 'c1', 'name': 'Safin', 'phone': '07501234567'},
      },
    ),
    'GET /zos/customer/order' => (200, {'order': null, 'to_rate': null}),
    'GET /zos/customer/cars' => (200, {'cars': []}),
    'GET /zos/customer/bus-lines' => (200, {'lines': [], 'live': []}),
    _ => null,
  },
);

Future<void> tap(WidgetTester tester, String key) async {
  final target = find.byKey(ValueKey(key));
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  for (final size in [
    const Size(320, 568),
    const Size(390, 844),
    const Size(1000, 800),
  ]) {
    testWidgets('Transport offers both rides before loading a map at $size', (
      tester,
    ) async {
      screen(tester, size, addTearDown);
      final server = rideServer();
      final store = MemoryStore()..write('zos.customer', 'session');
      await tester.pumpWidget(
        MaterialApp(
          home: ZosCustomerApp(
            client: server.client(key: 'zos.customer', store: store),
            tileProvider: OfflineTiles(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final language in ZosLanguage.values) {
        await tap(tester, 'zos-lang-${language.code}');
        expect(find.text(zosText(language, 'chooseRide')), findsOneWidget);
        expect(find.text(zosText(language, 'taxiRide')), findsOneWidget);
        expect(find.text(zosText(language, 'busRide')), findsOneWidget);
        final bus = find.byKey(const ValueKey('zos-customer-choose-bus'));
        await tester.ensureVisible(bus);
        await tester.pumpAndSettle();
        expect(tester.getRect(bus).right, lessThanOrEqualTo(size.width));
        expect(tester.getRect(bus).left, greaterThanOrEqualTo(0));
        expect(Directionality.of(tester.element(bus)), language.direction);
        expect(tester.takeException(), isNull);
      }
      expect(server.seen, isNot(contains('GET /zos/customer/order')));
      expect(server.seen, isNot(contains('GET /zos/customer/cars')));
      expect(server.seen, isNot(contains('GET /zos/customer/bus-lines')));
      expect(find.byType(CustomerVehicleMap), findsNothing);
      expect(find.byType(ZosCustomerBusLines), findsNothing);
      await tap(tester, 'zos-customer-choose-bus');
      expect(find.byKey(const ValueKey('zos-customer-tab-taxi')), findsNothing);
      expect(find.byKey(const ValueKey('zos-customer-tab-bus')), findsNothing);
      expect(find.byType(ZosCustomerBusLines), findsOneWidget);
      expect(find.byType(CustomerVehicleMap), findsNothing);
      await tap(tester, 'zos-customer-ride-options');
      await tap(tester, 'zos-customer-choose-taxi');
      expect(find.byKey(const ValueKey('zos-customer-tab-taxi')), findsNothing);
      expect(find.byKey(const ValueKey('zos-customer-tab-bus')), findsNothing);
      expect(find.byType(CustomerVehicleMap), findsOneWidget);
      expect(find.byType(ZosCustomerBusLines), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
    'Guest keeps the bus choice through sign-in and can change it without losing entries',
    (tester) async {
      screen(tester, const Size(390, 844), addTearDown);
      final server = rideServer();
      final store = MemoryStore();
      await tester.pumpWidget(
        MaterialApp(
          home: ZosCustomerApp(
            client: server.client(key: 'zos.customer', store: store),
            tileProvider: OfflineTiles(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('zos-field-customer-phone')),
        findsNothing,
      );
      await tap(tester, 'zos-customer-choose-bus');
      expect(find.text('Bus ride'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('zos-field-customer-phone')),
        '07501234567',
      );
      await tester.enterText(
        find.byKey(const ValueKey('zos-field-customer-password')),
        'test-password',
      );
      await tap(tester, 'zos-customer-ride-options');
      await tap(tester, 'zos-customer-choose-taxi');
      expect(find.text('Taxi ride'), findsOneWidget);
      expect(find.text('07501234567'), findsOneWidget);
      await tap(tester, 'zos-customer-ride-options');
      await tap(tester, 'zos-customer-choose-bus');
      await tap(tester, 'zos-customer-go');
      expect(store.read('zos.customer'), 'customer-session');
      expect(find.byType(ZosCustomerBusLines), findsOneWidget);
      expect(find.byType(CustomerVehicleMap), findsNothing);
      expect(server.seen, isNot(contains('GET /zos/customer/cars')));
      await tap(tester, 'zos-customer-ride-options');
      await tap(tester, 'zos-customer-choose-taxi');
      expect(find.byType(CustomerVehicleMap), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
