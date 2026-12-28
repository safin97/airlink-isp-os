import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:airlink_isp_os/api.dart';
import 'package:airlink_isp_os/sas4_clients.dart';
import 'package:airlink_isp_os/sas4_connection.dart';

void main() {
  testWidgets('Online users page size preserves search and refresh size', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final requests = <Uri>[];
    final api = Api(
      client: MockClient((request) async {
        if (request.url.path == '/api/integrations/sas4') {
          return http.Response('{"configured":true}', 200);
        }
        requests.add(request.url);
        return http.Response(
          jsonEncode({
            'clients': [],
            'total': 100,
            'page': int.parse(request.url.queryParameters['page']!),
            'last_page': 10,
            'collection_status': 'available',
          }),
          200,
        );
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
    expect(requests.last.queryParameters['count'], '10');
    await tester.enterText(find.byType(TextField), 'Ali');
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(requests.last.queryParameters['page'], '2');
    await tester.tap(find.byKey(const ValueKey('online-users-page-size')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('50').last);
    await tester.pumpAndSettle();
    expect(requests.last.queryParameters, {
      'page': '1',
      'search': 'Ali',
      'count': '50',
    });
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(requests.last.queryParameters['count'], '50');
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(requests.last.queryParameters, {
      'page': '2',
      'search': 'Ali',
      'count': '50',
    });
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(requests.last.queryParameters, {
      'page': '1',
      'search': '',
      'count': '50',
    });
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
    expect(find.byTooltip('Clear search'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Online users speed selects only the vendor port, including retained readings',
    (tester) async {
      tester.view.physicalSize = const Size(2400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var hasPrimary = true;
      final api = Api(
        client: MockClient((request) async {
          if (request.url.path == '/api/integrations/sas4') {
            return http.Response('{"configured":true}', 200);
          }
          return http.Response(
            jsonEncode({
              'clients': [
                for (final vendor in ['mikrotik', 'ubiquiti_ac'])
                  {
                    'username': vendor,
                    'online': true,
                    'detected_vendor': vendor,
                    'telemetry_status': 'available',
                    'telemetry_refreshing': true,
                    'ethernet_links': [
                      if (hasPrimary || vendor != 'mikrotik')
                        {'name': 'ether1', 'speed_mbps': 1000},
                      {'name': 'ether2', 'speed_mbps': 10},
                      if (hasPrimary || vendor == 'mikrotik')
                        {'name': 'eth0', 'speed_mbps': 100},
                      {'name': 'eth1', 'speed_mbps': 10},
                    ],
                  },
              ],
              'total': 2,
              'page': 1,
              'last_page': 1,
              'collection_status': 'available',
            }),
            200,
          );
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
      expect(find.text('ether1: 1 Gbps'), findsOneWidget);
      expect(find.text('eth0: 100 Mbps'), findsOneWidget);
      expect(find.textContaining('ether2:'), findsNothing);
      expect(find.textContaining('eth1:'), findsNothing);
      hasPrimary = false;
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.textContaining('ether1:'), findsNothing);
      expect(find.textContaining('eth0:'), findsNothing);
      expect(find.textContaining('ether2:'), findsNothing);
      expect(find.textContaining('eth1:'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('background warmup, stale results and recovery are explicit', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var status = 'warming';
    final api = Api(
      client: MockClient((request) async {
        if (request.url.path == '/api/integrations/sas4') {
          return http.Response('{"configured":true}', 200);
        }
        final ready = status == 'stale' || status == 'available';
        return http.Response(
          jsonEncode({
            'clients': ready
                ? [
                    {
                      'username': 'cached-customer',
                      'online': true,
                      'ip_address': '10.0.0.1',
                      'signal_dbm': -60,
                      'ssid': 'North',
                      'telemetry_status': 'available',
                      'ethernet_links': [],
                    },
                  ]
                : [],
            'total': ready ? 1 : null,
            'page': 1,
            'last_page': 1,
            'fetched_at': ready ? '2026-11-09T10:00:00+00:00' : null,
            'collection_status': status,
          }),
          200,
        );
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
    expect(
      find.textContaining('Collecting online sessions in the background'),
      findsOneWidget,
    );
    expect(find.text('0 online users'), findsNothing);
    expect(find.text('null online users'), findsNothing);
    expect(find.text('No users match this search.'), findsNothing);
    status = 'stale';
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('cached-customer'), findsOneWidget);
    expect(
      find.textContaining('Background refresh is delayed'),
      findsOneWidget,
    );
    status = 'unavailable';
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('cached-customer'), findsNothing);
    expect(
      find.textContaining('Online sessions are temporarily unavailable'),
      findsOneWidget,
    );
    status = 'available';
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('cached-customer'), findsOneWidget);
    expect(find.text('1 online users'), findsOneWidget);
    expect(find.textContaining('Background refresh is delayed'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'dashboard, users, online users, pagination and automatic refresh',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final requests = <http.Request>[];
      bool configured = false;
      final api = Api(
        client: MockClient((request) async {
          requests.add(request);
          if (request.method == 'PUT') configured = true;
          if (request.url.path.endsWith('/dashboard')) {
            return http.Response(
              jsonEncode({
                'total_users': 120,
                'active_users': 100,
                'online_users': 80,
                'expired_users': 20,
                'about_to_expire': 7,
                'balance': '1250.50',
                'reward_points': 42,
                'warnings': [],
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/clients') ||
              request.url.path.endsWith('/online')) {
            final page = int.parse(request.url.queryParameters['page']!);
            return http.Response(
              jsonEncode({
                'clients': [
                  {
                    'username': request.url.path.endsWith('/online')
                        ? 'online-$page'
                        : 'client-$page',
                    'name': 'Client $page',
                    'profile': '20 Mbps',
                    'status': 'online',
                    'ethernet_links': page == 1
                        ? [
                            {'name': 'eth0', 'speed_mbps': 1000},
                          ]
                        : [],
                    'signal_dbm': page == 1 ? -62 : null,
                    'ssid': page == 1 ? 'AirLink-test' : null,
                  },
                ],
                'total': 2,
                'page': page,
                'last_page': 2,
                'per_page': 1,
                'fetched_at': '2026-11-02T10:00:00Z',
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({
              'configured': configured,
              'server_url': 'http://airlinkcom.online',
              'username': '',
              'has_password': false,
            }),
            200,
          );
        }),
      )..user = {'role': 'manager'};
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: Sas4Connection(api: api)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).at(0), 'sas-reader');
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'test-credential',
      );
      await tester.tap(find.text('Save AirLink connection'));
      await tester.pumpAndSettle();
      final save = requests.singleWhere((request) => request.method == 'PUT');
      expect(jsonDecode(save.body), {
        'username': 'sas-reader',
        'password': 'test-credential',
      });
      expect(
        tester
            .widget<TextFormField>(find.byType(TextFormField).at(1))
            .controller!
            .text,
        isEmpty,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: Sas4Clients(api: api)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(TextFormField), findsNothing);
      expect(find.text('AirLink connection'), findsNothing);
      for (final label in [
        'Total users',
        'Active users',
        'Online users',
        'Expired users',
        'About to expire',
        'Balance',
        'Reward points',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      for (final value in ['120', '100', '80', '20', '7', '1,250.50', '42']) {
        expect(find.text(value), findsOneWidget);
      }
      final beforeDashboardRefresh = requests
          .where((r) => r.url.path.endsWith('/dashboard'))
          .length;
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(
        requests.where((r) => r.url.path.endsWith('/dashboard')).length,
        beforeDashboardRefresh + 1,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Sas4Clients(
                key: const ValueKey('users'),
                api: api,
                showDashboard: false,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Users list'), findsOneWidget);
      expect(find.text('client-1'), findsOneWidget);
      expect(find.text('20 Mbps'), findsOneWidget);
      expect(find.text('Page 1 of 2'), findsOneWidget);
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('client-2'), findsOneWidget);
      expect(find.text('Ethernet speed'), findsNothing);
      expect(find.text('Signal'), findsNothing);
      expect(find.text('Page 2 of 2'), findsOneWidget);
      final beforeRefresh = requests
          .where((r) => r.url.path.endsWith('/clients'))
          .length;
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(
        requests.where((r) => r.url.path.endsWith('/clients')).length,
        beforeRefresh + 1,
      );
      expect(requests.last.url.queryParameters['page'], '2');
      expect(find.text('client-2'), findsOneWidget);
      expect(find.text('Ethernet speed'), findsNothing);
      expect(find.text('Signal'), findsNothing);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Sas4Clients(
                key: const ValueKey('online'),
                api: api,
                showDashboard: false,
                showOnline: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('online-1'), findsOneWidget);
      expect(find.text('Device access'), findsNothing);
      expect(find.text('Connection'), findsNothing);
      expect(find.text('Open device'), findsNothing);
      expect(find.text('Ethernet speed'), findsOneWidget);
      expect(find.text('Signal'), findsOneWidget);
      expect(find.text('eth0: 1 Gbps'), findsOneWidget);
      expect(find.text('-62 dBm'), findsOneWidget);
      expect(find.text('SSID'), findsOneWidget);
      expect(find.text('AirLink-test'), findsOneWidget);
      expect(find.text('client-2'), findsNothing);
      await tester.enterText(find.byType(TextField), 'Ali');
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      expect(requests.last.url.path, endsWith('/online'));
      expect(requests.last.url.queryParameters['search'], 'Ali');
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(requests.last.url.path, endsWith('/online'));
      expect(requests.last.url.queryParameters['search'], 'Ali');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'background refresh preserves controls and ignores stale responses',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final pending = <Completer<http.Response>>[];
      int calls = 0;
      http.Response users(String name, String timestamp) => http.Response(
        jsonEncode({
          'clients': [
            {'username': name, 'profile': '20 Mbps'},
          ],
          'total': 1,
          'page': 1,
          'last_page': 1,
          'fetched_at': timestamp,
        }),
        200,
      );
      final api = Api(
        client: MockClient((request) async {
          if (request.url.path.endsWith('/user-actions')) {
            return http.Response('{"actions":{},"bulk_actions":[]}', 200);
          }
          if (request.url.path.endsWith('/sas4')) {
            return http.Response('{"configured":true}', 200);
          }
          calls++;
          if (calls == 1) return users('original', '2026-11-02T10:00:00Z');
          if (request.url.queryParameters['search'] == 'Ali') {
            return users('Ali', '2026-11-02T10:02:00Z');
          }
          final response = Completer<http.Response>();
          pending.add(response);
          return response.future;
        }),
      )..user = {'role': 'manager'};
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Sas4Clients(api: api, showDashboard: false),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final initialRow = tester.widget(find.text('original'));
      await tester.enterText(find.byType(TextField), 'draft');
      final editable = tester.state<EditableTextState>(
        find.descendant(
          of: find.byType(TextField),
          matching: find.byType(EditableText),
        ),
      );
      await tester.pump(const Duration(seconds: 5));
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(tester.widget<TextField>(find.byType(TextField)).enabled, isTrue);
      expect(editable.widget.focusNode.hasFocus, isTrue);
      expect(find.text('original'), findsOneWidget);
      pending.removeAt(0).complete(users('original', '2026-11-02T10:01:00Z'));
      await tester.pumpAndSettle();
      expect(
        identical(tester.widget(find.text('original')), initialRow),
        isTrue,
      );
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'draft',
      );
      await tester.pump(const Duration(seconds: 5));
      pending.removeAt(0).complete(users('changed', '2026-11-02T10:01:30Z'));
      await tester.pumpAndSettle();
      expect(find.text('changed'), findsOneWidget);
      expect(editable.widget.focusNode.hasFocus, isTrue);
      await tester.pump(const Duration(seconds: 5));
      await tester.enterText(find.byType(TextField), 'Ali');
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      expect(find.text('Ali'), findsWidgets);
      pending.removeAt(0).complete(users('stale', '2026-11-02T10:01:45Z'));
      await tester.pumpAndSettle();
      expect(find.text('stale'), findsNothing);
      expect(find.text('Ali'), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('technician cannot fetch AirLink credentials or client data', (
    tester,
  ) async {
    final api = Api(
      client: MockClient((request) async {
        fail('Unexpected AirLink request for a technician');
      }),
    )..user = {'role': 'technician'};
    await tester.pumpWidget(MaterialApp(home: Sas4Clients(api: api)));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Manager access is required to connect and view AirLink clients.',
      ),
      findsOneWidget,
    );
  });
}
