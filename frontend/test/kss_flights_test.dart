import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:airlink_isp_os/app_language.dart';
import 'package:airlink_isp_os/kss_flight_search.dart';
import 'package:airlink_isp_os/kss_service_admin.dart';
import 'package:airlink_isp_os/kss_flight_connection.dart';

import 'package:airlink_isp_os/app_workspace.dart';
import 'package:airlink_isp_os/kss_flights.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zos/zos.dart';

const app = WorkspaceAppDefinition(
  id: 'flights',
  name: 'Flight Tickets',
  description: 'Flights & ticket bookings',
  path: '/KSS/customer?app=flights',
  icon: Icons.flight,
  colors: [Colors.blue, Colors.indigo],
);

const png =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';

Map<String, dynamic> flightFixture({
  String id = 'outbound',
  bool back = false,
}) => {
  'id': id,
  'version': 3,
  'airline': 'Test Airlines',
  'flight_number': back ? 'QA102' : 'QA101',
  'origin': back ? 'Istanbul (IST)' : 'Erbil (EBL)',
  'destination': back ? 'Erbil (EBL)' : 'Istanbul (IST)',
  'departure_at': '2027-02-${back ? '09' : '01'}T08:00:00+03:00',
  'arrival_at': '2027-02-${back ? '09' : '01'}T10:50:00+03:00',
  'price_iqd': 250000,
  'cabin': 'economy',
  'stops': 0,
  'flight_status': 'scheduled',
  'baggage': '20 kg',
  'fare_rules': 'Confirm with the office',
  'source': 'Owner schedule',
};

Map<String, dynamic> googleFixture({
  String id = 'outbound',
  bool back = false,
}) => {
  ...flightFixture(id: id, back: back),
  'source_kind': 'google-flights',
  'source': 'Google Flights via SerpApi',
  'fare_amount': back ? 450 : 300,
  'fare_currency': 'USD',
  'fare_scope': 'round_trip',
  'offer_token': 'test-offer-$id',
  'departure_at': '2027-02-${back ? '09' : '01'}T09:00:00',
  'arrival_at': '2027-02-${back ? '09' : '01'}T12:00:00',
  'duration_minutes': 180,
  'retrieved_at': '2026-12-31T09:00:00Z',
  'segments': [],
  'extensions': ['Check fare conditions with the manager'],
};

class FakeServer {
  FakeServer({this.google = false});
  final bool google;
  final calls = <String>[];
  final bodies = <String, Object?>{};
  String status = 'priced';

  Map<String, dynamic> order() => {
    'id': 'o1',
    'status': status,
    'trip': {
      'origin': 'Erbil (EBL)',
      'destination': 'Istanbul (IST)',
      'departure_date': '2027-02-01',
    },
    'flight': {
      'airline': 'Turkish Airlines',
      'flight_number': 'TK 1191',
      'departs': '08:00 → 10:50',
    },
    'amount': '290000',
    'price_valid_until': '2027-01-20T12:00:00+00:00',
    'passenger_names': ['Ali Hassan'],
    'booking_reference': status == 'ticketed' ? 'RZPVXX' : null,
    'checkout': status == 'pending' ? {'qr_data': png, 'code': 'ABC'} : null,
    'deadline': status == 'pending' ? '2099-01-01T00:00:00+00:00' : null,
  };

  http.Client client() => MockClient((request) async {
    final key = '${request.method} ${request.url.path}';
    calls.add(key);
    if (request.body.isNotEmpty) bodies[key] = jsonDecode(request.body);
    if (key == 'POST /api/zos/kss/flights/orders/o1/pay') status = 'pending';
    Object? data = switch (key) {
      'GET /api/zos/kss/flights/config' => {'open': true},
      'POST /api/zos/kss/flights/search' =>
        google
            ? {
                'source': 'google-flights',
                'outbound': (bodies[key] as Map)['outbound_token'] == null
                    ? [googleFixture()]
                    : [],
                'inbound': (bodies[key] as Map)['outbound_token'] != null
                    ? [googleFixture(id: 'return', back: true)]
                    : [],
              }
            : {
                'outbound': [flightFixture()],
                'inbound': [flightFixture(id: 'return', back: true)],
              },
      'POST /api/zos/customer/login' => {'token': 't1'},
      'POST /api/zos/kss/flights/orders' => {...order(), 'status': 'requested'},
      'GET /api/zos/kss/flights/orders/mine' => {
        'orders': [order()],
      },
      'POST /api/zos/kss/flights/orders/o1/pay' ||
      'GET /api/zos/kss/flights/orders/o1' => order(),
      _ => null,
    };
    if (data == null) return http.Response('{"detail":"not found"}', 404);
    return http.Response(
      jsonEncode(data),
      200,
      headers: {'content-type': 'application/json'},
    );
  });
}

Future<FakeServer> openPage(
  WidgetTester tester, {
  bool signedIn = false,
  bool google = false,
}) async {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final server = FakeServer(google: google);
  final store = MemoryStore();
  if (signedIn) store.write('zos.customer', 'saved');
  final client = ZosClient(
    storageKey: 'zos.customer',
    client: server.client(),
    store: store,
  );
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: KssFlightsPage(app: app, client: client),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return server;
}

void main() {
  test('IQD reads simply', () {
    expect(iqd(1387500), '1,387,500 IQD');
  });

  test('published flight times retain their airport UTC offset', () {
    expect(
      flightTime('2027-02-01T00:30:00+03:00'),
      '2027-02-01 · 00:30 UTC+03:00',
    );
    expect(flightTime(null), '—');
  });

  testWidgets('request a trip, sign in and send the order inside KSS', (
    tester,
  ) async {
    final server = await openPage(tester);
    await tester.tap(find.byKey(const ValueKey('kss-flights-order')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('kss-flights-problem')), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('kss-flights-from')),
      'erb',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Erbil (EBL)').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('kss-flights-to')),
      'Istanbul (IST)',
    );
    await tester.tap(find.byKey(const ValueKey('kss-flights-leave')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('kss-flights-order')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('kss-flights-phone')),
      '0770 123 0000',
    );
    await tester.enterText(
      find.byKey(const ValueKey('kss-flights-password')),
      'customer-1',
    );
    await tester.tap(find.byKey(const ValueKey('kss-flights-sign-in')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('kss-flights-airline')),
      'Turkish Airlines',
    );
    await tester.enterText(
      find.byKey(const ValueKey('kss-flights-departs')),
      '08:00 → 10:50',
    );
    await tester.enterText(
      find.byKey(const ValueKey('kss-pax-0-given')),
      'علی',
    );
    await tester.enterText(
      find.byKey(const ValueKey('kss-pax-0-family')),
      'Hassan',
    );
    await tester.tap(find.byKey(const ValueKey('kss-flights-send')));
    await tester.pumpAndSettle();
    expect(
      find.text('Write names in English letters, as in the passport.'),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const ValueKey('kss-pax-0-given')),
      'Ali',
    );
    await tester.tap(find.byKey(const ValueKey('kss-flights-send')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('kss-flights-order-problem')),
      findsOneWidget,
    );
    await tester.ensureVisible(find.byKey(const ValueKey('kss-pax-0-born')));
    await tester.tap(find.byKey(const ValueKey('kss-pax-0-born')));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '05/04/1990');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('kss-flights-send')));
    await tester.pumpAndSettle();

    final sent = server.bodies['POST /api/zos/kss/flights/orders'] as Map;
    expect((sent['trip'] as Map)['origin'], 'Erbil (EBL)');
    expect((sent['trip'] as Map)['destination'], 'Istanbul (IST)');
    expect((sent['flight'] as Map)['airline'], 'Turkish Airlines');
    expect((sent['passengers'] as List).single, {
      'type': 'adult',
      'title': 'mr',
      'given_name': 'Ali',
      'family_name': 'Hassan',
      'born_on': '1990-05-04',
    });
    expect(find.byKey(const ValueKey('kss-flights-sent')), findsOneWidget);
  });

  testWidgets('a priced order is paid with FIB and shows the ticket', (
    tester,
  ) async {
    final server = await openPage(tester, signedIn: true);
    await tester.tap(find.text('My tickets'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('kss-flights-price')), findsOneWidget);
    expect(find.text('290,000 IQD'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('kss-flights-pay')));
    await tester.pumpAndSettle();
    expect(server.calls, contains('POST /api/zos/kss/flights/orders/o1/pay'));
    expect(find.byKey(const ValueKey('fib-payment-panel')), findsOneWidget);

    server.status = 'ticketed';
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('kss-flight-status-ticketed')),
      findsOneWidget,
    );
    expect(find.textContaining('RZPVXX'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('closed flights say so', (tester) async {
    final client = ZosClient(
      storageKey: 'zos.customer',
      store: MemoryStore(),
      client: MockClient(
        (_) async => http.Response(jsonEncode({'open': false}), 200),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KssFlightsPage(app: app, client: client),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('kss-flights-closed')), findsOneWidget);
    await tester.tap(find.text('My tickets'));
    await tester.pumpAndSettle();
    expect(find.text('Sign in'), findsWidgets);
  });

  testWidgets('owner saves the profit and prices an order', (tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final bodies = <String, Object?>{};
    final client = ZosClient(
      storageKey: 'zos.office',
      store: MemoryStore(),
      client: MockClient((request) async {
        final key = '${request.method} ${request.url.path}';
        if (request.body.isNotEmpty) bodies[key] = jsonDecode(request.body);
        final settings = {
          'markup_percent': '5',
          'fee_iqd': 1000,
          'enabled': true,
          'version': 3,
          'fib_ready': true,
        };
        final data = switch (key) {
          'GET /api/zos/kss/flights/settings' ||
          'PUT /api/zos/kss/flights/settings' => settings,
          'GET /api/zos/kss/flights/orders' => {
            'orders': [
              {
                'id': 'o1',
                'status': 'requested',
                'trip': {
                  'origin': 'Erbil (EBL)',
                  'destination': 'Istanbul (IST)',
                  'departure_date': '2027-02-01',
                  'cabin': 'economy',
                  'adults': 1,
                  'children': 0,
                  'infants': 0,
                },
                'flight': {
                  'airline': 'Turkish Airlines',
                  'departs': '08:00 → 10:50',
                },
                'contact': {'name': 'Ali', 'phone': '07701230000'},
                'passengers': [
                  {
                    'type': 'adult',
                    'title': 'mr',
                    'given_name': 'Ali',
                    'family_name': 'Hassan',
                    'born_on': '1990-05-04',
                  },
                ],
              },
            ],
          },
          'POST /api/zos/kss/flights/orders/o1/price' => {'id': 'o1'},
          _ => null,
        };
        if (data == null) return http.Response('{"detail":"no"}', 404);
        return http.Response(
          jsonEncode(data),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: KssFlightsAdmin(client: client)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('kss-flights-markup')),
      '7',
    );
    await tester.tap(find.byKey(const ValueKey('kss-flights-save')));
    await tester.pumpAndSettle();
    expect(bodies['PUT /api/zos/kss/flights/settings'], {
      'markup_percent': '7',
      'fee_iqd': 1000,
      'enabled': true,
      'version': 3,
    });

    await tester.tap(find.textContaining('Erbil (EBL) → Istanbul (IST)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Ali Hassan'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('kss-flights-set-price')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('kss-flights-ask-0')),
      '275100',
    );
    await tester.pump();
    // 275,100 + 5% + 1,000 → 290,000 (rounded up to 250).
    expect(find.text('Customer pays: 290,000 IQD'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('kss-flights-ask-ok')));
    await tester.pumpAndSettle();
    expect(bodies['POST /api/zos/kss/flights/orders/o1/price'], {
      'cost_iqd': 275100,
      'valid_hours': 12,
      'note': '',
    });
  });
  for (final google in [false, true]) {
    testWidgets('select a flight and send its reference; Google: $google', (
      tester,
    ) async {
      final server = await openPage(tester, signedIn: true, google: google);
      await tester.enterText(
        find.byKey(const ValueKey('kss-flights-from')),
        'Erbil (EBL)',
      );
      await tester.enterText(
        find.byKey(const ValueKey('kss-flights-to')),
        'Istanbul (IST)',
      );
      await tester.tap(find.byKey(const ValueKey('kss-flights-leave')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('kss-flights-search')));
      await tester.pumpAndSettle();
      expect(server.calls, contains('POST /api/zos/kss/flights/search'));
      expect(
        (server.bodies['POST /api/zos/kss/flights/search'] as Map)['source'],
        'google',
      );
      await tester.tap(find.byKey(const ValueKey('select-flight-outbound')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('kss-flights-continue')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('kss-flights-airline')), findsNothing);
      expect(find.textContaining('Test Airlines'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('kss-pax-0-given')),
        'Ali',
      );
      await tester.enterText(
        find.byKey(const ValueKey('kss-pax-0-family')),
        'Hassan',
      );
      await tester.tap(find.byKey(const ValueKey('kss-pax-0-born')));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '05/04/1990');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('kss-flights-send')));
      await tester.pumpAndSettle();
      final sent = server.bodies['POST /api/zos/kss/flights/orders'] as Map;
      if (google) {
        expect(sent['google_selection'], {'outbound': 'test-offer-outbound'});
        expect(sent['selection'], isNull);
      } else {
        expect(sent['selection'], {
          'outbound': {'id': 'outbound', 'version': 3},
        });
      }
      expect(sent['app_id'], 'flights');
      expect(find.byKey(const ValueKey('kss-flights-sent')), findsOneWidget);
    });
  }
  testWidgets('round trip requires both legs and details stay internal', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final server = FakeServer();
    List<Map<String, dynamic>?>? chosen;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: KssFlightSearch(
              client: ZosClient(
                storageKey: 'test',
                client: server.client(),
                store: MemoryStore(),
              ),
              appId: 'flights',
              trip: {
                'origin': 'Erbil (EBL)',
                'destination': 'Istanbul (IST)',
                'departure_date': '2027-02-01',
                'return_date': '2027-02-09',
              },
              onBack: () {},
              onRequest: () {},
              onSelected: (a, b) => chosen = [a, b],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final next = find.byKey(const ValueKey('kss-flights-continue'));
    expect(tester.widget<FilledButton>(next).onPressed, isNull);
    await tester.tap(find.byKey(const ValueKey('select-flight-outbound')));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(next).onPressed, isNull);
    await tester.tap(find.byKey(const ValueKey('select-flight-return')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Flight details').first);
    await tester.pumpAndSettle();
    expect(find.text('Baggage: 20 kg'), findsOneWidget);
    await tester.tap(next);
    expect(chosen!.map((f) => f!['id']), ['outbound', 'return']);
  });

  testWidgets('empty results allow an office request and errors can retry', (
    tester,
  ) async {
    var retry = false;
    var requested = false;
    var calls = 0;
    final client = ZosClient(
      storageKey: 'test',
      store: MemoryStore(),
      client: MockClient((request) async {
        calls++;
        return retry
            ? http.Response('{"outbound":[],"inbound":[]}', 200)
            : http.Response(
                '{"detail":"Service temporarily unavailable"}',
                503,
              );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: KssFlightSearch(
              client: client,
              appId: 'flights',
              trip: {
                'origin': 'Erbil',
                'destination': 'Istanbul',
                'departure_date': '2027-02-01',
              },
              onBack: () {},
              onRequest: () => requested = true,
              onSelected: (a, b) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Try again'), findsOneWidget);
    retry = true;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(
      find.text('No published flights match this search.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Ask the office to find a flight'));
    expect(requested, isTrue);
  });

  for (final width in [320.0, 390.0, 1280.0]) {
    for (final language in AppLanguage.values) {
      testWidgets('flight search and details fit $width in ${language.code}', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        appLanguage.value = language;
        addTearDown(() => appLanguage.value = AppLanguage.english);
        final boundary = GlobalKey();
        const output = String.fromEnvironment('FLIGHT_SCREENSHOTS');
        const fontPath = String.fromEnvironment('FLIGHT_TEST_FONT');
        if (output.isNotEmpty && fontPath.isNotEmpty) {
          final data = File(fontPath).readAsBytesSync();
          final font = FontLoader('Roboto')
            ..addFont(Future.value(ByteData.sublistView(data)));
          await font.load();
          final fallback = FontLoader('Ahem')
            ..addFont(Future.value(ByteData.sublistView(data)));
          await fallback.load();
          final icons = FontLoader('MaterialIcons')
            ..addFont(
              Future.value(
                ByteData.sublistView(
                  File(
                    '${File(fontPath).parent.path}/MaterialIcons-Regular.otf',
                  ).readAsBytesSync(),
                ),
              ),
            );
          await icons.load();
        }
        final client = ZosClient(
          storageKey: 'test',
          client: FakeServer(google: true).client(),
          store: MemoryStore(),
        );
        Widget shell(Widget child) => MaterialApp(
          theme: ThemeData(
            useMaterial3: true,
            colorSchemeSeed: const Color(0xff1769e0),
            fontFamily: 'Roboto',
          ),
          home: Directionality(
            textDirection: language.rtl ? TextDirection.rtl : TextDirection.ltr,
            child: Scaffold(
              body: RepaintBoundary(
                key: boundary,
                child: ColoredBox(color: const Color(0xfff8faff), child: child),
              ),
            ),
          ),
        );
        await tester.pumpWidget(
          shell(KssFlightsPage(app: app, client: client)),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(
          shell(
            SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: KssFlightSearch(
                client: client,
                appId: 'flights',
                trip: {
                  'origin': 'Erbil (EBL)',
                  'destination': 'Istanbul (IST)',
                  'departure_date': '2027-02-01',
                },
                onBack: () {},
                onRequest: () {},
                onSelected: (a, b) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        if (output.isNotEmpty && language == AppLanguage.english) {
          await tester.runAsync(() async {
            final image =
                await (boundary.currentContext!.findRenderObject()
                        as RenderRepaintBoundary)
                    .toImage();
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            await Directory(output).create(recursive: true);
            await File(
              '$output/flights-${width.toInt()}.png',
            ).writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }
      });
    }
  }
  testWidgets('owner edits and saves the complete published flight', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 3600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Map<String, dynamic>? saved;
    final client = ZosClient(
      storageKey: 'office',
      store: MemoryStore(),
      client: MockClient((request) async {
        if (request.method == 'PUT') {
          saved = Map<String, dynamic>.from(jsonDecode(request.body) as Map);
        }
        return http.Response('{}', 200);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    body: KssResourceEditor(
                      client: client,
                      appId: 'flights',
                      kind: 'airport',
                      initial: {
                        ...flightFixture(),
                        'kind': 'flight',
                        'active': true,
                        'title': {
                          for (final code in ['en', 'ku', 'ckb', 'ar'])
                            code: 'Erbil to Istanbul',
                        },
                      },
                    ),
                  ),
                ),
              ),
              child: const Text('Edit schedule'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Edit schedule'));
    await tester.pumpAndSettle();
    Finder field(String label) => find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == label,
    );
    await tester.enterText(field('Airline'), 'Updated airline');
    await tester.enterText(field('Baggage'), '30 kg');
    await tester.enterText(
      field('Fare rules'),
      'Changes require office confirmation',
    );
    await tester.enterText(field('Stops'), '1');
    await tester.ensureVisible(find.text('Save').last);
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();
    expect(saved?['airline'], 'Updated airline');
    expect(saved?['baggage'], '30 kg');
    expect(saved?['stops'], 1);
    expect(saved?['cabin'], 'economy');
    expect(saved?['price_iqd'], 250000);
    expect(saved?['departure_at'], '2027-02-01T08:00:00+03:00');
    expect(saved?['version'], 3);
  });
  testWidgets('Google return options load after selecting the outbound', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final server = FakeServer(google: true);
    List<Map<String, dynamic>?>? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: KssFlightSearch(
              client: ZosClient(
                storageKey: 'test',
                store: MemoryStore(),
                client: server.client(),
              ),
              appId: 'flights',
              trip: {
                'origin': 'Erbil (EBL)',
                'destination': 'Istanbul (IST)',
                'departure_date': '2027-02-01',
                'return_date': '2027-02-09',
              },
              onBack: () {},
              onRequest: () {},
              onSelected: (a, b) => selected = [a, b],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Select an outbound flight to see matching return flights.'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('select-flight-return')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('select-flight-outbound')));
    await tester.pumpAndSettle();
    expect(
      (server.bodies['POST /api/zos/kss/flights/search']
          as Map)['outbound_token'],
      'test-offer-outbound',
    );
    await tester.tap(find.byKey(const ValueKey('select-flight-return')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('kss-flights-continue')));
    expect(selected!.last!['offer_token'], 'test-offer-return');
  });

  testWidgets(
    'connection saves privately and manager panel omits connection controls',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Map<String, dynamic>? sent;
      final client = ZosClient(
        storageKey: 'test',
        store: MemoryStore(),
        client: MockClient((request) async {
          if (request.method == 'PUT') {
            sent = Map<String, dynamic>.from(jsonDecode(request.body) as Map);
          }
          final data = request.url.path.endsWith('/settings')
              ? {
                  'markup_percent': '5',
                  'fee_iqd': 0,
                  'can_configure': false,
                  'fib_ready': true,
                }
              : request.url.path.endsWith('/orders')
              ? {'orders': []}
              : {
                  'enabled': request.method == 'PUT',
                  'key_saved': request.method == 'PUT',
                  'daily_limit': 50,
                  'searches_today': 0,
                  'version': request.method == 'PUT' ? 1 : 0,
                };
          return http.Response(jsonEncode(data), 200);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: KssFlightConnection(client: client),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final key = find.byKey(const ValueKey('google-flights-key'));
      expect(tester.widget<TextField>(key).obscureText, isTrue);
      await tester.enterText(key, 'test-key-only-never-a-real-provider-key');
      await tester.tap(find.byKey(const ValueKey('google-flights-save')));
      await tester.pumpAndSettle();
      expect(sent?['api_key'], 'test-key-only-never-a-real-provider-key');
      expect(tester.widget<TextField>(key).controller!.text, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: KssFlightsAdmin(
                client: client,
                managerMode: true,
                appId: 'flights',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('google-flights-key')), findsNothing);
      expect(find.byKey(const ValueKey('kss-flights-save')), findsNothing);
      expect(find.text('No flight orders yet.'), findsOneWidget);
    },
  );
}
