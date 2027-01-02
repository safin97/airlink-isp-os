import 'dart:convert';
import 'package:airlink_isp_os/kss_map_connection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zos/zos.dart';

void main() {
  testWidgets('owner sees public API links with no map credential fields', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final client = ZosClient(
      storageKey: 'osm-owner',
      base: 'https://kss.example',
      store: MemoryStore(),
      client: MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/zos/maps/config');
        return http.Response(
          jsonEncode({
            'provider': 'OpenStreetMap',
            'search_provider': 'Photon · OpenStreetMap',
            'routing_provider': 'OSRM · OpenStreetMap',
          }),
          200,
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: KssMapConnection(client: client)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('OpenStreetMap'), findsOneWidget);
    expect(
      find.text('https://kss.example/api/zos/maps/config'),
      findsOneWidget,
    );
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Google Maps'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
