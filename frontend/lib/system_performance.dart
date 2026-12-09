import 'package:flutter/material.dart';
import 'app_language.dart';
import 'rendering_status.dart';

class SystemPerformance extends StatelessWidget {
  final Map<String, dynamic> data;
  const SystemPerformance({super.key, required this.data});

  String number(dynamic value, {String suffix = ''}) =>
      value is num ? '${value.toStringAsFixed(1)}$suffix' : 'Unavailable';

  String bytes(dynamic value) {
    if (value is! num) return 'Unavailable';
    if (value >= 1073741824) {
      return '${(value / 1073741824).toStringAsFixed(1)} GiB';
    }
    return '${(value / 1048576).toStringAsFixed(1)} MiB';
  }

  String throughput(dynamic value) => value is num
      ? '${(value / 1048576).toStringAsFixed(2)} MiB/s'
      : 'Unavailable';

  String latencyReading(Map data) {
    if (data['status'] == 'ready' && data['rtt_ms'] is num) {
      return '${data['less_than'] == true ? '<' : ''}${number(data['rtt_ms'], suffix: ' ms')}';
    }
    return switch (data['status']) {
      'no_reply' => 'No reply',
      'stale' => 'Stale',
      'unavailable' => 'Unavailable',
      _ => 'Measuring…',
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final memory = data['memory'] as Map? ?? {};
    final storage = data['storage'] as Map? ?? {};
    final latency = data['latency'] as Map? ?? {};
    final google = latency['google_dns'] as Map? ?? {};
    final gaming = latency['gaming'] as Map? ?? {};
    final cards = <Widget>[];
    Widget tile(
      String title,
      IconData icon,
      String reading,
      List<String> details, {
      dynamic percent,
      String? status,
      bool healthy = false,
    }) => Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 20, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: AppText(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            if (status != null) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(
                    healthy ? Icons.check_circle_outline : Icons.info_outline,
                    size: 16,
                    color: healthy
                        ? theme.colorScheme.primary
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(status, style: theme.textTheme.bodySmall),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            Text(
              reading,
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600),
            ),
            if (percent is num) ...[
              const SizedBox(height: 10),
              LinearProgressIndicator(
                value: (percent / 100).clamp(0.0, 1.0).toDouble(),
              ),
            ],
            const SizedBox(height: 10),
            ...details.map(
              (text) => Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(text, style: theme.textTheme.bodySmall),
              ),
            ),
          ],
        ),
      ),
    );
    cards.add(
      tile('CPU', Icons.memory, number(data['cpu_percent'], suffix: '%'), [
        'Clock: ${number(data['cpu_mhz'], suffix: ' MHz')}',
        '${data['cpu_cores'] ?? '—'} cores · ${data['cpu_threads'] ?? '—'} threads',
      ], percent: data['cpu_percent']),
    );
    final gpus = data['gpus'] as List?;
    if (gpus == null || gpus.isEmpty) {
      cards.add(
        tile('GPU', Icons.developer_board, 'Unavailable', [
          gpus == null
              ? 'GPU readings unavailable'
              : 'No GPU detected on this host',
        ]),
      );
    } else {
      for (final gpu in gpus.whereType<Map>()) {
        final ready = gpu['status'] == 'ready';
        final usage = gpu['utilization_percent'];
        final hasUsage =
            ready &&
            usage is num &&
            usage.isFinite &&
            usage >= 0 &&
            usage <= 100;
        final status = hasUsage
            ? (usage == 0 ? 'Working · Idle' : 'Working · Active')
            : gpu['status'] == 'not_loaded'
            ? 'Driver not loaded'
            : 'Usage unavailable';
        cards.add(
          tile(
            'GPU',
            Icons.developer_board,
            hasUsage ? number(usage, suffix: '%') : 'Unavailable',
            [
              gpu['name'] as String? ?? 'Unknown GPU',
              'GPU utilization',
              'VRAM: ${number(gpu['memory_used_mib'], suffix: ' MiB')} used / ${number(gpu['memory_total_mib'], suffix: ' MiB')}',
              'Temperature: ${number(gpu['temperature_c'], suffix: ' °C')}',
              'Power: ${number(gpu['power_watts'], suffix: ' W')}',
              if (gpu['compute_processes'] is List)
                'CUDA processes: ${(gpu['compute_processes'] as List).length}',
              for (final process
                  in (gpu['compute_processes'] as List? ?? []).whereType<Map>())
                '${process['name']} · PID ${process['pid']} · ${number(process['memory_mib'], suffix: ' MiB')}',
              'Driver: ${gpu['driver'] ?? 'Not loaded'}${gpu['driver_version'] == null ? '' : ' · ${gpu['driver_version']}'}',
              if (!ready)
                gpu['status'] == 'not_loaded'
                    ? 'GPU detected; driver not loaded'
                    : 'GPU detected; telemetry unavailable',
            ],
            percent: hasUsage ? usage : null,
            status: status,
            healthy: hasUsage,
          ),
        );
      }
    }
    final acceleration = data['acceleration'] as Map?;
    if (acceleration != null) {
      final cuda = acceleration['backend'] == 'cuda';
      cards.add(
        tile(
          'Analytics acceleration',
          Icons.bolt,
          cuda
              ? 'NVIDIA CUDA'
              : acceleration['backend'] == 'cpu'
              ? 'CPU'
              : 'Warming up',
          [
            'CUDA: ${acceleration['cuda_available'] == true ? 'Ready' : 'Unavailable'}',
            'Resident GPU data: ${bytes(acceleration['resident_bytes'])}',
            'VRAM limit: ${bytes(acceleration['memory_limit_bytes'])}',
            'Samples: ${acceleration['rows'] ?? '—'}',
            'Processing: ${number(acceleration['rows_per_second'], suffix: ' samples/s')}',
            'Compute: ${number(acceleration['compute_ms'], suffix: ' ms')}',
            'CUDA kernels: ${number(acceleration['kernel_ms'], suffix: ' ms')}',
            'Data refresh: ${number(acceleration['cycle_ms'], suffix: ' ms')}',
            if (acceleration['fallback_reason'] != null)
              '${acceleration['fallback_reason']}',
          ],
          status: acceleration['status'] == 'ready'
              ? 'Processing real telemetry'
              : 'SQL fallback available',
          healthy: acceleration['status'] == 'ready',
        ),
      );
    }
    final rendering = renderingStatus();
    if (rendering.isNotEmpty) {
      cards.add(
        tile(
          'This browser',
          Icons.monitor,
          rendering['renderer'] ?? 'Unknown',
          [
            rendering['status'] ?? 'Unavailable',
            if (rendering['device'] != null) rendering['device'],
            'Rendering uses this computer’s graphics hardware',
          ],
        ),
      );
    }
    cards.add(
      tile('Memory', Icons.storage, number(memory['percent'], suffix: '%'), [
        '${bytes(memory['used_bytes'])} used / ${bytes(memory['total_bytes'])}',
        '${bytes(memory['available_bytes'])} available',
      ], percent: memory['percent']),
    );
    cards.add(
      tile(
        'Storage',
        Icons.dns_outlined,
        number(storage['percent'], suffix: '%'),
        [
          '${bytes(storage['used_bytes'])} used / ${bytes(storage['total_bytes'])}',
          '${bytes(storage['free_bytes'])} free · system volume',
        ],
        percent: storage['percent'],
      ),
    );
    cards.add(
      tile(
        'Disk activity',
        Icons.swap_vert,
        throughput(data['disk_read_bytes_sec']),
        ['Read speed', 'Write: ${throughput(data['disk_write_bytes_sec'])}'],
      ),
    );
    cards.add(
      tile('Google DNS', Icons.dns_outlined, latencyReading(google), [
        '8.8.8.8 · ICMP round-trip',
        'Measured from this PC',
      ]),
    );
    cards.add(
      tile('Gaming ms', Icons.sports_esports_outlined, latencyReading(gaming), [
        '1.1.1.1 · Internet connection test',
        'Not actual PUBG / Call of Duty ping',
      ]),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const AppText(
          'PC performance',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        Text(
          data['status'] == 'stale'
              ? 'Performance readings are out of date.'
              : '${data['hostname'] ?? 'This PC'} · ${data['platform'] ?? 'System'}'
                    ' · Live readings',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final count = constraints.maxWidth >= 1100
                ? 4
                : constraints.maxWidth >= 700
                ? 3
                : constraints.maxWidth >= 460
                ? 2
                : 1;
            final width = (constraints.maxWidth - (count - 1) * 12) / count;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: cards
                  .map((card) => SizedBox(width: width, child: card))
                  .toList(),
            );
          },
        ),
      ],
    );
  }
}
