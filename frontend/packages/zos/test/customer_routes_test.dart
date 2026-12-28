import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:zos/zos.dart';

import 'helpers.dart';

const fastPath = [
  [37.144, 42.682],
  [37.15, 42.68],
  [37.12, 42.67],
];
const shortPath = [
  [37.144, 42.682],
  [37.14, 42.675],
  [37.12, 42.67],
];

Map<String, Object?> option(String preference, {int? duration}) => {
  'km': preference == 'fastest' ? 8.0 : 5.0,
  'price': preference == 'fastest' ? 5000 : 3500,
  'currency': 'IQD',
  'route': {
    'preference': preference,
    'path': preference == 'fastest' ? fastPath : shortPath,
    'distance_m': preference == 'fastest' ? 8000 : 5000,
    'duration_s': duration ?? (preference == 'fastest' ? 400 : 700),
  },
};

Map<String, Object?> quote({int? duration}) => {
  ...option('fastest', duration: duration),
  'route_options': [option('fastest', duration: duration), option('shortest')],
};

http.Response response(Object? data, [int status = 200]) =>
    http.Response(jsonEncode(data), status);

class RouteServer {
  final quotes = <Map<String, dynamic>>[];
  Map<String, dynamic>? booking;
  Map<String, Object?>? order;
  Future<http.Response> Function()? answerQuote;
  late final client = ZosClient(
    storageKey: 'zos.customer',
    store: MemoryStore()..write('zos.customer', 'customer-token'),
    client: MockClient((request) async {
      final path = request.url.path;
      final body = request.body.isEmpty
          ? null
          : Map<String, dynamic>.from(jsonDecode(request.body));
      if (path == '/api/zos/customer/config') {
        return response({'google_client_id': null, 'email_signup': false});
      }
      if (path == '/api/zos/customer/me') {
        return response({'id': 'c1', 'name': 'Ali', 'phone': '07701230000'});
      }
      if (path == '/api/zos/customer/order') {
        return response({'order': order, 'to_rate': null});
      }
      if (path == '/api/zos/customer/quote') {
        quotes.add(body!);
        return answerQuote != null ? await answerQuote!() : response(quote());
      }
      if (path == '/api/zos/customer/orders') {
        booking = body;
        final selected = option(body!['route_preference'] as String);
        order = {
          'id': 1,
          'status': 'accepted',
          'pickup': body['pickup'],
          'destination': body['destination'],
          'km': selected['km'],
          'price': selected['price'],
          'currency': 'IQD',
          'road_route': selected['route'],
        };
        return response(order, 201);
      }
      return response({'detail': 'Not Found'}, 404);
    }),
  );
}

Future<void> open(WidgetTester tester, RouteServer server) async {
  await tester.pumpWidget(
    MaterialApp(
      home: ZosCustomerApp(
        client: server.client,
        tileProvider: OfflineTiles(),
        interval: const Duration(hours: 1),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.ensureVisible(
    find.byKey(const ValueKey('zos-customer-choose-taxi')),
  );
  await tester.tap(find.byKey(const ValueKey('zos-customer-choose-taxi')));
  await tester.pumpAndSettle();
}

Future<void> pick(WidgetTester tester, Offset shift) async {
  await tester.tapAt(tester.getCenter(find.byType(FlutterMap)) + shift);
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
}

Future<void> tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
}

List<LatLng> pathOnMap(WidgetTester tester) => tester
    .widget<PolylineLayer>(find.byType(PolylineLayer))
    .polylines
    .single
    .points;
List<LatLng> points(List<List<double>> path) => [
  for (final point in path) LatLng(point[0], point[1]),
];

void main() {
  setUp(() => zosAppearance.useStore(MemoryStore()));
  tearDown(() => zosAppearance.useStore(MemoryStore()));
  testWidgets(
    'customer sees road geometry, compares fastest and shortest, books and restores it',
    (tester) async {
      screen(tester, const Size(430, 900), addTearDown);
      final server = RouteServer();
      await open(tester, server);
      await pick(tester, const Offset(-45, -50));
      expect(server.quotes, isEmpty);
      await pick(tester, const Offset(60, 30));
      expect(pathOnMap(tester), points(fastPath));
      expect(find.text('About 7 min'), findsOneWidget);
      expect(find.text('8.0 km · 5,000 IQD'), findsOneWidget);
      expect(
        tester
            .widget<ChoiceChip>(
              find.byKey(const ValueKey('zos-trip-route-fastest')),
            )
            .selected,
        isTrue,
      );
      expect(
        find.text(
          'Fare uses road distance. Travel time is estimated without live traffic.',
        ),
        findsOneWidget,
      );
      final mapState = tester.state(find.byType(FlutterMap));
      final mapHeight = tester.getSize(find.byType(FlutterMap)).height;
      final handle = find.byKey(const ValueKey('zos-trip-sheet-handle'));
      await tester.drag(handle, const Offset(0, 450));
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byType(FlutterMap)).height,
        greaterThan(mapHeight),
      );
      await tester.drag(handle, const Offset(0, -650));
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byType(FlutterMap)).height,
        lessThan(mapHeight),
      );
      expect(tester.state(find.byType(FlutterMap)), same(mapState));
      expect(pathOnMap(tester), points(fastPath));
      expect(server.booking, isNull);
      await tap(tester, 'zos-trip-route-shortest');
      expect(pathOnMap(tester), points(shortPath));
      expect(find.text('About 12 min'), findsOneWidget);
      expect(find.text('5.0 km · 3,500 IQD'), findsOneWidget);
      expect(server.quotes, hasLength(1));
      await tester.enterText(
        find.byKey(const ValueKey('zos-place-A')),
        'My pickup',
      );
      await tap(tester, 'zos-customer-ride-options');
      expect(
        find.byKey(const ValueKey('zos-customer-ride-choice')),
        findsOneWidget,
      );
      await tap(tester, 'zos-customer-choose-taxi');
      for (final brightness in [Brightness.dark, Brightness.light]) {
        final before = tester.state(find.byType(FlutterMap));
        final height = tester.getSize(find.byType(FlutterMap)).height;
        await tap(tester, 'zos-appearance-toggle');
        expect(
          Theme.of(tester.element(find.byType(FlutterMap))).brightness,
          brightness,
        );
        expect(tester.state(find.byType(FlutterMap)), same(before));
        expect(tester.getSize(find.byType(FlutterMap)).height, height);
        expect(pathOnMap(tester), points(shortPath));
        expect(find.text('5.0 km · 3,500 IQD'), findsOneWidget);
      }
      expect(find.text('My pickup'), findsOneWidget);
      expect(pathOnMap(tester), points(shortPath));
      expect(server.quotes, hasLength(1));
      await tap(tester, 'zos-order-taxi');
      expect(server.booking!['route_preference'], 'shortest');
      expect(server.booking!.containsKey('price'), isFalse);
      expect(server.booking!.containsKey('road_route'), isFalse);
      expect(pathOnMap(tester), points(shortPath));
      await tester.pumpWidget(const SizedBox());
      await open(tester, server);
      expect(pathOnMap(tester), points(shortPath));
      expect(server.quotes, hasLength(1));
      expect(
        find.textContaining('Shortest available · About 12 min'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'moving destination clears the old fare and road until a successful retry',
    (tester) async {
      screen(tester, const Size(430, 900), addTearDown);
      final server = RouteServer();
      await open(tester, server);
      await pick(tester, const Offset(-40, -40));
      await pick(tester, const Offset(40, 30));
      expect(pathOnMap(tester), points(fastPath));
      final pending = Completer<http.Response>();
      server.answerQuote = () => pending.future;
      await pick(tester, const Offset(70, -20));
      expect(
        find.byKey(const ValueKey('zos-customer-route-loading')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('zos-order-taxi')), findsNothing);
      expect(find.byType(PolylineLayer), findsNothing);
      pending.complete(response({'detail': 'No route'}, 502));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'No road route is available. Choose points near a road or try again.',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('zos-order-taxi')), findsNothing);
      server.answerQuote = null;
      await tap(tester, 'zos-customer-route-retry');
      expect(pathOnMap(tester), points(fastPath));
      expect(find.byKey(const ValueKey('zos-order-taxi')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final lateError in [false, true]) {
    testWidgets(
      'an old ${lateError ? 'failed' : 'successful'} lookup cannot replace the latest trip',
      (tester) async {
        screen(tester, const Size(430, 900), addTearDown);
        final server = RouteServer();
        final older = Completer<http.Response>();
        final newer = Completer<http.Response>();
        server.answerQuote = () =>
            server.quotes.length == 1 ? older.future : newer.future;
        await open(tester, server);
        await pick(tester, const Offset(-40, -40));
        await pick(tester, const Offset(40, 20));
        await pick(tester, const Offset(70, -30));
        expect(server.quotes, hasLength(2));
        newer.complete(response(quote(duration: 120)));
        await tester.pumpAndSettle();
        expect(find.text('About 2 min'), findsOneWidget);
        older.complete(
          lateError
              ? response({'detail': 'Old route failed'}, 502)
              : response(quote()),
        );
        await tester.pumpAndSettle();
        expect(find.text('About 2 min'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('zos-customer-route-retry')),
          findsNothing,
        );
        expect(pathOnMap(tester), points(fastPath));
        expect(find.byKey(const ValueKey('zos-order-taxi')), findsOneWidget);
      },
    );
  }
}
