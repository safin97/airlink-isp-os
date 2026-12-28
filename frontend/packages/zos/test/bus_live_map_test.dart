import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:zos/src/bus_lines_page.dart' show ZosStationBadge;
import 'package:zos/src/bus_live_map_page.dart';
import 'package:zos/src/strings.dart' show ZosLocale;
import 'package:zos/zos.dart';

import 'helpers.dart';

class _NoTaxis implements ZosLiveFeed {
  @override
  Stream<ZosFeedUpdate> cars() => const Stream.empty();
}

const _lines = [
  {
    'id': 1,
    'name': 'Castle to Hospital',
    'stations': [
      {'name': 'Castle', 'lat': 37.1436, 'lng': 42.6820},
      {'name': 'Hospital', 'lat': 37.1460, 'lng': 42.6700},
    ],
  },
  {
    'id': 2,
    'name': 'Second route',
    'stations': [
      {'name': 'A', 'lat': 37.1400, 'lng': 42.6800},
      {'name': 'B', 'lat': 37.1500, 'lng': 42.6900},
    ],
  },
];

void main() {
  test(
    'line names repeat every 3 km along the road, including around bends',
    () {
      const distance = Distance(roundResult: false);
      const start = LatLng(37.14, 42.68);
      final corner = distance.offset(start, 2000, 0);
      final nextCorner = distance.offset(corner, 3500, 90);
      final end = distance.offset(nextCorner, 1800, 0);
      final labels = busLineLabelPoints([
        start,
        corner,
        corner,
        nextCorner,
        end,
      ]);
      expect(labels, hasLength(3));
      expect(labels.first, start);
      // 3 km is 1 km after the first corner, and 6 km is 500 m after the next.
      expect(distance(corner, labels[1]), closeTo(1000, 1));
      expect(distance(nextCorner, labels[2]), closeTo(500, 1));
      expect(labels[1].longitude, greaterThan(corner.longitude));
      expect(labels[2].latitude, greaterThan(nextCorner.latitude));
      final straight = busLineLabelPoints([
        start,
        distance.offset(start, 9500, 0),
      ]);
      expect(straight, hasLength(4));
      for (var i = 1; i < straight.length; i++) {
        expect(distance(straight[i - 1], straight[i]), closeTo(3000, 1));
      }
      expect(busLineLabelPoints([start, distance.offset(start, 1500, 0)]), [
        start,
      ]);
      expect(busLineLabelPoints([start, start]), [start]);
      expect(busLineLabelPoints([]), isEmpty);
    },
  );

  testWidgets(
    'bus map refreshes GPS, preserves routes on errors and recovers',
    (tester) async {
      screen(tester, const Size(1200, 900), addTearDown);
      var reads = 0;
      var offline = false;
      var live = true;
      var lat = 37.1436;
      var lineName = 'Castle to Hospital';
      Future<dynamic> call(
        String path, {
        String method = 'GET',
        Object? body,
      }) async {
        expect(path, '/zos/bus-lines');
        expect(method, 'GET');
        reads++;
        if (offline) throw StateError('offline');
        return {
          'lines': [
            {..._lines.first, 'name': lineName},
            _lines.last,
          ],
          'buses': [
            {
              'id': '1',
              'number': 'B1',
              'line_id': 1,
              'live': live
                  ? {'lat': lat, 'lng': 42.6820, 'direction': 'back'}
                  : null,
            },
            {'id': '2', 'number': 'B2', 'line_id': 2},
          ],
        };
      }

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BusLiveMapPage(call: call, tileProvider: OfflineTiles()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Live buses: 1'), findsOneWidget);
      expect(find.text('Castle to Hospital'), findsNWidgets(2));
      expect(find.text('Second route'), findsNWidgets(2));
      expect(find.byKey(const ValueKey('zos-bus-pin-B1')), findsOneWidget);
      expect(find.byKey(const ValueKey('zos-bus-pin-B2')), findsNothing);
      expect(find.byType(ZosStationBadge), findsNothing);
      expect(
        tester.widget<PolylineLayer>(find.byType(PolylineLayer)).polylines,
        hasLength(4),
      );
      expect(
        tester
            .widget<MarkerLayer>(find.byType(MarkerLayer))
            .markers
            .last
            .point
            .latitude,
        lat,
      );

      lat = 37.145;
      lineName = 'Hospital express';
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<MarkerLayer>(find.byType(MarkerLayer))
            .markers
            .last
            .point
            .latitude,
        lat,
      );

      expect(find.text('Hospital express'), findsNWidgets(2));
      expect(find.text('Castle to Hospital'), findsNothing);
      offline = true;
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(
        find.text('Bus locations are unavailable. Reconnecting…'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('zos-bus-pin-B1')), findsNothing);
      expect(
        tester.widget<PolylineLayer>(find.byType(PolylineLayer)).polylines,
        hasLength(4),
      );

      expect(find.text('Hospital express'), findsNWidgets(2));
      offline = false;
      live = false;
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Live buses: 0'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('zos-bus-line-label-1-0-0')),
        findsOneWidget,
      );
      expect(find.text('No bus is sending its GPS right now.'), findsOneWidget);
      expect(
        tester.widget<PolylineLayer>(find.byType(PolylineLayer)).polylines,
        hasLength(4),
      );
      await tester.pumpWidget(const SizedBox());
      final stoppedAt = reads;
      await tester.pump(const Duration(seconds: 10));
      expect(reads, stoppedAt);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'bus map navigation follows bus permission and does not show taxis',
    (tester) async {
      screen(tester, const Size(1200, 1000), addTearDown);
      Future<dynamic> call(
        String path, {
        String method = 'GET',
        Object? body,
      }) async => {'lines': _lines, 'buses': []};
      Future<void> open(Set<String> permissions) async {
        await tester.pumpWidget(
          MaterialApp(
            home: ZosApp(
              feed: _NoTaxis(),
              call: call,
              tileProvider: OfflineTiles(),
              account: ZosStaffAccount(
                id: '1',
                username: 'viewer',
                name: 'Viewer',
                role: 'viewer',
                permissions: permissions,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await open({'map'});
      expect(find.byKey(const ValueKey('zos-page-busLiveMap')), findsNothing);
      await open({'map', 'buses'});
      await tester.tap(find.byKey(const ValueKey('zos-page-busLiveMap')));
      await tester.pumpAndSettle();
      expect(find.byType(BusLiveMapPage), findsOneWidget);
      expect(find.text('Drivers'), findsNothing);
      expect(find.text('Free 0'), findsNothing);
      expect(find.byType(ZosStationBadge), findsNothing);
      expect(find.byKey(const ValueKey('zos-bus-new')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('zos-page-liveMap')));
      await tester.pumpAndSettle();
      expect(find.text('Free 0'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('bus map fits a narrow screen in all three languages', (
    tester,
  ) async {
    screen(tester, const Size(320, 700), addTearDown);
    Future<dynamic> call(
      String path, {
      String method = 'GET',
      Object? body,
    }) async => {'lines': _lines, 'buses': []};
    for (final language in ZosLanguage.values) {
      await tester.pumpWidget(
        MaterialApp(
          home: ZosLocale(
            language: language,
            child: Directionality(
              textDirection: language.direction,
              child: Scaffold(
                body: BusLiveMapPage(call: call, tileProvider: OfflineTiles()),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox());
  });
}
