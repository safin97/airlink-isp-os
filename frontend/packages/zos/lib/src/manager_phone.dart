import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'client.dart';
import 'strings.dart';
import 'manager_phone_words.dart';

class ManagerPhoneActivation extends StatefulWidget {
  const ManagerPhoneActivation({
    super.key,
    required this.client,
    required this.language,
    required this.onDone,
    required this.onSignOut,
    this.now,
  });
  final DateTime Function()? now;
  final ZosClient client;
  final ZosLanguage language;
  final ValueChanged<Object?> onDone;
  final Future<void> Function() onSignOut;
  @override
  State<ManagerPhoneActivation> createState() => _ManagerPhoneActivationState();
}

class _ManagerPhoneActivationState extends State<ManagerPhoneActivation> {
  final code = TextEditingController();
  List<String>? channels;
  String phone = '', channel = 'sms';
  String? challenge, error;
  bool busy = false, consent = false;
  DateTime? resendAt, expiresAt;
  Timer? timer;
  DateTime get instant => widget.now?.call() ?? DateTime.now();
  String t(String value) => managerPhoneText(widget.language, value);
  int get resendIn => resendAt == null
      ? 0
      : ((resendAt!.difference(instant).inMilliseconds / 1000).ceil()).clamp(
          0,
          60,
        );
  bool get expired => expiresAt != null && !instant.isBefore(expiresAt!);
  String problem(Object e) =>
      t(e is ZosError ? e.message : 'Something went wrong. Try again.');
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    timer?.cancel();
    code.dispose();
    super.dispose();
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final status = await widget.client.call('/zos/manager/phone/status');
      if (!mounted) return;
      if (status['required'] == false) {
        final me = await widget.client.call('/zos/me');
        if (mounted) widget.onDone(me);
        return;
      }
      setState(() {
        phone = '${status['phone']}';
        final available = List<String>.from(status['channels']);
        channels = [
          for (final c in ['whatsapp', 'sms'])
            if (available.contains(c)) c,
        ];
        channel = channels!.contains('whatsapp') ? 'whatsapp' : 'sms';
      });
    } catch (e) {
      if (mounted) setState(() => error = problem(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void countdown(int seconds) {
    resendAt = instant.add(Duration(seconds: seconds));
    timer?.cancel();
    timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {});
      if (resendIn == 0 && (expiresAt == null || expired)) timer.cancel();
    });
  }

  Future<void> send() async {
    if (busy || resendIn > 0 || !consent) return;
    setState(() {
      busy = true;
      error = null;
      challenge = null;
      expiresAt = null;
      code.clear();
    });
    try {
      final data = await widget.client.call(
        '/zos/manager/phone/start',
        method: 'POST',
        body: {
          'channel': channel,
          'language': widget.language.code,
          'consent': true,
        },
      );
      if (!mounted) return;
      setState(() {
        challenge = '${data['challenge']}';
        expiresAt = instant.add(
          Duration(seconds: (data['expires_seconds'] as num?)?.toInt() ?? 600),
        );
      });
      countdown((data['resend_seconds'] as num?)?.toInt() ?? 60);
    } catch (e) {
      if (mounted) {
        setState(() => error = problem(e));
        countdown(60);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> confirm() async {
    if (busy || challenge == null || expired) return;
    if (!RegExp(r'^[0-9]{4,10}$').hasMatch(code.text.trim())) {
      setState(() => error = t('Enter the verification code.'));
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.client.call(
        '/zos/manager/phone/confirm',
        method: 'POST',
        body: {'challenge': challenge, 'code': code.text.trim()},
      );
      if (!mounted) return;
      widget.client.keep('${result['token']}');
      widget.onDone(result['staff']);
    } catch (e) {
      if (mounted) setState(() => error = problem(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: widget.language.direction,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Icon(
          Icons.verified_user_outlined,
          size: 44,
          color: Color(0xff225de8),
        ),
        const SizedBox(height: 16),
        Text(
          t('Activate your manager account'),
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        Text(
          t(
            'Verify the phone number added by the owner to open your manager panel.',
          ),
        ),
        const SizedBox(height: 16),
        if (channels == null && busy) const LinearProgressIndicator(),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (channels == null && !busy)
          TextButton(onPressed: load, child: Text(t('Try again'))),
        if (channels != null) ...[
          SelectableText(
            phone,
            key: const ValueKey('manager-activation-phone'),
            textDirection: TextDirection.ltr,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 6),
          Text(t('Wrong number? Ask the owner to update it.')),
          const SizedBox(height: 16),
          if (channels!.isEmpty) ...[
            Text(t('Phone verification is unavailable. Contact the owner.')),
            TextButton(
              onPressed: busy ? null : load,
              child: Text(t('Try again')),
            ),
          ] else ...[
            Text(t('Receive your code by')),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in channels!)
                  ChoiceChip(
                    key: ValueKey('manager-channel-$c'),
                    label: Text(c == 'sms' ? 'SMS' : 'WhatsApp'),
                    avatar: Icon(
                      c == 'sms' ? Icons.sms_outlined : Icons.chat_outlined,
                    ),
                    selected: channel == c,
                    onSelected: busy
                        ? null
                        : (_) => setState(() {
                            if (channel != c) {
                              channel = c;
                              challenge = null;
                              expiresAt = null;
                              code.clear();
                              consent = false;
                              error = null;
                            }
                          }),
                  ),
              ],
            ),
            CheckboxListTile(
              key: const ValueKey('manager-phone-consent'),
              value: consent,
              onChanged: busy
                  ? null
                  : (v) => setState(() => consent = v == true),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(
                t(
                  channel == 'sms'
                      ? 'Agree to receive the verification code by SMS.'
                      : 'Agree to receive the verification code on WhatsApp.',
                ),
              ),
            ),
            if (challenge != null) ...[
              Text(
                t(
                  channel == 'whatsapp'
                      ? 'Enter the code sent to your WhatsApp number.'
                      : 'Enter the SMS code sent to your phone number.',
                ),
              ),
              const SizedBox(height: 8),
              if (expired)
                Text(t('This verification has expired. Request a new code.')),
              TextField(
                key: const ValueKey('manager-phone-code'),
                controller: code,
                enabled: !busy && !expired,
                keyboardType: TextInputType.number,
                textDirection: TextDirection.ltr,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(10),
                ],
                autofillHints: const [AutofillHints.oneTimeCode],
                decoration: InputDecoration(labelText: t('Verification code')),
                onSubmitted: (_) => confirm(),
              ),
              const SizedBox(height: 12),
              FilledButton(
                key: const ValueKey('manager-phone-confirm'),
                onPressed: busy || expired ? null : confirm,
                child: Text(t('Verify and activate')),
              ),
            ],
            OutlinedButton.icon(
              key: const ValueKey('manager-phone-send'),
              onPressed: busy || !consent || resendIn > 0 ? null : send,
              icon: const Icon(Icons.send_outlined),
              label: Text(
                resendIn > 0
                    ? '${t('Send again in')} $resendIn ${t('seconds')}'
                    : t(
                        challenge == null
                            ? (channel == 'sms'
                                  ? 'Send SMS code'
                                  : 'Send WhatsApp code')
                            : (channel == 'sms'
                                  ? 'Resend SMS code'
                                  : 'Resend WhatsApp code'),
                      ),
              ),
            ),
          ],
        ],
        if (busy && channels != null) const LinearProgressIndicator(),
        const SizedBox(height: 12),
        TextButton(
          key: const ValueKey('manager-phone-signout'),
          onPressed: busy ? null : widget.onSignOut,
          child: Text(context.zos('signOut')),
        ),
      ],
    ),
  );
}
