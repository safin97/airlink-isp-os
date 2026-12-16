import 'dart:convert';
import 'package:airlink_isp_os/api.dart';
import 'package:airlink_isp_os/performance_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> status({bool supported = true, bool cuda = true}) => {
  'supported': supported,
  'state': supported ? 'active' : 'unavailable',
  if (!supported)
    'reason': 'Resource limits apply on the installed AirLink Linux PC.',
  'settings': {
    'backend': 'auto',
    'gpu_memory_mib': 1024,
    'cpu_percent': 200,
    'ram_mib': 2048,
    'interval_seconds': 15,
  },
  'hardware': {
    'logical_cpus': 8,
    'ram_total_mib': 8192,
    'cpu_max_percent': 800,
    'ram_max_mib': 6144,
    'cuda_ready': cuda,
  },
};

Future<void> show(WidgetTester tester, Api api, {double width = 1200}) async {
  tester.view.physicalSize = Size(width, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(child: PerformanceSettings(api: api)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('only owners can view resource controls', (tester) async {
    final api = Api(
      client: MockClient((_) async => throw StateError('Must not request')),
    )..user = {'role': 'manager'};
    await show(tester, api);
    expect(find.byType(TextFormField), findsNothing);
  });

  testWidgets('preview shows controls and explains why apply is disabled', (
    tester,
  ) async {
    final api = Api(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode(status(supported: false, cuda: false)),
          200,
        ),
      ),
    )..user = {'role': 'owner'};
    await show(tester, api, width: 390);
    expect(find.byType(TextFormField), findsNWidgets(4));
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('save-performance')))
          .onPressed,
      isNull,
    );
    expect(
      find.textContaining('Resource limits apply on the installed'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('CPU-only hardware keeps CPU RAM and refresh controls usable', (
    tester,
  ) async {
    final api = Api(
      client: MockClient(
        (_) async => http.Response(jsonEncode(status(cuda: false)), 200),
      ),
    )..user = {'role': 'owner'};
    await show(tester, api);
    expect(
      tester
          .widget<TextFormField>(find.byKey(const ValueKey('gpu-memory')))
          .enabled,
      isFalse,
    );
    expect(
      tester
          .widget<TextFormField>(find.byKey(const ValueKey('cpu-limit')))
          .enabled,
      isTrue,
    );
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('save-performance')))
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('invalid limits and cancelled confirmation never write', (
    tester,
  ) async {
    var writes = 0;
    final api = Api(
      client: MockClient((request) async {
        if (request.method != 'GET') writes++;
        return http.Response(jsonEncode(status()), 200);
      }),
    )..user = {'role': 'owner'};
    await show(tester, api);
    await tester.enterText(find.byKey(const ValueKey('gpu-memory')), '9000');
    await tester.tap(find.byKey(const ValueKey('save-performance')));
    await tester.pumpAndSettle();
    expect(find.text('Enter a whole number from 64 to 4096'), findsOneWidget);
    expect(writes, 0);
    await tester.enterText(find.byKey(const ValueKey('gpu-memory')), '512');
    await tester.tap(find.byKey(const ValueKey('save-performance')));
    await tester.pumpAndSettle();
    expect(find.text('Apply performance limits?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(writes, 0);
  });

  testWidgets('save sends exact resource values and reports verified apply', (
    tester,
  ) async {
    Map<String, dynamic>? saved;
    final api = Api(
      client: MockClient((request) async {
        if (request.method == 'PUT') {
          saved = jsonDecode(request.body) as Map<String, dynamic>;
        }
        return http.Response(
          jsonEncode({
            ...status(),
            if (saved != null) 'settings': saved,
            'applied': saved != null,
          }),
          200,
        );
      }),
    )..user = {'role': 'owner'};
    await show(tester, api);
    await tester.enterText(find.byKey(const ValueKey('gpu-memory')), '512');
    await tester.enterText(find.byKey(const ValueKey('cpu-limit')), '150');
    await tester.enterText(find.byKey(const ValueKey('ram-limit')), '1536');
    await tester.enterText(
      find.byKey(const ValueKey('refresh-interval')),
      '10',
    );
    await tester.tap(find.byKey(const ValueKey('save-performance')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply and restart analytics'));
    await tester.pumpAndSettle();
    expect(saved, {
      'backend': 'auto',
      'gpu_memory_mib': 512,
      'cpu_percent': 150,
      'ram_mib': 1536,
      'interval_seconds': 10,
    });
    expect(find.textContaining('Limits applied.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed request does not claim success or retry the write', (
    tester,
  ) async {
    var writes = 0;
    final api = Api(
      client: MockClient((request) async {
        if (request.method == 'PUT') {
          writes++;
          return http.Response(
            '{"detail":"Previous configuration restored."}',
            409,
          );
        }
        return http.Response(jsonEncode(status()), 200);
      }),
    )..user = {'role': 'owner'};
    await show(tester, api);
    await tester.tap(find.byKey(const ValueKey('save-performance')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply and restart analytics'));
    await tester.pumpAndSettle();
    expect(writes, 1);
    expect(
      find.textContaining('Previous configuration restored.'),
      findsOneWidget,
    );
    expect(find.textContaining('Limits applied.'), findsNothing);
  });
}
