import 'package:flutter/material.dart';

import 'api.dart';
import 'app_language.dart';

const userActionLabels = {
  'create': 'Add user',
  'edit': 'Edit user',
  'edit_new_tab': 'Edit in new tab',
  'rename': 'Rename user',
  'add_traffic': 'Add traffic',
  'activate': 'Activate',
  'extend': 'Extend subscription',
  'change_password': 'Change password',
  'compensate': 'Compensate',
  'addon': 'Purchase add-on',
  'profile': 'Change profile',
  'deposit': 'Deposit',
  'withdraw': 'Withdraw',
  'pay_debt': 'Pay debt',
  'enable': 'Enable user',
  'disable': 'Disable user',
  'cancel': 'Cancel subscription',
  'delete': 'Delete user',
};

class Sas4UserActionDialog extends StatefulWidget {
  const Sas4UserActionDialog({
    super.key,
    required this.api,
    required this.action,
    this.userIds = const [],
  });
  final Api api;
  final String action;
  final List<int> userIds;

  @override
  State<Sas4UserActionDialog> createState() => _Sas4UserActionDialogState();
}

class _Sas4UserActionDialogState extends State<Sas4UserActionDialog>
    with LanguageRebuild {
  final formKey = GlobalKey<FormState>();
  final controllers = <String, TextEditingController>{};
  final values = <String, dynamic>{};
  Map<String, dynamic>? form;
  String? error;
  bool loading = true, submitting = false, uncertain = false;
  String get title => userActionLabels[widget.action]!;
  List<dynamic>? receipt;
  bool get completed =>
      receipt?.any((row) => row['status'] == 'completed') == true;
  String get path => '/integrations/sas4/user-actions/${widget.action}';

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
      final data = Map<String, dynamic>.from(
        await widget.api.request('$path?ids=${widget.userIds.join(',')}'),
      );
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
        !RegExp(r'^[a-zA-Z.@_0-9:-]+$').hasMatch(value)) {
      return tr(
        'Use letters, numbers, dots, @, underscores, colons or hyphens.',
      );
    }
    if (field['key'] == 'confirm_password' &&
        value != controllers['password']?.text) {
      return tr('Passwords do not match.');
    }
    if (field['key'] == 'confirmation' && value != form?['confirmation']) {
      return tr('Enter the exact deletion confirmation.');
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
    setState(() {
      submitting = true;
      error = null;
    });
    try {
      final result = await widget.api.request(
        path,
        method: widget.action == 'delete' ? 'DELETE' : 'POST',
        retry: false,
        body: {
          'request_id': form!['request_id'],
          'confirmed': true,
          'user_ids': widget.userIds,
          'values': payload,
        },
      );
      if (!mounted) return;
      if (result['ok'] == true && widget.userIds.length <= 1) {
        Navigator.pop(context, true);
      } else {
        setState(() {
          receipt = result['results'] as List;
          submitting = false;
          uncertain = true;
          if (result['ok'] != true) {
            error =
                'Some changes were not confirmed. Check user balances and history before starting another action.';
          }
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        submitting = false;
        uncertain = e is! ApiException || ![403, 422].contains(e.status);
        error = uncertain
            ? '${e.toString()}\n${tr('Close this form and refresh the users before starting another action.')}'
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
      return DropdownButtonFormField<Object>(
        key: ValueKey('user-action-field-$key'),
        initialValue: values[key] as Object?,
        isExpanded: true,
        decoration: InputDecoration(labelText: tr(field['label'])),
        items: [
          for (final option in field['options'] as List)
            DropdownMenuItem(
              value: option['value'] as Object,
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
      key: ValueKey('user-action-field-$key'),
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
                if ((form!['targets'] as List).isNotEmpty) ...[
                  Text(
                    '${widget.userIds.length} selected ${widget.userIds.length == 1 ? 'user' : 'users'}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  for (final row in form!['targets'] as List)
                    Text('${row['username']}'),
                  const SizedBox(height: 12),
                ],
                for (final entry in (form!['summary'] as Map).entries)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text('${tr(entry.key.toString())}: ${entry.value}'),
                  ),
                const SizedBox(height: 12),
                if ([
                  'delete',
                  'cancel',
                  'disable',
                  'enable',
                ].contains(widget.action))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(
                      widget.action == 'cancel'
                          ? tr(
                              'This cancels the subscription and applies the displayed refund.',
                            )
                          : '${tr(title)} — ${tr('applies to the selected users in AirLink.')}',
                    ),
                  ),
                for (final field in form!['fields'] as List)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: input(Map<String, dynamic>.from(field)),
                  ),
              ],
              if (receipt != null) ...[
                const SizedBox(height: 12),
                const AppText(
                  'Action results',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                for (final row in receipt!)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      row['status'] == 'completed'
                          ? Icons.check_circle_outline
                          : Icons.info_outline,
                    ),
                    title: Text('${row['username']}'),
                    subtitle: Text(
                      tr(
                        {
                              'completed': 'Completed',
                              'unconfirmed': 'Not confirmed — check history',
                              'not_started': 'Not started',
                            }[row['status']] ??
                            'Unknown',
                      ),
                    ),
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
          onPressed: submitting
              ? null
              : () => Navigator.pop(context, completed),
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
