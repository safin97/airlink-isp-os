import 'app_language.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'api.dart';
import 'section_access.dart';
import 'local_update.dart';
import 'backup_picker.dart';
import 'backup_selection.dart';

const updateFeedUrl =
    'https://github.com/safin97/airlink-isp-os/releases/latest/download/stable.json';

class UpdateCenter extends StatefulWidget {
  final Api api;
  final Future<BackupSelection?> Function() pickLocalFile;
  const UpdateCenter({
    super.key,
    required this.api,
    this.pickLocalFile = pickUpdateFile,
  });

  @override
  State<UpdateCenter> createState() => _UpdateCenterState();
}

class _UpdateCenterState extends State<UpdateCenter> with LanguageRebuild {
  bool get canEdit => canEditSection(widget.api.user ?? {}, 'software_updates');
  Map<String, dynamic>? snapshot;
  String? error;
  String? message;
  String? phase;
  bool checking = false;
  bool busy = false;
  bool localDialog = false;
  bool fetching = false;
  Timer? timer;

  Map get service => snapshot?['state'] as Map? ?? {};
  Map get installation => service['state'] as Map? ?? {};
  Map? get available => service['available'] as Map?;
  bool get configured => service['configured'] == true;
  bool get installSupported => service['install_supported'] != false;
  bool get recovering => installation['status'] == 'failed';
  bool get installing =>
      const {'queued', 'installing'}.contains(installation['status']);
  bool get restartPending => service['restart']?['pending'] == true;
  bool get restartSupported => service['restart_supported'] == true;
  bool get downloading => service['transfer']?['status'] == 'downloading';
  bool get operationActive =>
      service['operation_active'] == true || downloading;

  @override
  void initState() {
    super.initState();
    refresh(check: true);
    timer = Timer.periodic(const Duration(seconds: 3), (tick) {
      if (busy ||
          operationActive ||
          installing ||
          restartPending ||
          tick.tick % 10 == 0) {
        refresh(
          check: !busy && !operationActive && !installing && !restartPending,
        );
      }
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> refresh({bool check = false}) async {
    if (fetching || !mounted) return;
    fetching = true;
    if (check) setState(() => checking = true);
    try {
      var data = Map<String, dynamic>.from(
        await widget.api.request('/updates'),
      );
      if (!mounted) return;
      setState(() => snapshot = data);
      if (check &&
          canEdit &&
          !busy &&
          !operationActive &&
          data['state']?['configured'] == true &&
          !const {
            'queued',
            'installing',
          }.contains(data['state']?['state']?['status'])) {
        await widget.api.request('/updates/check', method: 'POST', body: {});
        data = Map<String, dynamic>.from(await widget.api.request('/updates'));
      }
      if (!mounted) return;
      setState(() {
        snapshot = data;
        error = null;
      });
    } catch (e) {
      if (mounted && !busy) setState(() => error = e.toString());
    } finally {
      fetching = false;
      if (mounted) setState(() => checking = false);
    }
  }

  Future<void> restartSystem() async {
    if (!canEdit ||
        !restartSupported ||
        busy ||
        operationActive ||
        installing ||
        recovering ||
        restartPending) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const AppText('Restart AirLink system?'),
        content: const AppText(
          'This restarts the entire AirLink PC. Monitoring and the dashboard will be unavailable briefly. The page will reconnect when the server returns.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const AppText('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const AppText('Restart system'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      busy = true;
      error = null;
      message = null;
      phase = 'Requesting system restart…';
    });
    try {
      final accepted = await widget.api.request(
        '/system/restart',
        method: 'POST',
        body: {'confirm': true},
      );
      if (!mounted) return;
      final previousBoot = accepted['boot_id'];
      setState(
        () => phase = 'Restart requested. Waiting for the server to return…',
      );
      final deadline = DateTime.now().add(const Duration(minutes: 5));
      while (mounted && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(seconds: 3));
        if (!mounted) return;
        try {
          final data = Map<String, dynamic>.from(
            await widget.api.request('/updates'),
          );
          if (!mounted) return;
          setState(() => snapshot = data);
          final boot = data['state']?['restart']?['boot_id'];
          if (previousBoot != null && boot != null && boot != previousBoot) {
            setState(() => message = 'System restarted successfully.');
            return;
          }
        } catch (_) {
          // A disconnected API is expected during reboot, not proof of completion.
        }
      }
      if (mounted) {
        setState(
          () => message =
              'Restart is not yet confirmed. Check the AirLink PC before trying again.',
        );
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          phase = null;
        });
      }
    }
  }

  Future<void> updateNow() async {
    if (!canEdit) return;
    final release = available;
    if (release == null || busy || operationActive || !installSupported) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Update to ${release['version']}?'),
        content: const AppText(
          'The server will download and verify the signed package, back up the database, and install the update. Monitoring pauses briefly while services restart.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const AppText('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const AppText('Update now'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await runUpdate(Map<String, dynamic>.from(release));
    }
  }

  Future<void> scheduleUpdate() async {
    if (!canEdit) return;
    final release = available;
    if (release == null || busy || operationActive || !installSupported) return;
    final controller = TextEditingController();
    final at = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Schedule ${release['version']}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AppText(
              'The signed package will be downloaded and verified now. Monitoring pauses at the scheduled installation time.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              decoration: InputDecoration(
                labelText: tr('Date and time with timezone'),
                hintText: tr('2026-12-01T02:00:00+01:00'),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const AppText('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const AppText('Schedule'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (at == null || !mounted) return;
    final date = DateTime.tryParse(at);
    if (date == null ||
        !date.isAfter(DateTime.now()) ||
        !RegExp(r'(Z|[+-]\d{2}:\d{2})$').hasMatch(at)) {
      setState(
        () => error = 'Enter a future date and time including its timezone.',
      );
      return;
    }
    await runUpdate(Map<String, dynamic>.from(release), at: at);
  }

  Future<void> prepareDownload(Map<String, dynamic> expected) async {
    Object? requestError;
    try {
      final response = await widget.api.request(
        '/updates/download',
        method: 'POST',
        body: {...expected, 'background': true},
      );
      // Older controllers complete the download before replying.
      if (response['status'] != 'downloading') return;
    } catch (e) {
      // A disconnected request does not cancel the server's download.
      requestError = e;
    }
    final deadline = DateTime.now().add(const Duration(hours: 1));
    while (mounted && DateTime.now().isBefore(deadline)) {
      Map<String, dynamic> data;
      try {
        data = Map<String, dynamic>.from(await widget.api.request('/updates'));
      } catch (_) {
        if (!mounted) return;
        setState(() => phase = 'Reconnecting to check download progress…');
        await Future<void>.delayed(const Duration(seconds: 3));
        continue;
      }
      if (!mounted) return;
      setState(() => snapshot = data);
      final transfer = service['transfer'] as Map? ?? {};
      if (transfer['version'] != expected['version'] ||
          transfer['sequence'] != expected['sequence']) {
        throw requestError ??
            StateError(
              'The prepared release changed. Check again before updating.',
            );
      }
      if (transfer['status'] == 'failed') {
        throw StateError(
          transfer['error']?.toString() ?? 'Download failed. Retry the update.',
        );
      }
      if (transfer['status'] == 'verified' &&
          service['operation_active'] != true) {
        return;
      }
      if (transfer['status'] != 'downloading' &&
          transfer['status'] != 'verified') {
        throw requestError ??
            StateError(
              'Download status is unavailable. Check the server before retrying.',
            );
      }
      setState(() => phase = 'Downloading signed update…');
      await Future<void>.delayed(const Duration(seconds: 3));
    }
    if (mounted) {
      throw StateError(
        'The download has not reported completion. Check its progress before retrying.',
      );
    }
  }

  Future<void> runUpdate(Map<String, dynamic> release, {String? at}) async {
    final local = release['upload_token'] != null;
    final expected = {
      'version': release['version'],
      'sequence': release['sequence'],
    };
    final previousFinish = installation['finished'];
    setState(() {
      busy = true;
      error = null;
      message = null;
      phase = local
          ? 'Starting local installation…'
          : 'Downloading signed update…';
    });
    try {
      if (!local) {
        await prepareDownload(expected);
        if (!mounted) return;
        setState(() => phase = 'Verifying package…');
        await widget.api.request(
          '/updates/verify',
          method: 'POST',
          body: expected,
        );
      }
      if (!mounted) return;
      if (at != null) {
        await widget.api.request(
          '/updates/schedule',
          method: 'POST',
          body: {...expected, 'at': at},
        );
        if (mounted) {
          setState(() => message = 'Verified update scheduled for $at.');
        }
        return;
      }
      setState(() => phase = 'Starting installation…');
      await widget.api.request(
        local ? '/updates/local/install' : '/updates/install',
        method: 'POST',
        body: local
            ? {...expected, 'token': release['upload_token'], 'confirm': true}
            : expected,
      );
      final deadline = DateTime.now().add(const Duration(minutes: 30));
      while (mounted && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(seconds: 2));
        if (!mounted) return;
        Map<String, dynamic> data;
        try {
          data = Map<String, dynamic>.from(
            await widget.api.request('/updates'),
          );
        } catch (_) {
          if (mounted) {
            setState(() => phase = 'Reconnecting while services restart…');
          }
          continue;
        }
        if (!mounted) return;
        setState(() => snapshot = data);
        final status = data['state']?['state'] as Map? ?? {};
        if (status['status'] == 'failed' || status['status'] == 'rejected') {
          throw StateError(
            status['error']?.toString() ??
                'Installation failed. Review recovery information on the server.',
          );
        }
        if (status['status'] == 'installed' &&
            status['version'] == release['version'] &&
            status['finished'] != previousFinish) {
          setState(
            () => message = status['reboot_required'] == true
                ? 'Update installed. Restart the server when convenient.'
                : 'Update installed successfully.',
          );
          return;
        }
        setState(
          () => phase = status['status'] == 'installing'
              ? 'Installing update and checking services…'
              : 'Waiting for the installer to start…',
        );
      }
      if (mounted) {
        setState(
          () => message =
              'Installation has not reported completion. Check the server status; do not start another update.',
        );
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          phase = null;
        });
        // Poll status only: keep a failed-operation error visible to the owner.
        try {
          final data = Map<String, dynamic>.from(
            await widget.api.request('/updates'),
          );
          if (mounted) setState(() => snapshot = data);
        } catch (_) {}
      }
    }
  }

  Future<void> localUpdate() async {
    if (!canEdit ||
        busy ||
        operationActive ||
        installing ||
        recovering ||
        restartPending) {
      return;
    }
    setState(() {
      busy = true;
      localDialog = true;
    });
    final release = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (context) =>
          LocalUpdateDialog(api: widget.api, pickFile: widget.pickLocalFile),
    );
    if (!mounted) return;
    setState(() {
      busy = false;
      localDialog = false;
    });
    if (release != null) await runUpdate(release);
  }

  @override
  Widget build(BuildContext context) {
    final release = available;
    final transfer = service['transfer'] as Map? ?? {};
    final total = (transfer['total'] as num?)?.toDouble() ?? 0;
    final received = (transfer['received'] as num?)?.toDouble() ?? 0;
    final progress = downloading && total > 0
        ? (received / total).clamp(0.0, 1.0)
        : null;
    final canInstall =
        canEdit &&
        configured &&
        installSupported &&
        release != null &&
        !busy &&
        !operationActive &&
        !checking &&
        !installing &&
        !recovering &&
        !restartPending &&
        error == null;
    final canRestart =
        canEdit &&
        restartSupported &&
        !busy &&
        !operationActive &&
        !checking &&
        !installing &&
        !recovering &&
        !restartPending;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!canEdit) const AppText('Read-only access'),
        Text(
          'Current version: ${snapshot?['current_version'] ?? (error == null ? 'Loading…' : 'Unavailable')}',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 12),
        const AppText(
          'Releases are fetched automatically from GitHub. Signed updates download and install here without opening another tab.',
        ),
        if (service['preview'] == true) ...[
          const SizedBox(height: 12),
          const AppText(
            'Local preview: release checks are live. Install updates or restart from the dashboard hosted on your AirLink PC.',
          ),
        ],
        if (snapshot != null && !configured) ...[
          const SizedBox(height: 12),
          const AppText(
            'Install the trusted publisher configuration on this appliance before checking for updates.',
          ),
        ],
        const SizedBox(height: 20),
        if (checking) const LinearProgressIndicator(),
        if (error != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (message != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(message!),
          ),
        if (release != null) ...[
          Text(
            'Available release: ${release['version']}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(
            '${((release['size'] as num? ?? 0) / (1024 * 1024)).toStringAsFixed(1)} MB · Signature verified',
          ),
          const SizedBox(height: 12),
          Text(
            release['reboot_required'] == true
                ? 'A restart is required after installation.'
                : 'No restart required.',
          ),
        ] else if (error == null &&
            service['last_check']?['up_to_date'] == true)
          const AppText('You are up to date.'),
        if (recovering)
          AppText(
            'The last installation failed. Review local recovery before retrying.',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if ((busy && !localDialog) ||
            operationActive ||
            installing ||
            restartPending) ...[
          const SizedBox(height: 16),
          Text(
            phase ??
                (downloading
                    ? 'Downloading signed update…'
                    : operationActive
                    ? 'An update operation is running on the server…'
                    : restartPending
                    ? 'System restart requested. Waiting for the server…'
                    : 'Installation is running on the server…'),
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(value: progress),
        ],
        const SizedBox(height: 20),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            FilledButton.icon(
              onPressed: canInstall ? updateNow : null,
              icon: const Icon(Icons.system_update_alt),
              label: const AppText('Update now'),
            ),
            OutlinedButton(
              onPressed:
                  canEdit &&
                      (configured || snapshot == null) &&
                      !busy &&
                      !operationActive &&
                      !checking &&
                      !installing
                  ? () => refresh(check: true)
                  : null,
              child: const AppText('Check again'),
            ),
            OutlinedButton(
              onPressed: canInstall ? scheduleUpdate : null,
              child: const AppText('Schedule update'),
            ),
            OutlinedButton.icon(
              onPressed:
                  canEdit &&
                      installSupported &&
                      service['local_update_supported'] == true &&
                      !busy &&
                      !operationActive &&
                      !installing &&
                      !recovering &&
                      !restartPending
                  ? localUpdate
                  : null,
              icon: const Icon(Icons.upload_file),
              label: const AppText('Update from file'),
            ),
            OutlinedButton.icon(
              onPressed: canRestart ? restartSystem : null,
              icon: const Icon(Icons.restart_alt),
              label: const AppText('Restart system'),
            ),
          ],
        ),
        const SizedBox(height: 20),
        if (release != null)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const AppText('Release notes'),
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: SelectableText(
                  release['release_notes']?.toString() ?? '',
                ),
              ),
            ],
          ),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const AppText('Update source'),
          children: [
            const SelectableText(updateFeedUrl),
            TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(
                  const ClipboardData(text: updateFeedUrl),
                );
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: AppText('Update URL copied')),
                  );
                }
              },
              icon: const Icon(Icons.copy_outlined),
              label: const AppText('Copy URL'),
            ),
          ],
        ),
        const SizedBox(height: 20),
        AppText(
          'Update history',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        if ((snapshot?['history'] as List? ?? []).isEmpty)
          const AppText('No update actions recorded.'),
        for (final item in (snapshot?['history'] as List? ?? []))
          ListTile(
            title: Text('${item['version']} · ${item['status']}'),
            subtitle: Text(item['created_at'].toString()),
          ),
      ],
    );
  }
}
