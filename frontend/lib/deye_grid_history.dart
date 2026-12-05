import 'dart:async';
import 'package:flutter/material.dart';
import 'api.dart';

class DeyeGridHistoryDialog extends StatefulWidget {
  const DeyeGridHistoryDialog({
    super.key,
    required this.api,
    required this.stationId,
  });
  final Api api;
  final String stationId;

  @override
  State<DeyeGridHistoryDialog> createState() => _DeyeGridHistoryDialogState();
}

class _DeyeGridHistoryDialogState extends State<DeyeGridHistoryDialog> {
  List<Map<String, dynamic>> items = [];
  int page = 1;
  bool busy = false, hasMore = false;
  String? error;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    load(1);
    timer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (!busy) load(page, quiet: true);
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> load(int selected, {bool quiet = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      if (!quiet) error = null;
    });
    try {
      final result = await widget.api.request(
        '/integrations/deye/stations/${widget.stationId}/grid-history?page=$selected',
      );
      if (!mounted) return;
      if (result is! Map || result['items'] is! List) {
        throw const FormatException('Grid history is unavailable. Try again.');
      }
      setState(() {
        items = (result['items'] as List)
            .whereType<Map>()
            .where((item) => item['state'] == 'up' || item['state'] == 'down')
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        page = selected;
        hasMore = result['has_more'] == true;
        error = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e.toString();
          items = [];
          hasMore = false;
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String time(dynamic value) {
    final stamp = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
    return stamp?.toString().split('.').first ?? 'Unavailable';
  }

  String duration(dynamic value) {
    if (value is! num || !value.isFinite || value < 0) return 'Unavailable';
    final seconds = value.floor();
    return '${seconds ~/ 3600}h ${(seconds % 3600) ~/ 60}m ${seconds % 60}s';
  }

  Widget period(Map<String, dynamic> item) {
    final up = item['state'] == 'up';
    final color = up ? Colors.green : Colors.orange;
    return Container(
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Icon(
                up ? Icons.power_outlined : Icons.power_off_outlined,
                color: color,
                size: 18,
              ),
              Text(
                up ? 'Grid up' : 'Grid down',
                style: TextStyle(fontWeight: FontWeight.w700, color: color),
              ),
              if (item['ongoing'] == true)
                const Text('Ongoing', style: TextStyle(fontSize: 12)),
            ],
          ),
          const SizedBox(height: 6),
          Text('Detected: ${time(item['started_at'])}'),
          Text(
            item['ended_at'] == null
                ? 'Last checked: ${time(item['last_seen_at'])}'
                : 'Ended: ${time(item['ended_at'])}',
          ),
          Text(
            up
                ? 'Confirmed uptime: ${duration(item['confirmed_seconds'])}'
                : 'Confirmed downtime: ${duration(item['confirmed_seconds'])}',
          ),
          if (item['monitoring_interrupted'] == true)
            const Text(
              'Monitoring interrupted; duration includes confirmed samples only.',
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Grid history'),
    content: SizedBox(
      width: 640,
      height: MediaQuery.sizeOf(context).height * .6,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Station ${widget.stationId} · times in your local timezone',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 6),
          const Text(
            'Grid up and Grid down events from cloud voltage readings. Durations include confirmed samples only; monitoring gaps are excluded.',
          ),
          const SizedBox(height: 10),
          if (busy) const LinearProgressIndicator(),
          if (error != null)
            Expanded(child: Center(child: Text(error!)))
          else if (items.isEmpty)
            Expanded(
              child: Center(
                child: Text(
                  busy
                      ? 'Loading history…'
                      : 'No grid up/down history recorded yet. New periods will appear as AirLink monitors this station. Older totals are preserved.',
                ),
              ),
            )
          else
            Expanded(
              child: ListView.builder(
                itemCount: items.length,
                itemBuilder: (_, index) => period(items[index]),
              ),
            ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                tooltip: 'Newer history',
                onPressed: busy || page == 1 ? null : () => load(page - 1),
                icon: const Icon(Icons.chevron_left),
              ),
              Text('Page $page'),
              IconButton(
                tooltip: 'Older history',
                onPressed: busy || !hasMore ? null : () => load(page + 1),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ],
      ),
    ),
    actions: [
      TextButton.icon(
        onPressed: busy ? null : () => load(1),
        icon: const Icon(Icons.refresh),
        label: const Text('Refresh'),
      ),
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Close'),
      ),
    ],
  );
}
