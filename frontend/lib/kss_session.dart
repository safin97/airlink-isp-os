import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:zos/zos.dart';
import 'api.dart';
import 'app_language.dart';
import 'kss_design.dart';
import 'kss_flights.dart';

class KssSession extends ChangeNotifier {
  KssSession({ZosClient? client})
    : client = client ?? ZosClient(storageKey: 'zos.customer', base: Api.base) {
    this.client.onSignedOut = () {
      user = null;
      notifyListeners();
    };
    appLanguage.addListener(saveDisplayPreferences);
    zosAppearance.addListener(saveDisplayPreferences);
    refresh();
    timer = Timer.periodic(const Duration(seconds: 60), (_) => refresh());
  }
  final ZosClient client;
  Map<String, dynamic>? user;
  Map<String, dynamic> get preferences => kssMap(user?['preferences']);
  Set<String> get favorites => {
    for (final id in (preferences['favorites'] as List? ?? [])) '$id',
  };
  List<String> get recent => [
    for (final id in (user?['recent'] as List? ?? [])) '$id',
  ];
  Timer? timer, displayTimer;
  void saveDisplayPreferences() {
    displayTimer?.cancel();
    if (user == null) return;
    displayTimer = Timer(const Duration(milliseconds: 600), () async {
      if (disposed || user == null) return;
      try {
        await updatePreferences({
          'language': appLanguage.value.code,
          'appearance': zosAppearance.mode,
        });
      } catch (_) {
        /* Device preference remains saved offline. */
      }
    });
  }

  bool disposed = false, loading = false;
  int tab = 0;
  void show(int next) {
    tab = next;
    notifyListeners();
    if (next == 4) refresh();
  }

  Future<void> refresh() async {
    if (loading || disposed) return;
    client.token = client.store.read(client.storageKey);
    if (!client.signedIn) {
      if (user != null) {
        user = null;
        notifyListeners();
      }
      return;
    }
    loading = true;
    try {
      user = kssMap(await client.call('/zos/kss/superapp/me'));
      if (!disposed) notifyListeners();
    } catch (_) {
      /* Keep cached profile on a transient network failure. */
    } finally {
      loading = false;
    }
  }

  Future<bool> signIn(BuildContext context) async {
    client.token = client.store.read(client.storageKey);
    if (client.signedIn) {
      await refresh();
      if (user != null) return true;
    }
    if (!context.mounted) return false;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          24,
          24,
          24,
          24 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 500),
          child: KssSignIn(
            title: 'Sign in',
            client: client,
            onDone: () => Navigator.pop(context, true),
          ),
        ),
      ),
    );
    if (ok == true) await refresh();
    return ok == true;
  }

  Future<void> updatePreferences(Map<String, dynamic> changes) async {
    final body = {
      'favorites': <String>[],
      'shortcuts': <String>[],
      'language': appLanguage.value.code,
      'appearance': zosAppearance.mode,
      'hide_balance': false,
      ...preferences,
      ...changes,
      'version': user?['version'] ?? 0,
    };
    user = kssMap(
      await client.call(
        '/zos/kss/superapp/preferences',
        method: 'PUT',
        body: body,
      ),
    );
    if (!disposed) notifyListeners();
  }

  Future<void> favorite(BuildContext context, String id) async {
    if (!await signIn(context)) return;
    final next = favorites;
    if (!next.add(id)) next.remove(id);
    try {
      await updatePreferences({'favorites': next.toList()});
    } catch (e) {
      if (context.mounted) kssError(context, e);
      await refresh();
    }
  }

  Future<void> visit(String id) async {
    if (!client.signedIn) return;
    try {
      await client.call('/zos/kss/superapp/visits/$id', method: 'POST');
      await refresh();
    } catch (_) {}
  }

  Future<void> logout() async {
    await client.call('/zos/customer/logout', method: 'POST');
    client.forget();
    user = null;
    notifyListeners();
  }

  @override
  void dispose() {
    disposed = true;
    timer?.cancel();
    displayTimer?.cancel();
    appLanguage.removeListener(saveDisplayPreferences);
    zosAppearance.removeListener(saveDisplayPreferences);
    client.onSignedOut = null;
    super.dispose();
  }
}

String kssRequestKey() => List.generate(
  24,
  (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
).join();
void kssError(BuildContext context, Object error) =>
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(tr(error.toString())),
        duration: const Duration(seconds: 5),
      ),
    );
Future<bool> kssConfirm(
  BuildContext context,
  String title,
  String message, {
  String action = 'Confirm',
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr(title)),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr(action)),
          ),
        ],
      ),
    ) ==
    true;

/// Direct links and cached pages use the same customer authorization gate.
class KssAccessGate extends StatelessWidget {
  const KssAccessGate({
    super.key,
    required this.session,
    required this.builder,
  });
  final KssSession session;
  final WidgetBuilder builder;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) => session.client.signedIn && session.user != null
        ? Builder(builder: builder)
        : Center(
            child: KssCard(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.lock_outline, size: 40, color: kssBlue),
                  const SizedBox(height: 16),
                  Text(tr('Sign in to continue')),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () => session.signIn(context),
                    child: Text(tr('Sign in')),
                  ),
                ],
              ),
            ),
          ),
  );
}
