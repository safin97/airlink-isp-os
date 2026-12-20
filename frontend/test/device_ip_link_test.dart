import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:url_launcher/link.dart';
import 'package:airlink_isp_os/api.dart';
import 'package:airlink_isp_os/device_ip_link.dart';
import 'package:airlink_isp_os/online_device_dialog.dart';
import 'package:airlink_isp_os/sas4_clients.dart';

void main() {
  test('only plain IP addresses become device links', () {
    expect(deviceWebUri('10.0.0.1').toString(), 'http://10.0.0.1');
    expect(deviceWebUri(' 10.0.0.1 ').toString(), 'http://10.0.0.1');
    expect(deviceWebUri('2001:db8::1').toString(), 'http://[2001:db8::1]');
    for (final value in [
      null,
      '',
      '—',
      '10.0.0.999',
      'example.com',
      '10.0.0.1@example.com',
      'javascript:alert(1)',
    ]) {
      expect(deviceWebUri(value), isNull, reason: '$value');
    }
  });

  testWidgets('device login needs the permission; manual form without saved', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final paths = <String>[];
    final api = Api(
      client: MockClient((request) async {
        paths.add(request.url.path);
        if (request.url.path == '/api/integrations/sas4') {
          return http.Response('{"configured":true}', 200);
        }
        return http.Response(
          jsonEncode({
            'clients': [
              {'username': 'ali', 'online': true, 'ip_address': '10.0.0.1'},
            ],
            'total': 1,
            'page': 1,
            'last_page': 1,
            'collection_status': 'available',
          }),
          200,
        );
      }),
    );
    for (final sections in [
      ['isp_card'],
      ['isp_card', 'online_device_login'],
    ]) {
      api.user = {
        'role': 'manager',
        'sections': sections,
        'editable_sections': [],
      };
      final allowed = sections.length == 2;
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(allowed),
          home: Scaffold(
            body: SingleChildScrollView(
              child: Sas4Clients(
                api: api,
                showDashboard: false,
                showOnline: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byTooltip('Log in to device'),
        allowed ? findsOneWidget : findsNothing,
      );
      expect(find.byTooltip('Open device in a new tab'), findsOneWidget);
    }
    await tester.tap(find.byTooltip('Log in to device'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('device-username')), findsOneWidget);
    expect(paths.where((path) => path.contains('device-')), isEmpty);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  for (final width in [1600.0, 390.0]) {
    testWidgets(
      'online user IP opens a tab, icon opens device login at $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final logins = <dynamic>[];
        final api = Api(
          client: MockClient((request) async {
            if (request.url.path.endsWith('/device-login-profiles')) {
              return http.Response('[]', 200);
            }
            if (request.url.path.endsWith('/online-device/login')) {
              logins.add(jsonDecode(request.body));
              return http.Response('{"detail":"Device login rejected."}', 502);
            }
            if (request.url.path == '/api/integrations/sas4') {
              return http.Response('{"configured":true}', 200);
            }
            return http.Response(
              jsonEncode({
                'clients': [
                  for (final ip in ['10.0.0.1', null])
                    {
                      'username': 'user-$ip',
                      'session_id': 90,
                      'online': true,
                      'ip_address': ip,
                      'telemetry_status': 'available',
                      'ethernet_links': [],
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
              body: SingleChildScrollView(
                child: Sas4Clients(
                  api: api,
                  showDashboard: false,
                  showOnline: true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final link = tester.widget<Link>(find.byType(Link));
        expect(link.uri.toString(), 'http://10.0.0.1');
        expect(link.target, LinkTarget.blank);
        expect(
          find.descendant(
            of: find.byType(Link),
            matching: find.text('10.0.0.1'),
          ),
          findsOneWidget,
        );
        await tester.ensureVisible(find.byTooltip('Log in to device'));
        await tester.tap(find.byTooltip('Log in to device'));
        await tester.pumpAndSettle();
        expect(find.byType(OnlineDeviceDialog), findsOneWidget);
        expect(logins, isEmpty, reason: 'no login before Connect');
        await tester.tap(find.byType(DropdownButtonFormField<String>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Temporary username and password').last);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('device-username')),
          'admin',
        );
        await tester.enterText(
          find.byKey(const ValueKey('device-password')),
          'device-secret',
        );
        await tester.tap(find.text('Connect'));
        await tester.pumpAndSettle();
        expect(logins.single['ip_address'], '10.0.0.1');
        expect(logins.single['username'], 'user-10.0.0.1');
        expect(logins.single['session_id'], '90');
        expect(logins.single['login']['username'], 'admin');
        expect(find.textContaining('Device login rejected.'), findsOneWidget);
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
        expect(find.byType(OnlineDeviceDialog), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
