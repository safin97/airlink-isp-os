import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zos/zos.dart';
import 'package:zos/src/strings.dart' show zosText, zosWords;
import 'package:zos/src/taxiu.dart';
import 'helpers.dart';

const homePoint = {'name': 'Home', 'lat': 37.14, 'lng': 42.68};
const parkPoint = {'name': 'Riverside park', 'lat': 37.15, 'lng': 42.69};

class TaxiuServer {
  Map<String, Object?>? active;
  Map<String, dynamic>? booking, lastQuote;
  bool failQuote = false;
  Map<String, Object?> quote(String preference, String category) => {
    'km': preference == 'shortest' ? 3.0 : 4.0,
    'price': category == 'comfort'
        ? 4200
        : category == 'van'
        ? 5100
        : 3000,
    'currency': 'IQD',
    'route': {
      'preference': preference,
      'path': [
        [37.14, 42.68],
        [37.145, 42.685],
        [37.15, 42.69],
      ],
      'distance_m': preference == 'shortest' ? 3000 : 4000,
      'duration_s': preference == 'shortest' ? 720 : 480,
    },
  };
  late final server = FakeZos((method, path, body, token) {
    switch (path) {
      case '/zos/maps/search':
        return (
          200,
          {
            'places': [
              {...homePoint, 'address': 'Zakho'},
              {...parkPoint, 'address': 'Zakho'},
            ],
          },
        );
      case '/zos/customer/config':
        return (200, {'google_client_id': null});
      case '/zos/customer/me':
        return (200, {'id': 'c1', 'name': 'Customer', 'phone': '07501234567'});
      case '/zos/customer/order':
        return (200, {'order': active, 'to_rate': null});
      case '/zos/customer/cars':
        return (200, {'cars': []});
      case '/zos/customer/history':
        return (
          200,
          {
            'orders': [
              {'pickup': homePoint, 'destination': parkPoint},
            ],
          },
        );
      case '/zos/customer/quote':
        lastQuote = body;
        if (failQuote) return (502, {'detail': 'Route unavailable'});
        return (
          200,
          {
            ...quote('fastest', '${body!['category']}'),
            'route_options': [
              quote('fastest', '${body['category']}'),
              quote('shortest', '${body['category']}'),
            ],
          },
        );
      case '/zos/customer/orders':
        booking = body;
        active = {
          'id': 5,
          'status': 'new',
          'pickup': body!['pickup'],
          'destination': body['destination'],
          ...quote('${body['route_preference']}', '${body['category']}'),
        };
        return (201, active);
      default:
        return null;
    }
  });
  late final client = server.client(
    key: 'zos.customer',
    store: MemoryStore()..write('zos.customer', 'test-session'),
  );
}

Future<void> click(WidgetTester tester, Key key) async {
  final target = find.byKey(key);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> location(WidgetTester tester, String field, String name) async {
  await click(tester, ValueKey('taxiu-$field'));
  await tester.enterText(
    find.byKey(const ValueKey('taxiu-place-search')),
    name,
  );
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(ListTile, name));
  await tester.pumpAndSettle();
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pumpAndSettle();
}

Future<void> open(
  WidgetTester tester,
  TaxiuServer server,
  ZosLanguage language,
) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: taxiuTheme(Brightness.light),
      home: RepaintBoundary(
        key: const ValueKey('taxiu-snapshot'),
        child: Scaffold(
          appBar: AppBar(title: const Text('Taxiu')),
          body: ZosCustomerApp(
            client: server.client,
            language: language,
            initialRide: CustomerRide.taxi,
            lockRide: true,
            taxiu: true,
            tileProvider: OfflineTiles(),
            interval: const Duration(hours: 1),
          ),
          bottomNavigationBar: NavigationBar(
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.local_taxi),
                label: 'Ride',
              ),
              NavigationDestination(
                icon: Icon(Icons.history),
                label: 'Activity',
              ),
              NavigationDestination(
                icon: Icon(Icons.person_outline),
                label: 'Account',
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> snapshot(WidgetTester tester, String name) async {
  const directory = String.fromEnvironment('TAXIU_SCREENSHOTS');
  if (directory.isEmpty) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('taxiu-snapshot')),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    await Directory(directory).create(recursive: true);
    await File('$directory/$name.png').writeAsBytes(data!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  setUp(() => zosAppearance.useStore(MemoryStore()));
  tearDown(() => zosAppearance.useStore(MemoryStore()));
  setUpAll(() async {
    const fontPath = String.fromEnvironment('TAXIU_TEST_FONT');
    if (fontPath.isNotEmpty) {
      final loader = FontLoader('Roboto')
        ..addFont(
          File(
            fontPath,
          ).readAsBytes().then((bytes) => ByteData.sublistView(bytes)),
        );
      await loader.load();
      await (FontLoader('Ahem')..addFont(
            File(
              fontPath,
            ).readAsBytes().then((bytes) => ByteData.sublistView(bytes)),
          ))
          .load();
      final iconFont =
          '${File(fontPath).parent.path}/MaterialIcons-Regular.otf';
      await (FontLoader('MaterialIcons')..addFont(
            File(
              iconFont,
            ).readAsBytes().then((bytes) => ByteData.sublistView(bytes)),
          ))
          .load();
    }
  });
  test('Taxiu labels are translated in all supported languages', () {
    for (final key in zosWords.keys.where((k) => k.startsWith('taxiu'))) {
      for (final language in ZosLanguage.values.where(
        (l) => l != ZosLanguage.english,
      )) {
        expect(
          zosText(language, key),
          isNot(zosText(ZosLanguage.english, key)),
          reason: '$key ${language.code}',
        );
      }
    }
  });
  test('Recent places validate, deduplicate and preserve coordinates', () {
    final rows = [
      {'pickup': homePoint, 'destination': parkPoint},
      {'pickup': homePoint},
      {
        'pickup': {'name': 'Invalid', 'lat': 200, 'lng': 42},
      },
      {
        'destination': {'name': 'No coordinates'},
      },
    ];
    final places = TaxiuPlace.fromHistory(rows);
    expect(places.map((p) => p.name), ['Riverside park', 'Home']);
    expect(places.first.point.latitude, 37.15);
  });
  for (final language in ZosLanguage.values) {
    for (final size in [
      const Size(320, 568),
      const Size(390, 844),
      const Size(1280, 800),
    ]) {
      testWidgets('Taxiu pickup and vehicle flow at $size ${language.code}', (
        tester,
      ) async {
        screen(tester, size, addTearDown);
        final server = TaxiuServer();
        await open(tester, server, language);
        expect(find.byKey(const ValueKey('taxiu-route-entry')), findsOneWidget);
        final map = find.byType(FlutterMap);
        expect(
          Theme.of(tester.element(map)).extension<TaxiuStyle>(),
          isNotNull,
        );
        expect(Directionality.of(tester.element(map)), language.direction);
        expect(find.byKey(const ValueKey('zos-phone-menu')), findsNothing);
        await location(tester, 'pickup', 'Home');
        await location(tester, 'destination', 'Riverside park');
        expect(server.lastQuote!['pickup'], {'lat': 37.14, 'lng': 42.68});
        expect(server.lastQuote!['destination'], {'lat': 37.15, 'lng': 42.69});
        await click(tester, const ValueKey('taxiu-find-ride'));
        await click(tester, const ValueKey('taxiu-vehicle-comfort'));
        expect(server.lastQuote!['category'], 'comfort');
        expect(find.text('4,200 IQD'), findsWidgets);
        final mapState = tester.state(map);
        if (size.width < 760) {
          await tester.drag(
            find.byKey(const ValueKey('zos-trip-sheet-handle')),
            const Offset(0, 500),
          );
          await tester.pumpAndSettle();
          expect(tester.state(map), same(mapState));
          await tester.drag(
            find.byKey(const ValueKey('zos-trip-sheet-handle')),
            const Offset(0, -600),
          );
          await tester.pumpAndSettle();
        } else {
          expect(
            find.byKey(const ValueKey('taxiu-desktop-layout')),
            findsOneWidget,
          );
        }
        final scroll = tester
            .widget<SingleChildScrollView>(
              find.byKey(const ValueKey('zos-trip-sheet-scroll')),
            )
            .controller;
        scroll?.jumpTo(0);
        await tester.pump();
        await snapshot(tester, '${language.code}-${size.width.toInt()}');
        zosAppearance.setMode('night');
        await tester.pumpAndSettle();
        expect(Theme.of(tester.element(map)).brightness, Brightness.dark);
        expect(tester.state(map), same(mapState));
        expect(tester.takeException(), isNull);
        expect(server.booking, isNull);
        await tester.pumpWidget(const SizedBox());
      });
    }
  }
  testWidgets(
    'Request submits selected real route, category and payment only after confirmation',
    (tester) async {
      screen(tester, const Size(390, 844), addTearDown);
      final server = TaxiuServer();
      await open(tester, server, ZosLanguage.english);
      await location(tester, 'pickup', 'Home');
      await location(tester, 'destination', 'Riverside park');
      await click(tester, const ValueKey('taxiu-find-ride'));
      await click(tester, const ValueKey('taxiu-vehicle-van'));
      await click(tester, const ValueKey('zos-trip-route-shortest'));
      await tester.ensureVisible(find.text('KSS Wallet'));
      await tester.tap(find.text('KSS Wallet'));
      await tester.pumpAndSettle();
      expect(server.booking, isNull);
      await tester.ensureVisible(find.byKey(const ValueKey('zos-order-taxi')));
      await tester.tap(find.byKey(const ValueKey('zos-order-taxi')));
      await tester.pump(const Duration(milliseconds: 500));
      expect(server.booking!['category'], 'van');
      expect(server.booking!['payment'], 'wallet');
      expect(server.booking!['route_preference'], 'shortest');
      expect(server.booking!['pickup'], homePoint);
      expect(server.booking!['destination'], parkPoint);
      expect(server.booking!.containsKey('price'), isFalse);
      expect(find.byKey(const ValueKey('zos-trip-new')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'OpenStreetMap address selections populate the quote and explicit booking',
    (tester) async {
      screen(tester, const Size(390, 844), addTearDown);
      final server = TaxiuServer();
      await open(tester, server, ZosLanguage.english);
      for (final entry in [('pickup', homePoint), ('destination', parkPoint)]) {
        await click(tester, ValueKey('taxiu-${entry.$1}'));
        await click(tester, const ValueKey('taxiu-picker-search'));
        await tester.enterText(
          find.byKey(const ValueKey('map-place-query')),
          '${entry.$2['name']}',
        );
        await click(tester, const ValueKey('map-place-search'));
        await tester.tap(find.widgetWithText(ListTile, '${entry.$2['name']}'));
        await tester.pump();
        await click(tester, const ValueKey('map-place-confirm'));
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();
      }
      expect(server.lastQuote!['pickup'], {'lat': 37.14, 'lng': 42.68});
      expect(server.lastQuote!['destination'], {'lat': 37.15, 'lng': 42.69});
      expect(server.booking, isNull);
      await click(tester, const ValueKey('taxiu-find-ride'));
      await tester.ensureVisible(find.byKey(const ValueKey('zos-order-taxi')));
      await tester.tap(find.byKey(const ValueKey('zos-order-taxi')));
      await tester.pump(const Duration(milliseconds: 500));
      expect(server.booking!['pickup'], homePoint);
      expect(server.booking!['destination'], parkPoint);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Failed routing blocks requesting and retry restores the live quote',
    (tester) async {
      screen(tester, const Size(390, 844), addTearDown);
      final server = TaxiuServer()..failQuote = true;
      await open(tester, server, ZosLanguage.english);
      await location(tester, 'pickup', 'Home');
      await location(tester, 'destination', 'Riverside park');
      expect(
        find.byKey(const ValueKey('zos-customer-route-retry')),
        findsOneWidget,
      );
      final cta = find.descendant(
        of: find.byKey(const ValueKey('taxiu-find-ride')),
        matching: find.byType(FilledButton),
      );
      expect(tester.widget<FilledButton>(cta).onPressed, isNull);
      server.failQuote = false;
      await click(tester, const ValueKey('zos-customer-route-retry'));
      expect(tester.widget<FilledButton>(cta).onPressed, isNotNull);
      expect(server.booking, isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Changing a recent destination to a map point clears the stale fare and name',
    (tester) async {
      screen(tester, const Size(390, 844), addTearDown);
      final server = TaxiuServer();
      await open(tester, server, ZosLanguage.english);
      await location(tester, 'pickup', 'Home');
      await location(tester, 'destination', 'Riverside park');
      await click(tester, const ValueKey('taxiu-destination'));
      await tester.tap(find.byKey(const ValueKey('taxiu-picker-map')));
      await tester.pumpAndSettle();
      final cta = find.descendant(
        of: find.byKey(const ValueKey('taxiu-find-ride')),
        matching: find.byType(FilledButton),
      );
      expect(tester.widget<FilledButton>(cta).onPressed, isNull);
      await tester.tapAt(tester.getCenter(find.byType(FlutterMap)));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      final destination = tester.widget<TaxiuLocationButton>(
        find.byKey(const ValueKey('taxiu-destination')),
      );
      expect(
        destination.value,
        zosText(ZosLanguage.english, 'destinationPoint'),
      );
      expect(tester.widget<FilledButton>(cta).onPressed, isNotNull);
      expect(server.booking, isNull);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('Place picker remains usable with a phone keyboard', (
    tester,
  ) async {
    screen(tester, const Size(320, 568), addTearDown);
    await open(tester, TaxiuServer(), ZosLanguage.arabic);
    await click(tester, const ValueKey('taxiu-destination'));
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    await tester.enterText(
      find.byKey(const ValueKey('taxiu-place-search')),
      'park',
    );
    await tester.pumpAndSettle();
    expect(find.text('Riverside park'), findsOneWidget);
    expect(tester.takeException(), isNull);
    tester.view.resetViewInsets();
    await tester.pumpWidget(const SizedBox());
  });
}
