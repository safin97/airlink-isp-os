import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:airlink_isp_os/api.dart';
import 'package:airlink_isp_os/online_device_dialog.dart';

const ok = {
  'host': 'google.com',
  'address': '142.250.1.1',
  'sent': 4,
  'received': 3,
  'loss_percent': 25,
  'min_ms': 9.5,
  'avg_ms': 12.2,
  'max_ms': 15.0,
};

Future<List<Map>> open(
  WidgetTester tester,
  String vendor,
  http.Response Function(Map body, int call) reply, {
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final pings = <Map>[];
  final api = Api(
    client: MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/device-access')) return http.Response('{}', 200);
      if (path.endsWith('/device-login-profiles')) {
        return http.Response(
          '[{"id":"saved","name":"Saved","username":"admin","enabled":true}]',
          200,
        );
      }
      if (path.endsWith('/online-device/login')) {
        return http.Response(
          jsonEncode({
            'vendor': vendor,
            'connection': {'transport': 'web', 'protocol': 'https'},
          }),
          200,
        );
      }
      expect(path, endsWith('/online-device/ping'));
      pings.add(jsonDecode(request.body) as Map);
      return reply(pings.last, pings.length);
    }),
  )..user = {'role': 'owner'};
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: OnlineDeviceDialog(
          api: api,
          row: const {'username': 'subscriber', 'ip_address': '10.2.3.4'},
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Connect'));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text('google.com'));
  await tester.pumpAndSettle();
  return pings;
}

void main() {
  for (final size in const [Size(390, 844), Size(1400, 1000)]) {
    testWidgets('MikroTik ping uses the connected login at ${size.width}', (
      tester,
    ) async {
      final pings = await open(
        tester,
        'MikroTik',
        (_, _) => http.Response(jsonEncode(ok), 200),
        size: size,
      );
      expect(find.text('8.8.8.8'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('device-ping-run')));
      await tester.pumpAndSettle();
      expect(pings.single['host'], '8.8.8.8');
      expect(pings.single['profile_id'], 'saved');
      expect(pings.single['vendor'], 'MikroTik');
      expect(pings.single['connection'], {
        'transport': 'web',
        'protocol': 'https',
      });
      expect(find.text('12 ms'), findsOneWidget);
      expect(find.text('Packet loss: 25%'), findsOneWidget);
      expect(find.text('google.com (142.250.1.1)'), findsOneWidget);
      expect(find.text('3 / 4'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('device-ping-host')));
      await tester.enterText(
        find.byKey(const ValueKey('device-ping-host')),
        ' dns.google ',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(pings.last['host'], 'dns.google');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('Ubiquiti ping trusts one SSH key and stops if it changes', (
    tester,
  ) async {
    final key = 'SHA256:${List.filled(43, 'A').join()}';
    final pings = await open(tester, 'Ubiquiti', (body, call) {
      return http.Response(
        jsonEncode(
          call == 2 ? ok : {'requires_trust': true, 'ssh_fingerprint': key},
        ),
        200,
      );
    });
    await tester.tap(find.text('google.com'));
    await tester.pumpAndSettle();
    expect(pings.map((p) => p['ssh_fingerprint']), [null, key]);
    expect(pings.last['host'], 'google.com');
    expect(find.text('12 ms'), findsOneWidget);
    await tester.ensureVisible(find.text('1.1.1.1'));
    await tester.tap(find.text('1.1.1.1'));
    await tester.pumpAndSettle();
    expect(pings.length, 3);
    expect(pings.last['ssh_fingerprint'], key);
    expect(find.textContaining('SSH host key changed'), findsOneWidget);
    expect(find.text('12 ms'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('No reply, device errors and empty input are clear', (
    tester,
  ) async {
    final pings = await open(
      tester,
      'MikroTik',
      (_, call) => call == 1
          ? http.Response(
              '{"host":"1.1.1.1","sent":4,"received":0,"loss_percent":100}',
              200,
            )
          : http.Response('{"detail":"No DNS on device"}', 422),
    );
    await tester.tap(find.text('1.1.1.1'));
    await tester.pumpAndSettle();
    expect(find.text('No reply'), findsOneWidget);
    expect(find.text('Packet loss: 100%'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('device-ping-run')));
    await tester.pumpAndSettle();
    expect(find.textContaining('No DNS on device'), findsOneWidget);
    expect(find.text('No reply'), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('device-ping-host')), ' ');
    await tester.tap(find.byKey(const ValueKey('device-ping-run')));
    await tester.pumpAndSettle();
    expect(find.text('Enter an IP address or DNS name.'), findsOneWidget);
    expect(pings.length, 2);
    await tester.pumpWidget(const SizedBox());
  });
}
