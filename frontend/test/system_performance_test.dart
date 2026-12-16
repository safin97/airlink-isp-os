import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:airlink_isp_os/system_performance.dart';

void main() {
  testWidgets('analytics reports measured CUDA work and CPU fallback', (
    tester,
  ) async {
    Future<void> show(String backend) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SystemPerformance(
              data: {
                'acceleration': {
                  'status': 'ready',
                  'backend': backend,
                  'cuda_available': backend == 'cuda',
                  'resident_bytes': backend == 'cuda' ? 18350080 : 0,
                  'memory_limit_bytes': 1073741824,
                  'rows': 327000,
                  'rows_per_second': 100000000,
                  'compute_ms': 3.27,
                  'kernel_ms': backend == 'cuda' ? 1.0 : null,
                  'cycle_ms': 280,
                  if (backend == 'cpu')
                    'fallback_reason': 'CUDA device unavailable',
                },
              },
            ),
          ),
        ),
      ),
    );
    await show('cuda');
    expect(find.text('NVIDIA CUDA'), findsOneWidget);
    expect(find.text('Resident GPU data: 17.5 MiB'), findsOneWidget);
    expect(find.text('VRAM limit: 1.0 GiB'), findsOneWidget);
    expect(find.text('CUDA: Ready'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await show('cpu');
    expect(find.text('NVIDIA CUDA'), findsNothing);
    expect(find.text('CUDA device unavailable'), findsNothing);
    expect(find.text('Processing: 100000000.0 samples/s'), findsOneWidget);
    expect(find.text('CUDA kernels: Unavailable'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('PC performance includes latency without network traffic cards', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SystemPerformance(
              data: {
                'status': 'ready',
                'hostname': 'AirLink PC',
                'platform': 'Linux',
                'cpu_percent': 24.5,
                'cpu_mhz': 3200,
                'cpu_cores': 4,
                'cpu_threads': 8,
                'memory': {
                  'percent': 50,
                  'used_bytes': 4294967296,
                  'total_bytes': 8589934592,
                  'available_bytes': 4294967296,
                },
                'latency': {
                  'google_dns': {'status': 'ready', 'rtt_ms': 12.4},
                  'gaming': {'status': 'no_reply', 'rtt_ms': null},
                },
                'gpus': [
                  {
                    'name': 'NVIDIA RTX',
                    'status': 'ready',
                    'driver': 'nvidia',
                    'driver_version': '610',
                    'utilization_percent': 0,
                    'memory_used_mib': 256,
                    'memory_total_mib': 8192,
                    'temperature_c': 42,
                  },
                ],
                'network': [
                  {
                    'name': 'eth0',
                    'kind': 'ethernet',
                    'is_up': true,
                    'rx_bytes_sec': 12500000,
                    'tx_bytes_sec': 125000,
                    'link_mbps': 1000,
                  },
                ],
                'disk_read_bytes_sec': 1048576,
                'disk_write_bytes_sec': 2097152,
              },
            ),
          ),
        ),
      ),
    );
    expect(find.text('PC performance'), findsOneWidget);
    expect(find.text('System TX & RX'), findsNothing);
    expect(find.text('Ethernet · eth0'), findsNothing);
    expect(find.text('24.5%'), findsOneWidget);
    expect(find.byType(Card), findsNWidgets(5));
    for (final title in [
      'CPU',
      'GPU',
      'Memory',
      'Disk activity',
      'Google DNS',
    ]) {
      expect(find.text(title), findsOneWidget);
    }
    expect(find.text('TX 1.00 Mbps\nRX 100.00 Mbps'), findsNothing);
    expect(find.text('12.4 ms'), findsOneWidget);
    expect(find.text('No reply'), findsNothing);
    expect(find.text('Gaming ms'), findsNothing);
    expect(find.text('Storage'), findsNothing);
    expect(find.textContaining('Unavailable'), findsNothing);
    expect(find.text('Not actual PUBG / Call of Duty ping'), findsNothing);
    expect(find.text('1.00 MiB/s'), findsOneWidget);
    expect(find.text('NVIDIA RTX'), findsOneWidget);
    expect(find.text('0.0%'), findsOneWidget);
    expect(find.text('Temperature: 42.0 °C'), findsOneWidget);
    expect(find.text('Driver: nvidia · 610'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: SystemPerformance(data: {})),
        ),
      ),
    );
    expect(find.text('Unavailable'), findsNothing);
    expect(find.byType(Card), findsNothing);
    expect(
      find.text('Waiting for current performance readings.'),
      findsOneWidget,
    );
    expect(find.text('0.0%'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'GPU follows CPU, keeps idle readings and hides unavailable telemetry',
    (tester) async {
      Future<void> show(String state, dynamic usage) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: SystemPerformance(
                  data: {
                    'cpu_percent': 12,
                    'gpus': [
                      {
                        'name': 'NVIDIA GeForce GTX 1660 Ti',
                        'status': state,
                        'driver': state == 'not_loaded' ? null : 'nvidia',
                        'utilization_percent': usage,
                      },
                    ],
                  },
                ),
              ),
            ),
          ),
        );
      }

      await show('ready', 64);
      final gpuCard = find.ancestor(
        of: find.text('NVIDIA GeForce GTX 1660 Ti'),
        matching: find.byType(Card),
      );
      final bar = find.descendant(
        of: gpuCard,
        matching: find.byType(LinearProgressIndicator),
      );
      expect(find.text('Working · Active'), findsOneWidget);
      expect(find.text('64.0%'), findsOneWidget);
      expect(tester.widget<LinearProgressIndicator>(bar).value, 0.64);
      final cards = tester.widgetList<Card>(find.byType(Card)).toList();
      expect(cards[1], tester.widget<Card>(gpuCard));

      await show('ready', 0);
      expect(find.text('Working · Idle'), findsOneWidget);
      expect(find.text('Working · Active'), findsNothing);
      expect(tester.widget<LinearProgressIndicator>(bar).value, 0);

      for (final usage in [null, -1, 101, double.nan, double.infinity, '25']) {
        await show('ready', usage);
        expect(find.text('GPU'), findsNothing);
        expect(find.text('Working · Idle'), findsNothing);
        expect(bar, findsNothing);
      }
      await show('loaded', 64);
      expect(find.text('GPU'), findsNothing);
      expect(find.text('64.0%'), findsNothing);
      expect(bar, findsNothing);
      await show('not_loaded', 64);
      expect(find.text('GPU'), findsNothing);
      expect(bar, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'partial readings omit missing details and preserve measured zero',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SystemPerformance(
                data: {
                  'status': 'ready',
                  'cpu_percent': 0,
                  'memory': {'available_bytes': 1048576},
                  'storage': {'percent': -1},
                  'gpus': [
                    {'status': 'ready', 'temperature_c': 42},
                  ],
                  'disk_write_bytes_sec': 0,
                  'acceleration': {'status': 'unavailable', 'backend': 'sql'},
                  'latency': {
                    'google_dns': {'status': 'stale', 'rtt_ms': 12},
                    'gaming': {'status': 'ready', 'rtt_ms': 0},
                  },
                },
              ),
            ),
          ),
        ),
      );
      expect(find.byType(Card), findsNWidgets(5));
      expect(find.text('0.0%'), findsOneWidget);
      expect(find.text('1.0 MiB available'), findsOneWidget);
      expect(find.text('42.0 °C'), findsOneWidget);
      expect(find.text('0.00 MiB/s'), findsOneWidget);
      expect(find.text('Write speed'), findsOneWidget);
      expect(find.text('0.0 ms'), findsOneWidget);
      expect(find.text('Not actual PUBG / Call of Duty ping'), findsOneWidget);
      for (final missing in ['Clock:', 'VRAM:', 'Power:', 'Unavailable']) {
        expect(find.textContaining(missing), findsNothing);
      }
      for (final missing in [
        'Storage',
        'Google DNS',
        'Analytics acceleration',
      ]) {
        expect(find.text(missing), findsNothing);
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('stale host samples do not display old performance as live', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SystemPerformance(
            data: {
              'status': 'stale',
              'cpu_percent': 45,
              'memory': {'percent': 50},
              'gpus': [
                {'status': 'ready', 'utilization_percent': 60},
              ],
            },
          ),
        ),
      ),
    );
    expect(find.byType(Card), findsNothing);
    expect(find.text('Performance readings are out of date.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
