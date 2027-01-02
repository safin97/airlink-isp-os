import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:zos/src/place_picker.dart';
import 'package:zos/src/strings.dart';
import 'helpers.dart';

void main() {
  test('place results validate coordinates and names', () {
    expect(
      MapPlaceSelection.parse({'name': 'Bad', 'lat': double.nan, 'lng': 42}),
      isNull,
    );
    expect(
      MapPlaceSelection.parse({'name': 'Bad', 'lat': 37, 'lng': 200}),
      isNull,
    );
    expect(MapPlaceSelection.parse({'name': '', 'lat': 37, 'lng': 42}), isNull);
    expect(
      MapPlaceSelection.parse({
        'name': 'A' * 300,
        'lat': 37,
        'lng': 42,
      })!.name.length,
      120,
    );
  });
  for (final language in ZosLanguage.values) {
    testWidgets('OSM search confirms a place and preserves ${language.code}', (
      tester,
    ) async {
      screen(tester, const Size(360, 740), addTearDown);
      MapPlaceSelection? selected;
      var requests = 0;
      final client = MockClient((request) async {
        requests++;
        expect(request.url.host, 'kss.example');
        expect(request.url.path, '/api/zos/maps/search');
        return http.Response(
          jsonEncode({
            'places': [
              {
                'name': 'Zakho market',
                'address': 'Zakho',
                'lat': 37.14,
                'lng': 42.68,
              },
            ],
          }),
          200,
        );
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ZosLocale(
              language: language,
              child: MapSearchBar(
                base: 'https://kss.example',
                client: client,
                tileProvider: OfflineTiles(),
                onSelected: (p) => selected = p,
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('transport-map-search')));
      await tester.pumpAndSettle();
      expect(
        Directionality.of(tester.element(find.byType(MapPlacePickerPage))),
        language.direction,
      );
      final confirm = find.byKey(const ValueKey('map-place-confirm'));
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await tester.enterText(
        find.byKey(const ValueKey('map-place-query')),
        'Zakho',
      );
      await tester.pump(const Duration(seconds: 2));
      expect(requests, 0); // Explicit search, no typing requests.
      await tester.tap(find.byKey(const ValueKey('map-place-search')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'Zakho market'));
      await tester.pumpAndSettle();
      expect(selected, isNull);
      await tester.enterText(
        find.byKey(const ValueKey('map-place-query')),
        'Duhok',
      );
      await tester.pump();
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await tester.tap(find.byKey(const ValueKey('map-place-search')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'Zakho market'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(confirm);
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(selected!.point, const LatLng(37.14, 42.68));
      expect(selected!.name, 'Zakho market');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
  testWidgets('stale search cannot re-enable selection after typing', (
    tester,
  ) async {
    final response = Completer<http.Response>();
    await tester.pumpWidget(
      MaterialApp(
        home: MapPlacePickerPage(
          base: 'https://kss.example',
          tileProvider: OfflineTiles(),
          client: MockClient((_) => response.future),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('map-place-query')),
      'Zakho',
    );
    await tester.tap(find.byKey(const ValueKey('map-place-search')));
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('map-place-query')),
      'Duhok',
    );
    response.complete(
      http.Response(
        '{"places":[{"name":"Old result","lat":37,"lng":42}]}',
        200,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Old result'), findsNothing);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('map-place-confirm')))
          .onPressed,
      isNull,
    );
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('landscape search failure stays usable and can be cancelled', (
    tester,
  ) async {
    screen(tester, const Size(640, 320), addTearDown);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MapSearchBar(
            base: 'https://kss.example',
            tileProvider: OfflineTiles(),
            client: MockClient((_) async => http.Response('{}', 502)),
            onSelected: (_) => fail('Cancelled search selected a point'),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('transport-map-search')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('map-place-query')),
      'Zakho',
    );
    await tester.tap(find.byKey(const ValueKey('map-place-search')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Address search is unavailable. Try again or choose a point on the map.',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pageBack();
    await tester.pumpAndSettle();
  });
}
