import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zos/zos.dart';

import 'helpers.dart';

Map<String, Object?> account(String role) => {
  'id': role,
  'username': role,
  'name': role,
  'role': role,
  'permissions': role == 'owner'
      ? ['map', 'orders', 'drivers', 'prices']
      : ['map'],
  'status': 'active',
  'must_change_password': false,
};

FakeZos server() => FakeZos(
  (method, path, body, token) => switch ('$method $path') {
    'GET /zos/setup' => (200, {'needs_owner': false}),
    'POST /zos/login' => (
      200,
      {
        'token': '${body!['username']}-token',
        'staff': account('${body['username']}'),
      },
    ),
    'GET /zos/me' when token == 'manager-token' => (200, account('manager')),
    'GET /zos/me' => (200, account('owner')),
    'POST /zos/logout' => (200, {'ok': true}),
    'GET /zos/staff' => (
      200,
      {
        'staff': [
          account('owner'),
          {...account('manager'), 'id': 'm1'},
          {...account('manager'), 'id': 'm2'},
          {...account('bus_driver'), 'id': 'b1'},
        ],
      },
    ),
    'GET /zos/drivers' => (
      200,
      {
        'drivers': [
          {'id': 'd1', 'account': 'active'},
          {'id': 'd2', 'account': 'pending'},
        ],
      },
    ),
    'GET /zos/orders' => (
      200,
      {
        'orders': [
          {'id': 'o1', 'status': 'new'},
          {'id': 'o2', 'status': 'done'},
        ],
      },
    ),
    'GET /zos/prices' => (
      200,
      {'start_price': 1000, 'per_km': 500, 'minimum': 3000, 'currency': 'IQD'},
    ),
    'GET /zos/cars' => (200, {'cars': []}),
    _ => null,
  },
);

Future<void> open(WidgetTester tester, FakeZos zos, MemoryStore store) async {
  screen(tester, const Size(1440, 1000), addTearDown);
  await tester.pumpWidget(
    MaterialApp(
      home: ZosOffice(
        client: zos.client(key: 'zos.admin', store: store),
        adminOnly: true,
        tileProvider: OfflineTiles(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> signIn(WidgetTester tester, String username) async {
  await tester.enterText(
    find.byKey(const ValueKey('zos-field-username')),
    username,
  );
  await tester.enterText(
    find.byKey(const ValueKey('zos-field-password')),
    'pass-word-1',
  );
  await tester.tap(find.byKey(const ValueKey('zos-sign-in')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a manager cannot open the admin panel', (tester) async {
    final zos = server();
    final store = MemoryStore();
    await open(tester, zos, store);
    expect(find.text('KSS admin panel'), findsOneWidget);
    await signIn(tester, 'manager');
    expect(
      find.text('Only the KSS owner can open the admin panel'),
      findsOneWidget,
    );
    expect(zos.seen, contains('POST /zos/logout'));
    expect(store.read('zos.admin'), isNull);
    expect(find.byKey(const ValueKey('zos-page-overview')), findsNothing);
  });

  testWidgets('the owner gets the overview and every page', (tester) async {
    final zos = server();
    await open(tester, zos, MemoryStore());
    await signIn(tester, 'owner');
    expect(find.byKey(const ValueKey('zos-page-overview')), findsOneWidget);
    expect(find.byKey(const ValueKey('zos-page-accounts')), findsOneWidget);
    // Counts: 2 managers, 1 bus driver, 2 taxi drivers (1 waiting), 1 open order.
    final managers = find.byKey(const ValueKey('admin-card-adminManagers'));
    expect(
      find.descendant(of: managers, matching: find.text('2')),
      findsOneWidget,
    );
    expect(find.text('1 waiting'), findsOneWidget);
    expect(find.text('Start 1000 · per km 500 · minimum 3000'), findsOneWidget);
    // A card opens its page.
    await tester.tap(find.byKey(const ValueKey('admin-card-adminPrices')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('admin-card-adminPrices')), findsNothing);
  });

  testWidgets('a manager signed in before is sent to the sign-in page', (
    tester,
  ) async {
    final zos = server();
    final store = MemoryStore()..write('zos.admin', 'manager-token');
    await open(tester, zos, store);
    expect(find.byKey(const ValueKey('zos-sign-in')), findsOneWidget);
    expect(store.read('zos.admin'), isNull);
  });
}
