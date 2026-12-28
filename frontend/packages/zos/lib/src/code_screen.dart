import 'dart:async';

import 'package:flutter/material.dart';

import 'frame.dart';
import 'strings.dart';

/// Step 2 of a Gmail sign-up: type the 6-digit code from the email.
class ZosCodeScreen extends StatefulWidget {
  const ZosCodeScreen({
    super.key,
    required this.keyPrefix,
    required this.email,
    required this.language,
    required this.onLanguage,
    required this.onConfirm,
    required this.onResend,
    required this.onBack,
    this.resendSeconds = 60,
  });

  /// Keys start with this, for example zos-driver.
  final String keyPrefix;
  final String email;
  final ZosLanguage language;
  final ValueChanged<ZosLanguage> onLanguage;
  final Future<void> Function(String code) onConfirm;

  /// Sends a new code; returns the seconds until the next one may be asked.
  final Future<int> Function() onResend;
  final VoidCallback onBack;
  final int resendSeconds;

  @override
  State<ZosCodeScreen> createState() => _ZosCodeScreenState();
}

class _ZosCodeScreenState extends State<ZosCodeScreen> {
  final form = GlobalKey<FormState>();
  final code = TextEditingController();
  bool sending = false;
  String? problem;
  int resendIn = 0;
  Timer? clock;

  @override
  void initState() {
    super.initState();
    startClock(widget.resendSeconds);
  }

  @override
  void dispose() {
    clock?.cancel();
    code.dispose();
    super.dispose();
  }

  void startClock(int seconds) {
    clock?.cancel();
    resendIn = seconds;
    clock = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted || resendIn <= 1) {
        timer.cancel();
        if (mounted) setState(() => resendIn = 0);
        return;
      }
      setState(() => resendIn -= 1);
    });
  }

  Future<void> run(Future<void> Function() work) async {
    if (sending) return;
    setState(() {
      sending = true;
      problem = null;
    });
    try {
      await work();
    } catch (e) {
      if (mounted) setState(() => problem = zosReason(context, e));
    }
    if (mounted) setState(() => sending = false);
  }

  void confirm() {
    if (!(form.currentState?.validate() ?? false)) return;
    run(() => widget.onConfirm(code.text.trim()));
  }

  void resend() => run(() async {
    final seconds = await widget.onResend();
    if (mounted) setState(() => startClock(seconds));
  });

  @override
  Widget build(BuildContext context) => Form(
    key: form,
    child: ZosNarrow(
      children: [
        ZosSignInHeader(
          title: context.zos('checkGmail'),
          subtitle: context
              .zos('codeSent')
              .replaceAll('{email}', '\u2066${widget.email}\u2069'),
          language: widget.language,
          onLanguage: widget.onLanguage,
        ),
        if (problem != null) ZosNotice(problem!, error: true),
        ZosField(
          fieldKey: '${widget.keyPrefix}-code',
          label: context.zos('activationCode'),
          controller: code,
          phone: true,
          enabled: !sending,
          autofill: const [AutofillHints.oneTimeCode],
          validator: (v) =>
              RegExp(r'^\d{6}$').hasMatch(v) ? null : context.zos('badCode'),
          onSubmitted: confirm,
        ),
        ZosButton(
          key: ValueKey('${widget.keyPrefix}-activate'),
          label: context.zos(sending ? 'signingIn' : 'activateAccount'),
          onPressed: sending ? null : confirm,
        ),
        const SizedBox(height: 12),
        TextButton(
          key: ValueKey('${widget.keyPrefix}-resend'),
          onPressed: sending || resendIn > 0 ? null : resend,
          child: Text(
            resendIn > 0
                ? context
                      .zos('sendAgainIn')
                      .replaceAll('{seconds}', '$resendIn')
                : context.zos('sendAgain'),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
        ),
        TextButton(
          key: ValueKey('${widget.keyPrefix}-change-gmail'),
          onPressed: sending ? null : widget.onBack,
          child: Text(context.zos('changeGmail')),
        ),
      ],
    ),
  );
}
