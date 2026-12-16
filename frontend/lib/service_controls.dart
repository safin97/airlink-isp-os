import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'api.dart';
import 'app_language.dart';

class ServiceControls extends StatefulWidget {
  const ServiceControls({super.key, required this.api});
  final Api api;

  @override
  State<ServiceControls> createState() => _ServiceControlsState();
}

class _ServiceControlsState extends State<ServiceControls> {
  static const labels = {
    'monitor': 'Monitoring',
    'api': 'API and dashboard',
    'alerts': 'Alerts',
    'all': 'API, monitoring and alerts',
  };
  Map<String, dynamic>? data;
  String? error;
  String? waitingFor;
  DateTime? requestedAt;
  bool loading = false;
  bool submitting = false;
  Timer? timer;

  Map<String, dynamic> get operation =>
      Map<String, dynamic>.from(data?['operation'] as Map? ?? {});
  bool get busy => submitting || waitingFor != null || data?['busy'] == true;
  bool get enabled => data?['supported'] == true && !busy;

  @override
  void initState() {
    super.initState();
    if (widget.api.user?['role'] == 'owner') {
      unawaited(load());
      timer = Timer.periodic(const Duration(seconds: 3), (_) => load());
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> load() async {
    if (loading) return;
    loading = true;
    final requested = waitingFor;
    try {
      final suffix = requested == null ? '' : '?request_id=$requested';
      final result = Map<String, dynamic>.from(
        await widget.api.request('/system/services$suffix'),
      );
      if (!mounted || requested != waitingFor) return;
      setState(() {
        data = result;
        error = null;
        final job = operation;
        if (requested != null &&
            job['id'] == requested &&
            ['completed', 'failed', 'unconfirmed'].contains(job['status'])) {
          waitingFor = null;
          requestedAt = null;
        }
      });
    } catch (e) {
      if (mounted) {
        setState(
          () => error = waitingFor == null
              ? e.toString()
              : 'Reconnecting to check the restart result…',
        );
      }
    } finally {
      loading = false;
      if (mounted &&
          requestedAt != null &&
          DateTime.now().difference(requestedAt!) >
              const Duration(minutes: 3)) {
        setState(() {
          waitingFor = null;
          requestedAt = null;
          error =
              'Restart completion could not be confirmed. Check the service status before retrying.';
        });
      }
    }
  }

  Future<void> restart(String target) async {
    if (!enabled) return;
    final includesApi = target == 'api' || target == 'all';
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: AppText('Restart ${labels[target]}?'),
        content: AppText(
          includesApi
              ? 'The dashboard will briefly disconnect. It will reconnect and check the result. This restarts the selected services without rebooting the PC.'
              : 'The selected service will pause briefly while it restarts. Device configuration and saved data are kept.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const AppText('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const AppText('Restart now'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted || !enabled) return;
    final random = Random.secure();
    final id = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    setState(() {
      submitting = true;
      waitingFor = id;
      requestedAt = DateTime.now();
      error = null;
      data = {...?data, 'operation': <String, dynamic>{}};
    });
    try {
      final result = Map<String, dynamic>.from(
        await widget.api
            .request(
              '/system/services/restart',
              method: 'POST',
              body: {'target': target, 'confirm': true, 'request_id': id},
            )
            .timeout(const Duration(seconds: 15)),
      );
      if (mounted && waitingFor == id) {
        setState(() => data = {...?data, 'operation': result});
      }
    } catch (e) {
      if (mounted && waitingFor == id) {
        setState(() {
          if (e is ApiException && e.status < 500) {
            waitingFor = null;
            requestedAt = null;
            error = e.toString();
          } else {
            error =
                'The connection was interrupted. Checking whether the restart was accepted…';
          }
        });
      }
    } finally {
      if (mounted) {
        setState(() => submitting = false);
        unawaited(load());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.api.user?['role'] != 'owner') return const SizedBox.shrink();
    final rows = (data?['services'] as List? ?? [])
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
    final job = operation;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const AppText(
          'Restart monitoring, the API, or alerts when needed. These controls do not reboot the AirLink PC.',
        ),
        const SizedBox(height: 16),
        if (data == null && error == null) const LinearProgressIndicator(),
        if (data?['reason'] != null) AppText('${data!['reason']}'),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: AppText(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (busy)
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: AppText(
              'Restart requested. Waiting for the service result…',
            ),
          ),
        if (job['status'] == 'completed')
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: AppText('Service restart completed and verified.'),
          ),
        if (job['status'] == 'failed' || job['status'] == 'unconfirmed')
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: AppText(
              '${job['error'] ?? 'Service restart could not be verified.'}',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        for (final row in rows)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 24,
                runSpacing: 12,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppText(
                        labels[row['key']] ?? '${row['name']}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      AppText('Status: ${row['state'] ?? 'unknown'}'),
                    ],
                  ),
                  OutlinedButton.icon(
                    key: ValueKey('restart-${row['key']}'),
                    onPressed: enabled && row['loaded'] == true
                        ? () => restart('${row['key']}')
                        : null,
                    icon: const Icon(Icons.restart_alt),
                    label: const AppText('Restart'),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            FilledButton.icon(
              key: const ValueKey('restart-all'),
              onPressed:
                  enabled &&
                      rows.length == 3 &&
                      rows.every((row) => row['loaded'] == true)
                  ? () => restart('all')
                  : null,
              icon: const Icon(Icons.restart_alt),
              label: const AppText('Restart API, monitoring and alerts'),
            ),
            TextButton.icon(
              onPressed: loading ? null : load,
              icon: const Icon(Icons.refresh),
              label: const AppText('Refresh status'),
            ),
          ],
        ),
      ],
    );
  }
}
