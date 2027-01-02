import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zos/zos.dart';

import 'helpers.dart';

Map<String, Object?> order(
  String status, {
  bool withDriver = true,
  int id = 9,
}) => {
  'id': id,
  'status': status,
  'customer_name': 'Ali',
  'customer_phone': '07701230000',
  'pickup': {'name': 'Pickup point', 'lat': 37.144, 'lng': 42.682},
  'destination': {'name': 'Destination', 'lat': 37.120, 'lng': 42.670},
  'km': 2.8,
  'price': 3000,
  'currency': 'IQD',
  if (withDriver)
    'driver': {
      'name': 'Omar',
      'phone': '07501110001',
      'car': 'Toyota',
      'plate': 'TX 104',
      'lat': 37.141,
      'lng': 42.680,
    },
};

Future<void> tapMap(WidgetTester tester, Offset shift) async {
  final centre = tester.getCenter(find.byType(FlutterMap));
  await tester.tapAt(centre + shift);
  // The map waits to see if it is a double tap.
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'a customer signs up, picks two points, orders, follows and gives stars',
    (tester) async {
      screen(tester, const Size(420, 900), addTearDown);
      Map<String, Object?> current = {'order': null, 'to_rate': null};
      final server = FakeZos(
        (method, path, body, token) => switch ('$method $path') {
          'GET /zos/customer/config' => (200, {'google_client_id': null}),
          'POST /zos/customer/signup' when body!['phone'] == '07701230000' => (
            201,
            {
              'token': 'c-token',
              'customer': {
                'id': 'c1',
                'name': 'Ali',
                'phone': '07701230000',
                'needs_phone': false,
              },
            },
          ),
          'GET /zos/customer/order' => (200, current),
          'POST /zos/customer/quote' => (
            200,
            {
              'km': 2.8,
              'price': 3000,
              'currency': 'IQD',
              'route': {
                'preference': 'fastest',
                'distance_m': 2800,
                'duration_s': 400,
                'path': [
                  [37.144, 42.682],
                  [37.14, 42.68],
                  [37.12, 42.67],
                ],
              },
            },
          ),
          'POST /zos/customer/orders' => () {
            current = {
              'order': order('new', withDriver: false),
              'to_rate': null,
            };
            return (201, current['order']);
          }(),
          'POST /zos/customer/orders/9/rate' => (200, order('done')),
          _ => null,
        },
      );
      final store = MemoryStore();
      await tester.pumpWidget(
        MaterialApp(
          home: ZosCustomerApp(
            client: server.client(key: 'zos.customer', store: store),
            tileProvider: OfflineTiles(),
            interval: const Duration(milliseconds: 200),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('zos-customer-choose-taxi')),
      );
      await tester.tap(find.byKey(const ValueKey('zos-customer-choose-taxi')));
      await tester.pumpAndSettle();
      expect(find.text('Taxi ride'), findsOneWidget);
      // No Gmail key yet: no Gmail button, phone sign-in only.
      expect(find.text('or with your phone number'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('zos-customer-switch')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('zos-field-customer-name')),
        'Ali',
      );
      await tester.enterText(
        find.byKey(const ValueKey('zos-field-customer-phone')),
        '0770 123 0000',
      );
      await tester.enterText(
        find.byKey(const ValueKey('zos-field-customer-password')),
        'customer-1',
      );
      await tester.tap(find.byKey(const ValueKey('zos-customer-go')));
      await tester.pumpAndSettle();
      expect(server.bodies['POST /zos/customer/signup'], {
        'phone': '0770 123 0000',
        'password': 'customer-1',
        'name': 'Ali',
      });
      // The fake answers only the cleaned number, like the server.
      expect(find.text('New account'), findsOneWidget);
      expect(find.text('Not Found'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('zos-field-customer-phone')),
        '07701230000',
      );
      await tester.tap(find.byKey(const ValueKey('zos-customer-go')));
      await tester.pumpAndSettle();
      expect(store.read('zos.customer'), 'c-token');
      expect(find.text('© OpenStreetMap contributors'), findsOneWidget);
      expect(
        find.text('Tap the map where the taxi should pick you up'),
        findsOneWidget,
      );

      await tapMap(tester, const Offset(-40, -60));
      expect(find.text('Now tap where you want to go'), findsOneWidget);
      await tapMap(tester, const Offset(60, 40));
      expect(find.byKey(const ValueKey('zos-customer-price')), findsOneWidget);
      expect(find.text('2.8 km · 3,000 IQD'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('zos-place-A')),
        'Zakho Castle gate',
      );
      await tester.ensureVisible(find.byKey(const ValueKey('zos-order-taxi')));
      await tester.tap(find.byKey(const ValueKey('zos-order-taxi')));
      // A spinner turns while a car is found, so no settling here.
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      final sent = server.bodies['POST /zos/customer/orders']!;
      expect(sent['pickup']['name'], 'Zakho Castle gate');
      expect(sent['destination']['name'], 'Destination');
      expect(sent.containsKey('price'), isFalse); // the server sets the price
      expect(find.byKey(const ValueKey('zos-trip-new')), findsOneWidget);
      expect(find.text('Finding a car for you…'), findsOneWidget);

      current = {'order': order('accepted'), 'to_rate': null};
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(find.text('Omar is coming'), findsOneWidget);
      expect(find.text('Toyota · TX 104'), findsOneWidget);

      current = {'order': null, 'to_rate': order('done')};
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(find.text('How was your trip with Omar?'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.descendant(
                of: find.byKey(const ValueKey('zos-rate-send')),
                matching: find.byType(FilledButton),
              ),
            )
            .onPressed,
        isNull,
      ); // a star first
      await tester.tap(find.byKey(const ValueKey('zos-star-4')));
      await tester.pump();
      expect(find.text('Good'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('zos-rate-comment')),
        'Kind driver',
      );
      current = {'order': null, 'to_rate': null};
      await tester.ensureVisible(find.byKey(const ValueKey('zos-rate-send')));
      await tester.tap(find.byKey(const ValueKey('zos-rate-send')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(server.bodies['POST /zos/customer/orders/9/rate'], {
        'stars': 4,
        'comment': 'Kind driver',
      });
      await tester.pumpAndSettle();
      expect(find.text('Thank you!'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('Gmail sign-in, then the phone number is asked once', (
    tester,
  ) async {
    screen(tester, const Size(420, 900), addTearDown);
    final server = FakeZos(
      (method, path, body, token) => switch ('$method $path') {
        'GET /zos/customer/config' => (
          200,
          {'google_client_id': '1-a.apps.googleusercontent.com'},
        ),
        'POST /zos/customer/google'
            when body!['credential'] == 'google-proof' =>
          (
            200,
            {
              'token': 'g-token',
              'customer': {
                'id': 'c2',
                'name': 'Rezan',
                'email': 'r@gmail.com',
                'needs_phone': true,
              },
            },
          ),
        'POST /zos/customer/phone' => (
          200,
          {
            'id': 'c2',
            'name': 'Rezan',
            'phone': body!['phone'],
            'needs_phone': false,
          },
        ),
        'GET /zos/customer/order' => (200, {'order': null, 'to_rate': null}),
        _ => null,
      },
    );
    String? clientId;
    await tester.pumpWidget(
      MaterialApp(
        home: ZosCustomerApp(
          client: server.client(),
          tileProvider: OfflineTiles(),
          googleButton: (id, language, onCredential, onFailed) {
            clientId = id;
            return TextButton(
              key: const ValueKey('fake-google'),
              onPressed: () => onCredential('google-proof'),
              child: const Text('Continue with Google'),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('zos-customer-choose-taxi')),
    );
    await tester.tap(find.byKey(const ValueKey('zos-customer-choose-taxi')));
    await tester.pumpAndSettle();
    expect(clientId, '1-a.apps.googleusercontent.com');
    expect(find.text('or with your phone number'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('fake-google')));
    await tester.pumpAndSettle();
    expect(find.text('One more step, Rezan'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('zos-field-customer-phone')),
      '123',
    );
    await tester.tap(find.byKey(const ValueKey('zos-phone-save')));
    await tester.pumpAndSettle();
    expect(find.text('Enter 7–20 digits'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('zos-field-customer-phone')),
      '07705551111',
    );
    await tester.tap(find.byKey(const ValueKey('zos-phone-save')));
    await tester.pumpAndSettle();
    expect(
      find.text('Tap the map where the taxi should pick you up'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a customer registers with Gmail and the emailed code', (
    tester,
  ) async {
    screen(tester, const Size(420, 900), addTearDown);
    final server = FakeZos(
      (method, path, body, token) => switch ('$method $path') {
        'GET /zos/customer/config' => (
          200,
          {'google_client_id': null, 'email_signup': true},
        ),
        'POST /zos/customer/email/start' => (
          202,
          {'email': 'rezan@gmail.com', 'minutes': 10, 'resend_seconds': 2},
        ),
        'POST /zos/customer/email/confirm' when body!['code'] == '123456' => (
          201,
          {
            'token': 'c-token',
            'customer': {
              'id': 'c1',
              'name': 'Rezan',
              'email': 'rezan@gmail.com',
              'phone': null,
              'needs_phone': true,
            },
          },
        ),
        'POST /zos/customer/email/confirm' => (
          400,
          {'detail': 'Wrong code; check the email and try again'},
        ),
        'POST /zos/customer/login' => (401, {'detail': 'Wrong sign-in'}),
        _ => null,
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: ZosCustomerApp(
          client: server.client(key: 'zos.customer'),
          tileProvider: OfflineTiles(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('zos-customer-choose-taxi')),
    );
    await tester.tap(find.byKey(const ValueKey('zos-customer-choose-taxi')));
    await tester.pumpAndSettle();
    // Sign in takes a phone or a Gmail.
    expect(find.text('Phone number or Gmail'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('zos-field-customer-phone')),
      'Rezan@Gmail.com',
    );
    await tester.enterText(
      find.byKey(const ValueKey('zos-field-customer-password')),
      'customer-1',
    );
    await tester.tap(find.byKey(const ValueKey('zos-customer-go')));
    await tester.pumpAndSettle();
    expect(server.bodies['POST /zos/customer/login'], {
      'email': 'rezan@gmail.com',
      'password': 'customer-1',
    });

    await tester.tap(find.byKey(const ValueKey('zos-customer-switch')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('zos-signup-way')), findsOneWidget);
    expect(find.text('Send me a code'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('zos-field-customer-name')),
      'Rezan',
    );
    await tester.enterText(
      find.byKey(const ValueKey('zos-field-customer-email')),
      'rezan@yahoo.com',
    );
    await tester.tap(find.byKey(const ValueKey('zos-customer-go')));
    await tester.pumpAndSettle();
    expect(
      find.text('Enter a Gmail address, for example name@gmail.com'),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const ValueKey('zos-field-customer-email')),
      'Rezan@gmail.com',
    );
    await tester.tap(find.byKey(const ValueKey('zos-customer-go')));
    await tester.pumpAndSettle();
    expect(server.bodies['POST /zos/customer/email/start'], {
      'name': 'Rezan',
      'email': 'rezan@gmail.com',
      'password': 'customer-1',
    });
    expect(find.text('Check your Gmail'), findsOneWidget);
    expect(find.textContaining('rezan@gmail.com'), findsOneWidget);
    expect(find.text('Send again in 2 s'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('zos-field-customer-code')),
      '000000',
    );
    await tester.tap(find.byKey(const ValueKey('zos-customer-activate')));
    await tester.pumpAndSettle();
    expect(
      find.text('Wrong code; check the email and try again'),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Send the code again'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('zos-customer-resend')));
    await tester.pumpAndSettle();
    expect(
      server.seen.where((s) => s == 'POST /zos/customer/email/start').length,
      2,
    );
    await tester.enterText(
      find.byKey(const ValueKey('zos-field-customer-code')),
      '123456',
    );
    await tester.tap(find.byKey(const ValueKey('zos-customer-activate')));
    await tester.pumpAndSettle();
    expect(server.bodies['POST /zos/customer/email/confirm'], {
      'email': 'rezan@gmail.com',
      'code': '123456',
    });
    // Then the phone number is asked once, for the driver to call.
    expect(find.textContaining('Rezan'), findsWidgets);
    expect(
      find.byKey(const ValueKey('zos-field-customer-phone')),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('a customer sees bus lines on the map and opens one', (
    tester,
  ) async {
    screen(tester, const Size(420, 900), addTearDown);
    final store = MemoryStore()..write('zos.customer', 'c-token');
    final server = FakeZos(
      (method, path, body, token) => switch ('$method $path') {
        'GET /zos/customer/config' => (200, {'google_client_id': null}),
        'GET /zos/customer/me' => (
          200,
          {'id': 'c1', 'name': 'Ali', 'phone': '0770', 'needs_phone': false},
        ),
        'GET /zos/customer/order' => (200, {'order': null, 'to_rate': null}),
        'GET /zos/customer/bus-lines' => (
          200,
          {
            'lines': [
              {
                'id': 1,
                'name': 'Line 1',
                'km': 3.2,
                'fare': 1000,
                'fare_currency': 'IQD',
                'buses': 2,
                'status': 'active',
                'stations': [
                  {'name': 'Castle', 'lat': 37.1447, 'lng': 42.6822},
                  {'name': 'Bazaar', 'lat': 37.144, 'lng': 42.6855},
                  {'name': 'University', 'lat': 37.118, 'lng': 42.672},
                ],
              },
              {
                'id': 2,
                'name': 'Line 2',
                'km': 1.0,
                'fare': 2500,
                'fare_currency': 'IQD',
                'buses': 0,
                'status': 'active',
                'stations': [
                  {'name': 'Bazaar', 'lat': 37.144, 'lng': 42.6855},
                  {'name': 'Delal', 'lat': 37.1395, 'lng': 42.688},
                ],
              },
            ],
            'live': [
              {
                'line_id': 1,
                'number': 'B-7',
                'lat': 37.1443,
                'lng': 42.684,
                'direction': 'back',
              },
            ],
          },
        ),
        _ => null,
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: ZosCustomerApp(
          client: server.client(key: 'zos.customer', store: store),
          tileProvider: OfflineTiles(),
          interval: const Duration(seconds: 30),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('zos-customer-choose-taxi')),
    );
    await tester.tap(find.byKey(const ValueKey('zos-customer-choose-taxi')));
    await tester.pumpAndSettle();
    expect(server.seen, isNot(contains('GET /zos/customer/bus-lines')));
    await tester.tap(find.byKey(const ValueKey('zos-customer-ride-options')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('zos-customer-choose-bus')),
    );
    await tester.tap(find.byKey(const ValueKey('zos-customer-choose-bus')));
    await tester.pumpAndSettle();
    expect(find.text('Line 1'), findsOneWidget);
    expect(find.text('Castle ⇄ University'), findsOneWidget);
    expect(find.text('1,000 IQD per passenger'), findsOneWidget);
    expect(find.text('2,500 IQD per passenger'), findsOneWidget);
    expect(find.text('2 buses working now'), findsOneWidget);
    expect(find.text('No bus working now'), findsOneWidget);
    // Both lines drawn: blue going and orange coming back for each.
    final drawn = [
      for (final layer in tester.widgetList<PolylineLayer>(
        find.byType(PolylineLayer),
      ))
        ...layer.polylines,
    ];
    expect(drawn, hasLength(4));
    // The moving bus, orange because it is coming back.
    expect(find.byKey(const ValueKey('zos-bus-pin-B-7')), findsOneWidget);
    expect(find.text('1 on the map now'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('zos-customer-line-1')));
    await tester.pumpAndSettle();
    expect(find.text('Bus B-7 · Coming back to Castle'), findsOneWidget);
    expect(find.text('Final destination'), findsOneWidget);
    expect(find.text('Bazaar'), findsOneWidget);
    // Back to ordering a taxi.
    await tester.tap(find.byKey(const ValueKey('zos-customer-ride-options')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('zos-customer-choose-taxi')),
    );
    await tester.tap(find.byKey(const ValueKey('zos-customer-choose-taxi')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('zos-customer-step')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a bus GPS link shares the bus position and its direction', (
    tester,
  ) async {
    screen(tester, const Size(420, 900), addTearDown);
    var direction = 'going';
    var linkWorks = true;
    final server = FakeZos(
      (method, path, body, token) => !linkWorks || token != 'bus-key'
          ? (401, {'detail': 'This bus GPS link is old'})
          : switch ('$method $path') {
              'GET /zos/bus/me' => (
                200,
                {
                  'number': 'B-7',
                  'plate': 'P7',
                  'status': 'active',
                  'direction': direction,
                  'sharing': false,
                  'line': {
                    'id': 1,
                    'name': 'Line 1',
                    'stations': [
                      {'name': 'Castle', 'lat': 37.1447, 'lng': 42.6822},
                      {'name': 'University', 'lat': 37.118, 'lng': 42.672},
                    ],
                  },
                },
              ),
              'POST /zos/bus/location' => () {
                direction = '${body!['direction']}';
                return (200, {'ok': true});
              }(),
              'POST /zos/bus/stop' => (200, {'ok': true}),
              _ => null,
            },
    );
    final gps = StreamController<ZosFix>.broadcast();
    final store = MemoryStore();
    await tester.pumpWidget(
      MaterialApp(
        home: ZosBusApp(
          client: server.client(key: 'zos.bus', store: store),
          linkKey: 'bus-key',
          tileProvider: OfflineTiles(),
          gps: () => gps.stream,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(store.read('zos.bus'), 'bus-key');
    expect(find.text('Bus B-7'), findsOneWidget);
    expect(find.text('Going to University'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('zos-bus-start')));
    await tester.pump();
    gps.add(const ZosFix(37.13, 42.68, heading: 90));
    await tester.pumpAndSettle();
    expect(server.seen, contains('POST /zos/bus/location'));
    expect(direction, 'going');
    expect(find.text('Sharing your location with KSS'), findsOneWidget);
    expect(find.byKey(const ValueKey('zos-bus-pin-B-7')), findsOneWidget);
    // Turning back is sent at once, so the bus turns orange.
    await tester.tap(find.byKey(const ValueKey('zos-bus-back')));
    await tester.pumpAndSettle();
    expect(direction, 'back');
    await tester.tap(find.byKey(const ValueKey('zos-bus-stop-sharing')));
    await tester.pumpAndSettle();
    expect(server.seen, contains('POST /zos/bus/stop'));
    expect(find.byKey(const ValueKey('zos-bus-start')), findsOneWidget);
    // A new link from the office stops this phone.
    linkWorks = false;
    await tester.tap(find.byKey(const ValueKey('zos-bus-start')));
    await tester.pump();
    gps.add(const ZosFix(37.131, 42.681));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'This bus GPS link no longer works. Ask the office for a new one.',
      ),
      findsOneWidget,
    );
    expect(store.read('zos.bus'), isNull);
    await gps.close();
  });

  testWidgets('the bus page without a link says to open it, in Arabic', (
    tester,
  ) async {
    screen(tester, const Size(420, 900), addTearDown);
    final server = FakeZos((method, path, body, token) => null);
    await tester.pumpWidget(
      MaterialApp(
        home: ZosBusApp(
          client: server.client(key: 'zos.bus'),
          language: ZosLanguage.arabic,
          tileProvider: OfflineTiles(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('افتح رابط GPS الحافلة الذي أرسله لك المكتب.'),
      findsOneWidget,
    );
    expect(server.seen, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a driver signs in, works, shares GPS and finishes a trip', (
    tester,
  ) async {
    screen(tester, const Size(420, 900), addTearDown);
    var onDuty = false;
    var mustChange = true;
    Map<String, Object?>? offer;
    Map<String, Object?> me() => {
      'id': 'd1',
      'name': 'Omar',
      'on_duty': onDuty,
      'must_change_password': mustChange,
      'permissions': ['customer_phone'],
      'rating': 4.5,
      'ratings': 2,
    };
    final server = FakeZos(
      (method, path, body, token) => switch ('$method $path') {
        'POST /zos/driver/login' => (200, {'token': 'd-token', 'driver': me()}),
        'POST /zos/driver/password' => () {
          mustChange = false;
          return (200, {'ok': true});
        }(),
        'GET /zos/driver/me' => (200, me()),
        'POST /zos/driver/duty' => () {
          onDuty = body!['on_duty'] == true;
          return (200, me());
        }(),
        'POST /zos/driver/location' => (200, {'ok': true}),
        'POST /zos/driver/location/stop' => (200, {'ok': true}),
        'GET /zos/driver/order' => (200, {'order': offer}),
        'POST /zos/driver/orders/9/accept' => () {
          offer = {
            ...order('accepted', withDriver: false),
            'km_to_pickup': 0.4,
          };
          return (200, offer);
        }(),
        _ => null,
      },
    );
    final gps = StreamController<ZosFix>.broadcast();
    await tester.pumpWidget(
      MaterialApp(
        home: ZosDriverApp(
          client: server.client(),
          tileProvider: OfflineTiles(),
          gps: () => gps.stream,
          interval: const Duration(milliseconds: 200),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('KSS driver'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('zos-field-driver-phone')),
      '07501110001',
    );
    await tester.enterText(
      find.byKey(const ValueKey('zos-field-driver-password')),
      'first-pass-1',
    );
    await tester.tap(find.byKey(const ValueKey('zos-driver-sign-in')));
    await tester.pumpAndSettle();
    expect(find.text('Choose your own password'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('zos-field-new-password')),
      'new-pass-22',
    );
    await tester.enterText(
      find.byKey(const ValueKey('zos-field-again-password')),
      'new-pass-22',
    );
    await tester.tap(find.byKey(const ValueKey('zos-driver-new-password')));
    await tester.pumpAndSettle();
    expect(find.text('Not working'), findsOneWidget);
    expect(find.text('4.5 (2)'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('zos-duty')));
    await tester.pumpAndSettle();
    expect(onDuty, isTrue);
    expect(find.text('Waiting for your location…'), findsOneWidget);
    gps.add(const ZosFix(37.1436, 42.6820, heading: 90, speed: 8));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(server.bodies['POST /zos/driver/location'], {
      'lat': 37.1436,
      'lng': 42.682,
      'heading': 90,
      'speed': 8,
    });
    expect(find.text('Sharing your location with KSS'), findsOneWidget);

    // The driver turns GPS off, then on again.
    await tester.tap(find.byKey(const ValueKey('zos-gps-switch')));
    await tester.pumpAndSettle();
    expect(server.seen, contains('POST /zos/driver/location/stop'));
    expect(
      find.text(
        'Location is off. Your car is hidden from the map and gets no orders.',
      ),
      findsOneWidget,
    );
    expect(onDuty, isTrue); // still working
    await tester.tap(find.byKey(const ValueKey('zos-gps-switch')));
    await tester.pumpAndSettle();
    expect(find.text('Waiting for your location…'), findsOneWidget);
    gps.add(const ZosFix(37.1436, 42.6820, heading: 90, speed: 8));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('Sharing your location with KSS'), findsOneWidget);

    offer = {...order('sent', withDriver: false), 'km_to_pickup': 0.4};
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.text('New order for you'), findsOneWidget);
    expect(
      find.text('07701230000'),
      findsOneWidget,
    ); // allowed to see the phone
    expect(
      find.byKey(const ValueKey('zos-driver-step-refuse')),
      findsNothing,
    ); // not allowed to refuse
    await tester.tap(find.byKey(const ValueKey('zos-driver-step-accept')));
    await tester.pumpAndSettle();
    expect(find.text('Go to the customer'), findsOneWidget);
    expect(find.text('0.4 km to the customer'), findsOneWidget);
    await gps.close();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a new driver asks for an account and waits for the manager', (
    tester,
  ) async {
    screen(tester, const Size(420, 900), addTearDown);
    final server = FakeZos(
      (method, path, body, token) => switch ('$method $path') {
        'POST /zos/driver/signup' => (201, {'status': 'pending'}),
        _ => null,
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: ZosDriverApp(
          client: server.client(),
          language: ZosLanguage.arabic,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('zos-driver-sign-up')));
    await tester.pumpAndSettle();
    for (final (field, value) in [
      ('signup-name', 'Hassan'),
      ('signup-phone', '07501112222'),
      ('signup-car', 'Kia'),
      ('signup-plate', 'TX 151'),
      ('signup-password', 'driver-pass'),
    ]) {
      await tester.enterText(find.byKey(ValueKey('zos-field-$field')), value);
    }
    await tester.ensureVisible(find.byKey(const ValueKey('zos-driver-ask')));
    await tester.tap(find.byKey(const ValueKey('zos-driver-ask')));
    await tester.pumpAndSettle();
    expect(find.text('شكراً. سيتحقق المكتب من حسابك.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a driver asks with Gmail, types the code, then signs in with it',
    (tester) async {
      screen(tester, const Size(420, 900), addTearDown);
      final server = FakeZos(
        (method, path, body, token) => switch ('$method $path') {
          'GET /zos/driver/config' => (200, {'email_signup': true}),
          'POST /zos/driver/email/start' => (
            202,
            {'email': 'karim@gmail.com', 'resend_seconds': 60},
          ),
          'POST /zos/driver/email/confirm' when body!['code'] == '654321' => (
            201,
            {'status': 'pending'},
          ),
          'POST /zos/driver/login' => (
            403,
            {'detail': 'The manager has not accepted your account yet'},
          ),
          _ => null,
        },
      );
      await tester.pumpWidget(
        MaterialApp(home: ZosDriverApp(client: server.client())),
      );
      await tester.pumpAndSettle();
      expect(find.text('Phone number or Gmail'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('zos-driver-sign-up')));
      await tester.pumpAndSettle();
      for (final (field, value) in [
        ('signup-name', 'Karim'),
        ('signup-phone', '07502223344'),
        ('signup-email', 'Karim@gmail.com'),
        ('signup-car', 'Kia'),
        ('signup-plate', 'TX 9'),
        ('signup-password', 'driver-pass'),
      ]) {
        await tester.enterText(find.byKey(ValueKey('zos-field-$field')), value);
      }
      await tester.ensureVisible(find.byKey(const ValueKey('zos-driver-ask')));
      await tester.tap(find.byKey(const ValueKey('zos-driver-ask')));
      await tester.pumpAndSettle();
      expect(server.bodies['POST /zos/driver/email/start'], {
        'name': 'Karim',
        'email': 'karim@gmail.com',
        'phone': '07502223344',
        'car': 'Kia',
        'plate': 'TX 9',
        'password': 'driver-pass',
      });
      expect(server.seen, isNot(contains('POST /zos/driver/signup')));
      expect(find.text('Check your Gmail'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('zos-field-zos-driver-code')),
        '654321',
      );
      await tester.tap(find.byKey(const ValueKey('zos-driver-activate')));
      await tester.pumpAndSettle();
      expect(
        find.text('Thank you. The office will check your account.'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('zos-driver-to-sign-in')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('zos-field-driver-phone')),
        'karim@gmail.com',
      );
      await tester.enterText(
        find.byKey(const ValueKey('zos-field-driver-password')),
        'driver-pass',
      );
      await tester.tap(find.byKey(const ValueKey('zos-driver-sign-in')));
      await tester.pumpAndSettle();
      expect(server.bodies['POST /zos/driver/login'], {
        'email': 'karim@gmail.com',
        'password': 'driver-pass',
      });
      expect(
        find.text('The manager has not accepted your account yet'),
        findsOneWidget,
      );
    },
  );
}
