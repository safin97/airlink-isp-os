import 'frame.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import 'live_feed.dart';
import 'models.dart';
import 'office.dart' show usernameProblem;
import 'stars.dart';
import 'strings.dart';
import 'theme.dart';

const _fieldLine = Color(0xFF7D8891);

/// Drivers: accept or refuse new drivers, stop or turn on accounts,
/// and make an account for a driver.
class DriversPage extends StatefulWidget {
  const DriversPage({
    super.key,
    required this.call,
    this.interval = const Duration(seconds: 5),
    this.canManage = true,
    this.canAccess = true,
  });

  final ZosCall call;
  final Duration interval;

  /// Make, accept, refuse, stop and turn on driver accounts.
  final bool canManage;

  /// Choose what each driver may do.
  final bool canAccess;

  @override
  State<DriversPage> createState() => _DriversPageState();
}

class _DriversPageState extends State<DriversPage> {
  Timer? timer;
  bool reading = false;
  bool loaded = false;
  Object? error;
  List<ZosDriverAccount> drivers = [];

  /// Accounts with a change still on its way to the server.
  final working = <String>{};

  @override
  void initState() {
    super.initState();
    unawaited(read());
    timer = Timer.periodic(widget.interval, (_) => unawaited(read()));
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> read() async {
    if (reading) return;
    reading = true;
    try {
      final data = await widget.call('/zos/drivers');
      final rows = data is Map ? data['drivers'] : data;
      final next = [
        for (final row in rows is List ? rows : const [])
          if (row is Map)
            ?ZosDriverAccount.fromJson(Map<String, dynamic>.from(row)),
      ];
      if (!mounted) return;
      setState(() {
        drivers = next;
        loaded = true;
        error = null;
      });
    } catch (e) {
      if (mounted) setState(() => error = e);
    } finally {
      reading = false;
    }
  }

  void tell(String text) => ScaffoldMessenger.maybeOf(
    context,
  )?.showSnackBar(SnackBar(content: ZosText(text)));

  Future<bool> confirm(
    String askKey,
    String noteKey,
    String yesKey,
    String name,
  ) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(dialog.zos(askKey).replaceAll('{name}', name)),
          content: noteKey.isEmpty ? null : Text(dialog.zos(noteKey)),
          actions: [
            TextButton(
              key: const ValueKey('zos-confirm-no'),
              onPressed: () => Navigator.pop(dialog, false),
              child: Text(dialog.zos('no')),
            ),
            FilledButton(
              key: const ValueKey('zos-confirm-yes'),
              style: FilledButton.styleFrom(
                backgroundColor: ZosColors.black,
                foregroundColor: ZosColors.white,
              ),
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(dialog.zos(yesKey)),
            ),
          ],
        ),
      ) ==
      true;

  Future<void> change(ZosDriverAccount driver, String action) async {
    if (action == 'stop' &&
        !await confirm('stopAsk', 'stopNote', 'stop', driver.name)) {
      return;
    }
    if (action == 'refuse' &&
        !await confirm('refuseAsk', '', 'refuse', driver.name)) {
      return;
    }
    if (!mounted) return;
    setState(() => working.add(driver.id));
    try {
      await widget.call('/zos/drivers/${driver.id}/$action', method: 'POST');
    } catch (e) {
      if (mounted) tell('${context.zos('actionFailed')}: ${clean(e)}');
    }
    await read();
    if (mounted) setState(() => working.remove(driver.id));
  }

  Future<void> access(ZosDriverAccount driver) async {
    final chosen = await showDialog<Set<String>>(
      context: context,
      builder: (_) => _AccessDialog(driver: driver),
    );
    if (chosen == null || !mounted) return;
    setState(() => working.add(driver.id));
    try {
      await widget.call(
        '/zos/drivers/${driver.id}/access',
        method: 'PUT',
        body: {
          'permissions': [
            for (final p in zosDriverPermissions)
              if (chosen.contains(p)) p,
          ],
        },
      );
      if (mounted) tell(context.zos('accessSaved'));
    } catch (e) {
      if (mounted) tell('${context.zos('actionFailed')}: ${clean(e)}');
    }
    await read();
    if (mounted) setState(() => working.remove(driver.id));
  }

  @override
  Widget build(BuildContext context) {
    final waiting = [
      for (final d in drivers)
        if (d.account == 'pending') d,
    ];
    final team = [
      for (final d in drivers)
        if (d.account != 'pending') d,
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final lists = [
      Wrap(
        spacing: 16,
        runSpacing: 12,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            context.zos('driverAccounts'),
            style: const TextStyle(
              fontSize: 34,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
            ),
          ),
          if (error != null || !loaded)
            Container(
              key: const ValueKey('zos-drivers-status'),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: context.zosGround,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                context.zos(error != null ? 'driversOffline' : 'connecting'),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
        ],
      ),
      const SizedBox(height: 28),
      _Heading(context.zos('waitingYes')),
      if (loaded && waiting.isEmpty) _Empty(context.zos('noWaiting')),
      for (final d in waiting)
        _DriverRow(
          driver: d,
          actions: [
            if (widget.canManage) ...[
              _button(d, 'refuse', 'refuse', filled: false),
              _button(d, 'accept', 'acceptDriver', filled: true),
            ],
          ],
        ),
      const SizedBox(height: 32),
      _Heading(context.zos('yourDrivers')),
      if (loaded && team.isEmpty) _Empty(context.zos('noDrivers')),
      for (final d in team)
        _DriverRow(
          driver: d,
          state: switch (d.account) {
            'active' => context.zos('canWork'),
            'stopped' => context.zos('accountStopped'),
            _ => context.zos('refused'),
          },
          detail: d.account != 'active'
              ? null
              : d.mustChangePassword
              ? context.zos('firstSignIn')
              : context.zos(switch (d.carStatus) {
                  CarStatus.free => 'free',
                  CarStatus.onTrip => 'onTrip',
                  CarStatus.stopped => 'stopped',
                }),
          actions: [
            if (widget.canManage)
              switch (d.account) {
                'active' => _button(
                  d,
                  'stop',
                  'stop',
                  filled: false,
                  width: 120,
                ),
                'stopped' => _button(
                  d,
                  'start',
                  'turnOn',
                  filled: false,
                  width: 120,
                ),
                _ => _button(d, 'accept', 'acceptDriver', filled: false),
              },
            if (widget.canAccess && d.account == 'active')
              OutlinedButton.icon(
                key: ValueKey('zos-driver-access-${d.id}'),
                onPressed: working.contains(d.id) ? null : () => access(d),
                icon: const Icon(Icons.tune, size: 18),
                label: Text(context.zos('driverAccess')),
                style: OutlinedButton.styleFrom(
                  foregroundColor: context.zosInk,
                  side: BorderSide(color: context.zosInk, width: 2),
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
          ],
        ),
    ];
    final form = _MakeDriverForm(call: widget.call, onMade: read, tell: tell);
    return LayoutBuilder(
      builder: (context, size) {
        if (!widget.canManage) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(40, 32, 40, 40),
            children: lists,
          );
        }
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
                child: ColoredBox(
                  color: context.zosGround,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(32, 32, 32, 32),
                    child: form,
                  ),
                ),
              ),
            ],
          );
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 0),
          children: [
            ...lists,
            const SizedBox(height: 32),
            Container(
              margin: const EdgeInsets.only(bottom: 24),
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: context.zosGround,
                borderRadius: BorderRadius.circular(16),
              ),
              child: form,
            ),
          ],
        );
      },
    );
  }

  Widget _button(
    ZosDriverAccount driver,
    String action,
    String label, {
    required bool filled,
    double? width,
  }) {
    final busy = working.contains(driver.id);
    final style = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size(width ?? 0, 44)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 18),
      ),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      textStyle: const WidgetStatePropertyAll(
        TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      ),
    );
    final key = ValueKey('zos-driver-$action-${driver.id}');
    final onPressed = busy ? null : () => change(driver, action);
    return filled
        ? FilledButton(
            key: key,
            onPressed: onPressed,
            style: style.merge(
              FilledButton.styleFrom(
                backgroundColor: ZosColors.yellow,
                foregroundColor: ZosColors.black,
              ),
            ),
            child: Text(context.zos(label)),
          )
        : OutlinedButton(
            key: key,
            onPressed: onPressed,
            style: style.merge(
              OutlinedButton.styleFrom(
                foregroundColor: context.zosInk,
                side: BorderSide(color: context.zosInk, width: 2),
              ),
            ),
            child: Text(context.zos(label)),
          );
  }
}

String clean(Object error) => '$error'.replaceFirst('Exception: ', '');

/// Lets the owner tick what one driver may do.
class _AccessDialog extends StatefulWidget {
  const _AccessDialog({required this.driver});
  final ZosDriverAccount driver;

  @override
  State<_AccessDialog> createState() => _AccessDialogState();
}

class _AccessDialogState extends State<_AccessDialog> {
  late final chosen = {...widget.driver.permissions};

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      context.zos('driverAccessTitle').replaceAll('{name}', widget.driver.name),
    ),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final permission in zosDriverPermissions)
          CheckboxListTile(
            key: ValueKey('zos-driver-permission-$permission'),
            value: chosen.contains(permission),
            onChanged: (on) => setState(
              () => on == true
                  ? chosen.add(permission)
                  : chosen.remove(permission),
            ),
            title: Text(context.zos('driverPermission_$permission')),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
          ),
      ],
    ),
    actions: [
      TextButton(
        key: const ValueKey('zos-access-no'),
        onPressed: () => Navigator.pop(context),
        child: Text(context.zos('close')),
      ),
      FilledButton(
        key: const ValueKey('zos-access-save'),
        onPressed: () => Navigator.pop(context, chosen),
        style: FilledButton.styleFrom(
          backgroundColor: ZosColors.yellow,
          foregroundColor: ZosColors.black,
        ),
        child: Text(context.zos('save')),
      ),
    ],
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
      ),
    ),
  );
}

class _Empty extends StatelessWidget {
  const _Empty(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 14),
    decoration: BoxDecoration(
      border: Border(top: BorderSide(color: context.zosLine)),
    ),
    child: Text(text, style: TextStyle(color: context.zosMuted)),
  );
}

class _DriverRow extends StatelessWidget {
  const _DriverRow({
    required this.driver,
    required this.actions,
    this.state,
    this.detail,
  });

  final ZosDriverAccount driver;
  final List<Widget> actions;
  final String? state;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final carLine = [
      if (driver.car.isNotEmpty) driver.car,
      if (driver.plate.isNotEmpty) driver.plate,
    ].join(rtl ? '، ' : ', ');
    return Container(
      key: ValueKey('zos-driver-row-${driver.id}'),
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
            width: 260,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  driver.name,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (carLine.isNotEmpty)
                  Text(carLine, style: TextStyle(color: context.zosMuted)),
                if (driver.ratings > 0 && driver.rating != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: ZosStars(driver.rating!, count: driver.ratings),
                  ),
                if (driver.phone.isNotEmpty)
                  Text(
                    driver.phone,
                    textDirection: TextDirection.ltr,
                    style: TextStyle(color: context.zosMuted),
                  ),
                if (driver.email.isNotEmpty)
                  Text(
                    driver.email,
                    textDirection: TextDirection.ltr,
                    style: TextStyle(color: context.zosMuted),
                  ),
              ],
            ),
          ),
          if (state != null)
            SizedBox(
              width: 170,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    state!,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  if (detail != null)
                    Text(detail!, style: TextStyle(color: context.zosMuted)),
                ],
              ),
            ),
          ...actions,
        ],
      ),
    );
  }
}

class _MakeDriverForm extends StatefulWidget {
  const _MakeDriverForm({
    required this.call,
    required this.onMade,
    required this.tell,
  });

  final ZosCall call;
  final Future<void> Function() onMade;
  final void Function(String) tell;

  @override
  State<_MakeDriverForm> createState() => _MakeDriverFormState();
}

class _MakeDriverFormState extends State<_MakeDriverForm> {
  final form = GlobalKey<FormState>();
  final fields = {
    for (final key in ['name', 'phone', 'car', 'plate', 'password', 'username'])
      key: TextEditingController(),
  };
  bool sending = false;
  bool hidden = true;

  /// A taxi (car) driver, or a bus driver who signs in at the bus page.
  bool bus = false;
  List<ZosBusInfo>? buses;
  String? busId;

  Future<void> chooseBus(bool next) async {
    setState(() => bus = next);
    if (!next || buses != null) return;
    try {
      final data = await widget.call('/zos/bus-drivers/buses');
      final rows = data is Map ? data['buses'] : null;
      if (!mounted) return;
      setState(
        () => buses = [
          if (rows is List)
            for (final row in rows)
              if (row is Map)
                if (ZosBusInfo.fromJson(Map<String, dynamic>.from(row))
                    case final found?)
                  found,
        ],
      );
    } catch (e) {
      if (mounted) widget.tell('${context.zos('makeFailed')}: ${clean(e)}');
    }
  }

  Future<void> makeBusDriver() async {
    setState(() => sending = true);
    final name = fields['name']!.text.trim();
    final username = fields['username']!.text.trim().toLowerCase();
    try {
      await widget.call(
        '/zos/bus-drivers',
        method: 'POST',
        body: {
          'name': name,
          'username': username,
          'password': fields['password']!.text,
          'bus_id': busId,
        },
      );
      if (!mounted) return;
      widget.tell(
        context
            .zos('staffMade')
            .replaceAll('{name}', name)
            .replaceAll('{username}', username),
      );
      for (final field in fields.values) {
        field.clear();
      }
      setState(() => busId = null);
      await widget.onMade();
    } catch (e) {
      if (mounted) widget.tell('${context.zos('makeFailed')}: ${clean(e)}');
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  void dispose() {
    for (final field in fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  static String phoneDigits(String value) =>
      value.replaceAll(RegExp(r'[\s\-()]'), '');

  Future<void> make() async {
    if (!(form.currentState?.validate() ?? false)) return;
    if (bus) return makeBusDriver();
    setState(() => sending = true);
    final name = fields['name']!.text.trim();
    final phone = phoneDigits(fields['phone']!.text);
    try {
      await widget.call(
        '/zos/drivers',
        method: 'POST',
        body: {
          'name': name,
          'phone': phone,
          'car': fields['car']!.text.trim(),
          'plate': fields['plate']!.text.trim(),
          'password': fields['password']!.text,
        },
      );
      if (!mounted) return;
      widget.tell(
        context
            .zos('made')
            .replaceAll('{name}', name)
            .replaceAll('{phone}', phone),
      );
      for (final field in fields.values) {
        field.clear();
      }
      await widget.onMade();
    } catch (e) {
      if (mounted) widget.tell('${context.zos('makeFailed')}: ${clean(e)}');
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    String? required(String? value) =>
        (value ?? '').trim().isEmpty ? context.zos('required') : null;
    Widget field(
      String key,
      String label, {
      String? Function(String?)? check,
      TextInputType? type,
      int max = 80,
      bool password = false,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.zos(label),
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
          ),
          const SizedBox(height: 6),
          TextFormField(
            errorBuilder: zosValidationError,
            key: ValueKey('zos-new-driver-$key'),
            controller: fields[key],
            keyboardType: type,
            maxLength: max,
            obscureText: password && hidden,
            enabled: !sending,
            autocorrect: !password,
            enableSuggestions: !password,
            validator: check ?? required,
            style: const TextStyle(fontSize: 17),
            decoration: InputDecoration(
              counterText: '',
              filled: true,
              fillColor: context.zosSurface,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 15,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: _fieldLine, width: 2),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: context.zosInk, width: 2),
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              suffixIcon: password
                  ? IconButton(
                      tooltip: context.zos('firstPassword'),
                      onPressed: () => setState(() => hidden = !hidden),
                      icon: Icon(
                        hidden
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    )
                  : null,
            ),
          ),
        ],
      ),
    );
    return Form(
      key: form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.zos('makeAccount'),
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 16),
          SegmentedButton<bool>(
            key: const ValueKey('zos-new-driver-kind'),
            segments: [
              ButtonSegment(
                value: false,
                icon: const Icon(Icons.local_taxi_outlined),
                label: Text(
                  context.zos('car'),
                  key: const ValueKey('zos-new-driver-kind-car'),
                ),
              ),
              ButtonSegment(
                value: true,
                icon: const Icon(Icons.directions_bus_outlined),
                label: Text(
                  context.zos('busWord'),
                  key: const ValueKey('zos-new-driver-kind-bus'),
                ),
              ),
            ],
            selected: {bus},
            showSelectedIcon: false,
            onSelectionChanged: sending
                ? null
                : (chosen) => unawaited(chooseBus(chosen.first)),
          ),
          const SizedBox(height: 20),
          field('name', 'driverName'),
          if (bus) ...[
            field(
              'username',
              'username',
              max: 40,
              check: (value) => usernameProblem(context)(value ?? ''),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: DropdownButtonFormField<String>(
                key: ValueKey('zos-new-driver-bus-${buses?.length}'),
                initialValue: busId,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: context.zos('assignedBus'),
                ),
                items: [
                  for (final one in buses ?? const <ZosBusInfo>[])
                    DropdownMenuItem(
                      value: one.id,
                      child: Text(
                        [
                          one.number,
                          one.plate,
                          if (one.lineName?.isNotEmpty == true) one.lineName!,
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: sending
                    ? null
                    : (value) => setState(() => busId = value),
                validator: (id) =>
                    (buses ?? const <ZosBusInfo>[]).any((one) => one.id == id)
                    ? null
                    : context.zos('chooseDriverBus'),
              ),
            ),
            if (buses?.isEmpty == true)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(context.zos('addBusFirst')),
              ),
          ] else ...[
            field(
              'phone',
              'phoneNumber',
              type: TextInputType.phone,
              max: 30,
              check: (value) =>
                  RegExp(r'^\+?\d{7,20}$').hasMatch(phoneDigits(value ?? ''))
                  ? null
                  : context.zos('badPhone'),
            ),
            field('car', 'car'),
            field('plate', 'plate', max: 24),
          ],
          field(
            'password',
            'firstPassword',
            max: 128,
            password: true,
            check: (value) =>
                (value ?? '').length < 8 ? context.zos('shortPassword') : null,
          ),
          const SizedBox(height: 4),
          FilledButton(
            key: const ValueKey('zos-new-driver-make'),
            onPressed: sending ? null : make,
            style: FilledButton.styleFrom(
              backgroundColor: ZosColors.yellow,
              foregroundColor: ZosColors.black,
              minimumSize: const Size(0, 56),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              textStyle: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            child: Text(context.zos('makeButton')),
          ),
          const SizedBox(height: 16),
          Text(
            context.zos(bus ? 'makeBusDriverNote' : 'makeNote'),
            style: TextStyle(color: context.zosMuted),
          ),
        ],
      ),
    );
  }
}
