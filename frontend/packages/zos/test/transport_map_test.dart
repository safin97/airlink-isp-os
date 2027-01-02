import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:zos/src/transport_map.dart';
import 'package:zos/src/map_attribution.dart';
import 'helpers.dart';

void main() {
  for (final width in [320.0, 1280.0]) {
    testWidgets('OSM preserves pins taps credit and camera at $width', (
      tester,
    ) async {
      screen(tester, Size(width, 700), addTearDown);
      final controller = MapController();
      LatLng? tapped;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransportMap(
              controller: controller,
              tileProvider: OfflineTiles(),
              onTap: (p) => tapped = p,
              children: [
                MarkerLayer(
                  markers: [
                    Marker(
                      point: const LatLng(37.1436, 42.682),
                      child: const Icon(
                        Icons.local_taxi,
                        key: ValueKey('taxi-pin'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('taxi-pin')), findsOneWidget);
      expect(find.byType(ZosMapAttribution), findsOneWidget);
      expect(
        find.text('© OpenStreetMap contributors').hitTestable(),
        findsOneWidget,
      );
      expect(
        tester.widget<TileLayer>(find.byType(TileLayer)).urlTemplate,
        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
      );
      controller.move(const LatLng(37.15, 42.69), 15);
      await tester.pumpAndSettle();
      await tester.tapAt(Offset(width / 2, 250));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(tapped, isNotNull);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    });
  }
  testWidgets('public config can change OSM tile endpoint without keys', (
    tester,
  ) async {
    final requests = <Uri>[];
    final client = MockClient((request) async {
      requests.add(request.url);
      if (request.url.path.endsWith('/config')) {
        return http.Response(
          jsonEncode({
            'tile_url': 'https://tiles.example/{z}/{x}/{y}.png',
            'attribution': '© OpenStreetMap contributors · Test host',
          }),
          200,
        );
      }
      return http.Response.bytes(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
        ),
        200,
        headers: {
          'content-type': 'image/png',
          'cache-control': 'max-age=604800',
        },
      );
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ZosMapsEndpoint(
            base: 'https://kss.example',
            child: TransportMap(client: client, children: const []),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<TileLayer>(find.byType(TileLayer)).urlTemplate,
      'https://tiles.example/{z}/{x}/{y}.png',
    );
    expect(find.byKey(const ValueKey('transport-map-search')), findsOneWidget);
    expect(
      requests.any(
        (u) => u.path.endsWith('/session') || u.host.contains('google'),
      ),
      isFalse,
    );
    expect(
      find.text('© OpenStreetMap contributors · Test host'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    client.close();
  });
}
