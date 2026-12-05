import 'dart:convert';
import 'package:airlink_isp_os/api.dart';
import 'package:airlink_isp_os/deye_energy_overview.dart';
import 'package:airlink_isp_os/deye_grid_history.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> period(String state, {bool ongoing = false}) => {
  'state': state,
  'started_at': '2026-12-01T08:00:00Z',
  'ended_at': ongoing ? null : '2026-12-01T09:00:00Z',
  'last_seen_at': '2026-12-01T09:00:00Z',
  'confirmed_seconds': state == 'unknown' ? null : 3661,
  'ongoing': ongoing,
};

void main() {
  for (final width in [360.0, 1440.0]) {
    testWidgets('grid history opens from summary and pages at $width', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(Size(width, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final pages = <String>[];
      final api = Api(
        client: MockClient((request) async {
          expect(
            request.url.path,
            '/api/integrations/deye/stations/123/grid-history',
          );
          final page = request.url.queryParameters['page']!;
          pages.add(page);
          return http.Response(
            jsonEncode({
              'items': [
                period('unknown'),
                period(page == '1' ? 'up' : 'down', ongoing: page == '1'),
              ],
              'has_more': page == '1',
            }),
            200,
          );
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: SingleChildScrollView(
                child: DeyeEnergyOverview(
                  compact: true,
                  reading: const {},
                  onGridHistory: () => showDialog<void>(
                    context: context,
                    builder: (_) =>
                        DeyeGridHistoryDialog(api: api, stationId: '123'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.ensureVisible(find.text('History'));
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      expect(find.text('Grid history'), findsOneWidget);
      expect(find.textContaining('Monitoring unknown'), findsNothing);
      expect(
        find.descendant(
          of: find.byType(DeyeGridHistoryDialog),
          matching: find.text('Grid up'),
        ),
        findsOneWidget,
      );
      expect(find.text('Ongoing'), findsOneWidget);
      expect(find.text('Confirmed uptime: 1h 1m 1s'), findsOneWidget);
      expect(find.textContaining('Detected:'), findsOneWidget);
      expect(find.textContaining('Last checked:'), findsOneWidget);
      await tester.tap(find.byTooltip('Older history'));
      await tester.pumpAndSettle();
      expect(find.text('Grid down'), findsOneWidget);
      expect(find.text('Confirmed downtime: 1h 1m 1s'), findsOneWidget);
      expect(find.textContaining('Ended:'), findsOneWidget);
      expect(find.text('Page 2'), findsOneWidget);
      expect(pages, ['1', '2']);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 11));
      expect(pages, ['1', '2']);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
    'unknown-only history is empty and revoked access clears the view',
    (tester) async {
      var revoked = false;
      final api = Api(
        client: MockClient(
          (request) async => revoked
              ? http.Response(
                  jsonEncode({'detail': 'Solar access revoked'}),
                  403,
                )
              : http.Response(
                  jsonEncode({
                    'items': [period('unknown', ongoing: true)],
                    'has_more': false,
                  }),
                  200,
                ),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DeyeGridHistoryDialog(api: api, stationId: '123'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Monitoring unknown'), findsNothing);
      expect(
        find.textContaining('No grid up/down history recorded yet.'),
        findsOneWidget,
      );
      expect(find.text('Grid up'), findsNothing);
      expect(find.text('Grid down'), findsNothing);
      expect(find.textContaining('Confirmed downtime:'), findsNothing);
      revoked = true;
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(find.text('Solar access revoked'), findsOneWidget);
      expect(find.text('Monitoring unknown'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('empty history explains that old totals are preserved', (
    tester,
  ) async {
    final api = Api(
      client: MockClient(
        (request) async =>
            http.Response(jsonEncode({'items': [], 'has_more': false}), 200),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DeyeGridHistoryDialog(api: api, stationId: '123'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('No grid up/down history recorded yet.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
