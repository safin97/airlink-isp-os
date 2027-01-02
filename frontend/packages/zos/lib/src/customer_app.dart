import 'place_picker.dart';
import 'dart:async';
import 'whatsapp_signup.dart';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'browser.dart';
import 'client.dart';
import 'customer_bus_lines.dart';
import 'customer_ride_choice.dart';
import 'customer_vehicle_map.dart';
import 'frame.dart';
import 'models.dart';
import 'orders_page.dart' show money;
import 'stars.dart';
import 'strings.dart';
import 'theme.dart';
import 'trip_map_panel.dart';
import 'appearance.dart';
import 'zos_map.dart';
import 'taxi_tools.dart';
import 'taxiu.dart';

/// Builds the Gmail button. The browser one is Google's own; tests pass another.
typedef GoogleButtonBuilder =
    Widget Function(
      String clientId,
      ZosLanguage language,
      void Function(String credential) onCredential,
      VoidCallback onFailed,
    );

/// The customer phone page at /KSS/customer: sign in (phone or Gmail),
/// tap pickup and destination on the map, order, follow, give stars.
class ZosCustomerApp extends StatefulWidget {
  const ZosCustomerApp({
    super.key,
    required this.client,
    this.language = ZosLanguage.english,
    this.onLanguageChanged,
    this.tileProvider,
    this.gps,
    this.initialRide,
    this.autoLocate = false,
    this.lockRide = false,
    this.taxiu = false,
    this.googleButton,
    this.interval = const Duration(seconds: 4),
  });

  final ZosClient client;
  final ZosLanguage language;
  final ValueChanged<ZosLanguage>? onLanguageChanged;

  final TileProvider? tileProvider;

  /// The phone's GPS; the browser's by default.
  final Stream<ZosFix> Function()? gps;
  final GoogleButtonBuilder? googleButton;
  final Duration interval;

  final CustomerRide? initialRide;
  final bool autoLocate, lockRide;
  final bool taxiu;

  @override
  State<ZosCustomerApp> createState() => _ZosCustomerAppState();
}

enum _Stage { loading, offline, signIn, phone, home }

class _ZosCustomerAppState extends State<ZosCustomerApp> {
  late ZosLanguage language = widget.language;
  _Stage stage = _Stage.loading;
  Map<String, dynamic>? me;
  String? googleClientId;
  bool emailSignup = false;
  bool whatsappSignup = false, smsSignup = false;
  CustomerRide ride = CustomerRide.taxi;
  bool choosingRide = true;
  bool rideOpened = false;

  void chooseRide(CustomerRide value) => setState(() {
    ride = value;
    choosingRide = false;
    rideOpened = true;
  });

  void showRideChoice() => setState(() => choosingRide = true);

  @override
  void initState() {
    super.initState();
    if (widget.initialRide != null) {
      ride = widget.initialRide!;
      choosingRide = false;
      rideOpened = true;
    }
    widget.client.onSignedOut = () {
      if (mounted) setState(() => stage = _Stage.signIn);
    };
    unawaited(start());
  }

  @override
  void didUpdateWidget(ZosCustomerApp old) {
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
      final config = await widget.client.call('/zos/customer/config');
      googleClientId = config is Map && config['google_client_id'] != null
          ? '${config['google_client_id']}'
          : null;
      emailSignup = config is Map && config['email_signup'] == true;
      whatsappSignup = config is Map && config['whatsapp_signup'] == true;
      smsSignup = config is Map && config['sms_signup'] == true;
      if (widget.client.signedIn) {
        try {
          return signedIn(await widget.client.call('/zos/customer/me'));
        } on ZosError catch (e) {
          if (e.status != 401) rethrow;
        }
      }
      if (mounted) setState(() => stage = _Stage.signIn);
    } catch (_) {
      if (mounted) setState(() => stage = _Stage.offline);
    }
  }

  void signedIn(Object? data) {
    if (!mounted || data is! Map) return;
    setState(() {
      me = Map<String, dynamic>.from(data);
      stage = me!['needs_phone'] == true ? _Stage.phone : _Stage.home;
    });
  }

  Future<void> signIn(String path, Map<String, Object?> body) async {
    final data = await widget.client.call(path, method: 'POST', body: body);
    widget.client.keep('${data['token']}');
    signedIn(data['customer']);
  }

  Future<void> signOut() async {
    try {
      await widget.client.call('/zos/customer/logout', method: 'POST');
    } catch (_) {}
    widget.client.forget();
    if (mounted) {
      setState(() {
        stage = _Stage.signIn;
        choosingRide = true;
        rideOpened = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => ZosFrame(
    dayNight: true,
    taxiu: widget.taxiu,
    language: language,
    // Below the frame, so the words follow the chosen language.
    child: Builder(
      builder: (context) => Scaffold(
        body: SafeArea(
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (rideOpened)
                Offstage(
                  offstage: choosingRide,
                  child: TickerMode(
                    enabled: !choosingRide,
                    child: ExcludeFocus(
                      excluding: choosingRide,
                      child: Column(
                        children: [
                          if (stage != _Stage.home && !widget.lockRide)
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: TextButton.icon(
                                key: const ValueKey(
                                  'zos-customer-ride-options',
                                ),
                                onPressed: showRideChoice,
                                icon: const Icon(Icons.arrow_back),
                                label: Text(context.zos('rideOptions')),
                              ),
                            ),
                          Expanded(child: rideContent(context)),
                        ],
                      ),
                    ),
                  ),
                ),
              if (choosingRide)
                CustomerRideChoice(
                  language: language,
                  onLanguage: pickLanguage,
                  onChoose: chooseRide,
                ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget rideContent(BuildContext context) => switch (stage) {
    _Stage.loading => Center(child: Text(context.zos('connecting'))),
    _Stage.offline => ZosNarrow(
      children: [
        ZosSignInHeader(
          dayNight: true,
          title: context.zos(
            ride == CustomerRide.taxi ? 'taxiRide' : 'busRide',
          ),
          language: language,
          onLanguage: pickLanguage,
        ),
        ZosNotice(context.zos('serverDown'), error: true),
        ZosButton(label: context.zos('tryAgain'), onPressed: start),
      ],
    ),
    _Stage.signIn => _CustomerSignIn(
      ride: ride,
      language: language,
      onLanguage: pickLanguage,
      googleClientId: googleClientId,
      emailSignup: emailSignup,
      whatsappSignup: whatsappSignup,
      smsSignup: smsSignup,
      client: widget.client,
      onWhatsApp: signedIn,
      googleButton: widget.googleButton ?? _browserGoogleButton,
      onSignIn: (body) => signIn('/zos/customer/login', body),
      onSignUp: (body) => signIn('/zos/customer/signup', body),
      onSendCode: (body) => widget.client.call(
        '/zos/customer/email/start',
        method: 'POST',
        body: body,
      ),
      onConfirmCode: (body) => signIn('/zos/customer/email/confirm', body),
      onGoogle: (credential) =>
          signIn('/zos/customer/google', {'credential': credential}),
    ),
    _Stage.phone => _PhoneForm(
      language: language,
      onLanguage: pickLanguage,
      name: '${me?['name'] ?? ''}',
      onSend: (phone) async => signedIn(
        await widget.client.call(
          '/zos/customer/phone',
          method: 'POST',
          body: {'phone': phone},
        ),
      ),
      onSignOut: signOut,
    ),
    _Stage.home => _CustomerHome(
      autoLocate: widget.autoLocate,
      taxiu: widget.taxiu,
      ride: ride,
      onRideOptions: widget.lockRide ? null : showRideChoice,
      client: widget.client,
      me: me ?? const {},
      language: language,
      onLanguage: pickLanguage,
      onSignOut: signOut,
      tileProvider: widget.tileProvider,
      gps: widget.gps ?? watchPosition,
      interval: widget.interval,
    ),
  };
}

Widget _browserGoogleButton(
  String clientId,
  ZosLanguage language,
  void Function(String) onCredential,
  VoidCallback onFailed,
) {
  if (!googleAvailable) return const SizedBox.shrink();
  return SizedBox(
    height: 48,
    width: 300,
    child: HtmlElementView.fromTagName(
      tagName: 'div',
      onElementCreated: (element) => renderGoogleButton(
        element,
        clientId: clientId,
        locale: language.code == 'ku' ? 'ckb' : language.code,
        onCredential: onCredential,
        onFailed: onFailed,
      ),
    ),
  );
}

class _CustomerSignIn extends StatefulWidget {
  const _CustomerSignIn({
    required this.ride,
    required this.language,
    required this.onLanguage,
    required this.googleClientId,
    required this.emailSignup,
    required this.whatsappSignup,
    required this.smsSignup,
    required this.client,
    required this.onWhatsApp,
    required this.googleButton,
    required this.onSignIn,
    required this.onSignUp,
    required this.onSendCode,
    required this.onConfirmCode,
    required this.onGoogle,
  });

  final CustomerRide ride;
  final ZosLanguage language;
  final ValueChanged<ZosLanguage> onLanguage;
  final String? googleClientId;

  /// The office set up Gmail codes, so customers can register with Gmail.
  final bool emailSignup;
  final bool whatsappSignup;
  final bool smsSignup;
  final ZosClient client;
  final ValueChanged<Map<String, dynamic>> onWhatsApp;
  final GoogleButtonBuilder googleButton;
  final Future<void> Function(Map<String, Object?>) onSignIn;
  final Future<void> Function(Map<String, Object?>) onSignUp;
  final Future<Object?> Function(Map<String, Object?>) onSendCode;
  final Future<void> Function(Map<String, Object?>) onConfirmCode;
  final Future<void> Function(String credential) onGoogle;

  @override
  State<_CustomerSignIn> createState() => _CustomerSignInState();
}

class _CustomerSignInState extends State<_CustomerSignIn> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController();
  final phone = TextEditingController();
  final password = TextEditingController();
  final email = TextEditingController();
  final code = TextEditingController();
  bool newAccount = false;
  late bool withGmail = widget.emailSignup;
  bool sending = false;
  String? problem;

  /// The Gmail a code was sent to; the screen then asks for the code.
  String? codeSentTo;
  int resendIn = 0;
  Timer? clock;

  @override
  void dispose() {
    clock?.cancel();
    for (final c in [name, phone, password, email, code]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get gmailSignup => newAccount && withGmail && widget.emailSignup;

  void startClock(int seconds) {
    clock?.cancel();
    setState(() => resendIn = seconds);
    clock = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted || resendIn <= 1) {
        timer.cancel();
        if (mounted) setState(() => resendIn = 0);
        return;
      }
      setState(() => resendIn -= 1);
    });
  }

  Future<void> sendCode() async {
    final data = await widget.onSendCode({
      'name': name.text.trim(),
      'email': email.text.trim().toLowerCase(),
      'password': password.text,
    });
    if (!mounted) return;
    code.clear();
    setState(
      () => codeSentTo = data is Map && data['email'] != null
          ? '${data['email']}'
          : email.text.trim().toLowerCase(),
    );
    startClock(
      data is Map && data['resend_seconds'] is int
          ? data['resend_seconds'] as int
          : 60,
    );
  }

  void confirm() {
    if (!(form.currentState?.validate() ?? false)) return;
    run(
      () =>
          widget.onConfirmCode({'email': codeSentTo, 'code': code.text.trim()}),
    );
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

  void go() {
    if (!(form.currentState?.validate() ?? false)) return;
    if (gmailSignup) return unawaited(run(sendCode));
    final login = phone.text.trim();
    final body = {
      if (!newAccount && login.contains('@'))
        'email': login.toLowerCase()
      else
        'phone': login,
      'password': password.text,
      if (newAccount) 'name': name.text.trim(),
    };
    run(() => newAccount ? widget.onSignUp(body) : widget.onSignIn(body));
  }

  @override
  Widget build(BuildContext context) =>
      newAccount && !gmailSignup && (widget.whatsappSignup || widget.smsSignup)
      ? ZosNarrow(
          children: [
            WhatsAppSignup(
              client: widget.client,
              language: widget.language,
              whatsappEnabled: widget.whatsappSignup,
              smsEnabled: widget.smsSignup,
              onDone: widget.onWhatsApp,
              onBack: () => setState(() => newAccount = false),
            ),
          ],
        )
      : codeSentTo != null
      ? codeScreen(context)
      : signInScreen(context);

  /// Step 2 of Gmail sign-up: type the code from the email.
  Widget codeScreen(BuildContext context) => Form(
    key: form,
    child: ZosNarrow(
      children: [
        ZosSignInHeader(
          dayNight: true,
          title: context.zos('checkGmail'),
          subtitle: context
              .zos('codeSent')
              .replaceAll('{email}', '\u2066$codeSentTo\u2069'),
          language: widget.language,
          onLanguage: widget.onLanguage,
        ),
        if (problem != null) ZosNotice(problem!, error: true),
        ZosField(
          fieldKey: 'customer-code',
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
          key: const ValueKey('zos-customer-activate'),
          label: context.zos(sending ? 'signingIn' : 'activateAccount'),
          onPressed: sending ? null : confirm,
        ),
        const SizedBox(height: 12),
        TextButton(
          key: const ValueKey('zos-customer-resend'),
          onPressed: sending || resendIn > 0 ? null : () => run(sendCode),
          child: Text(
            resendIn > 0
                ? context
                      .zos('sendAgainIn')
                      .replaceAll('{seconds}', '$resendIn')
                : context.zos('sendAgain'),
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
        ),
        TextButton(
          key: const ValueKey('zos-customer-change-gmail'),
          onPressed: sending
              ? null
              : () => setState(() {
                  codeSentTo = null;
                  problem = null;
                  clock?.cancel();
                }),
          child: Text(context.zos('changeGmail')),
        ),
      ],
    ),
  );

  Widget signInScreen(BuildContext context) => Form(
    key: form,
    child: AutofillGroup(
      child: ZosNarrow(
        children: [
          ZosSignInHeader(
            dayNight: true,
            title: context.zos(
              newAccount
                  ? 'customerNew'
                  : widget.ride == CustomerRide.taxi
                  ? 'taxiRide'
                  : 'busRide',
            ),
            subtitle: context.zos('customerSubtitle'),
            language: widget.language,
            onLanguage: widget.onLanguage,
          ),
          if (problem != null) ZosNotice(problem!, error: true),
          if (widget.googleClientId != null) ...[
            Center(
              child: widget.googleButton(
                widget.googleClientId!,
                widget.language,
                (credential) => run(() => widget.onGoogle(credential)),
                () => setState(() => problem = context.zos('gmailFailed')),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                const Expanded(child: Divider()),
                Flexible(
                  flex: 3,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      context.zos('orPhone'),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                const Expanded(child: Divider()),
              ],
            ),
            const SizedBox(height: 20),
          ],
          if (newAccount && widget.emailSignup) ...[
            SegmentedButton<bool>(
              key: const ValueKey('zos-signup-way'),
              segments: [
                ButtonSegment(
                  value: true,
                  icon: const Icon(Icons.mail_outline),
                  label: Text(
                    context.zos('withGmail'),
                    key: const ValueKey('zos-signup-gmail'),
                  ),
                ),
                ButtonSegment(
                  value: false,
                  icon: const Icon(Icons.phone_outlined),
                  label: Text(
                    widget.whatsappSignup
                        ? (widget.smsSignup ? 'WhatsApp / SMS' : 'WhatsApp')
                        : (widget.smsSignup ? 'SMS' : context.zos('withPhone')),
                    key: const ValueKey('zos-signup-phone'),
                  ),
                ),
              ],
              selected: {withGmail},
              onSelectionChanged: sending
                  ? null
                  : (value) => setState(() {
                      withGmail = value.first;
                      problem = null;
                    }),
            ),
            const SizedBox(height: 16),
          ],
          if (newAccount)
            ZosField(
              fieldKey: 'customer-name',
              label: context.zos('yourName'),
              controller: name,
              enabled: !sending,
              autofill: const [AutofillHints.name],
            ),
          if (gmailSignup)
            ZosField(
              fieldKey: 'customer-email',
              label: context.zos('gmailAddress'),
              hint: context.zos('gmailCodeHint'),
              controller: email,
              email: true,
              enabled: !sending,
              autofill: const [AutofillHints.email],
              validator: (v) => zosGmailOk(v) ? null : context.zos('badGmail'),
            )
          else
            ZosField(
              fieldKey: 'customer-phone',
              label: context.zos(
                !newAccount && widget.emailSignup
                    ? 'phoneOrGmail'
                    : 'phoneNumber',
              ),
              controller: phone,
              phone: newAccount || !widget.emailSignup,
              email: !newAccount && widget.emailSignup,
              enabled: !sending,
              autofill: const [AutofillHints.telephoneNumber],
              validator: (v) => v.contains('@') && !newAccount
                  ? (zosGmailOk(v) ? null : context.zos('badGmail'))
                  : (zosPhoneOk(v) ? null : context.zos('badPhone')),
            ),
          ZosField(
            fieldKey: 'customer-password',
            label: context.zos('password'),
            hint: newAccount ? context.zos('passwordHint') : null,
            controller: password,
            secret: true,
            enabled: !sending,
            autofill: [
              newAccount ? AutofillHints.newPassword : AutofillHints.password,
            ],
            validator: (v) =>
                v.length < 8 ? context.zos('shortPassword') : null,
            onSubmitted: go,
          ),
          const SizedBox(height: 8),
          ZosButton(
            key: const ValueKey('zos-customer-go'),
            label: context.zos(
              sending
                  ? 'signingIn'
                  : (gmailSignup
                        ? 'sendCode'
                        : (newAccount ? 'makeMyAccount' : 'signIn')),
            ),
            onPressed: sending ? null : go,
          ),
          const SizedBox(height: 12),
          TextButton(
            key: const ValueKey('zos-customer-switch'),
            onPressed: sending
                ? null
                : () => setState(() {
                    newAccount = !newAccount;
                    problem = null;
                  }),
            child: Text(
              context.zos(newAccount ? 'haveAccount' : 'noAccount'),
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    ),
  );
}

class _PhoneForm extends StatefulWidget {
  const _PhoneForm({
    required this.language,
    required this.onLanguage,
    required this.name,
    required this.onSend,
    required this.onSignOut,
  });

  final ZosLanguage language;
  final ValueChanged<ZosLanguage> onLanguage;
  final String name;
  final Future<void> Function(String phone) onSend;
  final VoidCallback onSignOut;

  @override
  State<_PhoneForm> createState() => _PhoneFormState();
}

class _PhoneFormState extends State<_PhoneForm> {
  final form = GlobalKey<FormState>();
  final phone = TextEditingController();
  bool sending = false;
  String? problem;

  Future<void> go() async {
    if (sending || !(form.currentState?.validate() ?? false)) return;
    setState(() {
      sending = true;
      problem = null;
    });
    try {
      await widget.onSend(phone.text.trim());
    } catch (e) {
      if (mounted) setState(() => problem = zosReason(context, e));
    }
    if (mounted) setState(() => sending = false);
  }

  @override
  Widget build(BuildContext context) => Form(
    key: form,
    child: ZosNarrow(
      children: [
        ZosSignInHeader(
          dayNight: true,
          title: context.zos('addPhoneTitle').replaceAll('{name}', widget.name),
          subtitle: context.zos('addPhoneNote'),
          language: widget.language,
          onLanguage: widget.onLanguage,
        ),
        if (problem != null) ZosNotice(problem!, error: true),
        ZosField(
          fieldKey: 'customer-phone',
          label: context.zos('phoneNumber'),
          controller: phone,
          phone: true,
          enabled: !sending,
          validator: (v) => zosPhoneOk(v) ? null : context.zos('badPhone'),
          onSubmitted: go,
        ),
        ZosButton(
          key: const ValueKey('zos-phone-save'),
          label: context.zos('save'),
          onPressed: sending ? null : go,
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

/// Map, trip choice, order follow-up and stars.
class _CustomerHome extends StatefulWidget {
  const _CustomerHome({
    required this.ride,
    this.autoLocate = false,
    this.taxiu = false,
    required this.onRideOptions,
    required this.client,
    required this.me,
    required this.language,
    required this.onLanguage,
    required this.onSignOut,
    required this.tileProvider,
    required this.gps,
    required this.interval,
  });

  final CustomerRide ride;
  final bool autoLocate;
  final bool taxiu;
  final VoidCallback? onRideOptions;
  final ZosClient client;
  final Map<String, dynamic> me;
  final ZosLanguage language;
  final ValueChanged<ZosLanguage> onLanguage;
  final VoidCallback onSignOut;
  final TileProvider? tileProvider;
  final Stream<ZosFix> Function() gps;
  final Duration interval;

  @override
  State<_CustomerHome> createState() => _CustomerHomeState();
}

class _CustomerHomeState extends State<_CustomerHome> {
  final map = MapController();
  final fromName = TextEditingController();
  final toName = TextEditingController();
  LatLng? from;
  LatLng? to;
  LatLng? selectedPlaceFocus;
  int selectedPlaceRevision = 0;
  bool pickingFrom = true;
  Map<String, dynamic>? price;
  List<Map<String, dynamic>> routeOptions = [];
  String routePreference = 'fastest';
  String vehicleCategory = 'standard', paymentMethod = 'cash';
  DateTime? scheduledAt;
  bool findingRoute = false;
  String? routeProblem;
  Timer? quoteTimer;
  int quoteRevision = 0;
  ZosOrder? order;
  ZosOrder? toRate;
  final skipped = <int>{};
  int stars = 0;
  final comment = TextEditingController();
  bool busy = false;
  bool locating = false;
  String? problem;
  Timer? timer;
  List<TaxiuPlace> recentPlaces = [];
  bool choosingVehicle = false;
  int expandTrip = 0, collapseTrip = 0;

  /// Taxi (order a car) or bus lines on the map.
  bool get buses => widget.ride == CustomerRide.bus;
  StreamSubscription<ZosFix>? gpsWatch;

  @override
  void initState() {
    super.initState();
    if (widget.taxiu) unawaited(readRecentPlaces());
    unawaited(
      read().then((_) {
        if (mounted &&
            widget.autoLocate &&
            !buses &&
            order == null &&
            from == null) {
          useMyLocation();
        }
      }),
    );
    timer = Timer.periodic(widget.interval, (_) => unawaited(read()));
  }

  @override
  void didUpdateWidget(_CustomerHome old) {
    super.didUpdateWidget(old);
    if (old.ride != widget.ride && !buses) {
      fitRoute(order?.roadRoute ?? selectedRoute);
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    quoteTimer?.cancel();
    gpsWatch?.cancel();
    fromName.dispose();
    toName.dispose();
    comment.dispose();
    super.dispose();
  }

  Future<void> read() async {
    try {
      final data = await widget.client.call('/zos/customer/order');
      if (!mounted || data is! Map) return;
      final oldOrderId = order?.id;
      setState(() {
        order = data['order'] is Map
            ? ZosOrder.fromJson(Map<String, dynamic>.from(data['order']))
            : null;
        if (order != null && findingRoute) {
          quoteRevision++;
          quoteTimer?.cancel();
          findingRoute = false;
          price = null;
          routeOptions = [];
          routeProblem = null;
        }
        final rate = data['to_rate'] is Map
            ? ZosOrder.fromJson(Map<String, dynamic>.from(data['to_rate']))
            : null;
        if (rate?.id != toRate?.id) {
          stars = 0;
          comment.clear();
        }
        toRate = rate;
      });
      if (order?.id != oldOrderId) fitRoute(order?.roadRoute);
    } catch (_) {
      // The page keeps asking; a short drop in the connection is normal.
    }
  }

  Future<void> readRecentPlaces() async {
    try {
      final data = await widget.client.call('/zos/customer/history');
      if (mounted && data is Map) {
        setState(() => recentPlaces = TaxiuPlace.fromHistory(data['orders']));
      }
    } catch (_) {
      // History is optional. GPS and map selection stay available offline.
    }
  }

  Future<void> choosePlace(bool pickup) async {
    if (busy || order != null) return;
    final choice = await showModalBottomSheet<TaxiuPlaceChoice>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => ZosLocale(
        language: widget.language,
        child: Directionality(
          textDirection: widget.language.direction,
          child: TaxiuPlacePicker(
            pickup: pickup,
            recent: recentPlaces,
            mapsBase: widget.client.base,
            mapsClient: widget.client.client,
            mapTileProvider: widget.tileProvider,
            initialPoint: pickup ? from : to,
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    setState(() {
      pickingFrom = pickup;
      choosingVehicle = false;
      problem = null;
    });
    if (choice.locate) {
      useMyLocation();
    } else if (choice.place case final place?) {
      applySelectedPlace(place, pickup);
    } else {
      setState(() {
        if (pickup) {
          from = null;
          fromName.clear();
        } else {
          to = null;
          toName.clear();
        }
        collapseTrip++;
      });
      scheduleQuote();
    }
  }

  void applySelectedPlace(TaxiuPlace place, bool pickup) {
    if (busy || order != null) return;
    setState(() {
      choosingVehicle = false;
      problem = null;
      selectedPlaceFocus = place.point;
      selectedPlaceRevision++;
      if (pickup) {
        from = place.point;
        fromName.text = place.name;
        pickingFrom = false;
      } else {
        to = place.point;
        toName.text = place.name;
      }
      expandTrip++;
    });
    scheduleQuote(immediate: true);
    try {
      map.move(place.point, 15);
    } catch (_) {}
  }

  void tap(LatLng point) {
    if (order != null || busy) return;
    setState(() {
      problem = null;
      if (pickingFrom) {
        from = point;
        if (widget.taxiu || fromName.text.trim().isEmpty) {
          fromName.text = context.zos('pickupPoint');
        }
        pickingFrom = false;
      } else {
        to = point;
        if (widget.taxiu || toName.text.trim().isEmpty) {
          toName.text = context.zos('destinationPoint');
        }
      }
      if (widget.taxiu && from != null && to != null) expandTrip++;
    });
    scheduleQuote();
  }

  void useMyLocation() {
    if (order != null || busy) return;
    setState(() {
      locating = true;
      problem = null;
    });
    gpsWatch?.cancel();
    gpsWatch = widget.gps().listen(
      (fix) {
        gpsWatch?.cancel();
        if (!mounted) return;
        setState(() {
          locating = false;
          pickingFrom = true;
        });
        tap(LatLng(fix.lat, fix.lng));
        fromName.text = context.zos('myLocation');
        map.move(LatLng(fix.lat, fix.lng), 15);
      },
      onError: (Object e) {
        gpsWatch?.cancel();
        if (!mounted) return;
        setState(() {
          locating = false;
          problem = context.zos(
            e is ZosGpsError && e.denied ? 'gpsDenied' : 'gpsNone',
          );
        });
      },
    );
    // No GPS answer at all: say so after a while.
    Future.delayed(const Duration(seconds: 20), () {
      if (mounted && locating) {
        gpsWatch?.cancel();
        setState(() {
          locating = false;
          problem = context.zos('gpsNone');
        });
      }
    });
  }

  ZosRoadRoute? get selectedRoute => ZosRoadRoute.fromJson(price?['route']);

  void scheduleQuote({bool immediate = false}) {
    quoteTimer?.cancel();
    final revision = ++quoteRevision;
    final a = from, b = to;
    setState(() {
      price = null;
      routeOptions = [];
      routeProblem = null;
      findingRoute = a != null && b != null;
    });
    if (a == null || b == null) return;
    quoteTimer = Timer(
      immediate ? Duration.zero : const Duration(milliseconds: 350),
      () => unawaited(quote(revision, a, b)),
    );
  }

  void fitRoute(ZosRoadRoute? route) {
    if (route == null || buses) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || buses) return;
      try {
        map.fitCamera(
          CameraFit.bounds(
            bounds: LatLngBounds.fromPoints(route.points),
            padding: const EdgeInsets.all(48),
            maxZoom: 16,
          ),
        );
      } catch (_) {
        // The map may be detached while switching to bus lines.
      }
    });
  }

  Future<void> quote(int revision, LatLng a, LatLng b) async {
    try {
      final data = await widget.client.call(
        '/zos/customer/quote',
        method: 'POST',
        body: {
          'pickup': {'lat': a.latitude, 'lng': a.longitude},
          'destination': {'lat': b.latitude, 'lng': b.longitude},
          'route_preference': routePreference,
          'mini_app': true,
          'category': vehicleCategory,
        },
      );
      if (!mounted || revision != quoteRevision || order != null) return;
      final rows = data is Map ? data['route_options'] : null;
      final options = <Map<String, dynamic>>[
        for (final row in rows is List ? rows : [data])
          if (row is Map &&
              ZosRoadRoute.fromJson(row['route']) != null &&
              row['km'] is num &&
              row['price'] is num)
            Map<String, dynamic>.from(row),
      ];
      if (options.isEmpty) {
        throw ZosError(context.zos('tripRouteUnavailable'), 502);
      }
      setState(() {
        findingRoute = false;
        routeOptions = options;
        price = options.firstWhere(
          (option) => option['route']['preference'] == routePreference,
          orElse: () => options.first,
        );
        routePreference = selectedRoute!.preference;
      });
      fitRoute(selectedRoute);
    } catch (e) {
      if (mounted && revision == quoteRevision && order == null) {
        setState(() {
          findingRoute = false;
          price = null;
          routeProblem = e is ZosError && e.status == 502
              ? context.zos('tripRouteUnavailable')
              : zosReason(context, e);
        });
      }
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

  void orderTaxi() => act(() async {
    if (from == null || to == null || price == null || findingRoute) return;
    final a = from!, b = to!;
    String place(TextEditingController c, String key) =>
        c.text.trim().isEmpty ? context.zos(key) : c.text.trim();
    final made = await widget.client.call(
      '/zos/customer/orders',
      method: 'POST',
      body: {
        'scheduled_at': scheduledAt?.toUtc().toIso8601String(),
        'payment': paymentMethod,
        'route_preference': routePreference,
        'mini_app': true,
        'category': vehicleCategory,
        'pickup': {
          'name': place(fromName, 'pickupPoint'),
          'lat': a.latitude,
          'lng': a.longitude,
        },
        'destination': {
          'name': place(toName, 'destinationPoint'),
          'lat': b.latitude,
          'lng': b.longitude,
        },
      },
    );
    if (!mounted) return;
    setState(() {
      if (made is Map) {
        order = ZosOrder.fromJson(Map<String, dynamic>.from(made));
      }
      quoteRevision++;
      quoteTimer?.cancel();
      from = null;
      to = null;
      price = null;
      routeOptions = [];
      routeProblem = null;
      pickingFrom = true;
      choosingVehicle = false;
      expandTrip++;
      fromName.clear();
      toName.clear();
    });
  });

  Future<void> cancel(ZosOrder current) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(dialog.zos('cancelTripAsk')),
        actions: [
          TextButton(
            key: const ValueKey('zos-trip-keep'),
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(dialog.zos('keepTrip')),
          ),
          FilledButton(
            key: const ValueKey('zos-trip-cancel-yes'),
            onPressed: () => Navigator.pop(dialog, true),
            style: FilledButton.styleFrom(
              backgroundColor: ZosColors.black,
              foregroundColor: ZosColors.white,
            ),
            child: Text(dialog.zos('cancelTrip')),
          ),
        ],
      ),
    );
    if (yes == true) {
      await act(
        () => widget.client.call(
          '/zos/customer/orders/${current.id}/cancel',
          method: 'POST',
        ),
      );
    }
  }

  void rate(ZosOrder trip) => act(() async {
    await widget.client.call(
      '/zos/customer/orders/${trip.id}/rate',
      method: 'POST',
      body: {
        'stars': stars,
        if (comment.text.trim().isNotEmpty) 'comment': comment.text.trim(),
      },
    );
    if (mounted) {
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: ZosText(context.zos('thanksStars'))));
    }
  });

  @override
  Widget build(BuildContext context) {
    final current = order;
    final markers = <Marker>[
      if (current != null) ...[
        zosPin(
          current.pickup,
          'A',
          pickup: true,
          monochrome: widget.taxiu,
          label: current.pickupName,
        ),
        if (current.destination != null)
          zosPin(
            current.destination!,
            'B',
            pickup: false,
            monochrome: widget.taxiu,
            label: current.destinationName,
          ),
      ] else ...[
        if (from != null)
          zosPin(
            from!,
            'A',
            pickup: true,
            monochrome: widget.taxiu,
            label: context.zos('from'),
          ),
        if (to != null)
          zosPin(
            to!,
            'B',
            pickup: false,
            monochrome: widget.taxiu,
            label: context.zos('toPlace'),
          ),
      ],
    ];
    final route = current != null ? current.roadRoute : selectedRoute;
    final rating =
        toRate != null && current == null && !skipped.contains(toRate!.id)
        ? toRate
        : null;
    return Column(
      children: [
        if (!widget.taxiu)
          _TopBar(
            name: '${widget.me['name'] ?? ''}',
            language: widget.language,
            onLanguage: widget.onLanguage,
            onSignOut: widget.onSignOut,
            trailing: widget.onRideOptions == null
                ? null
                : IconButton(
                    key: const ValueKey('zos-customer-ride-options'),
                    tooltip: context.zos('rideOptions'),
                    onPressed: widget.onRideOptions,
                    icon: const Icon(
                      Icons.apps_rounded,
                      color: ZosColors.white,
                    ),
                  ),
          ),
        if (buses)
          Expanded(
            child: ZosCustomerBusLines(
              client: widget.client,
              tileProvider: widget.tileProvider,
            ),
          ),
        if (!buses)
          Expanded(
            child: ZosTripMapPanel(
              desktopPanel: widget.taxiu,
              initialExtent: widget.taxiu ? .43 : .28,
              expandRequest: expandTrip,
              collapseRequest: collapseTrip,
              title: widget.taxiu
                  ? context.zos(
                      current != null || rating != null
                          ? 'tripDetails'
                          : choosingVehicle
                          ? 'taxiuChooseRide'
                          : 'taxiuWhereTo',
                    )
                  : null,
              map: CustomerVehicleMap(
                focusPoint: selectedPlaceFocus,
                focusRevision: selectedPlaceRevision,
                pickingFrom: pickingFrom,
                onPlace: (MapPlaceSelection place) => applySelectedPlace(
                  TaxiuPlace(place.name, place.point),
                  pickingFrom,
                ),
                client: widget.client,
                controller: map,
                tileProvider: widget.tileProvider,
                onTap: tap,
                markers: markers,
                route: route,
                pins: [
                  if ((current?.pickup ?? from) case final p?)
                    {'label': 'A', 'lat': p.latitude, 'lng': p.longitude},
                  if ((current?.destination ?? to) case final p?)
                    {'label': 'B', 'lat': p.latitude, 'lng': p.longitude},
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (problem != null) ZosNotice(problem!, error: true),
                  if (rating != null)
                    rateCard(rating)
                  else if (current != null)
                    tripCard(current)
                  else
                    widget.taxiu ? taxiuCard() : chooseCard(),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Future<void> taxiuSchedule() async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: scheduledAt ?? now,
      firstDate: now,
      lastDate: now.add(const Duration(days: 30)),
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: scheduledAt == null
          ? TimeOfDay.now()
          : TimeOfDay.fromDateTime(scheduledAt!),
    );
    if (time == null || !mounted) return;
    final selected = DateTime(
      day.year,
      day.month,
      day.day,
      time.hour,
      time.minute,
    );
    if (!selected.isAfter(DateTime.now())) {
      setState(() => problem = context.zos('taxiuFutureTime'));
      return;
    }
    setState(() {
      scheduledAt = selected;
      problem = null;
    });
  }

  Widget taxiuCard() {
    final ready = from != null && to != null && price != null && !findingRoute;
    final fare = price == null
        ? null
        : '${money((price!['price'] as num).round())} ${price!['currency']}';
    return Column(
      key: ValueKey(
        choosingVehicle ? 'taxiu-ride-options' : 'taxiu-route-entry',
      ),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!choosingVehicle) ...[
          TaxiuLocationButton(
            key: const ValueKey('taxiu-pickup'),
            pickup: true,
            value: from == null ? null : fromName.text,
            selected: pickingFrom,
            onPressed: busy ? null : () => choosePlace(true),
          ),
          const SizedBox(height: 8),
          TaxiuLocationButton(
            key: const ValueKey('taxiu-destination'),
            pickup: false,
            value: to == null ? null : toName.text,
            selected: !pickingFrom,
            onPressed: busy ? null : () => choosePlace(false),
          ),
          const SizedBox(height: 10),
          Text(
            context.zos(pickingFrom ? 'tapPickup' : 'tapDestination'),
            key: const ValueKey('zos-customer-step'),
            style: TextStyle(fontSize: 12, color: context.zosMuted),
          ),
          if (from == null)
            TextButton.icon(
              key: const ValueKey('zos-my-location'),
              onPressed: locating || busy ? null : useMyLocation,
              icon: const Icon(Icons.my_location, size: 19),
              label: Text(context.zos(locating ? 'locating' : 'useMyLocation')),
            ),
        ] else ...[
          Material(
            color: context.zosGround,
            borderRadius: BorderRadius.circular(12),
            child: ListTile(
              key: const ValueKey('taxiu-edit-route'),
              leading: const Icon(Icons.route_outlined),
              title: Text(
                fromName.text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13),
              ),
              subtitle: Text(
                toName.text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: context.zosInk,
                ),
              ),
              trailing: const Icon(Icons.edit_outlined, size: 20),
              onTap: busy
                  ? null
                  : () => setState(() => choosingVehicle = false),
            ),
          ),
          const SizedBox(height: 14),
          for (final category in ['standard', 'comfort', 'van'])
            TaxiuVehicleChoice(
              key: ValueKey('taxiu-vehicle-$category'),
              category: category,
              selected: vehicleCategory == category,
              fare: vehicleCategory == category ? fare : null,
              onPressed: busy
                  ? null
                  : () {
                      if (vehicleCategory == category) return;
                      setState(() => vehicleCategory = category);
                      scheduleQuote(immediate: true);
                    },
            ),
        ],
        if (findingRoute) ...[
          const SizedBox(height: 12),
          const LinearProgressIndicator(minHeight: 2),
          const SizedBox(height: 8),
          Text(
            context.zos('findingRoadRoute'),
            key: const ValueKey('zos-customer-route-loading'),
            style: TextStyle(color: context.zosMuted),
          ),
        ],
        if (routeProblem != null) ...[
          const SizedBox(height: 12),
          ZosNotice(routeProblem!, error: true),
          TextButton(
            key: const ValueKey('zos-customer-route-retry'),
            onPressed: busy ? null : () => scheduleQuote(immediate: true),
            child: Text(context.zos('tryAgain')),
          ),
        ],
        if (ready) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final option in routeOptions)
                if (ZosRoadRoute.fromJson(option['route']) case final route?)
                  ChoiceChip(
                    key: ValueKey('zos-trip-route-${route.preference}'),
                    label: Text(
                      context.zos(
                        route.preference == 'shortest'
                            ? 'tripShortest'
                            : 'tripFastest',
                      ),
                    ),
                    selected: routePreference == route.preference,
                    onSelected: busy
                        ? null
                        : (_) {
                            setState(() {
                              price = option;
                              routePreference = route.preference;
                            });
                            fitRoute(route);
                          },
                  ),
            ],
          ),
          if (selectedRoute case final route?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '${(price!['km'] as num).toStringAsFixed(1)} ${context.zos('km')} · ${context.zos('tripMinutes').replaceAll('{minutes}', '${route.minutes}')}',
                key: const ValueKey('zos-customer-route-time'),
                style: TextStyle(color: context.zosMuted),
              ),
            ),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              key: const ValueKey('taxiu-schedule'),
              onPressed: busy ? null : taxiuSchedule,
              icon: const Icon(Icons.schedule, size: 18),
              label: Text(
                scheduledAt == null
                    ? context.zos('scheduleRide')
                    : '${MaterialLocalizations.of(context).formatShortDate(scheduledAt!)} · ${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(scheduledAt!))}',
              ),
            ),
            if (scheduledAt != null)
              IconButton(
                tooltip: context.zos('instantRide'),
                onPressed: busy
                    ? null
                    : () => setState(() => scheduledAt = null),
                icon: const Icon(Icons.close),
              ),
          ],
        ),
        if (choosingVehicle) ...[
          const SizedBox(height: 12),
          SegmentedButton<String>(
            segments: [
              ButtonSegment(
                value: 'cash',
                icon: const Icon(Icons.payments_outlined, size: 18),
                label: Text(context.zos('cash')),
              ),
              ButtonSegment(
                value: 'wallet',
                icon: const Icon(
                  Icons.account_balance_wallet_outlined,
                  size: 18,
                ),
                label: Text(context.zos('walletPayment')),
              ),
            ],
            selected: {paymentMethod},
            onSelectionChanged: busy
                ? null
                : (v) => setState(() => paymentMethod = v.first),
          ),
          const SizedBox(height: 16),
          if (fare != null)
            Row(
              children: [
                Expanded(
                  child: Text(
                    context.zos('taxiuEstimatedFare'),
                    style: TextStyle(color: context.zosMuted),
                  ),
                ),
                Flexible(
                  child: Text(
                    fare,
                    key: const ValueKey('zos-customer-price'),
                    textAlign: TextAlign.end,
                    style: const TextStyle(
                      fontSize: 23,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          const SizedBox(height: 8),
          Text(
            context.zos('tripRoadPriceNote'),
            style: TextStyle(fontSize: 12, color: context.zosMuted),
          ),
        ],
        const SizedBox(height: 16),
        ZosButton(
          key: ValueKey(choosingVehicle ? 'zos-order-taxi' : 'taxiu-find-ride'),
          label: context.zos(
            busy
                ? 'connecting'
                : choosingVehicle
                ? 'taxiuRequest'
                : 'taxiuFindRide',
          ),
          icon: choosingVehicle ? Icons.local_taxi : Icons.arrow_forward,
          onPressed: !ready || busy
              ? null
              : choosingVehicle
              ? orderTaxi
              : () => setState(() {
                  choosingVehicle = true;
                  expandTrip++;
                }),
        ),
      ],
    );
  }

  Widget chooseCard() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        context.zos(
          from == null
              ? 'tapPickup'
              : to == null
              ? 'tapDestination'
              : 'checkTrip',
        ),
        key: const ValueKey('zos-customer-step'),
        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 12),
      _PlaceRow(
        letter: 'A',
        pickup: true,
        label: context.zos('from'),
        controller: fromName,
        chosen: from != null,
        selected: pickingFrom,
        onTap: () => setState(() => pickingFrom = true),
      ),
      const SizedBox(height: 8),
      _PlaceRow(
        letter: 'B',
        pickup: false,
        label: context.zos('toPlace'),
        controller: toName,
        chosen: to != null,
        selected: !pickingFrom,
        onTap: from == null ? null : () => setState(() => pickingFrom = false),
      ),
      const SizedBox(height: 12),
      if (from == null || pickingFrom)
        ZosButton(
          key: const ValueKey('zos-my-location'),
          outlined: true,
          icon: Icons.my_location,
          label: context.zos(locating ? 'locating' : 'useMyLocation'),
          onPressed: locating || busy ? null : useMyLocation,
        ),
      if (findingRoute)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(
            context.zos('findingRoadRoute'),
            key: const ValueKey('zos-customer-route-loading'),
            textAlign: TextAlign.center,
          ),
        ),
      if (routeProblem != null) ...[
        ZosNotice(routeProblem!, error: true),
        TextButton(
          key: const ValueKey('zos-customer-route-retry'),
          onPressed: () => scheduleQuote(immediate: true),
          child: Text(context.zos('tryAgain')),
        ),
      ],
      Wrap(
        spacing: 8,
        children: [
          for (final category in ['standard', 'comfort', 'van'])
            ChoiceChip(
              label: Text(context.zos('ride-$category')),
              selected: vehicleCategory == category,
              onSelected: busy
                  ? null
                  : (_) {
                      setState(() => vehicleCategory = category);
                      scheduleQuote(immediate: true);
                    },
            ),
        ],
      ),
      Wrap(
        spacing: 8,
        children: [
          TextButton.icon(
            icon: const Icon(Icons.schedule),
            label: Text(
              scheduledAt == null
                  ? context.zos('scheduleRide')
                  : '${scheduledAt!.toLocal()}',
            ),
            onPressed: () async {
              final day = await showDatePicker(
                context: context,
                firstDate: DateTime.now(),
                lastDate: DateTime.now().add(const Duration(days: 30)),
              );
              if (day == null || !mounted) return;
              final time = await showTimePicker(
                context: context,
                initialTime: TimeOfDay.now(),
              );
              if (time != null && mounted) {
                setState(
                  () => scheduledAt = DateTime(
                    day.year,
                    day.month,
                    day.day,
                    time.hour,
                    time.minute,
                  ),
                );
              }
            },
          ),
          if (scheduledAt != null)
            IconButton(
              tooltip: context.zos('instantRide'),
              onPressed: () => setState(() => scheduledAt = null),
              icon: const Icon(Icons.close),
            ),
        ],
      ),
      SegmentedButton<String>(
        segments: [
          ButtonSegment(value: 'cash', label: Text(context.zos('cash'))),
          ButtonSegment(
            value: 'wallet',
            label: Text(context.zos('walletPayment')),
          ),
        ],
        selected: {paymentMethod},
        onSelectionChanged: (v) => setState(() => paymentMethod = v.first),
      ),
      if (price != null) ...[
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final option in routeOptions)
              if (ZosRoadRoute.fromJson(option['route']) case final route?)
                ChoiceChip(
                  key: ValueKey('zos-trip-route-${route.preference}'),
                  selected: routePreference == route.preference,
                  label: Text(
                    context.zos(
                      route.preference == 'shortest'
                          ? 'tripShortest'
                          : 'tripFastest',
                    ),
                  ),
                  onSelected: busy
                      ? null
                      : (_) {
                          setState(() {
                            price = option;
                            routePreference = route.preference;
                          });
                          fitRoute(route);
                        },
                ),
          ],
        ),
        if (selectedRoute case final route?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              context
                  .zos('tripMinutes')
                  .replaceAll('{minutes}', '${route.minutes}'),
              key: const ValueKey('zos-customer-route-time'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
        const SizedBox(height: 8),
        Text(
          '${(price!['km'] as num).toStringAsFixed(1)} ${context.zos('km')} · '
          '${money((price!['price'] as num).round())} ${price!['currency']}',
          key: const ValueKey('zos-customer-price'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900),
        ),
        Text(
          context.zos('tripRoadPriceNote'),
          textAlign: TextAlign.center,
          style: TextStyle(color: context.zosMuted),
        ),
        const SizedBox(height: 12),
        ZosButton(
          key: const ValueKey('zos-order-taxi'),
          icon: Icons.local_taxi,
          label: context.zos('orderTaxi'),
          onPressed: busy ? null : orderTaxi,
        ),
      ],
    ],
  );

  Widget tripCard(ZosOrder current) {
    final (title, note) = switch (current.status) {
      'new' || 'sent' => ('lookingForCar', 'lookingNote'),
      'accepted' => ('driverComing', 'driverComingNote'),
      _ => ('onTheRoad', 'onTheRoadNote'),
    };
    return Column(
      key: ValueKey('zos-trip-${current.status}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (current.waiting)
              const Padding(
                padding: EdgeInsetsDirectional.only(end: 12),
                child: SizedBox.square(
                  dimension: 22,
                  child: CircularProgressIndicator(strokeWidth: 3),
                ),
              ),
            Expanded(
              child: Text(
                context.zos(title).replaceAll('{name}', current.driverName),
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(context.zos(note), style: TextStyle(color: context.zosMuted)),
        const SizedBox(height: 12),
        Text(
          '${current.pickupName} → ${current.destinationName}',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        Text(
          '${current.km.toStringAsFixed(1)} ${context.zos('km')} · ${money(current.price)} ${current.currency}',
          style: TextStyle(fontSize: 16),
        ),
        if (current.roadRoute case final route?)
          Text(
            '${context.zos(route.preference == 'shortest' ? 'tripShortest' : 'tripFastest')} · '
            '${context.zos('tripMinutes').replaceAll('{minutes}', '${route.minutes}')}',
            style: TextStyle(color: context.zosMuted),
          ),
        if (current.onTrip && current.driverName.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: context.zosGround,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  current.driverName,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                Text('${current.driverCar} · ${current.driverPlate}'),
                if (current.driverPhone.isNotEmpty)
                  SelectableText(
                    current.driverPhone,
                    textDirection: TextDirection.ltr,
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
              ],
            ),
          ),
        ],
        if (current.miniApp.isNotEmpty)
          TaxiTools(client: widget.client, order: current),
        if (current.status != 'picked_up') ...[
          const SizedBox(height: 14),
          ZosButton(
            key: const ValueKey('zos-trip-cancel'),
            outlined: true,
            label: context.zos('cancelTrip'),
            onPressed: busy ? null : () => cancel(current),
          ),
        ],
      ],
    );
  }

  Widget rateCard(ZosOrder trip) => Column(
    key: const ValueKey('zos-rate'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        context.zos('rateTitle').replaceAll('{name}', trip.driverName),
        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
      ),
      Text(
        '${trip.pickupName} → ${trip.destinationName}',
        style: TextStyle(color: context.zosMuted),
      ),
      const SizedBox(height: 8),
      Center(
        child: ZosStarPicker(
          value: stars,
          onPick: (value) => setState(() => stars = value),
        ),
      ),
      if (stars > 0)
        Text(
          context.zos('starWord_$stars'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
      const SizedBox(height: 12),
      TextField(
        key: const ValueKey('zos-rate-comment'),
        controller: comment,
        maxLength: 300,
        maxLines: 2,
        decoration: InputDecoration(
          labelText: context.zos('rateComment'),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      const SizedBox(height: 8),
      ZosButton(
        key: const ValueKey('zos-rate-send'),
        label: context.zos('sendStars'),
        onPressed: busy || stars == 0 ? null : () => rate(trip),
      ),
      TextButton(
        key: const ValueKey('zos-rate-later'),
        onPressed: () => setState(() => skipped.add(trip.id)),
        child: Text(context.zos('notNow')),
      ),
    ],
  );
}

class _PlaceRow extends StatelessWidget {
  const _PlaceRow({
    required this.letter,
    required this.pickup,
    required this.label,
    required this.controller,
    required this.chosen,
    required this.selected,
    required this.onTap,
  });

  final String letter;
  final bool pickup;
  final String label;
  final TextEditingController controller;
  final bool chosen;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(12),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: selected ? context.zosInk : context.zosLine,
          width: 2,
        ),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: pickup ? ZosColors.black : ZosColors.yellow,
            child: Text(
              letter,
              style: TextStyle(
                color: pickup ? ZosColors.yellow : ZosColors.black,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: chosen
                ? TextField(
                    key: ValueKey('zos-place-$letter'),
                    controller: controller,
                    maxLength: 120,
                    decoration: InputDecoration(
                      labelText: label,
                      counterText: '',
                      border: InputBorder.none,
                    ),
                  )
                : Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      '$label: ${context.zos(pickup ? 'tapPickupShort' : 'tapDestinationShort')}',
                      style: TextStyle(color: context.zosMuted, fontSize: 16),
                    ),
                  ),
          ),
        ],
      ),
    ),
  );
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.name,
    required this.language,
    required this.onLanguage,
    required this.onSignOut,
    this.trailing,
  });

  final String name;
  final ZosLanguage language;
  final ValueChanged<ZosLanguage> onLanguage;
  final VoidCallback onSignOut;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Container(
    color: ZosColors.black,
    padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
    child: Row(
      children: [
        const ZosLogo(size: 36),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: ZosColors.white,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const ZosAppearanceToggle(onDarkBar: true),
        ?trailing,
        PopupMenuButton<Object>(
          key: const ValueKey('zos-phone-menu'),
          tooltip: context.zos('myAccount'),
          icon: const Icon(Icons.more_vert, color: ZosColors.white),
          onSelected: (value) =>
              value is ZosLanguage ? onLanguage(value) : onSignOut(),
          itemBuilder: (_) => [
            if (ZosLanguageControls.isVisible(context)) ...[
              for (final item in ZosLanguage.values)
                CheckedPopupMenuItem<Object>(
                  value: item,
                  checked: item == language,
                  child: Text(item.label),
                ),
              const PopupMenuDivider(),
            ],
            PopupMenuItem<Object>(
              key: const ValueKey('zos-phone-sign-out'),
              value: 'out',
              child: Text(context.zos('signOut')),
            ),
          ],
        ),
      ],
    ),
  );
}

/// The black top bar of the phone pages, shared with the driver page.
Widget zosPhoneBar({
  required String name,
  required ZosLanguage language,
  required ValueChanged<ZosLanguage> onLanguage,
  required VoidCallback onSignOut,
  Widget? trailing,
}) => _TopBar(
  name: name,
  language: language,
  onLanguage: onLanguage,
  onSignOut: onSignOut,
  trailing: trailing,
);
