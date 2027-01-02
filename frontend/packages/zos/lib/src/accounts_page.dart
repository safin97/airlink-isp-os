import 'dart:async';

import 'package:flutter/material.dart';

import 'frame.dart';
import 'live_feed.dart';
import 'models.dart';
import 'manager_phone_words.dart';
import 'office.dart' show passwordProblem, usernameProblem;
import 'strings.dart';
import 'theme.dart';

/// The owner's page: office and bus accounts, their access, phone page
/// addresses, and Gmail sign-in for customers.
class AccountsPage extends StatefulWidget {
  const AccountsPage({super.key, required this.call, this.me, this.origin});
  final ZosCall call;
  final ZosStaffAccount? me;

  /// The server address for the phone page links; the page's own by default.
  final Uri? origin;

  @override
  State<AccountsPage> createState() => _AccountsPageState();
}

class _AccountsPageState extends State<AccountsPage> {
  List<ZosStaffAccount> staff = [];
  List<ZosDriverAccount> drivers = [];
  List<ZosBusInfo> buses = [];
  List<String> phoneChannels = [];
  bool loaded = false;
  Object? error;
  final working = <String>{};

  @override
  void initState() {
    super.initState();
    unawaited(read());
  }

  Future<void> read() async {
    try {
      final data = await widget.call('/zos/staff');
      final rows = data is Map ? data['staff'] : null;
      final busRows = data is Map ? data['buses'] : null;
      // Driver accounts are extra: the office accounts show even without them.
      Object? driverData;
      try {
        driverData = await widget.call('/zos/drivers');
      } catch (_) {
        driverData = null;
      }
      final driverRows = driverData is Map ? driverData['drivers'] : null;
      if (!mounted) return;
      setState(() {
        phoneChannels = data is Map && data['manager_phone_channels'] is List
            ? List<String>.from(data['manager_phone_channels'])
            : [];
        buses = [
          for (final row in busRows is List ? busRows : const [])
            if (ZosBusInfo.fromJson(row) case final bus?) bus,
        ];
        staff = [
          for (final row in rows is List ? rows : const [])
            if (ZosStaffAccount.fromJson(row) case final account?) account,
        ];
        drivers = [
          for (final row in driverRows is List ? driverRows : const [])
            if (row is Map)
              if (ZosDriverAccount.fromJson(Map<String, dynamic>.from(row))
                  case final driver?)
                driver,
        ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        loaded = true;
        error = null;
      });
    } catch (e) {
      if (mounted) setState(() => error = e);
    }
  }

  void say(String text) => ScaffoldMessenger.maybeOf(
    context,
  )?.showSnackBar(SnackBar(content: ZosText(text)));

  Future<void> change(
    ZosStaffAccount account,
    Map<String, Object?> body,
  ) async {
    setState(() => working.add(account.id));
    try {
      await widget.call('/zos/staff/${account.id}', method: 'PUT', body: body);
      if (mounted) say(context.zos('accessSaved'));
    } catch (e) {
      if (mounted) {
        say('${context.zos('actionFailed')}: ${zosReason(context, e)}');
      }
    }
    await read();
    if (mounted) setState(() => working.remove(account.id));
  }

  Future<void> editAccess(ZosStaffAccount account) async {
    final result = await showDialog<(String, Set<String>, String?)>(
      context: context,
      builder: (_) => _AccessDialog(account: account, buses: buses),
    );
    if (result == null || !mounted) return;
    await change(account, {
      'role': result.$1,
      'bus_id': result.$3,
      'permissions': [
        for (final p in zosStaffPermissions)
          if (result.$2.contains(p)) p,
      ],
    });
  }

  Future<void> stopOrStart(ZosStaffAccount account) async {
    final stopping = account.status == 'active';
    if (stopping) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(
            dialog.zos('stopStaffAsk').replaceAll('{name}', account.name),
          ),
          content: Text(
            dialog.zos('stopStaffNote').replaceAll('{name}', account.name),
          ),
          actions: [
            TextButton(
              key: const ValueKey('zos-staff-stop-no'),
              onPressed: () => Navigator.pop(dialog, false),
              child: Text(dialog.zos('close')),
            ),
            FilledButton(
              key: const ValueKey('zos-staff-stop-yes'),
              onPressed: () => Navigator.pop(dialog, true),
              style: FilledButton.styleFrom(
                backgroundColor: ZosColors.black,
                foregroundColor: ZosColors.white,
              ),
              child: Text(dialog.zos('stop')),
            ),
          ],
        ),
      );
      if (yes != true || !mounted) return;
    }
    await change(account, {'status': stopping ? 'stopped' : 'active'});
  }

  Future<void> resetPassword(ZosStaffAccount account) async {
    final password = await showDialog<String>(
      context: context,
      builder: (_) => _ResetDialog(name: account.name),
    );
    if (password == null || !mounted) return;
    setState(() => working.add(account.id));
    try {
      await widget.call(
        '/zos/staff/${account.id}/password',
        method: 'POST',
        body: {'password': password},
      );
      if (mounted) {
        say(context.zos('resetDone').replaceAll('{name}', account.name));
      }
    } catch (e) {
      if (mounted) {
        say('${context.zos('actionFailed')}: ${zosReason(context, e)}');
      }
    }
    await read();
    if (mounted) setState(() => working.remove(account.id));
  }

  Future<void> updatePhone(ZosStaffAccount account) async {
    final result = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) =>
          _ManagerPhoneDialog(account: account, channels: phoneChannels),
    );
    if (result == null || !mounted) return;
    setState(() => working.add(account.id));
    try {
      await widget.call(
        '/zos/staff/${account.id}/phone',
        method: 'PUT',
        body: result,
      );
      if (mounted) say(context.zos('accessSaved'));
    } catch (e) {
      if (mounted) {
        say(managerPhoneText(ZosLocale.of(context), zosReason(context, e)));
      }
    }
    await read();
    if (mounted) setState(() => working.remove(account.id));
  }

  @override
  Widget build(BuildContext context) {
    final origin = widget.origin ?? Uri.base;
    final address = origin.hasAuthority
        ? '${origin.scheme}://${origin.authority}'
        : '';
    final lists = <Widget>[
      Text(
        context.zos('officeAndBusAccounts'),
        style: const TextStyle(
          fontSize: 34,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.5,
        ),
      ),
      const SizedBox(height: 6),
      Text(
        context.zos('officeAccountsNote'),
        style: TextStyle(fontSize: 16, color: context.zosMuted),
      ),
      const SizedBox(height: 20),
      if (error != null && !loaded)
        ZosNotice(zosReason(context, error!), error: true),
      for (final account in staff) _row(account),
      const SizedBox(height: 36),
      Text(
        context.zos('driverAccounts'),
        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 6),
      Text(
        context.zos('driverAccountsNote'),
        style: TextStyle(fontSize: 16, color: context.zosMuted),
      ),
      const SizedBox(height: 8),
      if (loaded && drivers.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(context.zos('noDriverAccounts')),
        ),
      for (final driver in drivers) _driverRow(driver),
      const SizedBox(height: 36),
      Text(
        context.zos('phonePages'),
        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 8),
      for (final (label, path) in [
        ('customerPage', '/KSS/customer'),
        ('driverPage', '/KSS/driver'),
      ])
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Wrap(
            spacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                context.zos(label),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              SelectableText(
                '$address$path',
                textDirection: TextDirection.ltr,
                style: TextStyle(color: context.zosMuted),
              ),
            ],
          ),
        ),
      const SizedBox(height: 28),
      _GmailSettings(call: widget.call, origin: address),
      const SizedBox(height: 28),
      _MailSettings(call: widget.call),
    ];
    final form = _MakeStaffForm(
      call: widget.call,
      onMade: read,
      buses: buses,
      phoneChannels: phoneChannels,
      ready: loaded,
    );
    return LayoutBuilder(
      builder: (context, size) {
        if (size.maxWidth >= 1050) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(40, 32, 40, 40),
                  children: lists,
                ),
              ),
              SizedBox(
                width: 420,
                child: Material(
                  color: context.zosGround,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(32),
                    child: form,
                  ),
                ),
              ),
            ],
          );
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
          children: [
            ...lists,
            const SizedBox(height: 32),
            Material(
              color: context.zosGround,
              borderRadius: BorderRadius.circular(16),
              child: Padding(padding: const EdgeInsets.all(24), child: form),
            ),
          ],
        );
      },
    );
  }

  Widget _driverRow(ZosDriverAccount driver) {
    final state = switch (driver.account) {
      'active' => 'canWork',
      'pending' => 'waitingYes',
      'refused' => 'refused',
      _ => 'accountStopped',
    };
    return Container(
      key: ValueKey('zos-driver-account-${driver.id}'),
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: context.zosLine)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${driver.name} · ${context.zos('role_driver')}',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          for (final line in [driver.phone, driver.email])
            if (line.isNotEmpty)
              Text(
                line,
                textDirection: TextDirection.ltr,
                style: TextStyle(color: context.zosMuted),
              ),
          Text(
            context.zos(state),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }

  Widget _row(ZosStaffAccount account) {
    final busy = working.contains(account.id);
    final assigned = buses.where((bus) => bus.id == account.busId).firstOrNull;
    final given = account.busDriver
        ? assigned == null
              ? context.zos('chooseDriverBus')
              : '${context.zos('assignedBus')}: ${_busLabel(assigned)}'
        : account.owner
        ? context.zos('fullAccess')
        : account.permissions.isEmpty
        ? context.zos('noAccess')
        : [
            for (final p in zosStaffPermissions)
              if (account.permissions.contains(p)) context.zos('permission_$p'),
          ].join(' · ');
    return Container(
      key: ValueKey('zos-staff-row-${account.username}'),
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: context.zosLine)),
      ),
      child: Wrap(
        spacing: 16,
        runSpacing: 12,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SizedBox(
            width: 340,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${account.name} · ${context.zos('role_${account.role}')}',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  account.username,
                  textDirection: TextDirection.ltr,
                  style: TextStyle(color: context.zosMuted),
                ),
                const SizedBox(height: 4),
                Text(given),
                if (account.phone.isNotEmpty)
                  Text(account.phone, textDirection: TextDirection.ltr),
                if (account.needsPhoneVerification || account.phoneVerified)
                  Text(
                    managerPhoneText(
                      ZosLocale.of(context),
                      account.needsPhoneVerification
                          ? 'Awaiting phone activation'
                          : 'Phone verified',
                    ),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                if (account.status != 'active')
                  Text(
                    context.zos('accountStopped'),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                if (account.mustChangePassword && account.status == 'active')
                  Text(
                    context.zos('firstSignIn'),
                    style: TextStyle(color: context.zosMuted),
                  ),
              ],
            ),
          ),
          if (!account.owner) ...[
            if (account.role == 'manager')
              _small(
                'zos-staff-phone-${account.username}',
                managerPhoneText(ZosLocale.of(context), 'Update phone'),
                busy ? null : () => updatePhone(account),
                icon: Icons.phone_outlined,
              ),
            _small(
              'zos-staff-access-${account.username}',
              context.zos('access'),
              busy ? null : () => editAccess(account),
              icon: Icons.tune,
            ),
            _small(
              'zos-staff-${account.status == 'active' ? 'stop' : 'start'}-${account.username}',
              context.zos(account.status == 'active' ? 'stop' : 'turnOn'),
              busy ? null : () => stopOrStart(account),
            ),
            _small(
              'zos-staff-reset-${account.username}',
              context.zos('newPasswordButton'),
              busy ? null : () => resetPassword(account),
            ),
          ],
        ],
      ),
    );
  }

  Widget _small(
    String key,
    String label,
    VoidCallback? onPressed, {
    IconData? icon,
  }) => OutlinedButton(
    key: ValueKey(key),
    onPressed: onPressed,
    style: OutlinedButton.styleFrom(
      foregroundColor: context.zosInk,
      side: BorderSide(color: context.zosInk, width: 2),
      minimumSize: const Size(0, 44),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[Icon(icon, size: 18), const SizedBox(width: 6)],
        Text(label),
      ],
    ),
  );
}

/// The owner chooses office permissions or assigns a bus to its driver.
class _AccessDialog extends StatefulWidget {
  const _AccessDialog({required this.account, required this.buses});
  final ZosStaffAccount account;
  final List<ZosBusInfo> buses;

  @override
  State<_AccessDialog> createState() => _AccessDialogState();
}

class _AccessDialogState extends State<_AccessDialog> {
  final form = GlobalKey<FormState>();
  late String role = widget.account.role;
  late String? busId = widget.account.busId;
  late final chosen = {...widget.account.permissions};

  void tick(String permission, bool on) => setState(() {
    if (on) {
      chosen.add(permission);
      final need = zosPermissionNeeds[permission];
      if (need != null) chosen.add(need);
    } else {
      chosen.remove(permission);
      // Without seeing, doing goes too.
      zosPermissionNeeds.forEach((doing, need) {
        if (need == permission) chosen.remove(doing);
      });
    }
  });

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      context.zos('accessTitle').replaceAll('{name}', widget.account.name),
    ),
    content: SizedBox(
      width: 420,
      child: Form(
        key: form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.zos('accountType'),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              RadioGroup<String>(
                groupValue: role,
                onChanged: (next) => setState(() => role = next ?? role),
                child: Column(
                  children: [
                    for (final value in ['manager', 'viewer', 'bus_driver'])
                      RadioListTile<String>(
                        key: ValueKey('zos-role-$value'),
                        value: value,
                        title: Text(context.zos('role_$value')),
                        subtitle: Text(context.zos('roleNote_$value')),
                        contentPadding: EdgeInsets.zero,
                      ),
                  ],
                ),
              ),
              const Divider(),
              if (role == 'bus_driver')
                _BusPicker(
                  buses: widget.buses,
                  value: busId,
                  onChanged: (value) => setState(() => busId = value),
                ),
              if (role != 'bus_driver')
                for (final permission in zosStaffPermissions)
                  CheckboxListTile(
                    key: ValueKey('zos-permission-$permission'),
                    value: chosen.contains(permission),
                    onChanged: (on) => tick(permission, on == true),
                    title: Text(context.zos('permission_$permission')),
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                  ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        key: const ValueKey('zos-access-no'),
        onPressed: () => Navigator.pop(context),
        child: Text(context.zos('close')),
      ),
      FilledButton(
        key: const ValueKey('zos-access-save'),
        onPressed: () {
          if (form.currentState?.validate() ?? false) {
            Navigator.pop(context, (
              role,
              role == 'bus_driver' ? <String>{} : chosen,
              role == 'bus_driver' ? busId : null,
            ));
          }
        },
        style: FilledButton.styleFrom(
          backgroundColor: ZosColors.yellow,
          foregroundColor: ZosColors.black,
        ),
        child: Text(context.zos('save')),
      ),
    ],
  );
}

class _ResetDialog extends StatefulWidget {
  const _ResetDialog({required this.name});
  final String name;

  @override
  State<_ResetDialog> createState() => _ResetDialogState();
}

class _ResetDialogState extends State<_ResetDialog> {
  final form = GlobalKey<FormState>();
  final password = TextEditingController();

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.zos('resetTitle').replaceAll('{name}', widget.name)),
    content: SizedBox(
      width: 380,
      child: Form(
        key: form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(context.zos('resetNote')),
            const SizedBox(height: 16),
            ZosField(
              fieldKey: 'reset-password',
              label: context.zos('firstPassword'),
              hint: context.zos('passwordHint'),
              controller: password,
              secret: true,
              validator: passwordProblem(context),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.zos('close')),
      ),
      FilledButton(
        key: const ValueKey('zos-reset-save'),
        onPressed: () {
          if (form.currentState?.validate() ?? false) {
            Navigator.pop(context, password.text);
          }
        },
        style: FilledButton.styleFrom(
          backgroundColor: ZosColors.yellow,
          foregroundColor: ZosColors.black,
        ),
        child: Text(context.zos('save')),
      ),
    ],
  );
}

class _ManagerPhoneDialog extends StatefulWidget {
  const _ManagerPhoneDialog({required this.account, required this.channels});
  final ZosStaffAccount account;
  final List<String> channels;
  @override
  State<_ManagerPhoneDialog> createState() => _ManagerPhoneDialogState();
}

class _ManagerPhoneDialogState extends State<_ManagerPhoneDialog> {
  final form = GlobalKey<FormState>();
  late final phone = TextEditingController(text: widget.account.phone);
  late bool required =
      widget.account.phoneVerificationRequired || widget.channels.isNotEmpty;
  String t(String value) => managerPhoneText(ZosLocale.of(context), value);
  @override
  void dispose() {
    phone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(t('Update phone')),
    content: SizedBox(
      width: 400,
      child: SingleChildScrollView(
        child: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.account.name),
              const SizedBox(height: 12),
              TextFormField(
                key: const ValueKey('manager-update-phone'),
                controller: phone,
                keyboardType: TextInputType.phone,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(
                  labelText: t('Manager phone number'),
                  hintText: '+9647501234567',
                ),
                validator: (v) => (v ?? '').trim().isEmpty && !required
                    ? null
                    : RegExp(r'^\+?[0-9 ()-]{8,30}$').hasMatch((v ?? '').trim())
                    ? null
                    : t('Enter the manager phone number.'),
              ),
              CheckboxListTile(
                key: const ValueKey('manager-update-required'),
                value: required,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(t('Require phone activation')),
                onChanged: (v) => setState(() => required = v == true),
              ),
              Text(
                t(
                  'Changing this number signs the manager out and requires verification again.',
                ),
              ),
              if (widget.channels.isEmpty)
                Text(
                  t(
                    'Enable SMS or WhatsApp verification in the owner settings first.',
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.zos('close')),
      ),
      FilledButton(
        key: const ValueKey('manager-update-save'),
        onPressed: () {
          if (form.currentState!.validate()) {
            Navigator.pop(context, <String, Object?>{
              'phone': phone.text.trim(),
              'required': required,
            });
          }
        },
        child: Text(context.zos('save')),
      ),
    ],
  );
}

class _MakeStaffForm extends StatefulWidget {
  const _MakeStaffForm({
    required this.call,
    required this.onMade,
    required this.buses,
    required this.phoneChannels,
    required this.ready,
  });
  final ZosCall call;
  final Future<void> Function() onMade;
  final List<ZosBusInfo> buses;
  final List<String> phoneChannels;
  final bool ready;

  @override
  State<_MakeStaffForm> createState() => _MakeStaffFormState();
}

class _MakeStaffFormState extends State<_MakeStaffForm> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController();
  final username = TextEditingController();
  final password = TextEditingController();
  final phone = TextEditingController();
  final email = TextEditingController();
  final car = TextEditingController();
  final plate = TextEditingController();
  String role = 'manager';
  String? busId;
  bool sending = false;
  bool requirePhone = true;
  String? problem;

  bool get driver => role == 'driver';
  bool get activation =>
      role == 'manager' && requirePhone && widget.phoneChannels.isNotEmpty;
  String t(String value) => managerPhoneText(ZosLocale.of(context), value);

  @override
  void dispose() {
    for (final c in [name, username, password, phone, email, car, plate]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> make() async {
    if (!widget.ready || sending || !(form.currentState?.validate() ?? false)) {
      return;
    }
    setState(() {
      sending = true;
      problem = null;
    });
    try {
      if (driver) {
        await widget.call(
          '/zos/drivers',
          method: 'POST',
          body: {
            'name': name.text.trim(),
            'phone': phone.text.trim(),
            'email': email.text.trim().toLowerCase(),
            'car': car.text.trim(),
            'plate': plate.text.trim(),
            'password': password.text,
          },
        );
      } else {
        await widget.call(
          '/zos/staff',
          method: 'POST',
          body: {
            'name': name.text.trim(),
            'username': username.text.trim(),
            'password': password.text,
            'role': role,
            if (role == 'manager' &&
                (phone.text.trim().isNotEmpty || activation)) ...{
              'phone': phone.text.trim(),
              'require_phone_verification': activation,
            },
            if (role == 'bus_driver') 'bus_id': busId,
          },
        );
      }
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: ZosText(
            driver
                ? context
                      .zos('made')
                      .replaceAll('{name}', name.text.trim())
                      .replaceAll('{phone}', phone.text.trim())
                : context
                      .zos('staffMade')
                      .replaceAll('{name}', name.text.trim())
                      .replaceAll(
                        '{username}',
                        username.text.trim().toLowerCase(),
                      ),
          ),
        ),
      );
      for (final c in [name, username, password, phone, email, car, plate]) {
        c.clear();
      }
      setState(() => busId = null);
      await widget.onMade();
    } catch (e) {
      if (mounted) setState(() => problem = t(zosReason(context, e)));
    }
    if (mounted) setState(() => sending = false);
  }

  @override
  Widget build(BuildContext context) => Form(
    key: form,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.zos('makeStaff'),
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 16),
        if (problem != null) ZosNotice(problem!, error: true),
        ZosField(
          fieldKey: 'staff-name',
          label: context.zos('fullName'),
          controller: name,
          enabled: !sending,
        ),
        if (driver) ...[
          ZosField(
            fieldKey: 'staff-phone',
            label: context.zos('phoneNumber'),
            controller: phone,
            phone: true,
            enabled: !sending,
            validator: (v) => zosPhoneOk(v) ? null : context.zos('badPhone'),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: TextFormField(
              errorBuilder: zosValidationError,
              key: const ValueKey('zos-field-staff-email'),
              controller: email,
              enabled: !sending,
              keyboardType: TextInputType.emailAddress,
              textDirection: TextDirection.ltr,
              validator: (value) {
                final text = (value ?? '').trim();
                if (text.isEmpty || zosGmailOk(text)) return null;
                return context.zos('badGmail');
              },
              decoration: InputDecoration(
                labelText: context.zos('gmailOptional'),
                filled: true,
                fillColor: context.zosSurface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          ZosField(
            fieldKey: 'staff-car',
            label: context.zos('car'),
            controller: car,
            enabled: !sending,
          ),
          ZosField(
            fieldKey: 'staff-plate',
            label: context.zos('plate'),
            controller: plate,
            enabled: !sending,
          ),
        ] else
          ZosField(
            fieldKey: 'staff-username',
            label: context.zos('username'),
            hint: context.zos('usernameHint'),
            controller: username,
            enabled: !sending,
            validator: usernameProblem(context),
          ),
        if (role == 'manager') ...[
          TextFormField(
            key: const ValueKey('zos-field-manager-phone'),
            controller: phone,
            enabled: !sending,
            keyboardType: TextInputType.phone,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(
              labelText: t('Manager phone number'),
              hintText: '+9647501234567',
            ),
            validator: (v) => (v ?? '').trim().isEmpty && !activation
                ? null
                : RegExp(r'^\+?[0-9 ()-]{8,30}$').hasMatch((v ?? '').trim())
                ? null
                : t('Enter the manager phone number.'),
          ),
          CheckboxListTile(
            key: const ValueKey('zos-manager-phone-required'),
            value: activation,
            onChanged: sending || widget.phoneChannels.isEmpty
                ? null
                : (v) => setState(() => requirePhone = v == true),
            title: Text(t('Require phone activation')),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            subtitle: Text(
              t(
                widget.phoneChannels.isEmpty
                    ? 'Enable SMS or WhatsApp verification in the owner settings first.'
                    : 'The manager verifies this number by SMS or WhatsApp on first login.',
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        ZosField(
          fieldKey: 'staff-password',
          label: context.zos('firstPassword'),
          hint: context.zos('passwordHint'),
          controller: password,
          secret: true,
          enabled: !sending,
          validator: passwordProblem(context),
        ),
        Text(
          context.zos('accountType'),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        RadioGroup<String>(
          groupValue: role,
          onChanged: (next) {
            if (!sending) setState(() => role = next ?? role);
          },
          child: Column(
            children: [
              for (final value in ['manager', 'viewer', 'driver', 'bus_driver'])
                RadioListTile<String>(
                  key: ValueKey('zos-new-role-$value'),
                  value: value,
                  enabled: !sending,
                  title: Text(context.zos('role_$value')),
                  subtitle: Text(context.zos('roleNote_$value')),
                  contentPadding: EdgeInsets.zero,
                ),
            ],
          ),
        ),
        if (role == 'bus_driver')
          _BusPicker(
            buses: widget.buses,
            value: busId,
            onChanged: sending
                ? null
                : (value) => setState(() => busId = value),
          ),
        const SizedBox(height: 12),
        ZosButton(
          key: const ValueKey('zos-staff-make'),
          label: context.zos('makeButton'),
          onPressed: sending || !widget.ready ? null : make,
        ),
        const SizedBox(height: 10),
        Text(
          context.zos(
            driver
                ? 'makeDriverNote'
                : role == 'bus_driver'
                ? 'makeBusDriverNote'
                : 'makeStaffNote',
          ),
          style: TextStyle(color: context.zosMuted),
        ),
      ],
    ),
  );
}

String _busLabel(ZosBusInfo bus) => [
  bus.number,
  bus.plate,
  if (bus.lineName?.isNotEmpty == true) bus.lineName!,
].join(' · ');

class _BusPicker extends StatelessWidget {
  const _BusPicker({
    required this.buses,
    required this.value,
    required this.onChanged,
  });
  final List<ZosBusInfo> buses;
  final String? value;
  final ValueChanged<String?>? onChanged;

  @override
  Widget build(BuildContext context) {
    final selected = buses.any((bus) => bus.id == value) ? value : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<String>(
          key: ValueKey('zos-account-bus-$selected'),
          initialValue: selected,
          isExpanded: true,
          decoration: InputDecoration(labelText: context.zos('assignedBus')),
          items: [
            for (final bus in buses)
              DropdownMenuItem(
                value: bus.id,
                child: Text(
                  _busLabel(bus),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: onChanged,
          validator: (id) => buses.any((bus) => bus.id == id)
              ? null
              : context.zos('chooseDriverBus'),
        ),
        if (buses.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(context.zos('addBusFirst')),
          ),
      ],
    );
  }
}

/// Gmail sign-in for customers: the owner pastes the Google client ID.
class _GmailSettings extends StatefulWidget {
  const _GmailSettings({required this.call, required this.origin});
  final ZosCall call;
  final String origin;

  @override
  State<_GmailSettings> createState() => _GmailSettingsState();
}

class _GmailSettingsState extends State<_GmailSettings> {
  final clientId = TextEditingController();
  bool loaded = false;
  bool saving = false;
  String? problem;

  @override
  void initState() {
    super.initState();
    unawaited(load());
  }

  Future<void> load() async {
    try {
      final data = await widget.call('/zos/settings');
      if (!mounted) return;
      clientId.text = data is Map ? '${data['google_client_id'] ?? ''}' : '';
      setState(() => loaded = true);
    } catch (e) {
      if (mounted) setState(() => problem = zosReason(context, e));
    }
  }

  Future<void> save() async {
    setState(() {
      saving = true;
      problem = null;
    });
    try {
      await widget.call(
        '/zos/settings',
        method: 'PUT',
        body: {'google_client_id': clientId.text.trim()},
      );
      if (mounted) {
        ScaffoldMessenger.maybeOf(
          context,
        )?.showSnackBar(SnackBar(content: ZosText(context.zos('gmailSaved'))));
      }
    } catch (e) {
      if (mounted) setState(() => problem = zosReason(context, e));
    }
    if (mounted) setState(() => saving = false);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        context.zos('gmailTitle'),
        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 8),
      Text(
        context
            .zos('gmailHelp')
            .replaceAll(
              '{origin}',
              widget.origin.isEmpty ? 'https://…' : widget.origin,
            ),
        style: const TextStyle(fontSize: 15, height: 1.45),
      ),
      const SizedBox(height: 16),
      if (problem != null) ZosNotice(problem!, error: true),
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: TextField(
          key: const ValueKey('zos-gmail-client-id'),
          controller: clientId,
          enabled: loaded && !saving,
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(
            labelText: context.zos('gmailClientId'),
            hintText: '1234567890-abc.apps.googleusercontent.com',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
      ),
      const SizedBox(height: 12),
      FilledButton(
        key: const ValueKey('zos-gmail-save'),
        onPressed: loaded && !saving ? save : null,
        style: FilledButton.styleFrom(
          backgroundColor: ZosColors.yellow,
          foregroundColor: ZosColors.black,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 24),
        ),
        child: Text(context.zos('save')),
      ),
    ],
  );
}

/// The Gmail that sends activation codes to new customers.
class _MailSettings extends StatefulWidget {
  const _MailSettings({required this.call});
  final ZosCall call;

  @override
  State<_MailSettings> createState() => _MailSettingsState();
}

class _MailSettingsState extends State<_MailSettings> {
  final from = TextEditingController();
  final password = TextEditingController();
  bool loaded = false;
  bool busy = false;
  bool saved = false;
  bool ready = false;
  bool hidden = true;
  String? problem;

  @override
  void initState() {
    super.initState();
    unawaited(load());
  }

  @override
  void dispose() {
    from.dispose();
    password.dispose();
    super.dispose();
  }

  void show(Object? data) {
    if (data is! Map) return;
    from.text = '${data['mail_from'] ?? ''}';
    saved = data['mail_password_saved'] == true;
    ready = data['mail_ready'] == true;
  }

  Future<void> load() async {
    try {
      final data = await widget.call('/zos/settings');
      if (!mounted) return;
      setState(() {
        show(data);
        loaded = true;
      });
    } catch (e) {
      if (mounted) setState(() => problem = zosReason(context, e));
    }
  }

  Future<void> work(Future<String> Function() job) async {
    setState(() {
      busy = true;
      problem = null;
    });
    try {
      final message = await job();
      if (mounted) tellMail(context, message);
    } catch (e) {
      if (mounted) setState(() => problem = zosReason(context, e));
    }
    if (mounted) setState(() => busy = false);
  }

  Future<String> save() async {
    final data = await widget.call(
      '/zos/settings',
      method: 'PUT',
      body: {
        'mail_from': from.text.trim(),
        if (password.text.trim().isNotEmpty) 'mail_password': password.text,
      },
    );
    if (!mounted) return '';
    setState(() {
      show(data);
      password.clear();
    });
    return context.zos('mailSaved');
  }

  Future<String> test() async {
    final data = await widget.call('/zos/settings/mail-test', method: 'POST');
    if (!mounted) return '';
    return context
        .zos('mailTestSent')
        .replaceAll('{email}', '${data is Map ? data['sent_to'] : ''}');
  }

  @override
  Widget build(BuildContext context) => Column(
    key: const ValueKey('zos-mail-settings'),
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        context.zos('mailTitle'),
        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 8),
      Text(
        context.zos('mailHelp'),
        style: const TextStyle(fontSize: 15, height: 1.45),
      ),
      const SizedBox(height: 12),
      ZosNotice(
        context.zos(loaded && ready ? 'mailReady' : 'mailNotReady'),
        error: loaded && !ready,
      ),
      if (problem != null) ZosNotice(problem!, error: true),
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Column(
          children: [
            TextField(
              key: const ValueKey('zos-mail-from'),
              controller: from,
              enabled: loaded && !busy,
              keyboardType: TextInputType.emailAddress,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(
                labelText: context.zos('mailFrom'),
                hintText: 'zos.office@gmail.com',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('zos-mail-password'),
              controller: password,
              enabled: loaded && !busy,
              obscureText: hidden,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(
                labelText: context.zos('mailAppPassword'),
                helperText: saved ? context.zos('mailPasswordKept') : null,
                helperMaxLines: 2,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                suffixIcon: IconButton(
                  tooltip: context.zos(
                    hidden ? 'showPassword' : 'hidePassword',
                  ),
                  icon: Icon(hidden ? Icons.visibility : Icons.visibility_off),
                  onPressed: () => setState(() => hidden = !hidden),
                ),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          FilledButton(
            key: const ValueKey('zos-mail-save'),
            onPressed: loaded && !busy ? () => work(save) : null,
            style: FilledButton.styleFrom(
              backgroundColor: ZosColors.yellow,
              foregroundColor: ZosColors.black,
              minimumSize: const Size(0, 48),
              padding: const EdgeInsets.symmetric(horizontal: 24),
            ),
            child: Text(context.zos('save')),
          ),
          OutlinedButton(
            key: const ValueKey('zos-mail-test'),
            onPressed: loaded && ready && !busy ? () => work(test) : null,
            style: OutlinedButton.styleFrom(
              foregroundColor: context.zosInk,
              side: BorderSide(color: context.zosInk, width: 2),
              minimumSize: const Size(0, 48),
              padding: const EdgeInsets.symmetric(horizontal: 24),
            ),
            child: Text(context.zos('mailSendTest')),
          ),
        ],
      ),
    ],
  );
}

void tellMail(BuildContext context, String text) {
  if (text.isEmpty) return;
  ScaffoldMessenger.maybeOf(
    context,
  )?.showSnackBar(SnackBar(content: ZosText(text)));
}
