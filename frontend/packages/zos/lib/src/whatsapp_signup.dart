import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'client.dart';
import 'strings.dart';
import 'whatsapp_words.dart';

class WhatsAppSignup extends StatefulWidget {
  const WhatsAppSignup({
    super.key,
    required this.client,
    required this.language,
    required this.onDone,
    required this.onBack,
    this.whatsappEnabled = true,
    this.smsEnabled = false,
  });
  final ZosClient client;
  final ZosLanguage language;
  final ValueChanged<Map<String, dynamic>> onDone;
  final VoidCallback onBack;
  final bool whatsappEnabled, smsEnabled;
  @override
  State<WhatsAppSignup> createState() => _WhatsAppSignupState();
}

class _WhatsAppSignupState extends State<WhatsAppSignup> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController(),
      phone = TextEditingController(),
      password = TextEditingController(),
      code = TextEditingController();
  String? challenge, sentTo, error;
  bool consent = false, busy = false;
  late String channel;
  bool get sms => channel == 'sms';
  int resendIn = 0;
  Timer? timer;
  String t(String value) => whatsappText(widget.language, value);
  @override
  void initState() {
    super.initState();
    channel = widget.whatsappEnabled ? 'whatsapp' : 'sms';
  }

  @override
  void dispose() {
    timer?.cancel();
    for (final c in [name, phone, password, code]) {
      c.dispose();
    }
    super.dispose();
  }

  void countdown(int seconds) {
    timer?.cancel();
    setState(() => resendIn = seconds);
    timer = Timer.periodic(const Duration(seconds: 1), (clock) {
      if (!mounted || resendIn <= 1) {
        clock.cancel();
        if (mounted) setState(() => resendIn = 0);
      } else {
        setState(() => resendIn--);
      }
    });
  }

  Future<void> send({bool resend = false}) async {
    if (busy || (!resend && !(form.currentState?.validate() ?? false))) return;
    if (!consent) {
      setState(
        () => error = t(
          sms
              ? 'Agree to receive the verification code by SMS.'
              : 'Agree to receive the verification code on WhatsApp.',
        ),
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final data = await widget.client.call(
        '/zos/customer/phone/start',
        method: 'POST',
        body: {
          'name': name.text.trim(),
          'phone': phone.text.trim(),
          'password': password.text,
          'consent': true,
          'language': widget.language.code,
          'channel': channel,
        },
      );
      if (!mounted) return;
      setState(() {
        challenge = '${data['challenge']}';
        sentTo = '${data['phone']}';
        code.clear();
      });
      countdown((data['resend_seconds'] as num?)?.toInt() ?? 60);
    } catch (e) {
      if (mounted) {
        setState(() => error = t(e.toString()));
        countdown(60);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> confirm() async {
    if (busy ||
        challenge == null ||
        !(form.currentState?.validate() ?? false)) {
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final data = await widget.client.call(
        '/zos/customer/phone/confirm',
        method: 'POST',
        body: {'challenge': challenge, 'code': code.text.trim()},
      );
      if (!mounted) return;
      widget.client.keep('${data['token']}');
      widget.onDone(Map<String, dynamic>.from(data['customer'] as Map));
    } catch (e) {
      if (mounted) setState(() => error = t(e.toString()));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: widget.language.direction,
    child: Form(
      key: form,
      child: AutofillGroup(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(
              sms ? Icons.sms_outlined : Icons.chat_outlined,
              size: 40,
              color: sms ? const Color(0xff205ce5) : const Color(0xff168a5a),
            ),
            const SizedBox(height: 12),
            Text(
              t(
                challenge == null
                    ? (sms ? 'Sign up with SMS' : 'Sign up with WhatsApp')
                    : (sms ? 'Check your messages' : 'Check WhatsApp'),
              ),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            if (widget.smsEnabled && widget.whatsappEnabled) ...[
              Text(t('Receive your code by')),
              const SizedBox(height: 8),
              SegmentedButton<String>(
                key: const ValueKey('phone-signup-channel'),
                segments: [
                  ButtonSegment(
                    value: 'whatsapp',
                    label: Text(t('WhatsApp')),
                    icon: const Icon(Icons.chat_outlined),
                  ),
                  ButtonSegment(
                    value: 'sms',
                    label: Text(t('SMS')),
                    icon: const Icon(Icons.sms_outlined),
                  ),
                ],
                selected: {channel},
                showSelectedIcon: false,
                onSelectionChanged: busy
                    ? null
                    : (values) => setState(() {
                        if (channel == values.single) return;
                        channel = values.single;
                        challenge = null;
                        sentTo = null;
                        code.clear();
                        consent = false;
                        error = null;
                      }),
              ),
              const SizedBox(height: 16),
            ],
            if (challenge == null) ...[
              TextFormField(
                key: const ValueKey('whatsapp-name'),
                controller: name,
                enabled: !busy,
                decoration: InputDecoration(labelText: t('Your name')),
                autofillHints: const [AutofillHints.name],
                validator: (v) => (v ?? '').trim().isEmpty
                    ? t('This field is required')
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const ValueKey('whatsapp-phone'),
                controller: phone,
                enabled: !busy,
                keyboardType: TextInputType.phone,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(
                  labelText: t(sms ? 'Phone number' : 'WhatsApp number'),
                  hintText: '+9647501234567',
                ),
                autofillHints: const [AutofillHints.telephoneNumber],
                validator: (v) =>
                    RegExp(r'^\+?[0-9 ()-]{8,30}$').hasMatch((v ?? '').trim())
                    ? null
                    : t('Enter your phone number with its country code.'),
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const ValueKey('whatsapp-password'),
                controller: password,
                enabled: !busy,
                obscureText: true,
                autofillHints: const [AutofillHints.newPassword],
                decoration: InputDecoration(labelText: t('Password')),
                validator: (v) => (v ?? '').length < 8
                    ? t('Use at least 8 characters.')
                    : null,
              ),
              CheckboxListTile(
                key: const ValueKey('whatsapp-consent'),
                contentPadding: EdgeInsets.zero,
                value: consent,
                onChanged: busy
                    ? null
                    : (v) => setState(() => consent = v == true),
                title: Text(
                  t(
                    sms
                        ? 'I agree to receive an SMS code to verify my number.'
                        : 'I agree to receive a WhatsApp code to verify my number.',
                  ),
                ),
              ),
            ] else ...[
              Text(
                t(
                  sms
                      ? 'Enter the SMS code sent to your phone number.'
                      : 'Enter the code sent to your WhatsApp number.',
                ),
              ),
              Text(sentTo!, textDirection: TextDirection.ltr),
              const SizedBox(height: 12),
              TextFormField(
                key: const ValueKey('whatsapp-code'),
                controller: code,
                enabled: !busy,
                keyboardType: TextInputType.number,
                textDirection: TextDirection.ltr,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(10),
                ],
                autofillHints: const [AutofillHints.oneTimeCode],
                decoration: InputDecoration(labelText: t('Verification code')),
                validator: (v) =>
                    RegExp(r'^[0-9]{4,10}$').hasMatch((v ?? '').trim())
                    ? null
                    : t('Enter the verification code.'),
                onFieldSubmitted: (_) => confirm(),
              ),
            ],
            if (error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: 12),
            FilledButton(
              key: const ValueKey('whatsapp-submit'),
              onPressed: busy || (challenge == null && resendIn > 0)
                  ? null
                  : challenge == null
                  ? () => send()
                  : confirm,
              child: Text(
                t(
                  busy
                      ? 'Please wait…'
                      : challenge == null
                      ? (sms ? 'Send SMS code' : 'Send WhatsApp code')
                      : 'Verify and create account',
                ),
              ),
            ),
            if (resendIn > 0)
              Text(
                '${t('Send again in')} $resendIn ${t('seconds')}',
                textAlign: TextAlign.center,
              ),
            if (challenge != null) ...[
              TextButton(
                key: const ValueKey('whatsapp-resend'),
                onPressed: busy || resendIn > 0
                    ? null
                    : () => send(resend: true),
                child: Text(
                  t(sms ? 'Resend SMS code' : 'Resend WhatsApp code'),
                ),
              ),
              TextButton(
                key: const ValueKey('whatsapp-change-number'),
                onPressed: busy
                    ? null
                    : () => setState(() {
                        challenge = null;
                        error = null;
                        code.clear();
                      }),
                child: Text(
                  t(
                    widget.smsEnabled && widget.whatsappEnabled
                        ? 'Change number or method'
                        : 'Change number',
                  ),
                ),
              ),
            ],
            TextButton(
              onPressed: busy ? null : widget.onBack,
              child: Text(t('Back to sign in')),
            ),
          ],
        ),
      ),
    ),
  );
}
