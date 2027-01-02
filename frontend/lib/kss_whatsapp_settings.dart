import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:zos/zos.dart';
import 'app_language.dart';
import 'kss_design.dart';

class KssWhatsAppSettings extends StatefulWidget {
  const KssWhatsAppSettings({super.key, required this.client});
  final ZosClient client;
  @override
  State<KssWhatsAppSettings> createState() => _KssWhatsAppSettingsState();
}

class _KssWhatsAppSettingsState extends State<KssWhatsAppSettings> {
  final form = GlobalKey<FormState>();
  final account = TextEditingController(),
      service = TextEditingController(),
      token = TextEditingController(),
      limit = TextEditingController(),
      phoneLimit = TextEditingController();
  Map<String, dynamic>? cfg;
  bool busy = false,
      enabled = false,
      smsEnabled = false,
      checked = false,
      whatsappChecked = false,
      dirty = false;
  String? error, notice;
  String t(String value) =>
      whatsappText(ZosLanguage.fromCode(appLanguage.value.code), value);
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    for (final c in [account, service, token, limit, phoneLimit]) {
      c.dispose();
    }
    super.dispose();
  }

  void apply(Object? result) {
    cfg = kssMap(result);
    account.text = '${cfg!['account_sid'] ?? ''}';
    service.text = '${cfg!['service_sid'] ?? ''}';
    limit.text = '${cfg!['daily_limit'] ?? 100}';
    phoneLimit.text = '${cfg!['phone_daily_limit'] ?? 5}';
    token.clear();
    enabled = cfg!['enabled'] == true;
    smsEnabled = cfg!['sms_enabled'] == true;
    checked = cfg!['checked'] == true;
    whatsappChecked =
        cfg!['whatsapp_checked'] == true ||
        (cfg!['whatsapp_checked'] == null && checked);
    dirty = false;
  }

  Future<void> load() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
      notice = null;
    });
    try {
      final data = await widget.client.call('/zos/kss/whatsapp/manage');
      if (mounted) setState(() => apply(data));
    } catch (e) {
      if (mounted) setState(() => error = t(e.toString()));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> reload() async {
    if (busy) return;
    if (dirty) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(t('Discard unsaved changes?')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(t('Cancel')),
            ),
            FilledButton(
              key: const ValueKey('twilio-discard-changes'),
              onPressed: () => Navigator.pop(c, true),
              child: Text(t('Reload saved settings')),
            ),
          ],
        ),
      );
      if (discard != true || !mounted) return;
    }
    await load();
  }

  void changed(String _) => setState(() {
    dirty = true;
    enabled = false;
    smsEnabled = false;
    checked = false;
    whatsappChecked = false;
    notice = null;
  });
  Future<void> run(bool check) async {
    if (busy || (!check && !(form.currentState?.validate() ?? false))) return;
    setState(() {
      busy = true;
      error = null;
      notice = null;
    });
    try {
      final data = await widget.client.call(
        check ? '/zos/kss/whatsapp/check' : '/zos/kss/whatsapp/manage',
        method: check ? 'POST' : 'PUT',
        body: check
            ? null
            : {
                'account_sid': account.text.trim(),
                'service_sid': service.text.trim(),
                if (token.text.trim().isNotEmpty)
                  'auth_token': token.text.trim(),
                'enabled': enabled,
                'sms_enabled': smsEnabled,
                'daily_limit': int.parse(limit.text),
                'phone_daily_limit': int.parse(phoneLimit.text),
                'version': cfg!['version'],
              },
      );
      if (mounted) {
        setState(() {
          apply(data);
          notice = t(
            check
                ? (whatsappChecked
                      ? 'Connection checked. Choose verification methods and save.'
                      : 'Twilio is connected. Complete the WhatsApp sender setup to enable WhatsApp.')
                : 'Saved.',
          );
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = t(e.toString()));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (cfg == null) {
      return error == null
          ? const Center(child: CircularProgressIndicator())
          : KssEmpty(error!, retry: load);
    }
    return KssPageBody(
      title: 'Twilio WhatsApp & SMS',
      children: [
        Text(
          t(
            'Configure WhatsApp and SMS verification for customer signup and manager account activation.',
          ),
        ),
        const SizedBox(height: 16),
        KssCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                t('Saved connection'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  Chip(
                    avatar: Icon(
                      cfg!['token_saved'] == true
                          ? Icons.lock_outline
                          : Icons.settings_outlined,
                    ),
                    label: Text(
                      t(
                        cfg!['token_saved'] == true
                            ? 'Credentials saved'
                            : 'Not configured',
                      ),
                    ),
                  ),
                  Chip(
                    key: const ValueKey('twilio-status-whatsapp'),
                    avatar: Icon(
                      cfg!['enabled'] == true
                          ? Icons.check_circle_outline
                          : Icons.chat_outlined,
                    ),
                    label: Text(
                      t(
                        cfg!['enabled'] == true
                            ? 'WhatsApp enabled'
                            : (cfg!['whatsapp_checked'] == true ||
                                  (cfg!['whatsapp_checked'] == null &&
                                      cfg!['checked'] == true))
                            ? 'WhatsApp disabled'
                            : 'WhatsApp setup needed',
                      ),
                    ),
                  ),
                  Chip(
                    key: const ValueKey('twilio-status-sms'),
                    avatar: Icon(
                      cfg!['sms_enabled'] == true
                          ? Icons.check_circle_outline
                          : Icons.sms_outlined,
                    ),
                    label: Text(
                      t(
                        cfg!['sms_enabled'] == true
                            ? 'SMS enabled'
                            : 'SMS disabled',
                      ),
                    ),
                  ),
                ],
              ),
              if (dirty)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(t('Unsaved changes')),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        KssCard(
          child: Form(
            key: form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  t('Connection credentials'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Text(
                  t(
                    'Only the owner can change this connection. Saved tokens stay hidden.',
                  ),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  key: const ValueKey('twilio-account-sid'),
                  controller: account,
                  enabled: !busy,
                  onChanged: changed,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(
                    labelText: t('Twilio Account SID'),
                    hintText: 'AC…',
                  ),
                  validator: (v) =>
                      RegExp(r'^AC[0-9a-fA-F]{32}$').hasMatch((v ?? '').trim())
                      ? null
                      : t('Enter a valid Twilio Account SID.'),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const ValueKey('twilio-auth-token'),
                  controller: token,
                  enabled: !busy,
                  onChanged: changed,
                  obscureText: true,
                  enableSuggestions: false,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: t('Twilio Auth Token'),
                    helperText: cfg!['token_saved'] == true
                        ? t('Leave blank to keep the saved token.')
                        : null,
                  ),
                  validator: (v) =>
                      (v ?? '').trim().isEmpty &&
                          (cfg!['token_saved'] != true ||
                              account.text.trim() != cfg!['account_sid'])
                      ? t('Enter the Twilio Auth Token.')
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const ValueKey('twilio-verify-service'),
                  controller: service,
                  enabled: !busy,
                  onChanged: changed,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(
                    labelText: t('Twilio Verify Service SID'),
                    hintText: 'VA…',
                  ),
                  validator: (v) =>
                      RegExp(r'^VA[0-9a-fA-F]{32}$').hasMatch((v ?? '').trim())
                      ? null
                      : t('Enter a valid Verify Service SID.'),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const ValueKey('twilio-daily-limit'),
                  controller: limit,
                  enabled: !busy,
                  onChanged: (_) => setState(() => dirty = true),
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: t('Daily verification request limit'),
                    helperText: t('Total requests across all phone numbers.'),
                    helperMaxLines: 3,
                  ),
                  validator: (v) {
                    final n = int.tryParse(v ?? '');
                    return n != null && n >= 1 && n <= 5000
                        ? null
                        : t('Enter a number from 1 to 5000.');
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const ValueKey('twilio-phone-daily-limit'),
                  controller: phoneLimit,
                  enabled: !busy,
                  onChanged: (_) => setState(() => dirty = true),
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: t('Daily code limit per phone'),
                    helperText: t(
                      'SMS and WhatsApp share this limit. Resets at 00:00 UTC. Wait 60 seconds between requests.',
                    ),
                    helperMaxLines: 5,
                  ),
                  validator: (v) {
                    final n = int.tryParse(v ?? '');
                    return n != null && n >= 1 && n <= 100
                        ? null
                        : t('Enter a number from 1 to 100.');
                  },
                ),
                const SizedBox(height: 12),
                SwitchListTile(
                  key: const ValueKey('twilio-enable-signup'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(t('Enable WhatsApp verification')),
                  value: enabled,
                  subtitle: Text(
                    t(
                      whatsappChecked
                          ? 'Connection checked'
                          : checked
                          ? 'Connect a WhatsApp sender and Messaging Service in Twilio Verify first.'
                          : 'Save and check the connection first.',
                    ),
                  ),
                  onChanged: busy || !whatsappChecked
                      ? null
                      : (v) => setState(() {
                          enabled = v;
                          dirty = true;
                        }),
                ),
                SwitchListTile(
                  key: const ValueKey('twilio-enable-sms'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(t('Enable SMS verification')),
                  value: smsEnabled,
                  subtitle: Text(
                    t(
                      checked
                          ? 'Connection checked'
                          : 'Save and check the connection first.',
                    ),
                  ),
                  onChanged: busy || !checked
                      ? null
                      : (value) => setState(() {
                          smsEnabled = value;
                          dirty = true;
                        }),
                ),
                Text(
                  t(
                    'These methods apply to customer signup and manager phone activation. Manager activation is required only for accounts selected by the owner.',
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  t(
                    'Checking the connection does not send a message. Codes are sent only when someone requests verification.',
                  ),
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                if (notice != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(notice!),
                  ),
                if (busy) const LinearProgressIndicator(),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    FilledButton(
                      key: const ValueKey('twilio-save'),
                      onPressed: busy ? null : () => run(false),
                      child: Text(t('Save')),
                    ),
                    OutlinedButton(
                      key: const ValueKey('twilio-check'),
                      onPressed: busy || dirty || cfg!['token_saved'] != true
                          ? null
                          : () => run(true),
                      child: Text(t('Check connection')),
                    ),
                    TextButton(
                      key: const ValueKey('twilio-reload'),
                      onPressed: busy ? null : reload,
                      child: Text(t('Reload saved settings')),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        KssCard(
          child: ExpansionTile(
            key: const ValueKey('twilio-setup-guide'),
            title: Text(t('Twilio setup')),
            tilePadding: EdgeInsets.zero,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      t(
                        'SMS uses the same Verify Service. Allow your customers’ countries in Twilio Verify Geo Permissions. WhatsApp also needs the sender setup below.',
                      ),
                    ),
                    const SizedBox(height: 12),
                    for (final step in [
                      '1. Register a WhatsApp sender in your Twilio account.',
                      '2. Add that sender to a Twilio Messaging Service.',
                      '3. Create a Verify Service. In its WhatsApp settings, select that Messaging Service.',
                      '4. Save the Account SID, Auth Token and Verify Service SID here. Check the connection, then enable signup and save.',
                    ])
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Text(t(step)),
                      ),
                    TextButton.icon(
                      onPressed: () => launchUrl(
                        Uri.parse(
                          'https://www.twilio.com/docs/verify/whatsapp/byo',
                        ),
                        mode: LaunchMode.externalApplication,
                      ),
                      icon: const Icon(Icons.open_in_new),
                      label: Text(t('Open Twilio setup guide')),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
