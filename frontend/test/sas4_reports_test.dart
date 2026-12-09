import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:airlink_isp_os/api.dart';
import 'package:airlink_isp_os/main.dart';
import 'package:airlink_isp_os/sas4_reports.dart';

void main() {
  test('activation chart excludes rollups and invalid counts', () {
    final entries = sas4ActivationEntries([
      {'period': '2026-12-01', 'profile': 'Home', 'activations': 12},
      {'period': '2026-12-01', 'profile': 'Business', 'activations': '3'},
      {'period': '2026-12-01', 'profile': 'Total', 'activations': 15},
      {'period': 'Total', 'profile': 'Home', 'activations': 12},
      {'period': 'Total', 'profile': 'Total', 'activations': 15},
      {'period': '2026-12-02', 'profile': 'Home', 'activations': -1},
      {'period': '2026-12-02', 'profile': 'Home', 'activations': 'NaN'},
      {'profile': 'Home', 'activations': 100},
    ]);
    expect(entries.map((e) => e.count), [12, 3]);
    expect(entries.first.label, '2026-12-01 · Home');
    expect(sas4ActivationEntries([]), isEmpty);
  });

  testWidgets(
    'ISP Card reports load, paginate and switch statistics and transfers',
    (tester) async {
      tester.view.physicalSize = const Size(1500, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final requests = <Uri>[];
      var fail = false;
      final api = Api(
        client: MockClient((r) async {
          requests.add(r.url);
          final path = r.url.path;
          if (path == '/api/integrations/sas4/reports') {
            return http.Response(
              jsonEncode([
                {'id': 'activations', 'name': 'Activations'},
                {
                  'id': 'activation-statistics',
                  'name': 'Activation statistics',
                },
                {'id': 'money-transfers', 'name': 'Money Transfers'},
                {'id': 'system-cards', 'name': 'System Cards'},
              ]),
              200,
            );
          }
          if (path.endsWith('/reports/managers')) {
            return http.Response(
              '[{"id":7,"username":"regional-manager"},{"id":8,"username":"branch-manager"}]',
              200,
            );
          }
          if (path.contains('/reports/')) {
            if (fail) {
              return http.Response(
                jsonEncode({'detail': 'AirLink permission denied'}),
                502,
              );
            }
            if (path.endsWith('/system-cards')) {
              return http.Response(
                jsonEncode({
                  'columns': [
                    {'key': 'series', 'label': 'Series'},
                    {'key': 'type', 'label': 'Type'},
                    {'key': 'suspended', 'label': 'Suspended'},
                  ],
                  'rows': [
                    {'series': 'SERIES-A', 'type': 0, 'suspended': 1},
                  ],
                  'total': 26,
                  'page': int.parse(r.url.queryParameters['page']!),
                  'last_page': 2,
                }),
                200,
              );
            }
            return http.Response(
              jsonEncode({
                'columns': [
                  {'key': 'name', 'label': 'Username'},
                ],
                'rows': [
                  {'name': 'record-${r.url.queryParameters['page']}'},
                ],
                'total': 26,
                'page': int.parse(r.url.queryParameters['page']!),
                'last_page': 2,
              }),
              200,
            );
          }
          if (path == '/api/card-system/radius') {
            return http.Response(
              '{"rows":[],"columns":[],"total":0,"page":1,"last_page":1,"actions":{}}',
              200,
            );
          }
          if (path == '/api/card-system') {
            return http.Response('{"items":[],"total":0}', 200);
          }
          if (path == '/api/integrations/sas4') {
            return http.Response('{"configured":false}', 200);
          }
          return http.Response(path == '/api/dashboard' ? '{}' : '[]', 200);
        }),
      )..user = {'username': 'owner', 'role': 'owner'};
      await tester.pumpWidget(
        MaterialApp(
          home: Operations(api: api, logout: () async {}),
        ),
      );
      await tester.pumpAndSettle();
      expect(pages, contains('Card System'));
      expect(find.widgetWithText(ListTile, 'Card System'), findsOneWidget);
      await tester.tap(find.widgetWithText(ListTile, 'Card System'));
      await tester.pumpAndSettle();
      expect(
        find.text('Live cards from your saved AirLink Radius connection.'),
        findsOneWidget,
      );
      expect(
        requests.map((uri) => uri.path),
        contains('/api/card-system/radius'),
      );
      expect(
        tester
            .widget<ListTile>(find.widgetWithText(ListTile, 'Card System'))
            .selected,
        isTrue,
      );
      await tester.tap(find.widgetWithText(ListTile, 'ISP Card'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('isp-card-system')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('isp-card-reports')));
      await tester.pumpAndSettle();
      expect(find.text('AirLink Reports'), findsOneWidget);
      expect(find.text('record-1'), findsOneWidget);
      Future<void> choose(String text, {bool last = false}) async {
        final fields = find.byType(DropdownButtonFormField<String>);
        await tester.tap(last ? fields.last : fields.first);
        await tester.pumpAndSettle();
        await tester.tap(find.text(text).last);
        await tester.pumpAndSettle();
      }

      expect(requests.last.path, endsWith('/activation-statistics'));
      expect(requests.last.queryParameters['period'], 'monthly');
      await choose('Activations');
      await tester.enterText(
        find.byKey(const ValueKey('sas4-report-search')),
        'alice',
      );
      expect(find.text('Apply'), findsNothing);
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      expect(requests.last.queryParameters['search'], 'alice');
      final managerField = find.byKey(const ValueKey('sas4-report-manager'));
      final beforeSearch = requests.length;
      await tester.enterText(managerField, 'g');
      await tester.pumpAndSettle();
      expect(find.text('regional-manager'), findsNothing);
      await tester.enterText(managerField, 'GI');
      await tester.pumpAndSettle();
      expect(find.text('regional-manager'), findsOneWidget);
      expect(find.text('branch-manager'), findsNothing);
      expect(requests.length, beforeSearch);

      await tester.tap(find.text('regional-manager').last);
      await tester.pumpAndSettle();
      expect(requests.last.queryParameters['manager_id'], '7');
      await tester.tap(find.byTooltip('Next page'));
      await tester.pumpAndSettle();
      expect(find.text('record-2'), findsOneWidget);
      expect(requests.last.queryParameters['search'], 'alice');
      await choose('Activation statistics');
      expect(requests.last.path, endsWith('/activation-statistics'));
      expect(requests.last.queryParameters['period'], 'monthly');
      await choose('Daily', last: true);
      expect(requests.last.queryParameters['period'], 'daily');
      expect(requests.last.queryParameters['manager_id'], '7');
      expect(find.byKey(const ValueKey('sas4-report-search')), findsNothing);
      await choose('Monthly', last: true);
      expect(requests.last.queryParameters['period'], 'monthly');
      final monthField = find.byType(DropdownButtonFormField<int>).first;
      expect(
        tester.getTopLeft(monthField).dx,
        lessThan(
          tester
              .getTopLeft(find.byType(DropdownButtonFormField<String>).last)
              .dx,
        ),
      );
      await tester.tap(monthField);
      await tester.pumpAndSettle();
      await tester.tap(find.text('2').last);
      await tester.pumpAndSettle();
      expect(requests.last.queryParameters['month'], '2');
      expect(requests.last.queryParameters['page'], '1');

      await choose('Money Transfers');
      expect(requests.last.queryParameters['operation'], 'deposit');
      await choose('Withdrawal', last: true);
      expect(requests.last.queryParameters['operation'], 'withdrawal');
      expect(requests.last.queryParameters['manager_id'], '7');
      fail = true;
      await choose('Deposit', last: true);
      expect(find.text('AirLink permission denied'), findsOneWidget);
      expect(find.text('No records found for these filters.'), findsNothing);
      fail = false;
      await tester.tap(find.byTooltip('All managers'));
      await tester.pumpAndSettle();
      expect(requests.last.queryParameters['manager_id'], '-1');
      await choose('System Cards');
      expect(requests.last.path, endsWith('/system-cards'));
      expect(find.text('SERIES-A'), findsOneWidget);
      expect(find.text('Refill Card'), findsOneWidget);
      expect(find.text('Yes'), findsOneWidget);
      expect(find.text('From date'), findsNothing);
      expect(find.text('To date'), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('sas4-report-search')),
        'SERIES',
      );
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      expect(requests.last.queryParameters['search'], 'SERIES');
      await tester.tap(find.byTooltip('Next page'));
      await tester.pumpAndSettle();
      expect(requests.last.queryParameters['page'], '2');
      expect(requests.last.queryParameters['search'], 'SERIES');
      final beforeRefresh = requests.length;
      await tester.pump(const Duration(seconds: 15));
      await tester.pumpAndSettle();
      expect(requests.length, greaterThan(beforeRefresh));
      expect(requests.last.queryParameters['page'], '2');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
