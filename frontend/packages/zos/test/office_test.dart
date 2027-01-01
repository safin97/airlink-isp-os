import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zos/zos.dart';

import 'helpers.dart';

Map<String, Object?> staff({
  String role = 'owner',
  List<String> permissions = const [
    'map',
    'orders',
    'send',
    'drivers',
    'add_drivers',
    'driver_access',
    'prices',
    'edit_prices',
  ],
  bool mustChange = false,
}) => {
  'id': 's1',
  'username': 'safin',
  'name': 'Safin',
  'role': role,
  'permissions': permissions,
  'status': 'active',
  'must_change_password': mustChange,
};

Future<void> open(
  WidgetTester tester,
  FakeZos server, {
  MemoryStore? store,
}) async {
  screen(tester, const Size(1440, 1000), addTearDown);
  await tester.pumpWidget(
    MaterialApp(
      home: ZosOffice(
        client: server.client(key: 'zos.office', store: store),
        tileProvider: OfflineTiles(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> type(WidgetTester tester, String field, String text) =>
    tester.enterText(find.byKey(ValueKey('zos-field-$field')), text);

void main() {
  testWidgets('the first time, the AirLink OS owner makes the KSS owner', (
    tester,
  ) async {
    final server = FakeZos(
      (method, path, body, token) => switch ('$method $path') {
        'GET /zos/setup' => (200, {'needs_owner': true}),
        'POST /zos/setup' when body!['airlink_password'] == 'airlink-pass-1' =>
          (201, {'token': 'owner-token', 'staff': staff()}),
        'POST /zos/setup' => (
          401,
          {'detail': 'Only the AirLink OS owner can make the KSS owner'},
        ),
        'GET /zos/cars' => (200, {'cars': []}),
        _ => null,
      },
    );
    final store = MemoryStore();
    await open(tester, server, store: store);
    expect(find.text('Make the KSS owner'), findsOneWidget);
    expect(find.textContaining('AirLink OS', findRichText: true), findsWidgets);
    await type(tester, 'airlink-username', 'owner');
    await type(tester, 'airlink-password', 'wrong');
    await type(tester, 'name', 'Safin');
    await type(tester, 'username', 'safin');
    await type(tester, 'password', 'zos-owner-1');
    await tester.ensureVisible(find.byKey(const ValueKey('zos-setup')));
    await tester.tap(find.byKey(const ValueKey('zos-setup')));
    await tester.pumpAndSettle();
    expect(
      find.text('Only the AirLink OS owner can make the KSS owner'),
      findsOneWidget,
    );
    await type(tester, 'airlink-password', 'airlink-pass-1');
    await tester.ensureVisible(find.byKey(const ValueKey('zos-setup')));
    await tester.tap(find.byKey(const ValueKey('zos-setup')));
    await tester.pumpAndSettle();
    expect(store.read('zos.office'), 'owner-token');
    // Inside KSS: every page, the owner's Accounts page, and no way back to AirLink OS.
    for (final page in ZosPage.values) {
      // Advertisements and Apps show only when the KSS app gives their page.
      if (page == ZosPage.advertisements || page == ZosPage.apps) continue;
      // Overview is only in the admin panel.
      if (page == ZosPage.overview) continue;
      expect(find.byKey(ValueKey('zos-page-${page.name}')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('zos-back')), findsNothing);
  });

  testWidgets('sign in, change the first password, then sign out', (
    tester,
  ) async {
    var changed = false;
    final server = FakeZos(
      (method, path, body, token) => switch ('$method $path') {
        'GET /zos/setup' => (200, {'needs_owner': false}),
        'POST /zos/login' when body!['password'] == 'first-pass-1' => (
          200,
          {
            'token': 'karwan-token',
            'staff': staff(
              role: 'manager',
              permissions: ['map'],
              mustChange: true,
            ),
          },
        ),
        'POST /zos/login' => (401, {'detail': 'Wrong username or password'}),
        'POST /zos/password' => () {
          changed =
              body!['current'] == 'first-pass-1' &&
              body['password'] == 'second-pass-2';
          return (200, staff(role: 'manager', permissions: ['map']));
        }(),
        'GET /zos/cars' => (200, {'cars': []}),
        'POST /zos/logout' => (200, {'ok': true}),
        _ => null,
      },
    );
    final store = MemoryStore();
    await open(tester, server, store: store);
    expect(find.text('KSS office'), findsOneWidget);
    await type(tester, 'username', 'karwan');
    await type(tester, 'password', 'nope-nope');
    await tester.tap(find.byKey(const ValueKey('zos-sign-in')));
    await tester.pumpAndSettle();
    expect(find.text('Wrong username or password'), findsOneWidget);
    await type(tester, 'password', 'first-pass-1');
    await tester.tap(find.byKey(const ValueKey('zos-sign-in')));
    await tester.pumpAndSettle();
    expect(find.text('Choose your own password'), findsOneWidget);
    await type(tester, 'current-password', 'first-pass-1');
    await type(tester, 'new-password', 'second-pass-2');
    await type(tester, 'again-password', 'different-3');
    await tester.tap(find.byKey(const ValueKey('zos-new-password')));
    await tester.pumpAndSettle();
    expect(find.text('The two passwords are not the same'), findsOneWidget);
    await type(tester, 'again-password', 'second-pass-2');
    await tester.tap(find.byKey(const ValueKey('zos-new-password')));
    await tester.pumpAndSettle();
    expect(changed, isTrue);
    // Only the pages the owner gave: the live map.
    expect(find.byKey(const ValueKey('zos-page-liveMap')), findsOneWidget);
    for (final page in ['orders', 'drivers', 'prices', 'accounts']) {
      expect(find.byKey(ValueKey('zos-page-$page')), findsNothing);
    }
    await tester.tap(find.byKey(const ValueKey('zos-account')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('zos-sign-out')));
    await tester.pumpAndSettle();
    expect(find.text('KSS office'), findsOneWidget);
    expect(store.read('zos.office'), isNull);
    expect(server.seen, contains('POST /zos/logout'));
  });

  testWidgets(
    'a view-only account sees orders, drivers and prices but cannot change them',
    (tester) async {
      final server = FakeZos(
        (method, path, body, token) => switch ('$method $path') {
          'GET /zos/me' => (
            200,
            staff(
              role: 'viewer',
              permissions: ['map', 'orders', 'drivers', 'prices'],
            ),
          ),
          'GET /zos/cars' => (200, {'cars': []}),
          'GET /zos/orders' => (
            200,
            {
              'orders': [
                {
                  'id': 7,
                  'status': 'new',
                  'customer_name': 'Ali',
                  'customer_phone': '0770',
                  'pickup': {'name': 'Castle', 'lat': 37.14, 'lng': 42.68},
                  'destination': {
                    'name': 'Bazaar',
                    'lat': 37.144,
                    'lng': 42.685,
                  },
                  'km': 2.0,
                  'price': 3000,
                  'currency': 'IQD',
                },
                {
                  'id': 6,
                  'status': 'done',
                  'customer_name': 'Hana',
                  'pickup': {'name': 'Bridge', 'lat': 37.14, 'lng': 42.68},
                  'destination': {
                    'name': 'University',
                    'lat': 37.12,
                    'lng': 42.67,
                  },
                  'km': 3.0,
                  'price': 3000,
                  'currency': 'IQD',
                  'rating': 4,
                  'driver': {'name': 'Omar'},
                },
              ],
            },
          ),
          'GET /zos/drivers' => (
            200,
            {
              'drivers': [
                {
                  'id': 'd1',
                  'name': 'Omar',
                  'account': 'active',
                  'status': 'free',
                  'rating': 4.5,
                  'ratings': 2,
                },
                {'id': 'd2', 'name': 'Hassan', 'account': 'pending'},
              ],
            },
          ),
          'GET /zos/prices' => (
            200,
            {
              'start_price': 1000,
              'per_km': 500,
              'minimum': 3000,
              'currency': 'IQD',
            },
          ),
          _ => null,
        },
      );
      final store = MemoryStore()..write('zos.office', 'viewer-token');
      await open(tester, server, store: store);
      expect(find.byKey(const ValueKey('zos-page-accounts')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('zos-page-orders')));
      await tester.pumpAndSettle();
      expect(find.text('Castle'), findsOneWidget);
      expect(find.byKey(const ValueKey('zos-send-7')), findsNothing);
      expect(find.byKey(const ValueKey('zos-cancel-7')), findsNothing);
      expect(tester.widget<ZosStars>(find.byType(ZosStars)).value, 4);

      await tester.tap(find.byKey(const ValueKey('zos-page-drivers')));
      await tester.pumpAndSettle();
      expect(find.text('Hassan'), findsOneWidget);
      expect(find.byKey(const ValueKey('zos-driver-accept-d2')), findsNothing);
      expect(find.byKey(const ValueKey('zos-driver-stop-d1')), findsNothing);
      expect(find.byKey(const ValueKey('zos-driver-access-d1')), findsNothing);
      expect(find.byKey(const ValueKey('zos-new-driver-make')), findsNothing);
      expect(find.text('4.5 (2)'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('zos-page-prices')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('zos-prices-save')), findsNothing);
      expect(
        find.byKey(const ValueKey('zos-prices-view-only')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('the owner makes accounts and chooses their access', (
    tester,
  ) async {
    final accounts = <Map<String, Object?>>[
      staff(),
      {
        ...staff(role: 'manager', permissions: ['map', 'orders', 'send']),
        'id': 's2',
        'username': 'karwan',
        'name': 'Karwan',
      },
    ];
    final server = FakeZos(
      (method, path, body, token) => switch ('$method $path') {
        'GET /zos/me' => (200, staff()),
        'GET /zos/cars' => (200, {'cars': []}),
        'GET /zos/staff' => (200, {'staff': accounts}),
        'GET /zos/settings' => (200, {'google_client_id': ''}),
        'PUT /zos/settings' => (200, body),
        'POST /zos/staff' => () {
          accounts.add({
            ...staff(role: body!['role'], permissions: ['map']),
            'id': 's3',
            'username': body['username'],
            'name': body['name'],
          });
          return (201, accounts.last);
        }(),
        'PUT /zos/staff/s2' => (200, accounts[1]),
        _ => null,
      },
    );
    await open(tester, server, store: MemoryStore()..write('zos.office', 't'));
    await tester.tap(find.byKey(const ValueKey('zos-page-accounts')));
    await tester.pumpAndSettle();
    expect(find.text('Safin · Owner'), findsOneWidget);
    expect(find.text('Full access'), findsOneWidget);
    expect(find.byKey(const ValueKey('zos-staff-access-safin')), findsNothing);
    expect(find.textContaining('/KSS/customer'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('zos-staff-access-karwan')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('zos-role-viewer')));
    // Changing prices brings seeing prices with it.
    await tester.tap(find.byKey(const ValueKey('zos-permission-edit_prices')));
    // Without seeing orders, sending goes too.
    await tester.tap(find.byKey(const ValueKey('zos-permission-orders')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('zos-access-save')));
    await tester.pumpAndSettle();
    final sent = server.bodies['PUT /zos/staff/s2']!;
    expect(sent['role'], 'viewer');
    expect(sent['permissions'], ['map', 'prices', 'edit_prices']);

    await type(tester, 'staff-name', 'Dilan');
    await type(tester, 'staff-username', 'dilan');
    await type(tester, 'staff-password', 'short');
    await tester.ensureVisible(find.byKey(const ValueKey('zos-staff-make')));
    await tester.tap(find.byKey(const ValueKey('zos-staff-make')));
    await tester.pumpAndSettle();
    expect(server.seen, isNot(contains('POST /zos/staff')));
    await type(tester, 'staff-password', 'first-pass-1');
    await tester.ensureVisible(
      find.byKey(const ValueKey('zos-new-role-viewer')),
    );
    await tester.tap(find.byKey(const ValueKey('zos-new-role-viewer')));
    await tester.ensureVisible(find.byKey(const ValueKey('zos-staff-make')));
    await tester.tap(find.byKey(const ValueKey('zos-staff-make')));
    await tester.pumpAndSettle();
    expect(server.bodies['POST /zos/staff'], {
      'name': 'Dilan',
      'username': 'dilan',
      'password': 'first-pass-1',
      'role': 'viewer',
    });
    expect(find.textContaining('Dilan · View only'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('zos-gmail-client-id')),
      '123-abc.apps.googleusercontent.com',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('zos-gmail-save')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('zos-gmail-save')));
    await tester.pumpAndSettle();
    expect(server.bodies['PUT /zos/settings'], {
      'google_client_id': '123-abc.apps.googleusercontent.com',
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('the owner makes a driver account from Accounts', (tester) async {
    final drivers = <Map<String, Object?>>[];
    final server = FakeZos(
      (method, path, body, token) => switch ('$method $path') {
        'GET /zos/me' => (200, staff()),
        'GET /zos/cars' => (200, {'cars': []}),
        'GET /zos/staff' => (
          200,
          {
            'staff': [staff()],
          },
        ),
        'GET /zos/drivers' => (200, {'drivers': drivers}),
        'GET /zos/settings' => (200, {'google_client_id': ''}),
        'POST /zos/drivers' => () {
          drivers.add({
            'id': 'd1',
            'name': body!['name'],
            'phone': '07503334455',
            'email': body['email'],
            'account': 'active',
          });
          return (201, drivers.last);
        }(),
        _ => null,
      },
    );
    await open(tester, server, store: MemoryStore()..write('zos.office', 't'));
    await tester.tap(find.byKey(const ValueKey('zos-page-accounts')));
    await tester.pumpAndSettle();
    expect(find.text('No driver accounts yet.'), findsOneWidget);
    await tester.ensureVisible(
      find.byKey(const ValueKey('zos-new-role-driver')),
    );
    await tester.tap(find.byKey(const ValueKey('zos-new-role-driver')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('zos-field-staff-username')),
      findsNothing,
    );
    for (final (field, value) in [
      ('staff-name', 'Dilshad'),
      ('staff-phone', '0750 333 4455'),
      ('staff-email', 'dilshad@yahoo.com'),
      ('staff-car', 'Opel'),
      ('staff-plate', 'TX 7'),
      ('staff-password', 'first-pass-1'),
    ]) {
      await tester.ensureVisible(find.byKey(ValueKey('zos-field-$field')));
      await tester.enterText(find.byKey(ValueKey('zos-field-$field')), value);
    }
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('zos-staff-make')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('zos-staff-make')));
    await tester.pumpAndSettle();
    expect(server.seen, isNot(contains('POST /zos/drivers')));
    expect(
      find.text('Enter a Gmail address, for example name@gmail.com'),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const ValueKey('zos-field-staff-email')),
      'Dilshad@gmail.com',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('zos-staff-make')));
    await tester.tap(find.byKey(const ValueKey('zos-staff-make')));
    await tester.pumpAndSettle();
    expect(server.bodies['POST /zos/drivers'], {
      'name': 'Dilshad',
      'phone': '0750 333 4455',
      'email': 'dilshad@gmail.com',
      'car': 'Opel',
      'plate': 'TX 7',
      'password': 'first-pass-1',
    });
    expect(
      find.text('Account made. Dilshad signs in with 0750 333 4455.'),
      findsOneWidget,
    );
    expect(find.text('Dilshad · Driver'), findsOneWidget);
    expect(find.text('dilshad@gmail.com'), findsOneWidget);
  });

  testWidgets('Badini sign-in reads right to left', (tester) async {
    final server = FakeZos(
      (method, path, body, token) => switch ('$method $path') {
        'GET /zos/setup' => (200, {'needs_owner': false}),
        _ => null,
      },
    );
    screen(tester, const Size(400, 800), addTearDown);
    await tester.pumpWidget(
      MaterialApp(
        home: ZosOffice(client: server.client(), language: ZosLanguage.badini),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('نڤیسینگەها KSS'), findsOneWidget);
    expect(
      Directionality.of(tester.element(find.text('نڤیسینگەها KSS'))),
      TextDirection.rtl,
    );
    expect(tester.takeException(), isNull);
  });
}
