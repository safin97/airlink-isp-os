import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:zos/src/bus_lines_page.dart' show sideways, zosLineRoutes;
import 'package:zos/zos.dart';

import 'helpers.dart';

class EmptyFeed implements ZosLiveFeed {
  @override
  Stream<ZosFeedUpdate> cars() => const Stream.empty();
}

/// Bus lines and buses in memory.
class BusServer {
  final lines = <Map<String, Object?>>[];
  final buses = <Map<String, Object?>>[];
  final calls = <String>[];
  final bodies = <String, Object?>{};
  String? gpsKey;
  Future<dynamic> Function(List<dynamic> points)? preview;
  final previews = <List<dynamic>>[];

  Future<dynamic> call(String path, {String method = 'GET', Object? body}) {
    calls.add('$method $path');
    bodies['$method $path'] = body;
    if (path == '/zos/bus-lines/preview-route' && method == 'POST') {
      final points = (body! as Map)['points'] as List;
      previews.add(points);
      return preview?.call(points) ??
          Future.value({
            'path': [
              for (final p in points) [p['lat'], p['lng']],
            ],
          });
    }
    if (path == '/zos/bus-lines' && method == 'GET') {
      for (final l in lines) {
        l['buses'] = buses.where((b) => b['line_id'] == l['id']).length;
      }
      for (final b in buses) {
        final line = lines.where((l) => l['id'] == b['line_id']);
        b['line_name'] = line.isEmpty ? null : line.first['name'];
      }
      return Future.value({'lines': lines, 'buses': buses});
    }
    if (path == '/zos/bus-lines' && method == 'POST') {
      final b = body! as Map;
      lines.add({...b, 'id': lines.length + 1, 'km': 2.5});
      return Future.value(lines.last);
    }
    if (path.startsWith('/zos/bus-lines/') && method == 'PUT') {
      final id = int.parse(path.split('/').last);
      final i = lines.indexWhere((l) => l['id'] == id);
      lines[i] = {...(body! as Map), 'id': id, 'km': 1.0};
      return Future.value(lines[i]);
    }
    if (path.startsWith('/zos/bus-lines/') && method == 'DELETE') {
      final id = int.parse(path.split('/').last);
      lines.removeWhere((l) => l['id'] == id);
      for (final b in buses) {
        if (b['line_id'] == id) b['line_id'] = null;
      }
      return Future.value({'ok': true});
    }
    if (path == '/zos/buses' && method == 'POST') {
      final b = Map<String, Object?>.from(body! as Map);
      final line = lines.where((l) => l['id'] == b['line_id']);
      buses.add({
        ...b,
        'id': 'bus${buses.length + 1}',
        'line_name': line.isEmpty ? null : line.first['name'],
      });
      return Future.value(buses.last);
    }
    if (path.endsWith('/roads') && method == 'POST') {
      final id = int.parse(path.split('/')[3]);
      final l = lines.firstWhere((l) => l['id'] == id);
      l['road_going'] = [
        [37.1447, 42.6822],
        [37.135, 42.679],
        [37.118, 42.672],
      ];
      l['road_back'] = [
        [37.118, 42.672],
        [37.136, 42.680],
        [37.1447, 42.6822],
      ];
      return Future.value(l);
    }
    if (path.endsWith('/gps-link')) {
      if (method == 'POST') gpsKey = 'key${calls.length}';
      if (method == 'DELETE') gpsKey = null;
      return Future.value({'key': gpsKey});
    }
    throw ZosError('Not found', 404);
  }
}

Future<BusServer> openBuses(
  WidgetTester tester, {
  ZosStaffAccount? account,
  Size size = const Size(1440, 1000),
  ZosLanguage language = ZosLanguage.english,
}) async {
  screen(tester, size, addTearDown);
  final server = BusServer();
  await tester.pumpWidget(
    MaterialApp(
      home: ZosApp(
        feed: EmptyFeed(),
        call: server.call,
        account: account,
        language: language,
        tileProvider: OfflineTiles(),
      ),
    ),
  );
  final phoneMenu = find.byKey(const ValueKey('zos-mobile-menu'));
  if (phoneMenu.evaluate().isNotEmpty) {
    await tester.tap(phoneMenu);
    await tester.pumpAndSettle();
  }
  await tester.tap(find.byKey(const ValueKey('zos-page-buses')));
  await tester.pumpAndSettle();
  return server;
}

Future<void> tapMap(WidgetTester tester, Offset shift) async {
  final centre = tester.getCenter(find.byType(FlutterMap));
  await tester.tapAt(centre + shift);
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pumpAndSettle();
}

List<Polyline> routes(WidgetTester tester) => [
  for (final layer in tester.widgetList<PolylineLayer>(
    find.byType(PolylineLayer),
  ))
    ...layer.polylines,
];

void main() {
  testWidgets('draft follows roads automatically and ignores outdated replies', (
    tester,
  ) async {
    final server = await openBuses(tester);
    final replies = <Completer<dynamic>>[];
    server.preview = (_) {
      final reply = Completer<dynamic>();
      replies.add(reply);
      return reply.future;
    };
    await tester.tap(find.byKey(const ValueKey('zos-line-new')));
    await tester.pumpAndSettle();
    await tapMap(tester, const Offset(-150, 0));
    expect(replies, isEmpty);
    await tapMap(tester, const Offset(50, 60));
    expect(replies, hasLength(1));
    expect(
      find.byKey(const ValueKey('zos-road-preview-loading')),
      findsOneWidget,
    );
    await tapMap(tester, const Offset(150, 20));
    expect(replies, hasLength(2));
    const latest = [
      [37.14, 42.68],
      [37.142, 42.681],
      [37.144, 42.682],
      [37.146, 42.684],
    ];
    replies[1].complete({'path': latest});
    await tester.pumpAndSettle();
    expect(routes(tester).single.points, [
      for (final p in latest) LatLng(p[0], p[1]),
    ]);
    replies[0].complete({
      'path': [
        [37.10, 42.60],
        [37.11, 42.61],
      ],
    });
    await tester.pumpAndSettle();
    expect(routes(tester).single.points, hasLength(4));
    expect(
      find.byKey(const ValueKey('zos-road-preview-loading')),
      findsNothing,
    );
    // Reordering uses the new stop order, then cancelling ignores the in-flight result.
    final previous = server.previews.last;
    await tester.ensureVisible(find.byKey(const ValueKey('zos-station-up-2')));
    await tester.tap(find.byKey(const ValueKey('zos-station-up-2')));
    await tester.pump(const Duration(milliseconds: 400));
    expect(server.previews.last, [previous[0], previous[2], previous[1]]);
    await tester.ensureVisible(find.byKey(const ValueKey('zos-line-cancel')));
    await tester.tap(find.byKey(const ValueKey('zos-line-cancel')));
    await tester.pumpAndSettle();
    replies.last.complete({'path': latest});
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('zos-line-editor')), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('going and coming-back previews remain separate and can retry', (
    tester,
  ) async {
    final server = await openBuses(tester);
    var fail = false;
    var reads = 0;
    server.preview = (points) async {
      reads++;
      if (fail) throw StateError('road service offline');
      return {
        'path': [
          [points.first['lat'], points.first['lng']],
          [37.143 + reads / 10000, 42.681],
          [points.last['lat'], points.last['lng']],
        ],
      };
    };
    await tester.tap(find.byKey(const ValueKey('zos-line-new')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('zos-line-name')),
      'Road route',
    );
    await tapMap(tester, const Offset(-120, 0));
    await tapMap(tester, const Offset(100, 60));
    final outgoing = routes(tester).single.points;
    expect(outgoing, hasLength(3));
    await tester.ensureVisible(find.byKey(const ValueKey('zos-line-next')));
    await tester.tap(find.byKey(const ValueKey('zos-line-next')));
    await tester.pumpAndSettle();
    fail = true;
    await tapMap(tester, const Offset(-120, 60));
    expect(
      find.byKey(const ValueKey('zos-road-preview-retry')),
      findsOneWidget,
    );
    expect(routes(tester).first.points, outgoing);
    expect(routes(tester).last.points, hasLength(2));
    fail = false;
    await tester.ensureVisible(
      find.byKey(const ValueKey('zos-road-preview-retry')),
    );
    await tester.tap(find.byKey(const ValueKey('zos-road-preview-retry')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('zos-road-preview-retry')), findsNothing);
    expect(routes(tester).first.points, outgoing);
    expect(routes(tester).last.points, hasLength(3));
    expect(routes(tester).last.color, ZosColors.busBack);
    // Dropping below two stops clears the route and sends no invalid preview.
    final before = reads;
    await tester.ensureVisible(
      find.byKey(const ValueKey('zos-station-remove-1')),
    );
    await tester.tap(find.byKey(const ValueKey('zos-station-remove-1')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(reads, before);
    expect(routes(tester), hasLength(1));
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });

  test(
    'saved return stations draw a different path, including without road service',
    () {
      final line = ZosBusLine.fromJson({
        'id': 1,
        'name': 'Two ways',
        'stations': [
          {'name': 'A', 'lat': 37.14, 'lng': 42.68},
          {'name': 'B', 'lat': 37.15, 'lng': 42.69},
        ],
        'return_stations': [
          {'name': 'B', 'lat': 37.15, 'lng': 42.69},
          {'name': 'C', 'lat': 37.16, 'lng': 42.67},
          {'name': 'A', 'lat': 37.14, 'lng': 42.68},
        ],
      })!;
      final routes = zosLineRoutes(line);
      expect(routes.first.points, hasLength(2));
      expect(routes.last.points, hasLength(3));
      expect(routes.last.points[1].latitude, closeTo(37.16, 0.001));
      expect(line.backStations[1].name, 'C');
    },
  );

  testWidgets('a line follows the roads; a straight one can find them', (
    tester,
  ) async {
    screen(tester, const Size(1440, 1000), addTearDown);
    final server = BusServer()
      ..lines.add({
        'id': 1,
        'name': 'Line 1',
        'km': 4.0,
        'status': 'active',
        'stations': [
          {'name': 'Castle', 'lat': 37.1447, 'lng': 42.6822},
          {'name': 'University', 'lat': 37.118, 'lng': 42.672},
        ],
      });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BusLinesPage(
            call: server.call,
            canEdit: true,
            tileProvider: OfflineTiles(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // No road path yet: straight, with a button to find the roads.
    expect(routes(tester).first.points, hasLength(2));
    expect(find.byKey(const ValueKey('zos-line-straight-1')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('zos-line-roads-1')));
    await tester.pumpAndSettle();
    expect(server.calls, contains('POST /zos/bus-lines/1/roads'));
    expect(find.text('Line 1 now follows the roads'), findsOneWidget);
    expect(find.byKey(const ValueKey('zos-line-straight-1')), findsNothing);
    // Blue and orange each follow their own road path.
    final drawn = routes(tester);
    expect(drawn.map((p) => p.points.length), [3, 3]);
    expect(drawn[0].points[1].latitude, closeTo(37.135, 0.001));
    expect(drawn[1].points[1].latitude, closeTo(37.136, 0.001));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a moving bus shows on the office map; the owner makes its link',
    (tester) async {
      screen(tester, const Size(1440, 1000), addTearDown);
      final server = BusServer()
        ..lines.add({
          'id': 1,
          'name': 'Line 1',
          'km': 3.0,
          'status': 'active',
          'stations': [
            {'name': 'Castle', 'lat': 37.1447, 'lng': 42.6822},
            {'name': 'University', 'lat': 37.118, 'lng': 42.672},
          ],
        })
        ..buses.addAll([
          {
            'id': 'bus1',
            'number': 'B-7',
            'plate': 'P7',
            'line_id': 1,
            'status': 'active',
            'gps_link': true,
            'live': {'lat': 37.13, 'lng': 42.678, 'direction': 'going'},
          },
          {
            'id': 'bus2',
            'number': 'B-8',
            'plate': 'P8',
            'line_id': 1,
            'status': 'active',
            'gps_link': false,
            'live': null,
          },
        ]);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BusLinesPage(
              call: server.call,
              canEdit: true,
              tileProvider: OfflineTiles(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('zos-bus-pin-B-7')), findsOneWidget);
      expect(find.byKey(const ValueKey('zos-bus-pin-B-8')), findsNothing);
      expect(find.text('On the map now'), findsOneWidget);
      expect(find.text('No GPS link yet'), findsOneWidget);
      // The page reads the buses again by itself.
      final reads = server.calls.where((c) => c == 'GET /zos/bus-lines').length;
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(
        server.calls.where((c) => c == 'GET /zos/bus-lines').length,
        greaterThan(reads),
      );

      await tester.tap(find.byKey(const ValueKey('zos-bus-link-B-8')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('zos-gps-link-make')));
      await tester.pumpAndSettle();
      final text = tester.widget<SelectableText>(
        find.byKey(const ValueKey('zos-gps-link-text')),
      );
      expect(text.data, endsWith('/KSS/bus?key=${server.gpsKey}'));
      await tester.tap(find.byKey(const ValueKey('zos-gps-link-stop')));
      await tester.pumpAndSettle();
      expect(server.calls, contains('DELETE /zos/buses/bus2/gps-link'));
      expect(find.byKey(const ValueKey('zos-gps-link-make')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('zos-gps-link-close')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('the owner makes a line by tapping stations, then adds a bus', (
    tester,
  ) async {
    final server = await openBuses(tester);
    expect(find.text('No bus lines yet.'), findsOneWidget);
    expect(find.byKey(const ValueKey('zos-bus-legend')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('zos-line-new')));
    await tester.pumpAndSettle();
    expect(find.text('Tap the map to add a station'), findsWidgets);
    await tester.enterText(
      find.byKey(const ValueKey('zos-line-name')),
      'Line 1',
    );
    // One station is not enough.
    await tapMap(tester, const Offset(-200, 0));
    await tester.ensureVisible(find.byKey(const ValueKey('zos-line-next')));
    await tester.tap(find.byKey(const ValueKey('zos-line-next')));
    await tester.pumpAndSettle();
    expect(find.text('A line needs at least 2 stations'), findsOneWidget);
    await tapMap(tester, const Offset(0, -120));
    await tapMap(tester, const Offset(200, 60));
    expect(find.text('First station'), findsOneWidget);
    expect(find.text('Final destination'), findsOneWidget);
    // Only the going route exists during the first step.
    final drawn = routes(tester);
    expect(drawn.map((p) => p.color), [const Color(0xFF1F6FEB)]);

    await tester.enterText(
      find.byKey(const ValueKey('zos-station-name-0')),
      'Castle',
    );
    await tester.enterText(
      find.byKey(const ValueKey('zos-station-name-2')),
      'University',
    );
    // Move the final station up one; then move it back down.
    await tester.tap(find.byKey(const ValueKey('zos-station-up-2')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('zos-station-name-1')))
          .controller!
          .text,
      'University',
    );
    await tester.tap(find.byKey(const ValueKey('zos-station-down-1')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('zos-line-next')));
    await tester.tap(find.byKey(const ValueKey('zos-line-next')));
    await tester.pumpAndSettle();
    expect(find.text('2. Coming back'), findsOneWidget);
    expect(server.calls, isNot(contains('POST /zos/bus-lines')));
    // The final going station starts the return route; it still needs another stop.
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('zos-station-name-0')))
          .controller!
          .text,
      'University',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('zos-line-save')));
    await tester.tap(find.byKey(const ValueKey('zos-line-save')));
    await tester.pumpAndSettle();
    expect(find.text('A line needs at least 2 stations'), findsOneWidget);
    await tapMap(tester, const Offset(-100, 100));
    await tester.enterText(
      find.byKey(const ValueKey('zos-station-name-1')),
      'Return road',
    );
    expect(routes(tester).map((p) => p.color), [
      ZosColors.busGoing,
      ZosColors.busBack,
    ]);
    // Revisiting Going must preserve both drafts.
    await tester.ensureVisible(find.byKey(const ValueKey('zos-line-back')));
    await tester.tap(find.byKey(const ValueKey('zos-line-back')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('zos-station-name-0')))
          .controller!
          .text,
      'Castle',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('zos-line-next')));
    await tester.tap(find.byKey(const ValueKey('zos-line-next')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('zos-station-name-1')))
          .controller!
          .text,
      'Return road',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('zos-line-save')));
    await tester.tap(find.byKey(const ValueKey('zos-line-save')));
    await tester.pumpAndSettle();
    final sent = server.bodies['POST /zos/bus-lines']! as Map;
    expect(sent['name'], 'Line 1');
    expect(sent['status'], 'active');
    expect(
      [for (final s in sent['return_stations'] as List) s['name']],
      ['University', 'Return road'],
    );
    expect(
      [for (final s in sent['stations'] as List) s['name']],
      ['Castle', 'Station 2', 'University'],
    );
    expect(find.text('Line 1'), findsOneWidget);
    expect(find.text('Castle → University'), findsOneWidget);
    expect(find.text('3 stations · 2.5 km · 0 buses'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('zos-line-edit-1')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('zos-station-name-0')))
          .controller!
          .text,
      'Castle',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('zos-line-next')));
    await tester.tap(find.byKey(const ValueKey('zos-line-next')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('zos-station-name-1')))
          .controller!
          .text,
      'Return road',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('zos-line-cancel')));
    await tester.tap(find.byKey(const ValueKey('zos-line-cancel')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('zos-bus-new')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('zos-field-bus-number')),
      'B-1',
    );
    await tester.enterText(
      find.byKey(const ValueKey('zos-field-bus-plate')),
      'BUS 11',
    );
    await tester.enterText(
      find.byKey(const ValueKey('zos-field-bus-driver')),
      'Azad',
    );
    await tester.tap(find.byKey(const ValueKey('zos-bus-save')));
    await tester.pumpAndSettle();
    expect(server.bodies['POST /zos/buses'], {
      'number': 'B-1',
      'plate': 'BUS 11',
      'line_id': 1,
      'driver_name': 'Azad',
      'driver_phone': '',
      'status': 'active',
    });
    expect(find.text('B-1 · BUS 11'), findsOneWidget);
    expect(find.text('3 stations · 2.5 km · 1 buses'), findsOneWidget);

    // Delete asks first; the bus stays without a line.
    await tester.tap(find.byKey(const ValueKey('zos-line-delete-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('zos-bus-ask-yes')));
    await tester.pumpAndSettle();
    expect(server.calls, contains('DELETE /zos/bus-lines/1'));
    expect(find.text('No line'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a view-only account sees lines but cannot change them', (
    tester,
  ) async {
    final server = BusServer()
      ..lines.add({
        'id': 1,
        'name': 'Line 1',
        'km': 3.2,
        'status': 'active',
        'stations': [
          {'name': 'Castle', 'lat': 37.1447, 'lng': 42.6822},
          {'name': 'University', 'lat': 37.118, 'lng': 42.672},
        ],
      });
    screen(tester, const Size(1440, 1000), addTearDown);
    await tester.pumpWidget(
      MaterialApp(
        home: ZosApp(
          feed: EmptyFeed(),
          call: server.call,
          tileProvider: OfflineTiles(),
          account: const ZosStaffAccount(
            id: 's2',
            username: 'vian',
            name: 'Vian',
            role: 'viewer',
            permissions: {'buses'},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Line 1'), findsOneWidget);
    expect(find.byKey(const ValueKey('zos-line-new')), findsNothing);
    expect(find.byKey(const ValueKey('zos-bus-new')), findsNothing);
    expect(find.byKey(const ValueKey('zos-line-edit-1')), findsNothing);
    expect(
      find.text('You can see the lines. Only the owner adds and changes them.'),
      findsOneWidget,
    );
    expect(routes(tester), hasLength(2));
  });

  testWidgets('Badini and Arabic read right to left on a phone', (
    tester,
  ) async {
    for (final language in [ZosLanguage.badini, ZosLanguage.arabic]) {
      await openBuses(tester, language: language, size: const Size(420, 900));
      expect(
        Directionality.of(tester.element(find.byType(BusLinesPage))),
        TextDirection.rtl,
      );
      expect(tester.takeException(), isNull);
    }
  });

  test('the way back sits beside the way there', () {
    const a = LatLng(37.14, 42.68);
    const b = LatLng(37.14, 42.70);
    final going = sideways([a, b], 14);
    final back = sideways([b, a], 14);
    // Going east, the right-hand side is south; coming back, it is north.
    expect(going.first.latitude, lessThan(a.latitude));
    expect(back.first.latitude, greaterThan(a.latitude));
  });
}
