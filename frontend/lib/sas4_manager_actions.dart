import 'package:flutter/material.dart';

import 'api.dart';
import 'app_language.dart';

const managerActionLabels = {
  'create': 'Add manager',
  'edit': 'Edit manager',
  'rename': 'Rename manager',
  'enable': 'Enable manager',
  'disable': 'Disable manager',
  'deposit': 'Deposit',
  'withdraw': 'Withdraw',
  'pay_debt': 'Pay debt',
  'assign_group': 'Assign group',
  'assign_site': 'Assign site',
  'add_reward_points': 'Add reward points',
  'deduct_reward_points': 'Deduct reward points',
  'delete': 'Delete manager',
};

class Sas4ManagerActionDialog extends StatefulWidget {
  const Sas4ManagerActionDialog({
    super.key,
    required this.api,
    required this.action,
    this.managerId,
  });
  final Api api;
  final String action;
  final int? managerId;

  @override
  State<Sas4ManagerActionDialog> createState() =>
      _Sas4ManagerActionDialogState();
}

class _Sas4ManagerActionDialogState extends State<Sas4ManagerActionDialog>
    with LanguageRebuild {
  final formKey = GlobalKey<FormState>();
  final controllers = <String, TextEditingController>{};
  final values = <String, dynamic>{};
  Map<String, dynamic>? form;
  String? error;
  bool loading = true, submitting = false, uncertain = false;
  String get title => managerActionLabels[widget.action]!;
  String get path => widget.action == 'create'
      ? '/integrations/sas4/managers/new'
      : '/integrations/sas4/managers/${widget.managerId}/actions/${widget.action}';

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    for (final controller in controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final data = Map<String, dynamic>.from(await widget.api.request(path));
      if (!mounted) return;
      for (final field in data['fields'] as List) {
        final key = field['key'] as String;
        values[key] = field['value'];
        if (field['kind'] != 'bool' && field['kind'] != 'select') {
          controllers[key]?.dispose();
          controllers[key] = TextEditingController(
            text: '${field['value'] ?? ''}',
          );
        }
      }
      setState(() {
        form = data;
        loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e.toString();
          loading = false;
        });
      }
    }
  }

  String? validate(Map<String, dynamic> field, String? raw) {
    final value = field['kind'] == 'password' ? raw ?? '' : (raw ?? '').trim();
    if (field['required'] == true && value.isEmpty) {
      return tr('This field is required.');
    }
    if (field['kind'] == 'integer' || field['kind'] == 'money') {
      final pattern = field['kind'] == 'integer'
          ? r'^[0-9]{1,12}$'
          : r'^[0-9]{1,12}(\.[0-9]{1,2})?$';
      if (!RegExp(pattern).hasMatch(value) ||
          (double.tryParse(value) ?? 0) <= 0) {
        return tr(
          field['kind'] == 'integer'
              ? 'Enter a positive whole number.'
              : 'Enter a positive amount with at most two decimal places.',
        );
      }
    }
    if (field['key'] == 'username' &&
        !RegExp(r'^[a-zA-Z.@_0-9]+$').hasMatch(value)) {
      return tr('Use letters, numbers, dots, @ or underscores.');
    }
    if (field['key'] == 'confirm_password' &&
        value != controllers['password']?.text) {
      return tr('Passwords do not match.');
    }
    if (field['key'] == 'confirm_username' && value != form?['username']) {
      return tr('Enter the exact manager username.');
    }
    return null;
  }

  Future<void> submit() async {
    if (submitting ||
        uncertain ||
        form == null ||
        !formKey.currentState!.validate()) {
      return;
    }
    final payload = <String, dynamic>{...values};
    for (final entry in controllers.entries) {
      payload[entry.key] = entry.value.text;
    }
    // Send only changed editor fields; the API preserves the rest of the profile.
    if (widget.action == 'edit') {
      for (final field in form!['fields'] as List) {
        final original = field['value'];
        final key = field['key'] as String;
        if (payload[key] == original ||
            (original == null && payload[key] == '')) {
          payload.remove(key);
        }
      }
    }
    setState(() {
      submitting = true;
      error = null;
    });
    try {
      await widget.api.request(
        widget.action == 'delete'
            ? '/integrations/sas4/managers/${widget.managerId}'
            : path,
        method: widget.action == 'delete' ? 'DELETE' : 'POST',
        retry: false,
        body: {
          'request_id': form!['request_id'],
          'confirmed': true,
          'values': payload,
        },
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        submitting = false;
        uncertain = e is! ApiException || ![403, 422].contains(e.status);
        error = uncertain
            ? '${e.toString()}\n${tr('Close this form and refresh the manager before starting another action.')}'
            : e.toString();
      });
    }
  }

  Widget input(Map<String, dynamic> field) {
    final key = field['key'] as String;
    if (field['kind'] == 'bool') {
      return SwitchListTile.adaptive(
        contentPadding: EdgeInsets.zero,
        title: AppText(field['label']),
        value: values[key] == true,
        onChanged: submitting || uncertain
            ? null
            : (value) => setState(() => values[key] = value),
      );
    }
    if (field['kind'] == 'select') {
      return DropdownButtonFormField<int>(
        key: ValueKey('manager-field-$key'),
        initialValue: values[key] as int?,
        isExpanded: true,
        decoration: InputDecoration(labelText: tr(field['label'])),
        items: [
          for (final option in field['options'] as List)
            DropdownMenuItem(
              value: option['value'] as int,
              child: Text(option['label'], overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: submitting || uncertain
            ? null
            : (value) => setState(() => values[key] = value),
        validator: (value) => value == null && field['required'] == true
            ? tr('Choose an option.')
            : null,
      );
    }
    return TextFormField(
      key: ValueKey('manager-field-$key'),
      controller: controllers[key],
      enabled: !submitting && !uncertain,
      decoration: InputDecoration(
        labelText: tr(field['label']),
        counterText: '',
      ),
      obscureText: field['kind'] == 'password',
      enableSuggestions: field['kind'] != 'password',
      autocorrect: false,
      maxLength: field['max_length'] as int? ?? 100,
      maxLines: field['kind'] == 'multiline' ? 3 : 1,
      keyboardType: ['money', 'integer'].contains(field['kind'])
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      validator: (value) => validate(field, value),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !submitting,
    child: AlertDialog(
      title: AppText(title),
      scrollable: true,
      content: SizedBox(
        width: 480,
        child: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (loading) const LinearProgressIndicator(),
              if (form != null) ...[
                if (form!['username'] != null) ...[
                  Text(
                    form!['username'],
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 12),
                ],
                if ([
                  'deposit',
                  'withdraw',
                  'pay_debt',
                ].contains(widget.action)) ...[
                  for (final entry in const {
                    'balance': 'Balance',
                    'loan_balance': 'Loan balance',
                    'debt': 'Total debt',
                    'debt_for_me': 'Debt to you',
                  }.entries)
                    if (form!['summary']?[entry.key] != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(
                          '${tr(entry.value)}: ${form!['summary'][entry.key]}',
                        ),
                      ),
                  const SizedBox(height: 12),
                ],
                if (widget.action == 'delete')
                  const Padding(
                    padding: EdgeInsets.only(bottom: 16),
                    child: AppText(
                      'This will delete the manager account in AirLink.',
                    ),
                  ),
                if (widget.action == 'disable')
                  const Padding(
                    padding: EdgeInsets.only(bottom: 16),
                    child: AppText('This manager will be disabled in AirLink.'),
                  ),
                if (widget.action == 'enable')
                  const Padding(
                    padding: EdgeInsets.only(bottom: 16),
                    child: AppText('This manager will be enabled in AirLink.'),
                  ),
                for (final field in form!['fields'] as List)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: input(Map<String, dynamic>.from(field)),
                  ),
              ],
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (submitting) const LinearProgressIndicator(),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: submitting ? null : () => Navigator.pop(context, false),
          child: AppText(uncertain ? 'Close' : 'Cancel'),
        ),
        if (form == null && !loading)
          TextButton(onPressed: load, child: const AppText('Retry')),
        if (form != null && !uncertain)
          FilledButton(
            style: widget.action == 'delete'
                ? FilledButton.styleFrom(
                    backgroundColor: const Color(0xffbb253e),
                  )
                : null,
            onPressed: submitting ? null : submit,
            child: AppText('Confirm $title'),
          ),
      ],
    ),
  );
}
