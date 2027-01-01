import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'browser.dart';
import 'client.dart';
import 'code_screen.dart';
import 'driver_vehicle.dart';
import 'customer_app.dart' show zosPhoneBar;
import 'frame.dart';
import 'models.dart';
import 'taxi_tools.dart';
import 'office.dart' show zosNewPasswordFields;
import 'orders_page.dart' show money;
import 'stars.dart';
import 'strings.dart';
import 'theme.dart';
import 'transport_layout.dart';
import 'zos_map.dart';

/// The driver phone page at /KSS/driver: sign in or ask for an account,
/// go on duty, share GPS, take and finish trips.
class ZosDriverApp extends StatefulWidget {
  const ZosDriverApp({
    super.key,
    required this.client,
    this.language = ZosLanguage.english,
    this.onLanguageChanged,
    this.tileProvider,
    this.gps,
    this.interval = const Duration(seconds: 4),
  });

  final ZosClient client;
  final ZosLanguage language;
  final ValueChanged<ZosLanguage>? onLanguageChanged;
  final TileProvider? tileProvider;

  /// The phone's GPS; the browser's by default.
  final Stream<ZosFix> Function()? gps;
  final Duration interval;

  @override
  State<ZosDriverApp> createState() => _ZosDriverAppState();
}

enum _Stage {
  loading,
  offline,
  signIn,
  signUp,
  code,
  waiting,
  newPassword,
  home,
}

class _ZosDriverAppState extends State<ZosDriverApp> {
  late ZosLanguage language = widget.language;
  _Stage stage = _Stage.loading;
  Map<String, dynamic>? me;

  /// The office set up Gmail codes, so drivers can sign up with Gmail.
  bool emailSignup = false;

  /// A Gmail sign-up waiting for its code.
  Map<String, Object?>? asking;
  int resendSeconds = 60;

  @override
  void initState() {
    super.initState();
    widget.client.onSignedOut = () {
      if (mounted) setState(() => stage = _Stage.signIn);
    };
    unawaited(start());
  }

  @override
  void didUpdateWidget(ZosDriverApp old) {
    super.didUpdateWidget(old);
    if (old.language != widget.language) language = widget.language;
  }

  void pickLanguage(ZosLanguage value) {
    setState(() => language = value);
    widget.onLanguageChanged?.call(value);
  }

  Future<void> start() async {
    setState(() => stage = _Stage.loading);
    try {
      final config = await widget.client.call('/zos/driver/config');
      emailSignup = config is Map && config['email_signup'] == true;
    } catch (_) {
      emailSignup = false;
    }
    if (!mounted) return;
    if (!widget.client.signedIn) return setState(() => stage = _Stage.signIn);
    try {
      signedIn(await widget.client.call('/zos/driver/me'));
    } on ZosError {
      widget.client.forget();
      if (mounted) setState(() => stage = _Stage.signIn);
    } catch (_) {
      if (mounted) setState(() => stage = _Stage.offline);
    }
  }

  void signedIn(Object? data) {
    if (!mounted || data is! Map) return;
    setState(() {
      me = Map<String, dynamic>.from(data);
      stage = me!['must_change_password'] == true
          ? _Stage.newPassword
          : _Stage.home;
    });
  }

  Future<void> signOut() async {
    try {
      await widget.client.call('/zos/driver/logout', method: 'POST');
    } catch (_) {}
    widget.client.forget();
    if (mounted) setState(() => stage = _Stage.signIn);
  }

  @override
  Widget build(BuildContext context) => ZosFrame(
    dayNight: true,
    language: language,
    // Below the frame, so the words follow the chosen language.
    child: Builder(
      builder: (context) => Scaffold(
        body: SafeArea(
          child: switch (stage) {
            _Stage.loading => Center(child: Text(context.zos('connecting'))),
            _Stage.offline => ZosNarrow(
              children: [
                ZosSignInHeader(
                  dayNight: true,
                  title: context.zos('driverTitle'),
                  language: language,
                  onLanguage: pickLanguage,
                ),
                ZosNotice(context.zos('serverDown'), error: true),
                ZosButton(label: context.zos('tryAgain'), onPressed: start),
              ],
            ),
            _Stage.signIn => _DriverSignIn(
              language: language,
              onLanguage: pickLanguage,
              emailSignup: emailSignup,
              onSend: (login, password) async {
                final data = await widget.client.call(
                  '/zos/driver/login',
                  method: 'POST',
                  body: {
                    if (login.contains('@'))
                      'email': login.toLowerCase()
                    else
                      'phone': login,
                    'password': password,
                  },
                );
                widget.client.keep('${data['token']}');
                signedIn(data['driver']);
              },
              onSignUp: () => setState(() => stage = _Stage.signUp),
            ),
            _Stage.signUp => _DriverSignUp(
              language: language,
              onLanguage: pickLanguage,
              emailSignup: emailSignup,
              onSend: (body) async {
                if (body['email'] != null) {
                  final data = await widget.client.call(
                    '/zos/driver/email/start',
                    method: 'POST',
                    body: body,
                  );
                  if (!mounted) return;
                  return setState(() {
                    asking = body;
                    resendSeconds = data is Map && data['resend_seconds'] is int
                        ? data['resend_seconds'] as int
                        : 60;
                    stage = _Stage.code;
                  });
                }
                await widget.client.call(
                  '/zos/driver/signup',
                  method: 'POST',
                  body: body,
                );
                if (mounted) setState(() => stage = _Stage.waiting);
              },
              onBack: () => setState(() => stage = _Stage.signIn),
            ),
            _Stage.code => ZosCodeScreen(
              keyPrefix: 'zos-driver',
              email: '${asking?['email'] ?? ''}',
              language: language,
              onLanguage: pickLanguage,
              resendSeconds: resendSeconds,
              onConfirm: (code) async {
                await widget.client.call(
                  '/zos/driver/email/confirm',
                  method: 'POST',
                  body: {'email': asking?['email'], 'code': code},
                );
                if (mounted) {
                  setState(() {
                    asking = null;
                    stage = _Stage.waiting;
                  });
                }
              },
              onResend: () async {
                final data = await widget.client.call(
                  '/zos/driver/email/start',
                  method: 'POST',
                  body: asking,
                );
                return data is Map && data['resend_seconds'] is int
                    ? data['resend_seconds'] as int
                    : 60;
              },
              onBack: () => setState(() => stage = _Stage.signUp),
            ),
            _Stage.waiting => ZosNarrow(
              children: [
                ZosSignInHeader(
                  dayNight: true,
                  title: context.zos('driverAsked'),
                  subtitle: context.zos('driverAskedNote'),
                  language: language,
                  onLanguage: pickLanguage,
                ),
                ZosButton(
                  key: const ValueKey('zos-driver-to-sign-in'),
                  label: context.zos('signIn'),
                  onPressed: () => setState(() => stage = _Stage.signIn),
                ),
              ],
            ),
            _Stage.newPassword => _DriverNewPassword(
              language: language,
              onLanguage: pickLanguage,
              name: '${me?['name'] ?? ''}',
              onSend: (password) async {
                await widget.client.call(
                  '/zos/driver/password',
                  method: 'POST',
                  body: {'password': password},
                );
                signedIn(await widget.client.call('/zos/driver/me'));
              },
              onSignOut: signOut,
            ),
            _Stage.home => _DriverHome(
              client: widget.client,
              me: me ?? const {},
              language: language,
              onLanguage: pickLanguage,
              onSignOut: signOut,
              onMe: signedIn,
              tileProvider: widget.tileProvider,
              gps: widget.gps ?? watchPosition,
              interval: widget.interval,
            ),
          },
        ),
      ),
    ),
  );
}

mixin _Form<T extends StatefulWidget> on State<T> {
  final formKey = GlobalKey<FormState>();
  bool sending = false;
  String? problem;

  Future<void> send(Future<void> Function() work) async {
    if (sending || !(formKey.currentState?.validate() ?? false)) return;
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
}

class _DriverSignIn extends StatefulWidget {
  const _DriverSignIn({
    required this.language,
    required this.onLanguage,
    required this.emailSignup,
    required this.onSend,
    required this.onSignUp,
  });

  final ZosLanguage language;
  final ValueChanged<ZosLanguage> onLanguage;
  final bool emailSignup;
  final Future<void> Function(String login, String password) onSend;
  final VoidCallback onSignUp;

  @override
  State<_DriverSignIn> createState() => _DriverSignInState();
}

class _DriverSignInState extends State<_DriverSignIn> with _Form {
  final phone = TextEditingController();
  final password = TextEditingController();

  void go() => send(() => widget.onSend(phone.text.trim(), password.text));

  @override
  Widget build(BuildContext context) => Form(
    key: formKey,
    child: AutofillGroup(
      child: ZosNarrow(
        children: [
          ZosSignInHeader(
            dayNight: true,
            title: context.zos('driverTitle'),
            subtitle: context.zos('driverSubtitle'),
            language: widget.language,
            onLanguage: widget.onLanguage,
          ),
          if (problem != null) ZosNotice(problem!, error: true),
          ZosField(
            fieldKey: 'driver-phone',
            label: context.zos(
              widget.emailSignup ? 'phoneOrGmail' : 'phoneNumber',
            ),
            controller: phone,
            phone: !widget.emailSignup,
            email: widget.emailSignup,
            enabled: !sending,
            autofill: const [AutofillHints.telephoneNumber],
            validator: (v) => v.contains('@')
                ? (zosGmailOk(v) ? null : context.zos('badGmail'))
                : (zosPhoneOk(v) ? null : context.zos('badPhone')),
          ),
          ZosField(
            fieldKey: 'driver-password',
            label: context.zos('password'),
            controller: password,
            secret: true,
            enabled: !sending,
            autofill: const [AutofillHints.password],
            onSubmitted: go,
          ),
          const SizedBox(height: 8),
          ZosButton(
            key: const ValueKey('zos-driver-sign-in'),
            label: context.zos(sending ? 'signingIn' : 'signIn'),
            onPressed: sending ? null : go,
          ),
          const SizedBox(height: 12),
          TextButton(
            key: const ValueKey('zos-driver-sign-up'),
            onPressed: sending ? null : widget.onSignUp,
            child: Text(
              context.zos('driverNoAccount'),
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    ),
  );
}

class _DriverSignUp extends StatefulWidget {
  const _DriverSignUp({
    required this.language,
    required this.onLanguage,
    required this.emailSignup,
    required this.onSend,
    required this.onBack,
  });

  final ZosLanguage language;
  final ValueChanged<ZosLanguage> onLanguage;
  final bool emailSignup;
  final Future<void> Function(Map<String, Object?> body) onSend;
  final VoidCallback onBack;

  @override
  State<_DriverSignUp> createState() => _DriverSignUpState();
}

class _DriverSignUpState extends State<_DriverSignUp> with _Form {
  final name = TextEditingController();
  final phone = TextEditingController();
  final car = TextEditingController();
  final plate = TextEditingController();
  final password = TextEditingController();
  final email = TextEditingController();

  void go() => send(
    () => widget.onSend({
      'name': name.text.trim(),
      if (widget.emailSignup && email.text.trim().isNotEmpty)
        'email': email.text.trim().toLowerCase(),
      'phone': phone.text.trim(),
      'car': car.text.trim(),
      'plate': plate.text.trim(),
      'password': password.text,
    }),
  );

  @override
  Widget build(BuildContext context) => Form(
    key: formKey,
    child: ZosNarrow(
      children: [
        ZosSignInHeader(
          dayNight: true,
          title: context.zos('driverSignUp'),
          subtitle: context.zos('driverSignUpNote'),
          language: widget.language,
          onLanguage: widget.onLanguage,
        ),
        if (problem != null) ZosNotice(problem!, error: true),
        ZosField(
          fieldKey: 'signup-name',
          label: context.zos('driverName'),
          controller: name,
          enabled: !sending,
        ),
        ZosField(
          fieldKey: 'signup-phone',
          label: context.zos('phoneNumber'),
          controller: phone,
          phone: true,
          enabled: !sending,
          validator: (v) => zosPhoneOk(v) ? null : context.zos('badPhone'),
        ),
        if (widget.emailSignup)
          _OptionalGmail(controller: email, enabled: !sending),
        ZosField(
          fieldKey: 'signup-car',
          label: context.zos('car'),
          controller: car,
          enabled: !sending,
        ),
        ZosField(
          fieldKey: 'signup-plate',
          label: context.zos('plate'),
          controller: plate,
          enabled: !sending,
        ),
        ZosField(
          fieldKey: 'signup-password',
          label: context.zos('password'),
          hint: context.zos('passwordHint'),
          controller: password,
          secret: true,
          enabled: !sending,
          validator: (v) => v.length < 8 ? context.zos('shortPassword') : null,
        ),
        ZosButton(
          key: const ValueKey('zos-driver-ask'),
          label: context.zos('driverAskButton'),
          onPressed: sending ? null : go,
        ),
        const SizedBox(height: 12),
        TextButton(
          onPressed: widget.onBack,
          child: Text(context.zos('haveAccount')),
        ),
      ],
    ),
  );
}

class _DriverNewPassword extends StatefulWidget {
  const _DriverNewPassword({
    required this.language,
    required this.onLanguage,
    required this.name,
    required this.onSend,
    required this.onSignOut,
  });

  final ZosLanguage language;
  final ValueChanged<ZosLanguage> onLanguage;
  final String name;
  final Future<void> Function(String password) onSend;
  final VoidCallback onSignOut;

  @override
  State<_DriverNewPassword> createState() => _DriverNewPasswordState();
}

class _DriverNewPasswordState extends State<_DriverNewPassword> with _Form {
  final password = TextEditingController();
  final again = TextEditingController();

  @override
  Widget build(BuildContext context) => Form(
    key: formKey,
    child: ZosNarrow(
      children: [
        ZosSignInHeader(
          dayNight: true,
          title: context.zos('newPasswordTitle'),
          subtitle: context
              .zos('newPasswordSubtitle')
              .replaceAll('{name}', widget.name),
          language: widget.language,
          onLanguage: widget.onLanguage,
        ),
        if (problem != null) ZosNotice(problem!, error: true),
        ...zosNewPasswordFields(
          context,
          password: password,
          again: again,
          enabled: !sending,
        ),
        ZosButton(
          key: const ValueKey('zos-driver-new-password'),
          label: context.zos('savePassword'),
          onPressed: sending
              ? null
              : () => send(() => widget.onSend(password.text)),
        ),
        const SizedBox(height: 12),
        TextButton(
          onPressed: widget.onSignOut,
          child: Text(context.zos('signOut')),
        ),
      ],
    ),
  );
}

class _DriverHome extends StatefulWidget {
  const _DriverHome({
    required this.client,
    required this.me,
    required this.language,
    required this.onLanguage,
    required this.onSignOut,
    required this.onMe,
    required this.tileProvider,
    required this.gps,
    required this.interval,
  });

  final ZosClient client;
  final Map<String, dynamic> me;
  final ZosLanguage language;
  final ValueChanged<ZosLanguage> onLanguage;
  final VoidCallback onSignOut;
  final ValueChanged<Object?> onMe;
  final TileProvider? tileProvider;
  final Stream<ZosFix> Function() gps;
  final Duration interval;

  @override
  State<_DriverHome> createState() => _DriverHomeState();
}

enum _Gps { off, waiting, sharing, denied, none, outside }

class _DriverHomeState extends State<_DriverHome> {
  final map = MapController();
  ZosOrder? order;
  double? kmToPickup;
  LatLng? here;
  _Gps gps = _Gps.off;
  StreamSubscription<ZosFix>? watch;
  DateTime? lastSent;
  Timer? timer;
  bool busy = false;
  String? problem;

  bool get onDuty => widget.me['on_duty'] == true;
  Set<String> get permissions => {
    for (final p in (widget.me['permissions'] as List?) ?? const []) '$p',
  };

  @override
  void initState() {
    super.initState();
    if (onDuty) startGps();
    unawaited(read());
    timer = Timer.periodic(widget.interval, (_) => unawaited(read()));
  }

  @override
  void dispose() {
    timer?.cancel();
    watch?.cancel();
    super.dispose();
  }

  void startGps() {
    watch?.cancel();
    gps = _Gps.waiting;
    watch = widget.gps().listen(
      (fix) => unawaited(sendFix(fix)),
      onError: (Object e) {
        if (mounted) {
          setState(
            () => gps = e is ZosGpsError && e.denied ? _Gps.denied : _Gps.none,
          );
        }
      },
    );
  }

  void stopGps() {
    watch?.cancel();
    watch = null;
    gps = _Gps.off;
    lastSent = null; // a new start sends its first point at once
  }

  Future<void> sendFix(ZosFix fix) async {
    final point = LatLng(fix.lat, fix.lng);
    final first = here == null;
    if (mounted) setState(() => here = point);
    if (first) map.move(point, 15);
    // At most one GPS point every 5 seconds.
    final now = DateTime.now();
    if (lastSent != null &&
        now.difference(lastSent!) < const Duration(seconds: 5)) {
      return;
    }
    lastSent = now;
    try {
      await widget.client.call(
        '/zos/driver/location',
        method: 'POST',
        body: {
          'lat': fix.lat,
          'lng': fix.lng,
          if (fix.heading != null) 'heading': fix.heading!.clamp(0, 360),
          if (fix.speed != null) 'speed': fix.speed!.clamp(0, 100),
        },
      );
      if (mounted) setState(() => gps = _Gps.sharing);
    } on ZosError catch (e) {
      if (mounted && e.status == 422) setState(() => gps = _Gps.outside);
    } catch (_) {
      // The next point tries again.
    }
  }

  Future<void> read() async {
    try {
      final data = await widget.client.call('/zos/driver/order');
      if (!mounted || data is! Map) return;
      setState(() {
        final row = data['order'];
        order = row is Map
            ? ZosOrder.fromJson(Map<String, dynamic>.from(row))
            : null;
        kmToPickup = row is Map
            ? (row['km_to_pickup'] as num?)?.toDouble()
            : null;
      });
    } catch (_) {
      // Asked again in a few seconds.
    }
  }

  Future<void> act(Future<void> Function() work) async {
    if (busy) return;
    setState(() {
      busy = true;
      problem = null;
    });
    try {
      await work();
      await read();
    } catch (e) {
      if (mounted) setState(() => problem = zosReason(context, e));
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> chooseVehicle() async {
    final data = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => DriverVehicleDialog(client: widget.client, me: widget.me),
    );
    if (data != null && mounted) widget.onMe(data);
  }

  void duty(bool on) => act(() async {
    final data = await widget.client.call(
      '/zos/driver/duty',
      method: 'POST',
      body: {'on_duty': on},
    );
    widget.onMe(data);
    if (!mounted) return;
    setState(() => on ? startGps() : stopGps());
  });

  /// GPS on or off while working. Off hides the car from the map and orders.
  void shareLocation(bool on) => act(() async {
    if (on) {
      setState(startGps);
      return;
    }
    await widget.client.call('/zos/driver/location/stop', method: 'POST');
    if (mounted) setState(stopGps);
  });

  void step(ZosOrder current, String action) => act(
    () => widget.client.call(
      '/zos/driver/orders/${current.id}/$action',
      method: 'POST',
    ),
  );

  @override
  Widget build(BuildContext context) {
    final current = order;
    final rating = (widget.me['rating'] as num?)?.toDouble();
    final ratings = (widget.me['ratings'] as num?)?.round() ?? 0;
    return Column(
      children: [
        zosPhoneBar(
          name: '${widget.me['name'] ?? ''}',
          language: widget.language,
          onLanguage: widget.onLanguage,
          onSignOut: widget.onSignOut,
        ),
        ListTile(
          dense: true,
          leading: DriverPhotoButton(client: widget.client),
          title: Text(
            '${widget.me['car']}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            '${widget.me['plate']}',
            textDirection: TextDirection.ltr,
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          trailing: TextButton(
            onPressed: chooseVehicle,
            child: const ZosText('My vehicle'),
          ),
        ),
        Expanded(
          child: ZosMapPanel(
            map: ZosMap(
              controller: map,
              tileProvider: widget.tileProvider,
              markers: [
                if (current != null) ...[
                  zosPin(
                    current.pickup,
                    'A',
                    pickup: true,
                    label: current.pickupName,
                  ),
                  if (current.destination != null)
                    zosPin(
                      current.destination!,
                      'B',
                      pickup: false,
                      label: current.destinationName,
                    ),
                ],
                if (here != null)
                  zosTaxiPin(here!, label: context.zos('youAreHere')),
              ],
              lines: [
                if (current != null && current.destination != null)
                  (current.pickup, current.destination!),
              ],
            ),
            panel: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (problem != null) ZosNotice(problem!, error: true),
                  if (current == null) ...[
                    dutyCard(),
                    if (ratings > 0 && rating != null) ...[
                      const SizedBox(height: 12),
                      Center(child: ZosStars(rating, count: ratings, size: 22)),
                    ],
                  ] else
                    orderCard(current),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget dutyCard() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Semantics(
        toggled: onDuty,
        child: SwitchListTile(
          key: const ValueKey('zos-duty'),
          value: onDuty,
          onChanged: busy ? null : duty,
          activeThumbColor: ZosColors.black,
          activeTrackColor: ZosColors.yellow,
          contentPadding: EdgeInsets.zero,
          title: Text(
            context.zos(onDuty ? 'onDuty' : 'offDuty'),
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
          ),
          subtitle: Text(context.zos(onDuty ? 'onDutyNote' : 'offDutyNote')),
        ),
      ),
      if (onDuty)
        Semantics(
          toggled: watch != null,
          child: SwitchListTile(
            key: const ValueKey('zos-gps-switch'),
            value: watch != null,
            onChanged: busy ? null : shareLocation,
            activeThumbColor: ZosColors.black,
            activeTrackColor: ZosColors.yellow,
            contentPadding: EdgeInsets.zero,
            secondary: Icon(
              gps == _Gps.sharing ? Icons.gps_fixed : Icons.gps_not_fixed,
              color: gps == _Gps.sharing ? context.zosInk : context.zosMuted,
            ),
            title: Text(
              context.zos('shareMyLocation'),
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              context.zos(watch == null ? 'gpsOffNote' : 'gps_${gps.name}'),
              key: const ValueKey('zos-gps-state'),
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ),
    ],
  );

  Widget orderCard(ZosOrder current) {
    final phone = permissions.contains('customer_phone')
        ? current.customerPhone
        : '';
    final (title, next, nextLabel) = switch (current.status) {
      'sent' => ('newOrderForYou', 'accept', 'acceptOrder'),
      'accepted' => ('goToPickup', 'pickup', 'customerIn'),
      _ => ('driveToDestination', 'done', 'tripDone'),
    };
    return Column(
      key: ValueKey('zos-driver-order-${current.status}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.zos(title),
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        Text(
          '${current.pickupName} → ${current.destinationName}',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        Text(
          '${current.km.toStringAsFixed(1)} ${context.zos('km')} · ${money(current.price)} ${current.currency}',
          style: TextStyle(fontSize: 17),
        ),
        if (current.miniApp.isNotEmpty)
          TaxiTools(client: widget.client, order: current, driver: true),
        if (kmToPickup != null && current.status != 'picked_up')
          Text(
            context
                .zos('kmToPickup')
                .replaceAll('{km}', kmToPickup!.toStringAsFixed(1)),
            style: TextStyle(color: context.zosMuted),
          ),
        if (current.customerName.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            current.customerName,
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          if (phone.isNotEmpty)
            SelectableText(
              phone,
              textDirection: TextDirection.ltr,
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
        ],
        const SizedBox(height: 14),
        ZosButton(
          key: ValueKey('zos-driver-step-$next'),
          dark: current.status != 'sent',
          label: context.zos(nextLabel),
          onPressed: busy ? null : () => step(current, next),
        ),
        if (current.status == 'sent' && permissions.contains('refuse')) ...[
          const SizedBox(height: 10),
          ZosButton(
            key: const ValueKey('zos-driver-step-refuse'),
            outlined: true,
            label: context.zos('refuseOrder'),
            onPressed: busy ? null : () => step(current, 'refuse'),
          ),
        ],
      ],
    );
  }
}

/// A Gmail field that may stay empty; when filled, a code is sent to it.
class _OptionalGmail extends StatelessWidget {
  const _OptionalGmail({required this.controller, required this.enabled});
  final TextEditingController controller;
  final bool enabled;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: TextFormField(
      errorBuilder: zosValidationError,
      key: const ValueKey('zos-field-signup-email'),
      controller: controller,
      enabled: enabled,
      keyboardType: TextInputType.emailAddress,
      textDirection: TextDirection.ltr,
      autofillHints: const [AutofillHints.email],
      style: TextStyle(fontSize: 17),
      validator: (value) {
        final text = (value ?? '').trim();
        if (text.isEmpty) return null;
        return zosGmailOk(text) ? null : context.zos('badGmail');
      },
      decoration: InputDecoration(
        labelText: context.zos('gmailOptional'),
        helperText: context.zos('gmailCodeHint'),
        helperMaxLines: 3,
        filled: true,
        fillColor: context.zosSurface,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF7D8891), width: 2),
        ),
      ),
    ),
  );
}
