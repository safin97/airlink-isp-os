import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import 'client.dart';
import 'manager_phone.dart';
import 'bus_app.dart';
import 'frame.dart';
import 'live_feed.dart';
import 'models.dart';
import 'strings.dart';
import 'theme.dart';
import 'zos_app.dart';

/// The ZOS office at /KSS: its own sign-in, then the ZOS section.
class ZosOffice extends StatefulWidget {
  const ZosOffice({
    super.key,
    required this.client,
    this.language = ZosLanguage.english,
    this.onLanguageChanged,
    this.tileProvider,
    this.advertisementsBuilder,
    this.appsBuilder,
    this.adminOnly = false,
    this.managementOnly = false,
  });

  final ZosClient client;

  /// The admin panel at /admin: only the KSS owner gets in.
  final bool adminOnly;

  /// KSS-wide management, outside the Transport app. Reuses office sign-in.
  final bool managementOnly;
  final WidgetBuilder? advertisementsBuilder;
  final WidgetBuilder? appsBuilder;
  final ZosLanguage language;
  final ValueChanged<ZosLanguage>? onLanguageChanged;
  final TileProvider? tileProvider;

  @override
  State<ZosOffice> createState() => _ZosOfficeState();
}

enum _Stage {
  loading,
  offline,
  setup,
  signIn,
  phoneActivation,
  newPassword,
  ready,
}

class _ZosOfficeState extends State<ZosOffice> {
  late ZosLanguage language = widget.language;
  _Stage stage = _Stage.loading;
  ZosStaffAccount? account;
  late final feed = PollingLiveFeed((path) => widget.client.call(path));

  @override
  void initState() {
    super.initState();
    widget.client.onSignedOut = () {
      if (mounted) setState(() => _signedOut());
    };
    unawaited(start());
  }

  @override
  void didUpdateWidget(ZosOffice old) {
    super.didUpdateWidget(old);
    if (old.language != widget.language) language = widget.language;
  }

  void _signedOut() {
    account = null;
    stage = _Stage.signIn;
  }

  void pickLanguage(ZosLanguage value) {
    setState(() => language = value);
    widget.onLanguageChanged?.call(value);
  }

  Future<void> start() async {
    setState(() => stage = _Stage.loading);
    try {
      if (widget.client.signedIn) {
        try {
          final me = await widget.client.call('/zos/me');
          if (!widget.adminOnly || (me is Map && me['role'] == 'owner')) {
            return signedIn(me);
          }
          await leave();
        } on ZosError catch (e) {
          if (e.status != 401) rethrow;
        }
      }
      final setup = await widget.client.call('/zos/setup');
      if (!mounted) return;
      setState(
        () => stage = setup is Map && setup['needs_owner'] == true
            ? _Stage.setup
            : _Stage.signIn,
      );
    } catch (_) {
      if (mounted) setState(() => stage = _Stage.offline);
    }
  }

  void signedIn(Object? data) {
    final next = ZosStaffAccount.fromJson(data);
    if (!mounted || next == null) return;
    setState(() {
      account = next;
      stage = next.needsPhoneVerification
          ? _Stage.phoneActivation
          : next.mustChangePassword
          ? _Stage.newPassword
          : _Stage.ready;
    });
  }

  Future<void> signIn(String path, Map<String, Object?> body) async {
    final data = await widget.client.call(path, method: 'POST', body: body);
    widget.client.keep('${data['token']}');
    if (widget.adminOnly && data['staff']?['role'] != 'owner') {
      await leave();
      throw ZosError('Only the KSS owner can open the admin panel', 403);
    }
    signedIn(data['staff']);
  }

  /// Ends a session that may not use this page, without changing the screen.
  Future<void> leave() async {
    try {
      await widget.client.call('/zos/logout', method: 'POST');
    } catch (_) {
      // The token is forgotten below either way.
    }
    widget.client.forget();
  }

  Future<void> signOut() async {
    try {
      await widget.client.call('/zos/logout', method: 'POST');
    } catch (_) {
      // Signed out on this screen even if the server is away.
    }
    widget.client.forget();
    if (mounted) setState(_signedOut);
  }

  @override
  Widget build(BuildContext context) {
    if (stage == _Stage.ready && account != null) {
      if (account!.busDriver && !widget.managementOnly) {
        return ZosBusApp(
          key: ValueKey('zos-bus-account-${account!.id}'),
          client: widget.client,
          language: language,
          onLanguageChanged: pickLanguage,
          onSignOut: signOut,
          tileProvider: widget.tileProvider,
        );
      }
      return ZosApp(
        key: const ValueKey('zos-office'),
        advertisementsBuilder: widget.advertisementsBuilder,
        appsBuilder: widget.appsBuilder,
        admin: widget.adminOnly,
        managementOnly: widget.managementOnly,
        feed: feed,
        call: widget.client.call,
        client: widget.client,
        account: account,
        language: language,
        onLanguageChanged: pickLanguage,
        onSignOut: signOut,
        onAccountChanged: signedIn,
        tileProvider: widget.tileProvider,
      );
    }
    return ZosFrame(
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
                    title: context.zos('officeTitle'),
                    language: language,
                    onLanguage: pickLanguage,
                  ),
                  ZosNotice(context.zos('serverDown'), error: true),
                  ZosButton(
                    key: const ValueKey('zos-office-retry'),
                    label: context.zos('tryAgain'),
                    onPressed: start,
                  ),
                ],
              ),
              _Stage.setup => _SetupForm(
                language: language,
                onLanguage: pickLanguage,
                onSend: (body) => signIn('/zos/setup', body),
              ),
              _Stage.newPassword => _NewPasswordForm(
                language: language,
                onLanguage: pickLanguage,
                name: account?.name ?? '',
                onSend: (current, password) async => signedIn(
                  await widget.client.call(
                    '/zos/password',
                    method: 'POST',
                    body: {'current': current, 'password': password},
                  ),
                ),
                onSignOut: signOut,
              ),
              _Stage.phoneActivation => ZosNarrow(
                children: [
                  ZosSignInHeader(
                    title: context.zos('officeTitle'),
                    language: language,
                    onLanguage: pickLanguage,
                  ),
                  ManagerPhoneActivation(
                    key: ValueKey('manager-activation-${account?.id}'),
                    client: widget.client,
                    language: language,
                    onDone: signedIn,
                    onSignOut: signOut,
                  ),
                ],
              ),
              _ => _SignInForm(
                admin: widget.adminOnly,
                language: language,
                onLanguage: pickLanguage,
                onSend: (username, password) => signIn('/zos/login', {
                  'username': username,
                  'password': password,
                }),
              ),
            },
          ),
        ),
      ),
    );
  }
}

/// Runs a sign-in form's request and shows its refusal.
mixin _Sending<T extends StatefulWidget> on State<T> {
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

class _SignInForm extends StatefulWidget {
  const _SignInForm({
    required this.language,
    required this.onLanguage,
    required this.onSend,
    this.admin = false,
  });

  final bool admin;

  final ZosLanguage language;
  final ValueChanged<ZosLanguage> onLanguage;
  final Future<void> Function(String username, String password) onSend;

  @override
  State<_SignInForm> createState() => _SignInFormState();
}

class _SignInFormState extends State<_SignInForm> with _Sending {
  final username = TextEditingController();
  final password = TextEditingController();

  void go() => send(() => widget.onSend(username.text.trim(), password.text));

  @override
  Widget build(BuildContext context) => Form(
    key: formKey,
    child: AutofillGroup(
      child: ZosNarrow(
        children: [
          ZosSignInHeader(
            title: context.zos(widget.admin ? 'adminTitle' : 'officeTitle'),
            subtitle: context.zos(
              widget.admin ? 'adminSubtitle' : 'officeSubtitle',
            ),
            language: widget.language,
            onLanguage: widget.onLanguage,
          ),
          if (problem != null) ZosNotice(problem!, error: true),
          ZosField(
            fieldKey: 'username',
            label: context.zos('username'),
            controller: username,
            enabled: !sending,
            autofill: const [AutofillHints.username],
          ),
          ZosField(
            fieldKey: 'password',
            label: context.zos('password'),
            controller: password,
            secret: true,
            enabled: !sending,
            autofill: const [AutofillHints.password],
            onSubmitted: go,
          ),
          const SizedBox(height: 8),
          ZosButton(
            key: const ValueKey('zos-sign-in'),
            label: context.zos(sending ? 'signingIn' : 'signIn'),
            onPressed: sending ? null : go,
          ),
          const SizedBox(height: 16),
          Text(
            context.zos('askOwner'),
            style: TextStyle(color: context.zosMuted),
          ),
        ],
      ),
    ),
  );
}

class _SetupForm extends StatefulWidget {
  const _SetupForm({
    required this.language,
    required this.onLanguage,
    required this.onSend,
  });

  final ZosLanguage language;
  final ValueChanged<ZosLanguage> onLanguage;
  final Future<void> Function(Map<String, Object?> body) onSend;

  @override
  State<_SetupForm> createState() => _SetupFormState();
}

class _SetupFormState extends State<_SetupForm> with _Sending {
  final airlinkUser = TextEditingController();
  final airlinkPassword = TextEditingController();
  final name = TextEditingController();
  final username = TextEditingController();
  final password = TextEditingController();

  void go() => send(
    () => widget.onSend({
      'airlink_username': airlinkUser.text.trim(),
      'airlink_password': airlinkPassword.text,
      'name': name.text.trim(),
      'username': username.text.trim(),
      'password': password.text,
    }),
  );

  @override
  Widget build(BuildContext context) => Form(
    key: formKey,
    child: ZosNarrow(
      children: [
        ZosSignInHeader(
          title: context.zos('setupTitle'),
          subtitle: context.zos('setupSubtitle'),
          language: widget.language,
          onLanguage: widget.onLanguage,
        ),
        if (problem != null) ZosNotice(problem!, error: true),
        _Part(context.zos('setupAirLink')),
        ZosField(
          fieldKey: 'airlink-username',
          label: context.zos('airlinkUsername'),
          controller: airlinkUser,
          enabled: !sending,
        ),
        ZosField(
          fieldKey: 'airlink-password',
          label: context.zos('airlinkPassword'),
          controller: airlinkPassword,
          secret: true,
          enabled: !sending,
        ),
        _Part(context.zos('setupZos')),
        ZosField(
          fieldKey: 'name',
          label: context.zos('yourName'),
          controller: name,
          enabled: !sending,
        ),
        ZosField(
          fieldKey: 'username',
          label: context.zos('username'),
          hint: context.zos('usernameHint'),
          controller: username,
          enabled: !sending,
          validator: usernameProblem(context),
        ),
        ZosField(
          fieldKey: 'password',
          label: context.zos('newPassword'),
          hint: context.zos('passwordHint'),
          controller: password,
          secret: true,
          enabled: !sending,
          validator: passwordProblem(context),
        ),
        const SizedBox(height: 8),
        ZosButton(
          key: const ValueKey('zos-setup'),
          label: context.zos('setupButton'),
          onPressed: sending ? null : go,
        ),
      ],
    ),
  );
}

class _NewPasswordForm extends StatefulWidget {
  const _NewPasswordForm({
    required this.language,
    required this.onLanguage,
    required this.name,
    required this.onSend,
    required this.onSignOut,
  });

  final ZosLanguage language;
  final ValueChanged<ZosLanguage> onLanguage;
  final String name;
  final Future<void> Function(String current, String password) onSend;
  final VoidCallback onSignOut;

  @override
  State<_NewPasswordForm> createState() => _NewPasswordFormState();
}

class _NewPasswordFormState extends State<_NewPasswordForm> with _Sending {
  final current = TextEditingController();
  final password = TextEditingController();
  final again = TextEditingController();

  void go() => send(() => widget.onSend(current.text, password.text));

  @override
  Widget build(BuildContext context) => Form(
    key: formKey,
    child: ZosNarrow(
      children: [
        ZosSignInHeader(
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
          current: current,
          password: password,
          again: again,
          enabled: !sending,
        ),
        const SizedBox(height: 8),
        ZosButton(
          key: const ValueKey('zos-new-password'),
          label: context.zos('savePassword'),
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

/// Current, new and again: the same three fields wherever a password changes.
List<Widget> zosNewPasswordFields(
  BuildContext context, {
  TextEditingController? current,
  required TextEditingController password,
  required TextEditingController again,
  bool enabled = true,
}) => [
  if (current != null)
    ZosField(
      fieldKey: 'current-password',
      label: context.zos('currentPassword'),
      controller: current,
      secret: true,
      enabled: enabled,
    ),
  ZosField(
    fieldKey: 'new-password',
    label: context.zos('newPassword'),
    hint: context.zos('passwordHint'),
    controller: password,
    secret: true,
    enabled: enabled,
    validator: passwordProblem(context),
  ),
  ZosField(
    fieldKey: 'again-password',
    label: context.zos('passwordAgain'),
    controller: again,
    secret: true,
    enabled: enabled,
    validator: (value) =>
        value == password.text ? null : context.zos('passwordsDiffer'),
  ),
];

String? Function(String) passwordProblem(BuildContext context) =>
    (value) => value.length < 8 ? context.zos('shortPassword') : null;

String? Function(String) usernameProblem(BuildContext context) =>
    (value) => RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9._-]{2,31}$').hasMatch(value)
    ? null
    : context.zos('usernameHint');

class _Part extends StatelessWidget {
  const _Part(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 12),
    child: Text(
      text,
      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
    ),
  );
}
