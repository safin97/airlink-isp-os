import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'app_language.dart';
import 'kss_design.dart';
import 'kss_session.dart';
import 'kss_wallet.dart';

class KssScannerPage extends StatefulWidget {
  const KssScannerPage({
    super.key,
    required this.session,
    required this.onOpenApp,
    required this.active,
  });
  final KssSession session;
  final ValueChanged<String> onOpenApp;
  final bool active;
  @override
  State<KssScannerPage> createState() => _KssScannerPageState();
}

class _KssScannerPageState extends State<KssScannerPage> {
  final controller = MobileScannerController(
    autoStart: false,
    formats: const [BarcodeFormat.qrCode],
  );
  final text = TextEditingController();
  bool camera = false, busy = false;
  String? error;
  bool get supported =>
      kIsWeb ||
      const [
        TargetPlatform.android,
        TargetPlatform.iOS,
        TargetPlatform.macOS,
      ].contains(defaultTargetPlatform);
  @override
  void didUpdateWidget(KssScannerPage old) {
    super.didUpdateWidget(old);
    if (!widget.active && old.active) {
      controller.stop();
      camera = false;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!TickerMode.valuesOf(context).enabled && camera) {
      controller.stop();
      camera = false;
    }
  }

  @override
  void dispose() {
    controller.dispose();
    text.dispose();
    super.dispose();
  }

  Future<void> start() async {
    setState(() {
      camera = true;
      error = null;
    });
    try {
      await controller.start();
    } catch (e) {
      if (mounted) {
        setState(
          () => error = tr(
            'Camera access is unavailable. Allow camera access in your device settings or enter a KSS code below.',
          ),
        );
      }
    }
  }

  Future<void> resolve(String code) async {
    if (busy || code.trim().isEmpty) return;
    setState(() => busy = true);
    if (camera) await controller.stop();
    try {
      if (!mounted || !await widget.session.signIn(context)) return;
      final row = kssMap(
        await widget.session.client.call(
          '/zos/kss/superapp/qr/resolve',
          method: 'POST',
          body: {'code': code.trim()},
        ),
      );
      if (!mounted) return;
      if (row['kind'] == 'payment') {
        if (await kssConfirm(
          context,
          'Confirm payment',
          '${tr('To')}: ${row['recipient_name']}\n${kssAmount(row['amount_iqd'])}',
        )) {
          final receipt = kssMap(
            await widget.session.client.call(
              '/zos/kss/wallet/transfer',
              method: 'POST',
              body: {
                'recipient_id': row['recipient_id'],
                'amount_iqd': row['amount_iqd'],
                'payment_request': row['request_id'],
                'idempotency_key': 'qr-${row['request_id']}',
              },
            ),
          );
          if (mounted) await kssShowReceipt(context, receipt);
        }
      } else if (row['kind'] == 'app') {
        if (await kssConfirm(
          context,
          'Open service',
          kssWords(row['name']),
          action: 'Open',
        )) {
          widget.onOpenApp('${row['app_id']}');
        }
      } else {
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(
              tr(
                row['kind'] == 'ticket' ? 'Ticket verification' : 'My bookings',
              ),
            ),
            content: SelectableText(
              '${tr('Reference')}: ${row['reference'] ?? row['id']}\n${tr('Status')}: ${tr('${row['status']}')}',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(tr('Close')),
              ),
              FilledButton(
                onPressed: () {
                  Navigator.pop(context);
                  widget.onOpenApp('${row['app_id']}');
                },
                child: Text(tr('Open')),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          camera = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => KssPageBody(
    title: 'QR Scanner',
    children: [
      KssCard(
        child: Column(
          children: [
            if (camera && widget.active)
              ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: SizedBox(
                  height: 360,
                  child: MobileScanner(
                    controller: controller,
                    onDetect: (capture) {
                      final value = capture.barcodes.firstOrNull?.rawValue;
                      if (value != null) resolve(value);
                    },
                    errorBuilder: (context, error) => const KssEmpty(
                      'Camera access is unavailable. Allow camera access in your device settings or enter a KSS code below.',
                      icon: Icons.no_photography_outlined,
                    ),
                    overlayBuilder: (context, box) => Center(
                      child: Container(
                        width: 230,
                        height: 230,
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.white, width: 3),
                          borderRadius: BorderRadius.circular(25),
                        ),
                      ),
                    ),
                  ),
                ),
              )
            else ...[
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: kssBlue.withValues(alpha: .08),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.qr_code_scanner,
                  size: 64,
                  color: kssBlue,
                ),
              ),
              const SizedBox(height: 20),
              Text(
                tr('Scan & use with KSS'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 10),
              Text(
                tr(
                  'Scan a KSS code to open a service, view a booking or confirm a payment.',
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              if (supported)
                FilledButton.icon(
                  onPressed: busy ? null : start,
                  icon: const Icon(Icons.camera_alt_outlined),
                  label: Text(tr('Allow camera')),
                ),
            ],
            if (busy) const LinearProgressIndicator(),
            if (error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  tr(error!),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: 20),
            TextField(
              controller: text,
              decoration: InputDecoration(
                labelText: tr('Enter KSS QR code'),
                hintText: 'kss://app/…',
              ),
              onSubmitted: busy ? null : resolve,
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: busy ? null : () => resolve(text.text),
              icon: const Icon(Icons.verified_user_outlined),
              label: Text(tr('Validate code')),
            ),
          ],
        ),
      ),
      const SizedBox(height: 20),
      for (final item in [
        (Icons.account_balance_wallet_outlined, 'KSS payments'),
        (Icons.apps_rounded, 'Services & application links'),
        (Icons.confirmation_number_outlined, 'Bookings & ticket verification'),
      ])
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: KssCard(
            child: Row(
              children: [
                Icon(item.$1, color: kssBlue),
                const SizedBox(width: 15),
                Expanded(
                  child: Text(
                    tr(item.$2),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        ),
    ],
  );
}
