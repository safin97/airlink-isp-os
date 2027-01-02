import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:zos/src/live_map_page.dart' show LiveMapPage;
import 'package:zos/zos.dart';

class TestTiles extends TileProvider {
  @override
  ImageProvider getImage(
    TileCoordinates coordinates,
    TileLayer options,
  ) => MemoryImage(
    base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    ),
  );
}

class FakeFeed implements ZosLiveFeed {
  final controller = StreamController<ZosFeedUpdate>.broadcast();
  @override
  Stream<ZosFeedUpdate> cars() => controller.stream;
}

ZosCar car(String id, String name, CarStatus status, double lat, double lng) =>
    ZosCar(
      id: id,
      driverName: name,
      status: status,
      position: LatLng(lat, lng),
      car: 'Yellow sedan',
      plate: 'TX $id',
      phone: '0750 000 00$id',
    );

Future<FakeFeed> openZos(
  WidgetTester tester, {
  Size size = const Size(1440, 900),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final feed = FakeFeed();
  await tester.pumpWidget(
    MaterialApp(
      home: ZosApp(feed: feed, tileProvider: TestTiles()),
    ),
  );
  await tester.pumpAndSettle();
  return feed;
}

void main() {
  for (final width in [320.0, 1280.0]) {
    testWidgets(
      'map attribution stays visible below the driver card at $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final feed = FakeFeed();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: LiveMapPage(
                feed: feed,
                tileProvider: TestTiles(),
                showList: false,
              ),
            ),
          ),
        );
        feed.controller.add(
          ZosFeedUpdate([car('1', 'Omar', CarStatus.free, 37.1436, 42.6820)]),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('zos-car-1')));
        await tester.pumpAndSettle();
        final credit = find.text('© OpenStreetMap contributors');
        expect(credit.hitTestable(), findsOneWidget);
        final card = tester.getRect(
          find.byKey(const ValueKey('zos-driver-card')),
        );
        expect(card.bottom, lessThan(tester.getRect(credit).top));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await feed.controller.close();
      },
    );
  }

  testWidgets('main live map hides bus routes and their legend', (
    tester,
  ) async {
    final feed = await openZos(tester);
    final line = ZosBusLine.fromJson({
      'id': 1,
      'name': 'Castle to Hospital',
      'stations': [
        {'name': 'Castle', 'lat': 37.1436, 'lng': 42.6820},
        {'name': 'Hospital', 'lat': 37.1460, 'lng': 42.6700},
      ],
    })!;
    for (final error in [null, 'offline']) {
      feed.controller.add(ZosFeedUpdate([], busLines: [line], error: error));
      await tester.pumpAndSettle();
      expect(find.byType(PolylineLayer), findsNothing);
      expect(
        find.text('Going: first station → final destination'),
        findsNothing,
      );
      expect(
        find.text('Coming back: final destination → first station'),
        findsNothing,
      );
    }
    await tester.pumpWidget(const SizedBox());
    await feed.controller.close();
  });

  testWidgets('shows taxis in their status colours and the driver on tap', (
    tester,
  ) async {
    final feed = await openZos(tester);
    expect(find.text('Connecting to the KSS server…'), findsOneWidget);
    expect(find.text('© OpenStreetMap contributors'), findsOneWidget);

    feed.controller.add(
      ZosFeedUpdate([
        car('1', 'Omar', CarStatus.free, 37.144, 42.682),
        car('2', 'Sara', CarStatus.onTrip, 37.141, 42.679),
        car('3', 'Adam', CarStatus.stopped, 37.146, 42.686),
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.text('Free 1'), findsOneWidget);
    expect(find.text('On a trip 1'), findsOneWidget);
    expect(find.text('Stopped 1'), findsOneWidget);
    expect(find.byKey(const ValueKey('zos-map-status')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('zos-car-2')));
    await tester.pumpAndSettle();
    final card = find.byKey(const ValueKey('zos-driver-card'));
    expect(
      find.descendant(of: card, matching: find.text('Sara')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: card, matching: find.text('Driving a customer now')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: card,
        matching: find.textContaining('0750 000 002', findRichText: true),
      ),
      findsOneWidget,
    );

    // A car that stops sending GPS leaves the map and its card closes.
    feed.controller.add(
      ZosFeedUpdate([car('1', 'Omar', CarStatus.free, 37.145, 42.683)]),
    );
    await tester.pumpAndSettle();
    expect(card, findsNothing);
    expect(find.text('Free 1'), findsOneWidget);
    expect(find.text('On a trip 0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'says when the server is not connected, with no way back to AirLink OS',
    (tester) async {
      final feed = await openZos(tester);
      feed.controller.add(const ZosFeedUpdate([], error: 'offline'));
      await tester.pumpAndSettle();
      expect(find.textContaining('not connected yet'), findsOneWidget);
      expect(find.byKey(const ValueKey('zos-back')), findsNothing);
      expect(find.textContaining('AirLink OS'), findsNothing);
    },
  );

  testWidgets('Badini and Arabic read right to left', (tester) async {
    final feed = await openZos(tester, size: const Size(800, 700));
    feed.controller.add(
      ZosFeedUpdate([car('1', 'عومەر', CarStatus.free, 37.144, 42.682)]),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('zos-language-ku')));
    await tester.tap(find.byKey(const ValueKey('zos-language-ku')));
    await tester.pumpAndSettle();
    expect(find.text('نەخشێ ڕاستەوخۆ'), findsWidgets);
    expect(find.text('ڤالا 1'), findsOneWidget);
    expect(
      Directionality.of(tester.element(find.text('ڤالا 1'))),
      TextDirection.rtl,
    );
    await tester.ensureVisible(find.byKey(const ValueKey('zos-language-ar')));
    await tester.tap(find.byKey(const ValueKey('zos-language-ar')));
    await tester.pumpAndSettle();
    expect(find.text('متاح 1'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('zos-language-en')));
    await tester.tap(find.byKey(const ValueKey('zos-language-en')));
    await tester.pumpAndSettle();
    expect(
      Directionality.of(tester.element(find.text('Free 1'))),
      TextDirection.ltr,
    );
    expect(tester.takeException(), isNull);
  });

  test(
    'polling feed reads cars, skips rows without GPS and keeps the last reading on errors',
    () async {
      var calls = 0;
      final feed = PollingLiveFeed((path) async {
        calls++;
        expect(path, '/zos/cars');
        if (calls == 2) throw StateError('down');
        return {
          'bus_lines': [
            {'id': 1, 'name': 'Line 1', 'stations': []},
          ],
          'cars': [
            {
              'id': 7,
              'driver_name': 'Omar',
              'lat': 37.1,
              'lng': 42.6,
              'status': 'on_trip',
              'heading': 90,
            },
            {'id': 8, 'driver_name': 'No GPS'},
            {'id': 9, 'driver_name': 'Bad', 'lat': 120, 'lng': 42},
          ],
        };
      }, interval: const Duration(milliseconds: 20));
      final updates = await feed.cars().take(2).toList();
      expect(updates[0].cars.single.driverName, 'Omar');
      expect(updates[0].cars.single.status, CarStatus.onTrip);
      expect(updates[1].error, isA<StateError>());
      expect(updates[1].cars.single.id, '7');
      expect(updates[0].busLines.single.name, 'Line 1');
      expect(updates[1].busLines.single.id, 1);
    },
  );
}
