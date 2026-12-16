import 'package:flutter/material.dart';
import 'app_language.dart';
import 'rendering_status.dart';

class SystemPerformance extends StatelessWidget {
  final Map<String, dynamic> data;
  const SystemPerformance({super.key, required this.data});

  bool measured(dynamic value, {num minimum = 0, num? maximum}) =>
      value is num &&
      value.isFinite &&
      value >= minimum &&
      (maximum == null || value <= maximum);

  bool textAvailable(dynamic value) =>
      value is String &&
      value.trim().isNotEmpty &&
      ![
        'unavailable',
        'unknown',
        'not loaded',
        'n/a',
      ].contains(value.trim().toLowerCase());

  String number(num value, {String suffix = ''}) =>
      '${value.toStringAsFixed(1)}$suffix';

  String bytes(num value) => value >= 1073741824
      ? '${(value / 1073741824).toStringAsFixed(1)} GiB'
      : '${(value / 1048576).toStringAsFixed(1)} MiB';

  String throughput(num value) =>
      '${(value / 1048576).toStringAsFixed(2)} MiB/s';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final host = data['status'] == null || data['status'] == 'ready'
        ? data
        : <String, dynamic>{};
    final memory = host['memory'] as Map? ?? {};
    final storage = host['storage'] as Map? ?? {};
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
            if (measured(percent, maximum: 100)) ...[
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
    final cpuUsage = measured(host['cpu_percent'], maximum: 100);
    final cpuClock = measured(host['cpu_mhz'], minimum: 1);
    if (cpuUsage || cpuClock) {
      final cores = [
        if (measured(host['cpu_cores'], minimum: 1))
          '${host['cpu_cores']} cores',
        if (measured(host['cpu_threads'], minimum: 1))
          '${host['cpu_threads']} threads',
      ];
      cards.add(
        tile(
          'CPU',
          Icons.memory,
          cpuUsage
              ? number(host['cpu_percent'], suffix: '%')
              : number(host['cpu_mhz'], suffix: ' MHz'),
          [
            if (cpuUsage && cpuClock)
              'Clock: ${number(host['cpu_mhz'], suffix: ' MHz')}',
            if (!cpuUsage) 'Clock frequency',
            if (cores.isNotEmpty) cores.join(' · '),
          ],
          percent: cpuUsage ? host['cpu_percent'] : null,
        ),
      );
    }
    for (final gpu in (host['gpus'] as List? ?? []).whereType<Map>()) {
      if (gpu['status'] != 'ready') continue;
      final usage = gpu['utilization_percent'];
      final hasUsage = measured(usage, maximum: 100);
      final hasMemory = measured(gpu['memory_used_mib']);
      final hasTemperature = measured(gpu['temperature_c'], minimum: -273.15);
      final hasPower = measured(gpu['power_watts']);
      if (!hasUsage && !hasMemory && !hasTemperature && !hasPower) continue;
      final reading = hasUsage
          ? number(usage, suffix: '%')
          : hasMemory
          ? number(gpu['memory_used_mib'], suffix: ' MiB')
          : hasTemperature
          ? number(gpu['temperature_c'], suffix: ' °C')
          : number(gpu['power_watts'], suffix: ' W');
      cards.add(
        tile(
          'GPU',
          Icons.developer_board,
          reading,
          [
            if (textAvailable(gpu['name'])) gpu['name'],
            if (hasUsage) 'GPU utilization',
            if (hasMemory && measured(gpu['memory_total_mib'], minimum: 1))
              'VRAM: ${number(gpu['memory_used_mib'], suffix: ' MiB')} used / ${number(gpu['memory_total_mib'], suffix: ' MiB')}'
            else if (hasMemory)
              'VRAM used: ${number(gpu['memory_used_mib'], suffix: ' MiB')}'
            else if (measured(gpu['memory_total_mib'], minimum: 1))
              'VRAM total: ${number(gpu['memory_total_mib'], suffix: ' MiB')}',
            if (hasTemperature)
              'Temperature: ${number(gpu['temperature_c'], suffix: ' °C')}',
            if (hasPower) 'Power: ${number(gpu['power_watts'], suffix: ' W')}',
            if (gpu['compute_processes'] is List)
              'CUDA processes: ${(gpu['compute_processes'] as List).length}',
            for (final process
                in (gpu['compute_processes'] as List? ?? []).whereType<Map>())
              if (textAvailable(process['name']))
                [
                  '${process['name']}',
                  if (measured(process['pid'], minimum: 1))
                    'PID ${process['pid']}',
                  if (measured(process['memory_mib']))
                    number(process['memory_mib'], suffix: ' MiB'),
                ].join(' · '),
            if (textAvailable(gpu['driver']))
              'Driver: ${gpu['driver']}${textAvailable(gpu['driver_version']) ? ' · ${gpu['driver_version']}' : ''}',
          ],
          percent: hasUsage ? usage : null,
          status: hasUsage
              ? (usage == 0 ? 'Working · Idle' : 'Working · Active')
              : 'Telemetry available',
          healthy: true,
        ),
      );
    }
    final acceleration = host['acceleration'] as Map?;
    if (acceleration != null &&
        acceleration['status'] == 'ready' &&
        (acceleration['backend'] == 'cpu' ||
            (acceleration['backend'] == 'cuda' &&
                acceleration['cuda_available'] == true)) &&
        [
          'rows',
          'rows_per_second',
          'compute_ms',
          'cycle_ms',
          'kernel_ms',
        ].any((key) => measured(acceleration[key]))) {
      final cuda = acceleration['backend'] == 'cuda';
      cards.add(
        tile(
          'Analytics acceleration',
          Icons.bolt,
          cuda ? 'NVIDIA CUDA' : 'CPU',
          [
            if (cuda) 'CUDA: Ready',
            if (cuda && measured(acceleration['resident_bytes']))
              'Resident GPU data: ${bytes(acceleration['resident_bytes'])}',
            if (cuda &&
                measured(acceleration['memory_limit_bytes'], minimum: 1))
              'VRAM limit: ${bytes(acceleration['memory_limit_bytes'])}',
            if (measured(acceleration['rows']))
              'Samples: ${acceleration['rows']}',
            if (measured(acceleration['rows_per_second']))
              'Processing: ${number(acceleration['rows_per_second'], suffix: ' samples/s')}',
            if (measured(acceleration['compute_ms']))
              'Compute: ${number(acceleration['compute_ms'], suffix: ' ms')}',
            if (cuda && measured(acceleration['kernel_ms']))
              'CUDA kernels: ${number(acceleration['kernel_ms'], suffix: ' ms')}',
            if (measured(acceleration['cycle_ms']))
              'Data refresh: ${number(acceleration['cycle_ms'], suffix: ' ms')}',
          ],
          status: 'Processing real telemetry',
          healthy: true,
        ),
      );
    }
    void capacity(
      String title,
      IconData icon,
      Map values,
      String freeKey,
      String freeLabel,
    ) {
      final percent = measured(values['percent'], maximum: 100);
      final used = measured(values['used_bytes']);
      final total = measured(values['total_bytes'], minimum: 1);
      final free = measured(values[freeKey]);
      if (!percent && !used && !total && !free) return;
      final reading = percent
          ? number(values['percent'], suffix: '%')
          : used
          ? '${bytes(values['used_bytes'])} used'
          : free
          ? '${bytes(values[freeKey])} $freeLabel'
          : '${bytes(values['total_bytes'])} total';
      cards.add(
        tile(title, icon, reading, [
          if (used && total)
            '${bytes(values['used_bytes'])} used / ${bytes(values['total_bytes'])}'
          else if (used && percent)
            '${bytes(values['used_bytes'])} used'
          else if (total && (percent || used || free))
            '${bytes(values['total_bytes'])} total',
          if (free && (percent || used)) '${bytes(values[freeKey])} $freeLabel',
        ], percent: percent ? values['percent'] : null),
      );
    }

    capacity('Memory', Icons.storage, memory, 'available_bytes', 'available');
    capacity(
      'Storage',
      Icons.dns_outlined,
      storage,
      'free_bytes',
      'free · system volume',
    );
    final diskRead = measured(host['disk_read_bytes_sec']);
    final diskWrite = measured(host['disk_write_bytes_sec']);
    if (diskRead || diskWrite) {
      cards.add(
        tile(
          'Disk activity',
          Icons.swap_vert,
          throughput(
            diskRead
                ? host['disk_read_bytes_sec']
                : host['disk_write_bytes_sec'],
          ),
          [
            diskRead ? 'Read speed' : 'Write speed',
            if (diskRead && diskWrite)
              'Write: ${throughput(host['disk_write_bytes_sec'])}',
          ],
        ),
      );
    }
    void latencyCard(
      String title,
      IconData icon,
      Map value,
      List<String> details,
    ) {
      if (value['status'] != 'ready' || !measured(value['rtt_ms'])) return;
      cards.add(
        tile(
          title,
          icon,
          '${value['less_than'] == true ? '<' : ''}${number(value['rtt_ms'], suffix: ' ms')}',
          details,
        ),
      );
    }

    latencyCard('Google DNS', Icons.dns_outlined, google, [
      '8.8.8.8 · ICMP round-trip',
      'Measured from this PC',
    ]);
    latencyCard('Gaming ms', Icons.sports_esports_outlined, gaming, [
      '1.1.1.1 · Internet connection test',
      'Not actual PUBG / Call of Duty ping',
    ]);
    final hasHostReadings = cards.isNotEmpty;
    final rendering = renderingStatus();
    if (textAvailable(rendering['renderer']) &&
        textAvailable(rendering['status'])) {
      cards.add(
        tile('This browser', Icons.monitor, rendering['renderer'], [
          rendering['status'],
          if (textAvailable(rendering['device']) &&
              rendering['device'] != 'Browser does not disclose GPU')
            rendering['device'],
          'Rendering runs on this computer',
        ]),
      );
    }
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
              : !hasHostReadings
              ? 'Waiting for current performance readings.'
              : '${data['hostname'] ?? 'This PC'}${textAvailable(data['platform']) ? ' · ${data['platform']}' : ''} · Live readings',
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
