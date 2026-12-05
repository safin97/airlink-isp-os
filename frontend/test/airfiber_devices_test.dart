import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:airlink_isp_os/api.dart';
import 'package:airlink_isp_os/main.dart';
import 'live_socket_fixture.dart';

void main() {
  for (final model in ['AF60-LR', 'AF-5X', 'AF-4X']) {
    for (final automatic in [false, true]) {
      testWidgets('$model signal, link name and eth0 (auto: $automatic)', (
        tester,
      ) async {
        await tester.binding.setSurfaceSize(const Size(2200, 1100));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final socket = FakeSocket();
        final device = <String, dynamic>{
          'id': 'af',
          'name': '$model Roof',
          'tower_id': 'north',
          'vendor': automatic ? 'generic' : 'ubiquiti_airfiber',
          'detected_vendor': 'ubiquiti_airfiber',
          'vendor_label': 'Ubiquiti airFiber',
          'ip_address': '192.0.2.60',
          'status': 'online',
          'telemetry': {
            'wireless_ssids': ['North backhaul'],
            'signal_dbm': -61,
            'ethernet_links': [
              {'name': 'eth0', 'speed_mbps': 1000},
              {'name': 'ether1', 'speed_mbps': 100},
            ],
          },
        };
        final fixtures = {
          '/api/towers': [
            {'id': 'north', 'name': 'North', 'status': 'online'},
          ],
          '/api/devices': [device],
          '/api/dashboard': <String, dynamic>{},
          '/api/devices/af/ethernet-ports': {
            'supported': true,
            'ports': [],
            'poll_interval': 60,
          },
        };
        final api =
            Api(
                client: MockClient(
                  (r) async => http.Response(
                    jsonEncode(fixtures[r.url.path] ?? []),
                    200,
                  ),
                ),
                liveConnector: (uri, token) => socket,
              )
              ..user = {'username': 'viewer', 'role': 'viewer'}
              ..token = 'token';
        await tester.pumpWidget(
          MaterialApp(
            home: Operations(api: api, logout: () async {}),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ListTile, 'NOC Screen'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('North').first);
        await tester.pumpAndSettle();
        void readings() {
          expect(find.text('Wireless SSID / Signal'), findsOneWidget);
          expect(find.text('North backhaul'), findsOneWidget);
          expect(find.text('-61 dBm'), findsOneWidget);
          expect(find.text('Ethernet speed'), findsOneWidget);
          expect(find.text('eth0: 1000 Mbps'), findsOneWidget);
          expect(find.text('ether1: 100 Mbps'), findsNothing);
        }

        readings();
        device['status'] = 'offline';
        device['telemetry_stale_fields'] = [
          'wireless_ssids',
          'signal_dbm',
          'ethernet_links',
        ];
        socket.controller.add({
          'type': 'patch',
          'rows': {
            'devices': [device],
          },
        });
        await tester.pumpAndSettle();
        readings();
        expect(find.text('Last known readings'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('ethernet-ports-af')));
        await tester.pumpAndSettle();
        expect(find.text('Ethernet ports — $model Roof'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      });
    }
  }
}
