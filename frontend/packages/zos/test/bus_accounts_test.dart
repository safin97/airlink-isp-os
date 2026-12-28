import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zos/zos.dart';

import 'helpers.dart';

const buses = [
  {'id': 'b1', 'number': 'B-1', 'plate': 'P1', 'line_name': 'Hospital'},
  {'id': 'b2', 'number': 'B-2', 'plate': 'P2', 'line_name': 'Bazaar'},
];

Map<String, Object?> account({bool first = false}) => {
  'id': 'bd1',
  'name': 'Omar',
  'username': 'omar-bus',
  'role': 'bus_driver',
  'bus_id': 'b1',
  'permissions': [],
  'must_change_password': first,
};

Future<void> tap(WidgetTester tester, String key) async {
  await tester.pumpAndSettle();
  final button = find.byKey(ValueKey(key));
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Future<void> type(WidgetTester tester, String field, String value) async {
  final input = find.byKey(ValueKey('zos-field-$field'));
  await tester.ensureVisible(input);
  await tester.enterText(input, value);
  await tester.pumpAndSettle();
}

Future<void> openAccounts(WidgetTester tester, FakeZos server) async {
  screen(tester, const Size(1440, 1000), addTearDown);
  await tester.pumpWidget(
    MaterialApp(
      home: ZosFrame(
        language: ZosLanguage.english,
        child: Scaffold(body: AccountsPage(call: server.client().call)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'owner creates a bus driver with a required bus, then reassigns it',
    (tester) async {
      final accounts = <Map<String, Object?>>[];
      var refuse = true;
      final server = FakeZos(
        (method, path, body, token) => switch ('$method $path') {
          'GET /zos/staff' => (200, {'staff': accounts, 'buses': buses}),
          'GET /zos/drivers' => (200, {'drivers': []}),
          'GET /zos/settings' => (200, {'google_client_id': ''}),
          'POST /zos/staff' when refuse => (
            409,
            {'detail': 'This username is already used'},
          ),
          'POST /zos/staff' => () {
            accounts.add({...account(), ...body!});
            return (201, accounts.last);
          }(),
          'PUT /zos/staff/bd1' => () {
            accounts[0] = {...accounts[0], ...body!};
            return (200, accounts[0]);
          }(),
          _ => null,
        },
      );
      await openAccounts(tester, server);
      await tap(tester, 'zos-new-role-bus_driver');
      expect(find.text('Assigned bus'), findsOneWidget);
      expect(find.byKey(const ValueKey('zos-field-staff-phone')), findsNothing);
      await type(tester, 'staff-name', 'Omar');
      await type(tester, 'staff-username', 'omar-bus');
      await type(tester, 'staff-password', 'first-pass-1');
      await tap(tester, 'zos-staff-make');
      expect(find.text('Choose a bus for this driver'), findsOneWidget);
      expect(server.seen, isNot(contains('POST /zos/staff')));
      await tap(tester, 'zos-account-bus-null');
      await tester.tap(find.text('B-1 · P1 · Hospital').last);
      await tester.pumpAndSettle();
      await tap(tester, 'zos-staff-make');
      expect(find.text('This username is already used'), findsOneWidget);
      refuse = false;
      await tap(tester, 'zos-staff-make');
      expect(server.bodies['POST /zos/staff'], {
        'name': 'Omar',
        'username': 'omar-bus',
        'password': 'first-pass-1',
        'role': 'bus_driver',
        'bus_id': 'b1',
      });
      expect(find.text('Omar · Bus driver'), findsOneWidget);
      expect(find.text('Assigned bus: B-1 · P1 · Hospital'), findsOneWidget);
      await tap(tester, 'zos-staff-access-omar-bus');
      expect(find.byKey(const ValueKey('zos-permission-map')), findsNothing);
      await tap(tester, 'zos-account-bus-b1');
      await tester.tap(find.text('B-2 · P2 · Bazaar').last);
      await tester.pumpAndSettle();
      await tap(tester, 'zos-access-save');
      expect(server.bodies['PUT /zos/staff/bd1'], {
        'role': 'bus_driver',
        'bus_id': 'b2',
        'permissions': [],
      });
      expect(find.text('Assigned bus: B-2 · P2 · Bazaar'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'no buses gives guidance and cannot create an unassigned driver',
    (tester) async {
      final server = FakeZos(
        (method, path, body, token) => switch ('$method $path') {
          'GET /zos/staff' => (200, {'staff': [], 'buses': []}),
          'GET /zos/drivers' => (200, {'drivers': []}),
          'GET /zos/settings' => (200, {'google_client_id': ''}),
          _ => null,
        },
      );
      await openAccounts(tester, server);
      await tap(tester, 'zos-new-role-bus_driver');
      expect(
        find.text('Add a bus on the Bus lines page first.'),
        findsOneWidget,
      );
      await type(tester, 'staff-name', 'Omar');
      await type(tester, 'staff-username', 'omar-bus');
      await type(tester, 'staff-password', 'first-pass-1');
      await tap(tester, 'zos-staff-make');
      expect(server.seen, isNot(contains('POST /zos/staff')));
      expect(find.text('Choose a bus for this driver'), findsOneWidget);
    },
  );

  testWidgets(
    'bus driver signs in at ZOS, changes first password and opens the bus on a phone',
    (tester) async {
      screen(tester, const Size(430, 900), addTearDown);
      final server = FakeZos(
        (method, path, body, token) => switch ('$method $path') {
          'GET /zos/setup' => (200, {'needs_owner': false}),
          'POST /zos/login' => (
            200,
            {'token': 'bus-session', 'staff': account(first: true)},
          ),
          'POST /zos/password' => (200, account()),
          'GET /zos/bus/me' => (
            200,
            {
              'number': 'B-1',
              'plate': 'P1',
              'status': 'active',
              'direction': 'going',
              'line': {
                'id': 1,
                'name': 'Hospital',
                'stations': [
                  {'name': 'Castle', 'lat': 37.1447, 'lng': 42.6822},
                  {'name': 'Hospital', 'lat': 37.146, 'lng': 42.670},
                ],
              },
            },
          ),
          'POST /zos/bus/stop' || 'POST /zos/logout' => (200, {'ok': true}),
          _ => null,
        },
      );
      final store = MemoryStore();
      await tester.pumpWidget(
        MaterialApp(
          home: ZosOffice(
            client: server.client(key: 'zos.office', store: store),
            tileProvider: OfflineTiles(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await type(tester, 'username', 'omar-bus');
      await type(tester, 'password', 'first-pass-1');
      await tap(tester, 'zos-sign-in');
      expect(find.text('Choose your own password'), findsOneWidget);
      expect(server.seen, isNot(contains('GET /zos/bus/me')));
      await type(tester, 'current-password', 'first-pass-1');
      await type(tester, 'new-password', 'second-pass-2');
      await type(tester, 'again-password', 'second-pass-2');
      await tap(tester, 'zos-new-password');
      expect(find.text('Bus B-1'), findsOneWidget);
      expect(find.byKey(const ValueKey('zos-bus-start')), findsOneWidget);
      expect(find.byKey(const ValueKey('zos-page-accounts')), findsNothing);
      expect(server.seen, isNot(contains('GET /zos/cars')));
      await tap(tester, 'zos-phone-menu');
      await tap(tester, 'zos-phone-sign-out');
      expect(store.read('zos.office'), isNull);
      expect(
        server.seen,
        containsAll(['POST /zos/bus/stop', 'POST /zos/logout']),
      );
      expect(find.byKey(const ValueKey('zos-sign-in')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('restored bus session keeps account sign-out on expiry', (
    tester,
  ) async {
    screen(tester, const Size(430, 900), addTearDown);
    var expired = false;
    final server = FakeZos(
      (method, path, body, token) => switch ('$method $path') {
        'GET /zos/me' => (200, account()),
        'GET /zos/bus/me' when expired => (
          401,
          {'detail': 'Session expired; sign in again'},
        ),
        'GET /zos/bus/me' => (
          200,
          {'number': 'B-1', 'plate': 'P1', 'status': 'active'},
        ),
        _ => null,
      },
    );
    final store = MemoryStore()..write('zos.office', 'bus-session');
    final client = server.client(key: 'zos.office', store: store);
    await tester.pumpWidget(
      MaterialApp(
        home: ZosOffice(client: client, tileProvider: OfflineTiles()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Bus B-1'), findsOneWidget);
    expired = true;
    await expectLater(client.call('/zos/bus/me'), throwsA(isA<ZosError>()));
    await tester.pumpAndSettle();
    expect(store.read('zos.office'), isNull);
    expect(find.byKey(const ValueKey('zos-sign-in')), findsOneWidget);
    expect(
      find.text(
        'This bus GPS link no longer works. Ask the office for a new one.',
      ),
      findsNothing,
    );
  });
}
