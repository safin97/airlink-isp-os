import 'dart:async';
import 'dart:convert';

import 'package:airlink_isp_os/api.dart';
import 'package:airlink_isp_os/main.dart';
import 'package:airlink_isp_os/sas4_design.dart';
import 'package:airlink_isp_os/sas4_managers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> directory({
  int page = 1,
  String name = 'branch',
  bool empty = false,
}) => {
  'managers': empty
      ? []
      : [
          {
            'id': 7,
            'username': name,
            'name': 'Branch Manager',
            'enabled': false,
            'role': 'Reseller',
            'parent': 'regional',
            'balance': '1200.50',
            'loan_balance': '0',
            'users_count': 32,
            'phone': '0123456789',
          },
        ],
  'page': page,
  'last_page': empty ? 1 : 2,
  'total': empty ? 0 : 26,
};

Widget screen(Api api) => MaterialApp(
  home: Sas4Theme(
    child: Scaffold(
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Sas4Managers(api: api),
        ),
      ),
    ),
  ),
);

void main() {
  for (final width in [390.0, 1440.0]) {
    testWidgets(
      'manager directory searches, pages and opens details at $width',
      (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final requests = <Uri>[];
        final api = Api(
          client: MockClient((request) async {
            requests.add(request.url);
            expect(request.method, 'GET');
            expect(request.url.path, '/api/integrations/sas4/managers');
            return http.Response(
              jsonEncode(
                directory(
                  page: int.parse(request.url.queryParameters['page']!),
                  empty: request.url.queryParameters['search'] == 'missing',
                ),
              ),
              200,
            );
          }),
        );
        await tester.pumpWidget(screen(api));
        await tester.pumpAndSettle();
        expect(find.text('branch'), findsOneWidget);
        expect(find.text('Disabled'), findsOneWidget);
        expect(
          find.byType(DataTable),
          width < 800 ? findsNothing : findsOneWidget,
        );

        final detail = width < 800
            ? find.text('View details')
            : find.text('branch');
        await tester.ensureVisible(detail);
        await tester.tap(detail);
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(find.text('0123456789'), findsOneWidget);
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Next'));
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
        expect(requests.last.queryParameters['page'], '2');
        final field = find.byKey(const ValueKey('isp-manager-search'));
        await tester.ensureVisible(field);
        await tester.enterText(field, 'branch');
        await tester.pump(const Duration(milliseconds: 450));
        await tester.pumpAndSettle();
        expect(requests.last.queryParameters, {
          'page': '1',
          'count': '25',
          'search': 'branch',
        });
        await tester.ensureVisible(find.text('Next'));
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
        expect(requests.last.queryParameters['search'], 'branch');
        await tester.ensureVisible(field);
        await tester.enterText(field, 'missing');
        await tester.pump(const Duration(milliseconds: 450));
        await tester.pumpAndSettle();
        expect(find.text('No managers match your search.'), findsOneWidget);
        await tester.tap(find.byTooltip('Clear search'));
        await tester.pumpAndSettle();
        expect(requests.last.queryParameters['search'], '');
        expect(find.text('branch'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'old responses do not replace search results and failures offer retry',
    (tester) async {
      final first = Completer<http.Response>();
      var count = 0;
      var fail = false;
      final api = Api(
        client: MockClient((request) async {
          count++;
          if (count == 1) return first.future;
          if (fail) {
            return http.Response(
              '{"detail":"AirLink manager permission denied"}',
              502,
            );
          }
          return http.Response(jsonEncode(directory(name: 'new-result')), 200);
        }),
      );
      await tester.pumpWidget(screen(api));
      await tester.pump();
      await tester.enterText(
        find.byKey(const ValueKey('isp-manager-search')),
        'new',
      );
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      first.complete(
        http.Response(jsonEncode(directory(name: 'stale-result')), 200),
      );
      await tester.pumpAndSettle();
      expect(find.text('new-result'), findsOneWidget);
      expect(find.text('stale-result'), findsNothing);
      fail = true;
      await tester.tap(find.byTooltip('Refresh managers'));
      await tester.pumpAndSettle();
      expect(find.text('AirLink manager permission denied'), findsOneWidget);
      expect(find.text('No managers available.'), findsNothing);
      expect(find.text('new-result'), findsNothing);
      fail = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('new-result'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'ISP navigation opens Radius managers and retains local Managers',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const user = {
        'role': 'manager',
        'username': 'Operator',
        'sections': ['isp_card', 'managers'],
      };
      final requests = <String>[];
      final api = Api(
        client: MockClient((request) async {
          requests.add(request.url.path);
          Object body = [];
          if (request.url.path == '/api/auth/me') {
            body = user;
          } else if (request.url.path == '/api/integrations/sas4') {
            body = {'configured': true};
          } else if (request.url.path == '/api/integrations/sas4/dashboard') {
            body = {};
          } else if (request.url.path == '/api/integrations/sas4/managers') {
            body = directory();
          }
          return http.Response(jsonEncode(body), 200);
        }),
      )..user = user;
      await tester.pumpWidget(
        MaterialApp(
          home: Operations(api: api, logout: () async {}),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListTile, 'Managers'), findsNWidgets(2));
      await tester.tap(find.byKey(const ValueKey('isp-card-managers')));
      await tester.pumpAndSettle();
      expect(find.text('ISP Card / Managers'), findsOneWidget);
      expect(find.text('branch'), findsOneWidget);
      expect(requests, contains('/api/integrations/sas4/managers'));
      await tester.tap(find.widgetWithText(ListTile, 'Dashboard'));
      await tester.pumpAndSettle();
      expect(find.text('ISP Card / Dashboard'), findsOneWidget);
      expect(find.byType(Sas4Managers), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
