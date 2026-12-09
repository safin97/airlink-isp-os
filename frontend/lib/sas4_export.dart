import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'app_language.dart';
import 'backup_file.dart';

class Sas4ExportDialog extends StatefulWidget {
  final Api api;
  final Future<void> Function(Uint8List, String)? saveFile;
  const Sas4ExportDialog({super.key, required this.api, this.saveFile});

  @override
  State<Sas4ExportDialog> createState() => _Sas4ExportDialogState();
}

class _Sas4ExportDialogState extends State<Sas4ExportDialog> {
  bool includePasswords = false;
  bool busy = false;
  bool downloading = false;
  bool saved = false;
  bool cancelling = false;
  String? jobId;
  String? error;
  Map<String, dynamic>? job;
  Timer? poll;

  @override
  void dispose() {
    poll?.cancel();
    super.dispose();
  }

  Future<void> start() async {
    setState(() {
      busy = true;
      error = null;
      job = null;
      jobId = null;
      saved = false;
    });
    try {
      final result = await widget.api.request(
        '/integrations/sas4/client-exports',
        method: 'POST',
        body: {'include_passwords': includePasswords},
      );
      if (!mounted) return;
      jobId = result['id'] as String;
      await refresh();
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e.toString();
          busy = false;
          if (e is ApiException && e.status == 404) job = {'status': 'failed'};
        });
      }
    }
  }

  Future<void> refresh() async {
    poll?.cancel();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = Map<String, dynamic>.from(
        await widget.api.request('/integrations/sas4/client-exports/$jobId'),
      );
      if (!mounted) return;
      setState(() {
        job = result;
        busy = result['status'] == 'working';
        if (result['status'] == 'failed') error = result['error'] as String?;
      });
      if (busy) poll = Timer(const Duration(seconds: 2), refresh);
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e.toString();
          busy = false;
          if (e is ApiException && e.status == 404) job = {'status': 'failed'};
        });
      }
    }
  }

  Future<void> download() async {
    setState(() {
      downloading = true;
      error = null;
    });
    try {
      final bytes = await widget.api.request(
        '/integrations/sas4/client-exports/$jobId/file',
        binary: true,
      );
      if (!mounted) return;
      await (widget.saveFile ?? saveBackupFile)(
        bytes as Uint8List,
        job!['filename'] as String,
      );
      if (mounted) setState(() => saved = true);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => downloading = false);
    }
  }

  Future<void> close() async {
    poll?.cancel();
    if (jobId != null &&
        job?['status'] != 'ready' &&
        job?['status'] != 'failed') {
      setState(() => cancelling = true);
      try {
        await widget.api.request(
          '/integrations/sas4/client-exports/$jobId/cancel',
          method: 'POST',
        );
      } catch (e) {
        if (e is! ApiException || e.status != 404) {
          if (mounted) {
            setState(() {
              error = e.toString();
              cancelling = false;
            });
          }
          return;
        }
      }
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final ready = job?['status'] == 'ready';
    final recover = job?['include_passwords'] == true;
    return PopScope(
      canPop: !busy && !downloading && !cancelling,
      child: AlertDialog(
        title: const AppText('Export all users to Excel'),
        content: SizedBox(
          width: 620,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const AppText(
                  'Exports every user your AirLink connection can read, including offline and expired users. No AirLink Export to Excel permission is required. The current search and page do not limit the export.',
                ),
                const SizedBox(height: 12),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const AppText('Include passwords for AirLink recovery'),
                  subtitle: const AppText(
                    'Includes passwords only if AirLink returns them. Hidden passwords cannot be recovered. Store password-containing files privately.',
                  ),
                  value: includePasswords,
                  onChanged: busy || downloading || ready
                      ? null
                      : (value) => setState(() => includePasswords = value!),
                ),
                if (!includePasswords)
                  const AppText(
                    'Without passwords, this is a users report. You must supply passwords before importing it into AirLink.',
                  ),
                if (!kIsWeb && widget.saveFile == null)
                  const AppText(
                    'Open AirLink in a web browser to download Excel files.',
                  ),
                if (busy) ...[
                  const SizedBox(height: 16),
                  const LinearProgressIndicator(),
                  const SizedBox(height: 8),
                  AppText(
                    job?['total'] == null
                        ? 'Collecting all available users…'
                        : 'Preparing ${job!['processed']} of ${job!['total']} users. Keep this window open.',
                  ),
                ],
                if (ready) ...[
                  const SizedBox(height: 16),
                  AppText(
                    '${job!['total']} users ready. Download is available for 15 minutes.',
                  ),
                  if (recover)
                    const AppText('Passwords are included for AirLink import.'),
                ],
                if (saved)
                  const AppText(
                    'Download started. Check your browser downloads.',
                  ),
                if (error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                  if (jobId != null && job?['status'] != 'failed')
                    TextButton(
                      onPressed: busy || downloading ? null : refresh,
                      child: const AppText('Check export status'),
                    ),
                ],
                const SizedBox(height: 18),
                const AppText(
                  'Recover in AirLink',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                const AppText(
                  '1. Create matching service profiles and managers on the destination.\n'
                  '2. Open AirLink → Tools → Import Data and upload the Excel file.\n'
                  '3. Choose Users, match the column headers, and select Ignore Header.\n'
                  '4. Review validation before importing. Enable Update Existing Records only if you intend to overwrite matching users and your AirLink version supports it.',
                ),
                const SizedBox(height: 8),
                const AppText(
                  'Review the Recovery guide and Account status sheets. Disabled state, MAC locks, site assignments, billing, balances, quotas and session history need separate recovery. This is not a full AirLink backup.',
                ),
                TextButton.icon(
                  onPressed: () async {
                    final opened = await launchUrl(
                      Uri.parse('http://airlinkcom.online/'),
                      mode: LaunchMode.externalApplication,
                    );
                    if (!opened && mounted) {
                      setState(
                        () => error =
                            'Open airlinkcom.online in your browser, then Tools → Import Data.',
                      );
                    }
                  },
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: const AppText('Open AirLink'),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: downloading || cancelling || (busy && jobId == null)
                ? null
                : close,
            child: AppText(busy ? 'Cancel export' : 'Close'),
          ),
          if (ready)
            FilledButton.icon(
              onPressed: downloading ? null : download,
              icon: const Icon(Icons.download),
              label: AppText(downloading ? 'Downloading…' : 'Download Excel'),
            )
          else
            FilledButton.icon(
              onPressed:
                  busy ||
                      cancelling ||
                      (jobId != null && job?['status'] != 'failed') ||
                      (!kIsWeb && widget.saveFile == null)
                  ? null
                  : start,
              icon: const Icon(Icons.table_view),
              label: AppText(busy ? 'Preparing…' : 'Export all users'),
            ),
        ],
      ),
    );
  }
}
