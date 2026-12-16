import 'package:flutter/material.dart';
import 'api.dart';
import 'app_language.dart';
import 'sas4_design.dart';

class Sas4Sessions extends StatefulWidget {
  const Sas4Sessions({super.key, required this.api, required this.userId});
  final Api api;
  final int userId;

  @override
  State<Sas4Sessions> createState() => _Sas4SessionsState();
}

class _Sas4SessionsState extends State<Sas4Sessions> {
  Map<String, dynamic>? data;
  String? error;
  bool loading = false;
  int page = 1;
  int version = 0;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final requestVersion = ++version;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final value = Map<String, dynamic>.from(
        await widget.api.request(
          '/integrations/sas4/users/${widget.userId}/sessions?view=history&page=$page&count=10',
        ),
      );
      if (mounted && requestVersion == version) {
        setState(() => data = value);
      }
    } catch (e) {
      if (mounted && requestVersion == version) {
        setState(() {
          error = e.toString();
          data = null;
        });
      }
    } finally {
      if (mounted && requestVersion == version) setState(() => loading = false);
    }
  }

  String value(dynamic input) =>
      input == null || '$input'.trim().isEmpty ? 'Unavailable' : '$input';

  String bytes(dynamic input) {
    if (input is! num || !input.isFinite || input < 0) return 'Unavailable';
    if (input >= 1073741824) {
      return '${(input / 1073741824).toStringAsFixed(2)} GiB';
    }
    if (input >= 1048576) return '${(input / 1048576).toStringAsFixed(2)} MiB';
    if (input >= 1024) return '${(input / 1024).toStringAsFixed(2)} KiB';
    return '${input.toInt()} B';
  }

  String duration(dynamic input) {
    if (input is! num || !input.isFinite || input < 0) return 'Unavailable';
    final seconds = input.toInt();
    final days = seconds ~/ 86400;
    final hours = (seconds ~/ 3600) % 24;
    final minutes = (seconds ~/ 60) % 60;
    return '${days > 0 ? '${days}d ' : ''}${hours}h ${minutes}m ${seconds % 60}s';
  }

  String ethernetSpeed(dynamic input) {
    if (input is! List) return 'Unavailable';
    final links = input.whereType<Map>().where(
      (link) =>
          link['speed_mbps'] is num &&
          (link['speed_mbps'] as num).isFinite &&
          link['speed_mbps'] > 0,
    );
    if (links.isEmpty) return 'Unavailable';
    return links
        .map((link) {
          final speed = link['speed_mbps'] as num;
          final amount = speed >= 1000 ? speed / 1000 : speed;
          final units = speed >= 1000 ? 'Gbps' : 'Mbps';
          final label = amount.toString().replaceFirst(RegExp(r'\.0$'), '');
          return '${link['name'] ?? 'Ethernet'}: $label $units';
        })
        .join(' · ');
  }

  Widget sessionCard(Map row) {
    final state = row['session_state'];
    final label = state == 'active'
        ? 'Active (RADIUS)'
        : state == 'ended'
        ? 'Ended'
        : 'Status unavailable';
    final fields = <String, String>{
      'Started': value(row['started_at']),
      'Ended': state == 'active'
          ? 'Still connected according to RADIUS'
          : value(row['ended_at']),
      'Duration': duration(row['duration_seconds']),
      'IP address': value(row['ip_address']),
      'MAC address': value(row['mac_address']),
      'Signal': row['signal_dbm'] is num
          ? '${row['signal_dbm']} dBm'
          : 'Unavailable',
      'SSID': value(row['ssid']),
      'Ethernet speed': ethernetSpeed(row['ethernet_links']),
      if (row['telemetry_collected_at'] != null)
        'Device reading collected': value(row['telemetry_collected_at']),
      'Download': bytes(row['download_bytes']),
      'Upload': bytes(row['upload_bytes']),
      'NAS': value(row['nas_ip'] ?? row['nas']),
      'NAS port': value(row['nas_port']),
      'Profile': value(row['profile']),
      if (row['service'] != null) 'Service': value(row['service']),
      if (row['termination_cause'] != null)
        'Termination cause': value(row['termination_cause']),
      if (row['radius_session_id'] != null)
        'RADIUS session ID': value(row['radius_session_id']),
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  row['accounting_id'] == null
                      ? 'Session'
                      : 'Session ${row['accounting_id']}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Sas4StatusBadge(
                  label: label,
                  color: state == 'active'
                      ? const Color(0xff168ac0)
                      : const Color(0xff64748b),
                ),
              ],
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, box) {
                final width = box.maxWidth >= 850
                    ? (box.maxWidth - 32) / 3
                    : box.maxWidth >= 520
                    ? (box.maxWidth - 16) / 2
                    : box.maxWidth;
                return Wrap(
                  spacing: 16,
                  runSpacing: 12,
                  children: [
                    for (final entry in fields.entries)
                      SizedBox(
                        width: width,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            AppText(
                              entry.key,
                              style: Theme.of(context).textTheme.labelMedium,
                            ),
                            SelectableText(entry.value),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = data?['sessions'] as List? ?? [];
    final status = data?['collection_status'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const AppText('History'),
            TextButton.icon(
              onPressed: loading ? null : load,
              icon: const Icon(Icons.refresh),
              label: const AppText('Refresh sessions'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        const AppText(
          'Source: SAS4 RADIUS accounting. Times use the SAS4 server time zone. Device fields show the last saved reading for each session; older sessions without saved readings show Unavailable.',
        ),
        if (loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: LinearProgressIndicator(),
          ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: AppText(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (status == 'warming') const AppText('Loading session history.'),
        if (status == 'unavailable')
          const AppText(
            'Session history is unavailable. Use Refresh sessions to retry.',
          ),
        if (status == 'stale')
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: AppText(
              'Showing the last collected sessions. Current connection status is not confirmed.',
            ),
          ),
        if (data?['fetched_at'] != null)
          Text(
            'Last collected: ${data!['fetched_at']}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        const SizedBox(height: 12),
        if (!loading && rows.isEmpty && status == 'available')
          const AppText('No connection history on this page.'),
        for (final row in rows.whereType<Map>()) sessionCard(row),
        if (data?['total'] != null) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '${data!['total']} sessions · Page $page of ${data!['last_page']}',
              ),
              OutlinedButton(
                onPressed: loading || page <= 1
                    ? null
                    : () {
                        setState(() {
                          page--;
                          data = null;
                        });
                        load();
                      },
                child: const AppText('Previous'),
              ),
              OutlinedButton(
                onPressed: loading || page >= (data!['last_page'] as num? ?? 1)
                    ? null
                    : () {
                        setState(() {
                          page++;
                          data = null;
                        });
                        load();
                      },
                child: const AppText('Next'),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
