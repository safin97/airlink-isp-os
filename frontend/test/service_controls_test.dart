import 'dart:convert';
import 'package:airlink_isp_os/api.dart';
import 'package:airlink_isp_os/service_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> status({
  bool supported = true,
  Map<String, dynamic>? job,
}) => {
  'supported': supported,
  'busy': ['queued', 'running'].contains(job?['status']),
  'operation': job ?? <String, dynamic>{},
  'services': supported
      ? [
          for (final key in ['monitor', 'api', 'alerts'])
            {'key': key, 'name': key, 'state': 'active', 'loaded': true},
        ]
      : [],
  if (!supported)
    'reason':
        'Service restarts are available on the installed AirLink Linux OS.',
};

Future<void> show(WidgetTester tester, Api api) async {
  tester.view.physicalSize = const Size(1200, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(child: ServiceControls(api: api)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('non-owner cannot see or request service controls', (
    tester,
  ) async {
    var calls = 0;
    final api = Api(
      client: MockClient((request) async {
        calls++;
        return http.Response('{}', 200);
      }),
    )..user = {'role': 'manager'};
    await show(tester, api);
    expect(find.byType(FilledButton), findsNothing);
    expect(calls, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('local preview cannot restart services', (tester) async {
    final api = Api(
      client: MockClient(
        (request) async =>
            http.Response(jsonEncode(status(supported: false)), 200),
      ),
    )..user = {'role': 'owner'};
    await show(tester, api);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('restart-all')))
          .onPressed,
      isNull,
    );
    expect(find.textContaining('installed AirLink Linux OS'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('cancel sends nothing; confirmation waits for verified result', (
    tester,
  ) async {
    final writes = <Map<String, dynamic>>[];
    Map<String, dynamic>? job;
    final api = Api(
      client: MockClient((request) async {
        if (request.method == 'POST') {
          final body = Map<String, dynamic>.from(jsonDecode(request.body));
          writes.add(body);
          job = {
            'id': body['request_id'],
            'target': body['target'],
            'status': 'queued',
          };
          return http.Response(jsonEncode(job), 202);
        }
        return http.Response(jsonEncode(status(job: job)), 200);
      }),
    )..user = {'role': 'owner'};
    await show(tester, api);
    expect(find.text('Status: active'), findsNWidgets(3));
    await tester.tap(find.byKey(const ValueKey('restart-monitor')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(writes, isEmpty);
    await tester.tap(find.byKey(const ValueKey('restart-all')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('dashboard will briefly disconnect'),
      findsOneWidget,
    );
    await tester.tap(find.text('Restart now'));
    await tester.pumpAndSettle();
    expect(writes.single['target'], 'all');
    expect(writes.single['confirm'], isTrue);
    expect(writes.single['request_id'], matches(RegExp(r'^[a-f0-9]{32}$')));
    expect(find.text('Service restart completed and verified.'), findsNothing);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('restart-all')))
          .onPressed,
      isNull,
    );
    job = {...job!, 'status': 'completed'};
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(
      find.text('Service restart completed and verified.'),
      findsOneWidget,
    );
    expect(writes.length, 1);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('restart-all')))
          .onPressed,
      isNotNull,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('lost POST reconnects by request ID without repeating restart', (
    tester,
  ) async {
    var writes = 0;
    Map<String, dynamic>? job;
    var failRead = true;
    final ids = <String>[];
    final api = Api(
      client: MockClient((request) async {
        if (request.method == 'POST') {
          writes++;
          final body = jsonDecode(request.body);
          job = {'id': body['request_id'], 'target': 'api', 'status': 'queued'};
          throw http.ClientException('API connection closed');
        }
        final id = request.url.queryParameters['request_id'];
        if (id != null) {
          ids.add(id);
          if (failRead) throw http.ClientException('API restarting');
        }
        return http.Response(jsonEncode(status(job: job)), 200);
      }),
    )..user = {'role': 'owner'};
    await show(tester, api);
    await tester.tap(find.byKey(const ValueKey('restart-api')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restart now'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Reconnecting'), findsOneWidget);
    expect(find.text('Service restart completed and verified.'), findsNothing);
    failRead = false;
    job = {...job!, 'status': 'completed'};
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(writes, 1);
    expect(ids.toSet(), {job!['id']});
    expect(
      find.text('Service restart completed and verified.'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('failed restart is shown as failed', (tester) async {
    Map<String, dynamic>? job;
    final api = Api(
      client: MockClient((request) async {
        if (request.method == 'POST') {
          final body = jsonDecode(request.body);
          job = {
            'id': body['request_id'],
            'status': 'failed',
            'error': 'Monitoring did not start.',
          };
          return http.Response(jsonEncode(job), 202);
        }
        return http.Response(jsonEncode(status(job: job)), 200);
      }),
    )..user = {'role': 'owner'};
    await show(tester, api);
    await tester.tap(find.byKey(const ValueKey('restart-monitor')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restart now'));
    await tester.pumpAndSettle();
    expect(find.text('Monitoring did not start.'), findsOneWidget);
    expect(find.text('Service restart completed and verified.'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
