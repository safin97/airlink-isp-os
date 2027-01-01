import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:zos/zos.dart';
import 'app_language.dart';
import 'kss_design.dart';
import 'kss_session.dart';
import 'kss_qr_view.dart';

const withdrawalPath = '/zos/kss/wallet/withdrawals';

class KssWithdrawalDialog extends StatefulWidget {
  const KssWithdrawalDialog({
    super.key,
    required this.client,
    required this.withdrawal,
  });
  final ZosClient client;
  final Map<String, dynamic> withdrawal;
  @override
  State<KssWithdrawalDialog> createState() => _KssWithdrawalDialogState();
}

class _KssWithdrawalDialogState extends State<KssWithdrawalDialog>
    with WidgetsBindingObserver {
  late Map<String, dynamic> row;
  final elapsed = Stopwatch();
  Duration window = Duration.zero;
  Timer? timer;
  bool busy = false, expanded = false;
  String? error;
  int ticks = 0;
  int get seconds =>
      (window.inSeconds - elapsed.elapsed.inSeconds).clamp(0, 300);
  bool get pending => row['status'] == 'pending' && seconds > 0;
  String get status => row['status'] == 'pending' && seconds == 0
      ? 'expired'
      : '${row['status']}';

  void accept(Map<String, dynamic> value) {
    row = value;
    final end = DateTime.tryParse('${row['expires_at']}');
    final server = DateTime.tryParse('${row['server_time']}');
    window = end != null && server != null
        ? end.difference(server)
        : Duration.zero;
    elapsed
      ..reset()
      ..start();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    accept(widget.withdrawal);
    expanded = pending && row['code'] is String;
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => ticks++);
      if (row['status'] == 'pending' &&
          (ticks % 5 == 0 || seconds == 0 && ticks % 2 == 0)) {
        refresh();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refresh();
  }

  @override
  void dispose() {
    timer?.cancel();
    elapsed.stop();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> refresh({bool cancel = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final value = await widget.client.call(
        '$withdrawalPath/${row['id']}${cancel ? '/cancel' : ''}',
        method: cancel ? 'POST' : 'GET',
      );
      if (mounted) setState(() => accept(kssMap(value)));
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (expanded) {
      return KssQrFullscreen(
        title: 'Withdraw cash',
        share: kssQrFullscreenShare,
        amount: kssAmount(row['amount_iqd']),
        qr: pending && row['code'] is String
            ? QrImageView(
                key: const ValueKey('wallet-withdrawal-qr'),
                data: row['code'],
                backgroundColor: Colors.white,
              )
            : Center(
                child: Text(
                  tr(
                    status == 'completed'
                        ? 'Withdrawal completed'
                        : status == 'cancelled'
                        ? 'Withdrawal cancelled'
                        : 'Withdrawal QR expired',
                  ),
                ),
              ),
        footer: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (pending)
              Text(
                '${tr('QR expires in')}: ${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}',
              ),
            // Side by side, so the QR keeps more of a short window.
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                if (row['status'] == 'pending')
                  TextButton(
                    key: const ValueKey('wallet-withdrawal-cancel'),
                    onPressed: busy ? null : () => refresh(cancel: true),
                    child: Text(tr('Cancel withdrawal')),
                  ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(tr('Close')),
                ),
              ],
            ),
            if (error != null)
              Text(tr(error!), maxLines: 2, overflow: TextOverflow.ellipsis),
          ],
        ),
        onClose: () => setState(() => expanded = false),
      );
    }
    return AlertDialog(
      key: const ValueKey('wallet-withdrawal-dialog'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 16),
      title: Text(tr('Withdraw cash')),
      contentPadding: const EdgeInsets.fromLTRB(4, 16, 4, 12),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                kssAmount(row['amount_iqd']),
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 12),
              if (pending && row['code'] is String) ...[
                Text(
                  tr(
                    'Show this QR code only to an authorized KSS owner or manager.',
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                GestureDetector(
                  onTap: () => setState(() => expanded = true),
                  child: KssQrBox(
                    child: QrImageView(
                      key: const ValueKey('wallet-withdrawal-qr'),
                      data: row['code'],
                      backgroundColor: Colors.white,
                    ),
                  ),
                ),
                TextButton.icon(
                  key: const ValueKey('wallet-withdrawal-enlarge'),
                  onPressed: () => setState(() => expanded = true),
                  icon: const Icon(Icons.fullscreen),
                  label: Text(tr('Full screen')),
                ),
                const SizedBox(height: 8),
                Text(
                  '${tr('QR expires in')}: ${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}',
                ),
                const SizedBox(height: 8),
                Text(
                  tr(
                    'Your balance is deducted only when staff confirms the withdrawal.',
                  ),
                  textAlign: TextAlign.center,
                ),
                TextButton.icon(
                  onPressed: () =>
                      Clipboard.setData(ClipboardData(text: row['code'])),
                  icon: const Icon(Icons.copy),
                  label: Text(tr('Copy code')),
                ),
              ] else ...[
                Icon(
                  status == 'completed' ? Icons.check_circle : Icons.qr_code_2,
                  size: 48,
                ),
                Text(
                  tr(
                    status == 'completed'
                        ? 'Withdrawal completed'
                        : status == 'cancelled'
                        ? 'Withdrawal cancelled'
                        : 'Withdrawal QR expired',
                  ),
                ),
                if (row['staff_name'] != null)
                  Text('${tr('Cashier')}: ${row['staff_name']}'),
              ],
              if (error != null)
                Text(
                  tr(error!),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (busy) const LinearProgressIndicator(),
            ],
          ),
        ),
      ),
      actions: [
        if (row['status'] == 'pending')
          TextButton(
            key: const ValueKey('wallet-withdrawal-cancel'),
            onPressed: busy ? null : () => refresh(cancel: true),
            child: Text(tr('Cancel withdrawal')),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('Close')),
        ),
      ],
    );
  }
}

class KssCashWithdrawals extends StatefulWidget {
  const KssCashWithdrawals({super.key, required this.client});
  final ZosClient client;
  @override
  State<KssCashWithdrawals> createState() => _KssCashWithdrawalsState();
}

class _KssCashWithdrawalsState extends State<KssCashWithdrawals>
    with WidgetsBindingObserver {
  final scanner = MobileScannerController(
    autoStart: false,
    formats: const [BarcodeFormat.qrCode],
  );
  final code = TextEditingController();
  Map<String, dynamic>? row;
  String? error;
  String activeCode = '';
  bool camera = false, busy = false;
  bool get supported =>
      kIsWeb ||
      [
        TargetPlatform.android,
        TargetPlatform.iOS,
        TargetPlatform.macOS,
      ].contains(defaultTargetPlatform);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && camera) {
      scanner.stop();
      if (mounted) setState(() => camera = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    scanner.dispose();
    code.dispose();
    super.dispose();
  }

  Future<void> start() async {
    setState(() {
      camera = true;
      error = null;
    });
    try {
      await scanner.start();
    } catch (_) {
      if (mounted) {
        setState(() {
          camera = false;
          error =
              'Camera access is unavailable. Allow camera access in your device settings or enter a KSS code below.';
        });
      }
    }
  }

  Future<void> resolve(String value) async {
    if (busy || value.trim().isEmpty) return;
    setState(() {
      busy = true;
      error = null;
      row = null;
    });
    try {
      if (camera) {
        await scanner.stop();
        if (mounted) setState(() => camera = false);
      }
      final result = kssMap(
        await widget.client.call(
          '$withdrawalPath/resolve',
          method: 'POST',
          body: {'code': value.trim()},
        ),
      );
      if (mounted) {
        setState(() {
          row = result;
          activeCode = value.trim();
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> complete() async {
    final current = row;
    if (busy || current == null || current['status'] != 'pending') return;
    if (!await kssConfirm(
      context,
      'Confirm withdrawal',
      '${current['customer_name']}\n${kssAmount(current['amount_iqd'])}\n${tr('Debit the wallet, then hand over cash only after confirmation succeeds.')}',
    )) {
      return;
    }
    if (!mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.client.call(
        '$withdrawalPath/${current['id']}/complete',
        method: 'POST',
        body: {
          'code': activeCode,
          'amount_iqd': current['amount_iqd'],
          'confirmed': true,
        },
      );
      if (mounted) setState(() => row = kssMap(result));
    } catch (e) {
      if (mounted) {
        setState(
          () => error =
              '${tr(e.toString())}\n${tr('Withdrawal not confirmed. Check status before handing over cash.')}',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => KssPageBody(
    title: 'Cash withdrawals',
    children: [
      Text(
        tr(
          'Scan the customer QR code and verify the amount before confirming.',
        ),
      ),
      const SizedBox(height: 16),
      if (supported)
        OutlinedButton.icon(
          onPressed: busy ? null : start,
          icon: const Icon(Icons.qr_code_scanner),
          label: Text(tr('Scan withdrawal QR')),
        ),
      if (camera)
        SizedBox(
          height: 260,
          child: MobileScanner(
            controller: scanner,
            onDetect: (capture) {
              final value = capture.barcodes.firstOrNull?.rawValue;
              if (value != null) resolve(value);
            },
          ),
        ),
      const SizedBox(height: 12),
      TextField(
        controller: code,
        onSubmitted: busy ? null : resolve,
        decoration: InputDecoration(labelText: tr('KSS withdrawal code')),
        autocorrect: false,
      ),
      const SizedBox(height: 12),
      FilledButton.icon(
        key: const ValueKey('withdrawal-resolve'),
        onPressed: busy ? null : () => resolve(code.text),
        icon: const Icon(Icons.search),
        label: Text(tr('Check withdrawal')),
      ),
      if (busy) const LinearProgressIndicator(),
      if (error != null)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(
            tr(error!),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      if (row != null)
        KssCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${row!['customer_name']}',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              Text('${tr('Phone ending')}: ${row!['phone_ending']}'),
              const SizedBox(height: 12),
              Text(
                kssAmount(row!['amount_iqd']),
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 12),
              if (row!['status'] == 'pending') ...[
                Text(
                  tr(
                    'Debit the wallet, then hand over cash only after confirmation succeeds.',
                  ),
                ),
                FilledButton(
                  key: const ValueKey('withdrawal-complete'),
                  onPressed: busy ? null : complete,
                  child: Text(tr('Confirm withdrawal')),
                ),
              ] else
                Text(
                  tr(
                    row!['status'] == 'completed'
                        ? row!['already_completed'] == false
                              ? 'Withdrawal recorded. Hand over cash once.'
                              : 'Already completed. Do not pay again.'
                        : row!['status'] == 'cancelled'
                        ? 'Withdrawal cancelled'
                        : 'Withdrawal QR expired',
                  ),
                ),
              if (row!['transaction_id'] != null)
                SelectableText('${tr('Receipt')}: ${row!['transaction_id']}'),
              if (row!['staff_name'] != null)
                Text('${tr('Cashier')}: ${row!['staff_name']}'),
            ],
          ),
        ),
    ],
  );
}
