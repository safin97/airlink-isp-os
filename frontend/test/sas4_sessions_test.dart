import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:airlink_isp_os/api.dart';
import 'package:airlink_isp_os/sas4_sessions.dart';
import 'package:airlink_isp_os/sas4_clients.dart';

Map<String, dynamic> page({
  String state = 'available',
  int page = 1,
  bool history = true,
}) => {
  'sessions': [
    {
      'accounting_id': history ? 'history-$page' : 'current',
      'session_state': history ? 'ended' : 'active',
      'started_at': '2026-12-16 10:00:00',
      'ended_at': history ? '2026-12-16 11:00:00' : null,
      'duration_seconds': 3600,
      'download_bytes': 1048576,
      'upload_bytes': 0,
      'ip_address': '192.0.2.9',
      'mac_address': '00:11:22:33:44:55',
      'nas_ip': '192.0.2.1',
      'nas_port': 'pppoe-1',
      'profile': '20 Mbps',
      'signal_dbm': -61,
      'ssid': 'AirLink North',
      'ethernet_links': [
        {'name': 'ether1', 'speed_mbps': 1000},
      ],
      'telemetry_collected_at': '2026-12-16T10:50:00Z',
      if (history) 'termination_cause': 'User-Request',
    },
  ],
  'total': history ? 11 : 1,
  'page': page,
  'last_page': history ? 2 : 1,
  'collection_status': state,
  'fetched_at': '2026-12-16T11:00:00Z',
};

Future<void> show(WidgetTester tester, Api api, {double width = 1200}) async {
  tester.view.physicalSize = Size(width, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(child: Sas4Sessions(api: api, userId: 7)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'mobile history shows accounting data and saved device readings',
    (tester) async {
      final api = Api(
        client: MockClient((request) async {
          expect(request.url.path, '/api/integrations/sas4/users/7/sessions');
          expect(request.url.queryParameters['view'], 'history');
          return http.Response(jsonEncode(page()), 200);
        }),
      )..user = {'role': 'owner'};
      await show(tester, api, width: 390);
      expect(find.text('Ended'), findsNWidgets(2));
      expect(find.text('Current sessions'), findsNothing);
      for (final text in [
        '-61 dBm',
        'AirLink North',
        'ether1: 1 Gbps',
        '1.00 MiB',
        '0 B',
        '1h 0m 0s',
        '192.0.2.9',
        'pppoe-1',
      ]) {
        expect(find.text(text), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'history paginates independently and does not auto-refresh history',
    (tester) async {
      final calls = <Uri>[];
      final api = Api(
        client: MockClient((request) async {
          calls.add(request.url);
          return http.Response(
            jsonEncode(
              page(
                history: request.url.queryParameters['view'] == 'history',
                page: int.parse(request.url.queryParameters['page']!),
              ),
            ),
            200,
          );
        }),
      )..user = {'role': 'owner'};
      await show(tester, api);
      expect(find.text('Current sessions'), findsNothing);
      expect(find.text('User-Request'), findsOneWidget);
      expect(find.text('Session current'), findsNothing);
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(calls.last.queryParameters, {
        'view': 'history',
        'page': '2',
        'count': '10',
      });
      expect(find.text('Session history-2'), findsOneWidget);
      final before = calls.length;
      await tester.pump(const Duration(seconds: 31));
      expect(calls.length, before);
      await tester.tap(find.text('Refresh sessions'));
      await tester.pumpAndSettle();
      expect(calls.last.queryParameters['page'], '2');
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('unavailable history never appears as an empty history', (
    tester,
  ) async {
    var state = 'warming';
    final api = Api(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'sessions': [],
            'total': state == 'available' ? 0 : null,
            'last_page': 1,
            'collection_status': state,
          }),
          200,
        ),
      ),
    )..user = {'role': 'owner'};
    await show(tester, api);
    expect(find.textContaining('Loading session history.'), findsOneWidget);
    expect(find.text('No connection history on this page.'), findsNothing);
    state = 'unavailable';
    await tester.tap(find.text('Refresh sessions'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Session history is unavailable.'),
      findsOneWidget,
    );
    expect(find.text('No connection history on this page.'), findsNothing);
    state = 'available';
    await tester.tap(find.text('Refresh sessions'));
    await tester.pumpAndSettle();
    expect(find.text('No connection history on this page.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('refresh failure and lost permission clear session data', (
    tester,
  ) async {
    var code = 200;
    final api = Api(
      client: MockClient(
        (_) async => http.Response(
          code == 200
              ? jsonEncode(page())
              : '{"detail":"Sessions access denied"}',
          code,
        ),
      ),
    )..user = {'role': 'owner'};
    await show(tester, api);
    code = 502;
    await tester.tap(find.text('Refresh sessions'));
    await tester.pumpAndSettle();
    expect(find.text('Session history-1'), findsNothing);
    code = 403;
    await tester.tap(find.text('Refresh sessions'));
    await tester.pumpAndSettle();
    expect(find.text('Session history-1'), findsNothing);
    expect(find.text('Sessions access denied'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'late history response after leaving does not update a disposed view',
    (tester) async {
      final pending = Completer<http.Response>();
      final api = Api(client: MockClient((_) => pending.future))
        ..user = {'role': 'owner'};
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: Sas4Sessions(api: api, userId: 7)),
        ),
      );
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      pending.complete(http.Response(jsonEncode(page()), 200));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'history without saved readings keeps device fields unavailable',
    (tester) async {
      final result = page();
      final row = (result['sessions'] as List).first as Map;
      row.remove('signal_dbm');
      row.remove('ssid');
      row.remove('ethernet_links');
      final api = Api(
        client: MockClient((_) async => http.Response(jsonEncode(result), 200)),
      );
      await show(tester, api);
      for (final label in ['Signal', 'SSID', 'Ethernet speed']) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('Unavailable'), findsNWidgets(3));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('Online users can open sessions through subscriber details', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final paths = <String>[];
    final api = Api(
      client: MockClient((request) async {
        paths.add(request.url.path);
        final path = request.url.path;
        if (path.endsWith('/sessions')) {
          return http.Response(jsonEncode(page()), 200);
        }
        if (path.endsWith('/users/7')) {
          return http.Response(
            '{"id":7,"username":"subscriber","fields":[],"can_view_sessions":true}',
            200,
          );
        }
        if (path.endsWith('/online')) {
          return http.Response(
            '{"clients":[{"id":7,"username":"subscriber"}],"total":1,"page":1,"last_page":1}',
            200,
          );
        }
        return http.Response('{"configured":true}', 200);
      }),
    )..user = {'role': 'owner'};
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Sas4Clients(api: api, showDashboard: false, showOnline: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sessions'), findsNothing);
    expect(find.text('Status'), findsNothing);
    await tester.tap(find.text('subscriber'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('View profile'));
    await tester.pumpAndSettle();
    final sessions = find.text('Sessions');
    await tester.ensureVisible(sessions);
    await tester.tap(sessions);
    await tester.pumpAndSettle();
    expect(find.text('Current sessions'), findsNothing);
    expect(find.text('History'), findsOneWidget);
    expect(paths, contains('/api/integrations/sas4/users/7/sessions'));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
