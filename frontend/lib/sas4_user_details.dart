import 'sas4_design.dart';
import 'app_language.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'api.dart';
import 'sas4_recharge.dart';
import 'sas4_sessions.dart';
import 'customer_telegram.dart';
import 'twilio_whatsapp.dart';
import 'section_access.dart';

class Sas4UserDetails extends StatefulWidget {
  final Api api;
  final int userId;
  final bool showSessions;
  final bool startEditing;
  const Sas4UserDetails({
    super.key,
    required this.api,
    required this.userId,
    this.showSessions = false,
    this.startEditing = false,
  });
  @override
  State<Sas4UserDetails> createState() => _Sas4UserDetailsState();
}

class _Sas4UserDetailsState extends State<Sas4UserDetails>
    with LanguageRebuild {
  bool get canEdit => canEditSection(widget.api.user ?? {}, 'isp_card');
  final form = GlobalKey<FormState>();
  final controllers = <String, TextEditingController>{};
  final values = <String, dynamic>{};
  Map<String, dynamic>? details;
  String? error;
  bool loading = true;
  bool saving = false;
  bool editing = false;
  bool changed = false;
  bool saved = false;
  bool fetching = false;
  bool sessionsExpanded = false;
  int requestVersion = 0;
  Timer? refreshTimer;

  @override
  void initState() {
    super.initState();
    sessionsExpanded = widget.showSessions;
    editing = widget.startEditing && canEdit;
    load();
    refreshTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (!loading &&
          !saving &&
          !editing &&
          !fetching &&
          (ModalRoute.of(context)?.isCurrent ?? true)) {
        load(quiet: true);
      }
    });
  }

  @override
  void dispose() {
    refreshTimer?.cancel();
    for (final controller in controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  dynamic fieldValue(dynamic field) {
    final key = field['key'] as String;
    final kind = field['kind'];
    if (kind == 'select' || kind == 'switch') return values[key];
    final text = controllers[key]!.text;
    return kind == 'number'
        ? int.tryParse(text)
        : text.isEmpty
        ? null
        : text;
  }

  bool fieldChanged(dynamic field) {
    if (field['editable'] != true) return false;
    final value = fieldValue(field);
    if (field['kind'] == 'password' && (value == null || value == '')) {
      return false;
    }
    return value != field['value'] && !(value == null && field['value'] == '');
  }

  Future<void> load({bool preserveEdits = false, bool quiet = false}) async {
    if (quiet && (fetching || editing || saving)) return;
    final version = ++requestVersion;
    fetching = true;
    final editedKeys = <String>{
      if (preserveEdits && details != null)
        for (final field in details!['fields'])
          if (fieldChanged(field)) field['key'] as String,
    };
    try {
      final data = Map<String, dynamic>.from(
        await widget.api.request('/integrations/sas4/users/${widget.userId}'),
      );
      if (!mounted || version != requestVersion) return;
      if (quiet &&
          (editing || saving || !(ModalRoute.of(context)?.isCurrent ?? true))) {
        return;
      }
      if (quiet && error == null && jsonEncode(details) == jsonEncode(data)) {
        return;
      }
      for (final field in data['fields']) {
        final key = field['key'] as String;
        if (editedKeys.contains(key)) continue;
        values[key] = field['value'];
        controllers.putIfAbsent(key, () => TextEditingController()).text =
            field['value']?.toString() ?? '';
      }
      setState(() {
        details = data;
        error = null;
      });
    } catch (e) {
      if (mounted && version == requestVersion) {
        setState(() => error = e.toString());
      }
    } finally {
      if (version == requestVersion) fetching = false;
      if (mounted && version == requestVersion && loading) {
        setState(() => loading = false);
      }
    }
  }

  Future<void> close() async {
    if (saving) return;
    if (mounted) Navigator.pop(context, saved);
  }

  Future<bool> save() async {
    if (!canEdit) return false;
    if (!form.currentState!.validate()) return false;
    final changes = <String, dynamic>{};
    for (final field in details!['fields']) {
      if (fieldChanged(field)) changes[field['key']] = fieldValue(field);
    }
    if (changes.isEmpty) {
      setState(() {
        changed = false;
        editing = false;
      });
      return true;
    }
    setState(() {
      saving = true;
      requestVersion++;
      fetching = false;
      error = null;
    });
    try {
      await widget.api.request(
        '/integrations/sas4/users/${widget.userId}',
        method: 'PUT',
        body: {'changes': changes},
      );
      if (!mounted) return false;
      setState(() {
        for (final field in details!['fields']) {
          final key = field['key'] as String;
          if (field['kind'] == 'password') {
            controllers[key]!.clear();
          } else if (changes.containsKey(key)) {
            field['value'] = changes[key];
          }
        }
        if (changes.containsKey('username')) {
          details!['username'] = changes['username'];
        }
        changed = false;
        editing = false;
        saved = true;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: AppText('User information saved to AirLink.')),
      );
      return true;
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
      return false;
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> rechargeCard() async {
    if (!canEdit) return;
    if (saving) return;
    setState(() => saving = true);
    final recharged = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => Sas4Recharge(
        api: widget.api,
        userId: widget.userId,
        hasUnsavedEdits: changed,
      ),
    );
    if (!mounted) return;
    if (recharged == true) {
      saved = true;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: AppText('Card recharged successfully.')),
      );
    }
    // A confirmed package change may be followed by a cancelled recharge.
    await load(preserveEdits: true);
    if (mounted) setState(() => saving = false);
  }

  Widget rechargeSquare() {
    final allowed = details?['can_recharge'] == true;
    final enabled = canEdit && allowed && !saving;
    return Wrap(
      spacing: 12,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        FilledButton.icon(
          onPressed: enabled ? rechargeCard : null,
          icon: const Icon(Icons.add_card, size: 18),
          label: const AppText('Recharge card'),
        ),
        AppText(
          !canEdit
              ? 'Read-only access'
              : !allowed
              ? 'AirLink permission required'
              : changed
              ? 'Your edits stay unsaved'
              : 'Choose recharge type',
          style: const TextStyle(fontSize: 12, color: Sas4Style.muted),
        ),
      ],
    );
  }

  Widget fieldWidget(Map<String, dynamic> field) {
    final key = field['key'] as String;
    final kind = field['kind'];
    final editable = canEdit && field['editable'] == true;
    final label = field['label'] as String;
    final help = !editable
        ? field['reason'] as String?
        : kind == 'password'
        ? 'Leave blank to keep the current password'
        : kind == 'datetime'
        ? 'YYYY-MM-DD HH:MM:SS • AirLink server time'
        : field['help'] as String?;
    final decoration = InputDecoration(
      labelText: tr(label),
      helperText: help == null ? null : tr(help),
      helperMaxLines: 3,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      filled: editing && editable,
      enabledBorder: !editing
          ? const OutlineInputBorder(borderSide: BorderSide.none)
          : null,
      disabledBorder: !editing
          ? const OutlineInputBorder(borderSide: BorderSide.none)
          : null,
      floatingLabelBehavior: FloatingLabelBehavior.always,
    );
    if (kind == 'switch') {
      return SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: AppText(label),
        subtitle: help == null ? null : AppText(help),
        value: values[key] == 1 || values[key] == true,
        onChanged: editable && editing && !saving
            ? (value) => setState(() {
                values[key] = value ? 1 : 0;
                changed = true;
              })
            : null,
      );
    }
    if (kind == 'select') {
      final options = field['options'] as List;
      // String encoding keeps the None option selectable in Flutter dropdowns.
      return DropdownButtonFormField<String>(
        initialValue: '${values[key]}',
        isExpanded: true,
        decoration: decoration,
        items: options
            .map(
              (option) => DropdownMenuItem(
                value: '${option['value']}',
                child: Text(
                  '${option['label']}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            )
            .toList(),
        onChanged: editable && editing && !saving
            ? (value) {
                setState(() {
                  values[key] = value == 'null' ? null : int.parse(value!);
                  changed = true;
                });
              }
            : null,
      );
    }
    return TextFormField(
      controller: controllers[key],
      readOnly: !editable || !editing || saving,
      obscureText: kind == 'password',
      enableSuggestions: kind != 'password',
      autocorrect: kind != 'password',
      maxLines: kind == 'multiline' ? 3 : 1,
      decoration: decoration,
      keyboardType: kind == 'number'
          ? TextInputType.number
          : key == 'phone'
          ? TextInputType.phone
          : TextInputType.text,
      onChanged: (_) => setState(() => changed = true),
      validator: (value) {
        if (!editable) return null;
        if (key == 'username' &&
            (value == null ||
                !RegExp(r'^[a-zA-Z.@_0-9:\-]+$').hasMatch(value))) {
          return 'Enter a valid username';
        }
        if (kind == 'number' && (int.tryParse(value ?? '') ?? 0) < 1) {
          return 'Enter a positive number';
        }
        if (kind == 'datetime' &&
            value != null &&
            value.isNotEmpty &&
            !RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$').hasMatch(value)) {
          return 'Use YYYY-MM-DD HH:MM:SS';
        }
        return null;
      },
    );
  }

  Widget accountAndSessions() {
    final account = Sas4Panel(
      title: 'Subscriber account',
      icon: Icons.person_outline,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Sas4Identity(
            username: '${details!['username'] ?? ''}',
            name: [
              controllers['firstname']?.text ?? '',
              controllers['lastname']?.text ?? '',
            ].where((part) => part.isNotEmpty).join(' '),
          ),
          const SizedBox(height: 16),
          rechargeSquare(),
        ],
      ),
    );
    final sessions = Card(
      margin: EdgeInsets.zero,
      child: ExpansionTile(
        key: const ValueKey('user-sessions'),
        initiallyExpanded: widget.showSessions,
        leading: const Icon(Icons.history),
        title: const AppText('Sessions'),
        subtitle: const AppText('SAS4 RADIUS connection history'),
        childrenPadding: const EdgeInsets.all(16),
        onExpansionChanged: (expanded) =>
            setState(() => sessionsExpanded = expanded),
        children: [
          if (sessionsExpanded)
            if (details!['can_view_sessions'] == false)
              const AppText(
                'Your SAS4 account needs Users — Show Sessions permission.',
              )
            else
              Sas4Sessions(api: widget.api, userId: widget.userId),
        ],
      ),
    );
    return LayoutBuilder(
      builder: (context, box) {
        final sideBySide = box.maxWidth >= 900;
        final accountWidth = sideBySide ? box.maxWidth * 0.34 : box.maxWidth;
        final sessionsWidth = sideBySide
            ? box.maxWidth - accountWidth - 20
            : box.maxWidth;
        return Wrap(
          spacing: 20,
          runSpacing: 20,
          children: [
            SizedBox(width: accountWidth, child: account),
            SizedBox(width: sessionsWidth, child: sessions),
          ],
        );
      },
    );
  }

  Widget detailWorkspace() {
    const personalKeys = {
      'username',
      'firstname',
      'lastname',
      'phone',
      'email',
      'company',
      'address',
      'city',
      'notes',
    };
    const subscriptionKeys = {
      'profile_id',
      'expiration',
      'enabled',
      'parent_id',
    };
    final fields = (details!['fields'] as List).cast<Map>();
    final personal = fields
        .where((f) => personalKeys.contains(f['key']))
        .toList();
    final subscription = fields
        .where((f) => subscriptionKeys.contains(f['key']))
        .toList();
    final additional = fields
        .where(
          (f) =>
              !personalKeys.contains(f['key']) &&
              !subscriptionKeys.contains(f['key']),
        )
        .toList();
    Widget fieldsPanel(String title, IconData icon, List<Map> fields) =>
        Sas4Panel(
          title: title,
          icon: icon,
          child: LayoutBuilder(
            builder: (context, box) {
              final width = box.maxWidth >= 520
                  ? (box.maxWidth - 20) / 2
                  : box.maxWidth;
              return Wrap(
                spacing: 20,
                runSpacing: 20,
                children: [
                  for (final field in fields)
                    SizedBox(
                      width: width,
                      child: fieldWidget(Map<String, dynamic>.from(field)),
                    ),
                ],
              );
            },
          ),
        );
    final personalColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (personal.isNotEmpty)
          fieldsPanel('Personal information', Icons.badge_outlined, personal),
        if (additional.isNotEmpty) ...[
          const SizedBox(height: 20),
          fieldsPanel(
            'Account settings',
            Icons.manage_accounts_outlined,
            additional,
          ),
        ],
      ],
    );
    final subscriptionColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (subscription.isNotEmpty) ...[
          fieldsPanel('Subscription', Icons.layers_outlined, subscription),
          const SizedBox(height: 20),
        ],
        Sas4Panel(
          title: 'Customer contact',
          icon: Icons.chat_outlined,
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: !canEdit || saving
                    ? null
                    : () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => CustomerTelegram(
                            api: widget.api,
                            customerId: widget.userId,
                          ),
                        ),
                      ),
                icon: const Icon(Icons.send_outlined, size: 18),
                label: const Text('Customer Telegram'),
              ),
              if (hasSection(widget.api.user ?? {}, 'whatsapp'))
                OutlinedButton.icon(
                  onPressed: saving
                      ? null
                      : () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => CustomerWhatsApp(
                              api: widget.api,
                              customerId: widget.userId,
                            ),
                          ),
                        ),
                  icon: const Icon(Icons.chat_outlined, size: 18),
                  label: const Text('Customer WhatsApp'),
                ),
            ],
          ),
        ),
      ],
    );
    return Form(
      key: form,
      child: LayoutBuilder(
        builder: (context, box) => box.maxWidth >= 1000
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 3, child: personalColumn),
                  const SizedBox(width: 20),
                  Expanded(flex: 2, child: subscriptionColumn),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  personalColumn,
                  const SizedBox(height: 20),
                  subscriptionColumn,
                ],
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop) close();
    },
    child: Scaffold(
      appBar: AppBar(
        leading: IconButton(
          onPressed: saving ? null : close,
          icon: const Icon(Icons.arrow_back),
        ),
        title: Text(
          details == null
              ? tr('User information')
              : "${details!['username']} • ${tr('User information')}",
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: FilledButton.icon(
              onPressed:
                  !canEdit ||
                      loading ||
                      saving ||
                      details == null ||
                      (editing && !changed) ||
                      !(details!['fields'] as List).any(
                        (field) => field['editable'] == true,
                      )
                  ? null
                  : editing
                  ? save
                  : () => setState(() => editing = true),
              icon: Icon(editing ? Icons.save_outlined : Icons.edit_outlined),
              label: AppText(
                saving
                    ? 'Saving…'
                    : editing
                    ? 'Save changes'
                    : 'Edit',
              ),
            ),
          ),
        ],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 20),
                      child: Text(
                        error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  if (details != null) ...[
                    accountAndSessions(),
                    const SizedBox(height: 20),
                    detailWorkspace(),
                    const SizedBox(height: 20),
                    Sas4InfoStrip(
                      text: editing
                          ? 'Changes are saved to AirLink when you select Save changes.'
                          : 'Select Edit to change user information.',
                    ),
                  ],
                ],
              ),
            ),
    ),
  );
}
