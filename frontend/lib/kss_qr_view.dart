import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'app_language.dart';
import 'kss_design.dart';

/// Full-screen share of the screen's shorter side for Withdraw cash and
/// Receive money: large and easy to scan, with a small margin.
const kssQrFullscreenShare = 0.9;

/// The dialog QR's share of the dialog width; below full screen, so Full
/// screen always makes the QR larger.
const kssQrDialogShare = 0.8;

/// The most a QR outside full screen grows: 80% of the widest dialog (560).
const kssQrMostSide = 448.0;

/// One size for every QR shown outside full screen: 80% of the width it sits
/// in, at most [kssQrMostSide], so all QR codes in the app match.
class KssQrBox extends StatelessWidget {
  const KssQrBox({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => FractionallySizedBox(
    widthFactor: kssQrDialogShare,
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: kssQrMostSide),
        child: AspectRatio(aspectRatio: 1, child: child),
      ),
    ),
  );
}

/// The caller owns validity and timers, so full screen never freezes a QR.
class KssQrFullscreen extends StatelessWidget {
  const KssQrFullscreen({
    super.key,
    required this.title,
    required this.amount,
    required this.qr,
    required this.footer,
    required this.onClose,
    this.share = 1,
  });
  final String title, amount;
  final Widget qr, footer;
  final VoidCallback onClose;

  /// Share of the available width the QR takes; 1 fills it. A short window
  /// gives the QR its whole height, so it never ends up smaller than needed.
  final double share;
  @override
  Widget build(BuildContext context) => Dialog.fullscreen(
    child: Scaffold(
      appBar: AppBar(
        leading: IconButton(
          key: const ValueKey('qr-exit-fullscreen'),
          onPressed: onClose,
          icon: const Icon(Icons.fullscreen_exit),
          tooltip: tr('Exit full screen'),
        ),
        title: Text(tr(title)),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Text(
                amount,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: LayoutBuilder(
                  builder: (context, box) => Center(
                    child: SizedBox.square(
                      dimension: share == 1
                          ? box.biggest.shortestSide
                          : (box.maxWidth * share).clamp(0, box.maxHeight),
                      child: qr,
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: footer,
            ),
          ],
        ),
      ),
    ),
  );
}

/// Reuses the same payment-request code; resizing never creates a request.
class KssReceiveQrDialog extends StatefulWidget {
  const KssReceiveQrDialog({
    super.key,
    required this.code,
    required this.amount,
    required this.expiresAt,
    this.now = DateTime.now,
  });
  final String code;
  final int amount;
  final DateTime expiresAt;
  final DateTime Function() now;
  @override
  State<KssReceiveQrDialog> createState() => _KssReceiveQrDialogState();
}

class _KssReceiveQrDialogState extends State<KssReceiveQrDialog>
    with WidgetsBindingObserver {
  bool expanded = false;
  Timer? timer;
  bool get valid => widget.now().isBefore(widget.expiresAt);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) setState(() {});
  }

  @override
  void dispose() {
    timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Widget get qr => valid
      ? QrImageView(
          key: const ValueKey('wallet-receive-qr'),
          data: widget.code,
          backgroundColor: Colors.white,
        )
      : Center(child: Text(tr('QR code expired')));
  @override
  Widget build(BuildContext context) {
    if (expanded) {
      return KssQrFullscreen(
        title: 'Receive with KSS',
        amount: kssAmount(widget.amount),
        share: kssQrFullscreenShare,
        qr: qr,
        footer: Text(
          tr(
            valid
                ? 'This request expires after 15 minutes.'
                : 'QR code expired',
          ),
          textAlign: TextAlign.center,
        ),
        onClose: () => setState(() => expanded = false),
      );
    }
    return AlertDialog(
      title: Text(tr('Receive with KSS')),
      insetPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 16),
      contentPadding: const EdgeInsets.fromLTRB(4, 16, 4, 12),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(kssAmount(widget.amount)),
              const SizedBox(height: 12),
              if (valid) ...[
                GestureDetector(
                  onTap: () => setState(() => expanded = true),
                  child: KssQrBox(child: qr),
                ),
                TextButton.icon(
                  key: const ValueKey('wallet-receive-enlarge'),
                  onPressed: () => setState(() => expanded = true),
                  icon: const Icon(Icons.fullscreen),
                  label: Text(tr('Full screen')),
                ),
                Text(
                  tr('This request expires after 15 minutes.'),
                  textAlign: TextAlign.center,
                ),
              ] else
                Text(tr('QR code expired')),
            ],
          ),
        ),
      ),
      actions: [
        if (valid)
          TextButton(
            onPressed: () =>
                Clipboard.setData(ClipboardData(text: widget.code)),
            child: Text(tr('Copy')),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Close')),
        ),
      ],
    );
  }
}
