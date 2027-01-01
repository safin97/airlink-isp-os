import 'dart:async';
import 'dart:convert';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/link.dart';
import 'api.dart';
import 'payment_amount.dart';
import 'app_language.dart';
import 'branding.dart';
import 'client_dashboard.dart';
import 'client_plan_card.dart';
import 'fib_payment_panel.dart';
import 'client_support.dart';
import 'kss_qr_view.dart';
import 'airlink_promotions.dart' show AirLinkPackageList;

/// Lets a host show the signed-in dashboard's tabs in its own navigation bar.
/// The portal reports whether a customer is signed in and which tab is open;
/// the host calls [select] to switch tabs.
class ClientTabs extends ChangeNotifier {
  bool signedIn = false;
  int tab = 0;
  ValueChanged<int>? _select;
  bool _disposed = false;

  void select(int index) => _select?.call(index);

  // Reported while the portal builds or disposes: listeners hear it afterwards.
  void _report(bool signedIn, int tab) {
    if (this.signedIn == signedIn && this.tab == tab) return;
    this.signedIn = signedIn;
    this.tab = tab;
    scheduleMicrotask(() {
      if (!_disposed) notifyListeners();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class ClientPortal extends StatefulWidget {
  final Api? api;
  final bool embedded;
  final bool allowPin;
  final bool kssLinked;
  final ClientTabs? tabs;
  const ClientPortal({
    super.key,
    this.api,
    this.embedded = false,
    this.allowPin = false,
    this.kssLinked = false,
    this.tabs,
  });
  @override
  State<ClientPortal> createState() => _ClientPortalState();
}

class _ClientPortalState extends State<ClientPortal> with LanguageRebuild {
  late final Api api = widget.api ?? Api();
  final username = TextEditingController(),
      password = TextEditingController(),
      captcha = TextEditingController(),
      pin = TextEditingController();
  Map<String, dynamic>? account, options, card, order, selectedPackage;
  Map<String, dynamic>? connectionInfo;

  /// The antenna's Wi-Fi and Ethernet reading, shown in KSS only.
  Map<String, dynamic>? antenna;
  bool antennaLoading = false;
  DateTime? antennaAt;
  Timer? antennaRetry;
  String? error, message, autoLoginNotice, loginStage;
  bool busy = true, polling = false, fib = false, signedOut = false;

  /// The AirLink Company app recharges only with FIB Bank: no PIN entry.
  bool get fibOnly => widget.kssLinked || (widget.embedded && !widget.allowPin);
  bool phoneLogin = true;
  Timer? timer;
  int selectedTab = 0;
  bool viewingCards = false;
  bool checkingPin = false;
  List<Map<String, dynamic>> catalog = [];
  String? catalogSyncedAt;
  final rechargeSectionKey = GlobalKey();
  final dashboardKey = GlobalKey<ClientDashboardState>();

  // Brand customer-facing errors without changing API data or staff screens.
  String clientErrorMessage(Object error) => tr(
    error.toString().replaceAll(
      RegExp(r'\bSAS4\b', caseSensitive: false),
      'AirLink',
    ),
  );

  Future<void> scanPin() async {
    final value = await Navigator.of(
      context,
    ).push<String>(MaterialPageRoute(builder: (_) => const _RechargeScanner()));
    if (value != null && mounted) {
      setState(() {
        pin.text = value;
        fib = false;
      });
    }
  }

  Future<dynamic> request(String path, {String method = 'GET', Object? body}) =>
      api.request('/client$path', method: method, body: body, retry: false);

  @override
  void initState() {
    super.initState();
    restore();
  }

  @override
  void dispose() {
    widget.tabs
      ?.._select = null
      .._report(false, 0);
    timer?.cancel();
    antennaRetry?.cancel();
    if (widget.api == null) api.client.close();
    for (final controller in [username, password, captcha, pin]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> showPublicPackages() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => FractionallySizedBox(
        heightFactor: .9,
        child: _PublicPackages(api: api),
      ),
    );
  }

  Future<void> loginOptions() async {
    final result = await request('/login-options');
    if (mounted) {
      setState(() {
        options = Map<String, dynamic>.from(result);
        prefillPhonePassword();
      });
    }
  }

  bool get fixedPhonePassword =>
      phoneLogin &&
      options?['shared_phone_password'] == true &&
      options?['prefill_phone_password'] == true;

  void prefillPhonePassword() {
    if (fixedPhonePassword && password.text.isEmpty) password.text = '123';
  }

  String automaticLoginExplanation(Map<String, dynamic> result) {
    final explanation = switch (result['reason']) {
      'outside_subscriber_ranges' =>
        'Your connection IP is outside the automatic-login ranges. Ask your provider to check the subscriber ranges and routing.',
      'local_connection' =>
        'Automatic login needs a customer ISP connection. It is unavailable from this local address.',
      'auto_login_disabled' =>
        'Automatic login is not configured. Sign in with your PPPoE username and password.',
      'stale_session' =>
        'Your AirLink connection record is more than two minutes old. Ask your provider to check RADIUS accounting updates.',
      'ambiguous_session' =>
        'This IP matches more than one AirLink session. Sign in with your username and password.',
      'accounting_clock_mismatch' =>
        'The AirLink accounting time does not match the server clock. Ask your provider to check the server times.',
      'accounting_unavailable' || 'verification_unavailable' =>
        'Automatic login could not be verified. You can still try signing in with your username and password.',
      'account_unavailable' =>
        'Your account could not be verified for automatic login. Contact your provider or sign in manually.',
      'session_not_found' =>
        'No matching online AirLink session was found for your connection. Sign in manually, or ask your provider to check the subscriber IP and accounting.',
      _ =>
        'Automatic login is unavailable for this connection. Sign in with your PPPoE username and password.',
    };
    final ip = result['source_ip'];
    return '${tr(explanation)}${connectionInfo == null && ip is String && ip.isNotEmpty ? '\n${tr('Connection IP seen by AirLink')}: $ip' : ''}';
  }

  Future<void> restore() async {
    setState(() {
      busy = true;
      error = null;
      autoLoginNotice = null;
      connectionInfo = null;
      loginStage = 'Restoring your session…';
    });
    try {
      try {
        await loadAccount();
      } on ApiException catch (e) {
        if (e.status != 401) rethrow;
        Map<String, dynamic> result = {'authenticated': false};
        if (!signedOut && !widget.embedded) {
          if (mounted) {
            setState(() => loginStage = 'Checking your connection IP…');
          }
          try {
            final info = Map<String, dynamic>.from(
              await request('/connection-check'),
            );
            if (mounted) setState(() => connectionInfo = info);
          } catch (_) {
            // Older servers or a failed diagnostic must not block sign-in.
          }
          if (mounted) {
            setState(() => loginStage = 'Identifying your AirLink account…');
          }
          try {
            result = Map<String, dynamic>.from(
              await request('/auto-login', method: 'POST'),
            );
          } catch (_) {
            result = {
              'authenticated': false,
              'reason': 'verification_unavailable',
            };
          }
        }
        if (result['authenticated'] == true) {
          await loadAccount();
        } else {
          if (mounted && !signedOut && !widget.embedded) {
            setState(() => autoLoginNotice = automaticLoginExplanation(result));
          }
          await loginOptions();
        }
      }
    } catch (e) {
      if (mounted) setState(() => error = clientErrorMessage(e));
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          loginStage = null;
        });
      }
    }
  }

  Future<void> loadAccount() async {
    final result = await request('/account');
    if (!mounted) return;
    if (widget.kssLinked) unawaited(loadAntenna());
    setState(() {
      account = Map<String, dynamic>.from(result);
      final history = result['payments'] as List? ?? [];
      final pending = history
          .where(
            (row) => [
              'creating',
              'pending',
              'activating',
              'paid_review',
              'creation_unknown',
              'review_required',
            ].contains(row['status']),
          )
          .firstOrNull;
      if (pending != null) {
        order = Map<String, dynamic>.from(pending);
        fib = true;
      } else if (order != null) {
        final latest = history
            .where((row) => row['id'] == order!['id'])
            .firstOrNull;
        if (latest != null) order = Map<String, dynamic>.from(latest);
      }
    });
    watchPayment();
  }

  Future<void> signIn() async {
    if (busy ||
        options == null ||
        username.text.trim().isEmpty ||
        password.text.isEmpty) {
      return;
    }
    if (!mounted) return;
    setState(() {
      busy = true;
      error = null;
      message = null;
    });
    try {
      await request(
        '/login',
        method: 'POST',
        body: {
          (phoneLogin ? 'phone' : 'username'): username.text.trim(),
          'password': password.text,
          'challenge_id': options!['challenge_id'],
          'captcha_text': captcha.text.trim(),
        },
      );
      password.clear();
      captcha.clear();
      await loadAccount();
    } catch (e) {
      password.clear();
      captcha.clear();
      if (mounted) setState(() => error = clientErrorMessage(e));
      try {
        await loginOptions();
      } catch (_) {
        if (mounted) setState(() => options = null);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> signOut() async {
    if (busy) return;
    if (!mounted) return;
    setState(() => busy = true);
    try {
      await request('/logout', method: 'POST');
      timer?.cancel();
      if (!mounted) return;
      setState(() {
        account = null;
        order = null;
        card = null;
        fib = false;
        signedOut = true;
        selectedTab = 0;
        viewingCards = false;
        selectedPackage = null;
        autoLoginNotice = null;
        connectionInfo = null;
        antenna = null;
        antennaAt = null;
        antennaRetry?.cancel();
        catalog = [];
        catalogSyncedAt = null;
        error = null;
        message = null;
      });
      pin.clear();
      await loginOptions();
    } catch (e) {
      if (mounted) setState(() => error = clientErrorMessage(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> loadCatalog() async {
    setState(() {
      busy = true;
      error = null;
      catalog = [];
      catalogSyncedAt = null;
    });
    try {
      await loadAccount();
      final data = await request('/cards');
      if (mounted) {
        setState(() {
          catalog = (data['items'] as List)
              .map((row) => Map<String, dynamic>.from(row))
              .toList();
          catalogSyncedAt = data['synced_at'];
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = clientErrorMessage(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> loadQuote() async {
    setState(() {
      busy = true;
      checkingPin = true;
      error = null;
      message = null;
      card = null;
    });
    try {
      await loadAccount();
      final data = await request(
        selectedPackage == null
            ? '/fib-quote'
            : '/fib-quote?package_profile_id=${selectedPackage!['profile_id']}',
      );
      if (mounted) {
        setState(
          () => card = (data['items'] as List).isEmpty
              ? null
              : Map<String, dynamic>.from(data['items'][0]),
        );
      }
    } catch (e) {
      if (mounted) setState(() => error = clientErrorMessage(e));
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          checkingPin = false;
        });
      }
    }
  }

  Future<void> submit() async {
    if (busy ||
        account == null ||
        account!['can_recharge'] != true ||
        (fibOnly && !fib) ||
        order != null) {
      return;
    }
    if ((!fib && pin.text.trim().isEmpty) || (fib && card == null)) return;
    setState(() {
      busy = true;
      error = null;
      message = null;
    });
    try {
      final snapshot = {
        'transaction_id': account!['transaction_id'],
        'expected_profile_id': account!['profile_id'],
        'expected_expiration': account!['expiration'],
      };
      if (fib) {
        final result = await request(
          '/payments',
          method: 'POST',
          body: {
            ...snapshot,
            if (selectedPackage != null)
              'package_profile_id': selectedPackage!['profile_id'],
            'expected_amount': card!['price_iqd'],
            if (card!['card_source'] == 'saved_pin') ...{
              'card_source': 'saved_pin',
              'card_id': card!['id'],
            } else ...{
              'radius_card_id': int.parse(card!['id']),
              'radius_series': card!['series'],
            },
          },
        );
        if (mounted) setState(() => order = Map<String, dynamic>.from(result));
        watchPayment();
      } else {
        await request(
          '/recharge',
          method: 'POST',
          body: {...snapshot, 'pin': pin.text.trim()},
        );
        pin.clear();
        if (mounted) {
          setState(() => message = 'Your account was recharged successfully.');
        }
        await loadAccount();
      }
    } catch (e) {
      if (mounted) setState(() => error = clientErrorMessage(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void watchPayment() {
    timer?.cancel();
    if (order != null &&
        ['creating', 'pending', 'activating'].contains(order!['status'])) {
      timer = Timer.periodic(const Duration(seconds: 5), (_) => checkPayment());
    }
  }

  Future<void> checkPayment() async {
    if (busy || polling || order == null) return;
    final paymentId = order!['id'];
    final deadline = DateTime.tryParse(order!['expires_at'] ?? '');
    final cancelExpired =
        order!['status'] == 'pending' &&
        deadline != null &&
        !deadline.isAfter(DateTime.now());
    polling = true;
    try {
      final response = cancelExpired
          ? await request('/payments/$paymentId/retry', method: 'POST')
          : await request('/payments/$paymentId');
      final result = cancelExpired ? response['payment'] : response;
      if (!mounted || order?['id'] != paymentId) return;
      setState(() {
        order = Map<String, dynamic>.from(result);
        if (order!['status'] == 'completed') {
          selectedPackage = null;
          card = null;
          message = null;
        }
      });
      if (!['creating', 'pending', 'activating'].contains(order!['status'])) {
        timer?.cancel();
        if (order!['status'] == 'completed') await loadAccount();
      }
    } catch (e) {
      if (mounted) setState(() => error = clientErrorMessage(e));
    } finally {
      polling = false;
    }
  }

  Future<void> rechargeAgain() async {
    if (busy || polling || order == null) return;
    timer?.cancel();
    setState(() {
      busy = true;
      error = null;
      message = null;
    });
    try {
      if (!['completed', 'sandbox_paid'].contains(order!['status'])) {
        final result = await request(
          '/payments/${order!['id']}/retry',
          method: 'POST',
        );
        if (!mounted) return;
        setState(() {
          order = Map<String, dynamic>.from(result['payment']);
          if (order!['status'] == 'completed') {
            selectedPackage = null;
            card = null;
          }
        });
        if (result['can_retry'] != true) {
          if (order!['status'] == 'completed') await loadAccount();
          return;
        }
      }
      if (!mounted) return;
      setState(() {
        order = null;
        card = null;
      });
      // Fetch a new transaction ID and recheck unused PIN stock before payment.
      await loadQuote();
    } catch (e) {
      if (mounted) setState(() => error = clientErrorMessage(e));
    } finally {
      if (mounted) {
        setState(() => busy = false);
        watchPayment();
      }
    }
  }

  Widget imageData(String? value, {double size = 220}) {
    try {
      if (value == null ||
          !RegExp(r'^data:image/(png|jpeg|gif|webp);base64,').hasMatch(value)) {
        return const SizedBox.shrink();
      }
      return Image.memory(
        base64Decode(value.split(',')[1]),
        width: size,
        height: size,
        errorBuilder: (_, error, stack) =>
            const AppText('Image unavailable. Refresh to try again.'),
      );
    } catch (_) {
      return const SizedBox.shrink();
    }
  }

  /// The FIB QR at the app's one QR size.
  Widget paymentQr(String? value) {
    final image = imageData(value);
    return image is SizedBox
        ? image
        : KssQrBox(
            child: ColoredBox(
              color: Colors.white,
              child: imageData(value, size: double.infinity),
            ),
          );
  }

  Widget payment([BuildContext? themedContext]) {
    final context = themedContext ?? this.context;
    final status = order!['status'];
    final expiry = DateTime.tryParse(order!['expires_at'] ?? '');
    final expired = expiry != null && !expiry.isAfter(DateTime.now());
    final checkout = order!['checkout'] as Map? ?? {};
    final link = checkout['app_links']?['personal'] as String?;
    if (status == 'pending' && !expired) {
      return FibPaymentPanel(
        username: account?['username']?.toString() ?? '',
        amount:
            '${displayPaymentAmount(order!['amount'])} ${order!['currency']}',
        secondsLeft: expiry?.difference(DateTime.now()).inSeconds.clamp(0, 300),
        link: link,
        qr: paymentQr(checkout['qr_data']),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (order!['profile'] != null) ...[
          Text(
            '${order!['profile']}',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
        ],
        Text(
          '${displayPaymentAmount(order!['amount'])} ${order!['currency']}',
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 12),
        AppText(switch (status) {
          'completed' =>
            'Payment verified. Your internet account has been recharged.',
          'sandbox_paid' => 'Test payment verified. No real recharge was made.',
          'expired' => 'This payment expired. You can start a new payment.',
          'declined' => 'Payment was declined. You can start a new payment.',
          'creation_failed' =>
            'Payment could not be created. Review the amount and try again.',
          'activating' => 'Payment verified. Recharging your account…',
          'paid_review' || 'creation_unknown' || 'review_required' =>
            'This payment needs your provider’s review. Do not pay again.',
          _ =>
            expired
                ? 'Payment window ended. Cancelling payment…'
                : 'Complete your payment with FIB Bank.',
        }),
        if (order!['environment'] == 'sandbox')
          const AppText('Sandbox test — no real recharge'),
        if (status == 'pending' && !expired) ...[
          const SizedBox(height: 16),
          if (link != null && Uri.tryParse(link)?.scheme == 'https')
            Link(
              uri: Uri.parse(link),
              builder: (_, follow) => FilledButton.icon(
                onPressed: follow,
                icon: const Icon(Icons.account_balance),
                label: const AppText('Pay with FIB'),
              ),
            ),
          const SizedBox(height: 16),
          paymentQr(checkout['qr_data']),
          if (checkout['code'] != null)
            SelectableText(
              '${tr('Payment code')}: ${checkout['code']}',
              textAlign: TextAlign.center,
            ),
          if (expiry != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                '${tr('Time left')}: ${expiry.difference(DateTime.now()).inSeconds.clamp(0, 300)} s',
                textAlign: TextAlign.center,
              ),
            ),
        ],
        const SizedBox(height: 16),
        SelectableText(
          '${tr('Reference')}: ${order!['id']}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if ([
              'completed',
              'sandbox_paid',
              'expired',
              'declined',
              'creation_failed',
            ].contains(status) ||
            (status == 'pending' && expired))
          TextButton(
            onPressed: busy ? null : rechargeAgain,
            child: AppText(busy ? 'Checking payment…' : 'Recharge again'),
          ),
        TextButton(
          onPressed: busy ? null : checkPayment,
          child: const AppText('Refresh payment status'),
        ),
      ],
    );
  }

  String detail(dynamic value) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? '—' : text;
  }

  String get rechargeCost {
    final amount =
        order?['amount'] ??
        (fib ? (card?['price_iqd']) : (account?['recharge_cost']));
    final currency =
        order?['currency'] ?? (fib ? 'IQD' : (account?['currency']));
    if (detail(amount) == '—') return '—';
    return '${displayPaymentAmount(detail(amount))} ${currency ?? ''}'.trim();
  }

  void revealRecharge() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final section = rechargeSectionKey.currentContext;
      if (mounted && selectedTab == 0 && section != null) {
        Scrollable.ensureVisible(
          section,
          duration: const Duration(milliseconds: 250),
          alignment: 0,
        );
      }
    });
  }

  Widget homeAction(IconData icon, String title, VoidCallback? onPressed) =>
      OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 28),
            const SizedBox(height: 8),
            Text(
              tr(title),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      );

  Widget homeActions() => Column(
    children: [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: homeAction(
              Icons.credit_card,
              'Our Cards',
              busy
                  ? null
                  : () {
                      setState(() => viewingCards = true);
                      revealRecharge();
                      loadCatalog();
                    },
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: homeAction(
              Icons.add_card,
              'Recharge',
              busy
                  ? null
                  : () {
                      setState(() {
                        viewingCards = false;
                        error = null;
                      });
                      revealRecharge();
                    },
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Link(
              uri: Uri.parse('https://www.speedtest.net/'),
              target: LinkTarget.blank,
              builder: (_, follow) =>
                  homeAction(Icons.speed, 'SpeedTest', follow),
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      const AppText(
        'SpeedTest opens speedtest.net. Tap GO there to begin.',
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 20),
    ],
  );

  Future<void> choosePackage(Map<String, dynamic> plan) async {
    if (busy) return;
    final outstanding =
        order != null &&
        ![
          'completed',
          'sandbox_paid',
          'expired',
          'declined',
          'creation_failed',
        ].contains(order!['status']);
    setState(() {
      selectedTab = 0;
      viewingCards = false;
      error = null;
      if (outstanding) {
        message =
            'Finish or resolve your existing payment before choosing another package.';
      } else {
        order = null;
        selectedPackage = Map<String, dynamic>.from(plan);
        fib = true;
        card = null;
        message = null;
      }
    });
    dashboardKey.currentState?.showRecharge();
    if (!outstanding) await loadQuote();
  }

  Widget availableCards([BuildContext? themedContext]) {
    final context = themedContext ?? this.context;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const ValueKey('client-packages-back'),
            onPressed: busy
                ? null
                : () {
                    selectClientTab(0);
                    dashboardKey.currentState?.showRecharge();
                  },
            icon: const Icon(Icons.arrow_back),
            label: const AppText('Back'),
          ),
        ),
        // The AirLink Company page already shows these before sign-in.
        if (!fibOnly) AirLinkPackageList(api: api),
        Text(tr('Our Cards'), style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 20),
        if (!busy && error == null && catalog.isEmpty)
          const AppText(
            'No AirLink plans are available. Please refresh or contact your provider.',
          ),
        for (final plan in catalog)
          ClientPlanCard(
            plan: plan,
            current: plan['profile_id'] == account!['profile_id'],
            slideLabel: fibOnly
                ? 'Slide to choose this package'
                : 'Slide to the right to pay',
            showPurchase:
                account!['can_recharge'] == true &&
                account!['fib_configured'] == true,
            onRecharge:
                !busy &&
                    account!['can_recharge'] == true &&
                    account!['fib_configured'] == true
                ? () => choosePackage(plan)
                : null,
          ),
        if (catalog.isNotEmpty &&
            account!['fib_configured'] == true &&
            account!['can_recharge'] == true)
          const AppText(
            'Slide to the right to choose a package. Your AirLink service changes only after FIB confirms payment. FIB charges the available card value shown at checkout.',
          ),
        if (catalog.isNotEmpty &&
            account!['fib_configured'] != true &&
            account!['can_recharge'] == true)
          AppText(
            fibOnly
                ? 'FIB Bank recharge is not available right now. Please contact AirLink.'
                : 'Use a recharge PIN from Home to renew your service.',
          ),
        if (catalogSyncedAt != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              '${tr('Updated')}: ${DateTime.tryParse(catalogSyncedAt!)?.toLocal().toString().split('.').first ?? '—'}',
            ),
          ),
        const SizedBox(height: 12),
        TextButton(
          onPressed: busy ? null : loadCatalog,
          child: const AppText('Refresh cards'),
        ),
      ],
    );
  }

  Widget homePage() => SafeArea(
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: ListView(
          key: const PageStorageKey("client-home"),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          children: [
            if (account == null) ...[
              LayoutBuilder(
                builder: (context, constraints) => Center(
                  child: AirLinkLogo(
                    width: constraints.maxWidth < 360
                        ? constraints.maxWidth
                        : 360,
                  ),
                ),
              ),
              const SizedBox(height: 24),
            ],
            Text(
              account == null
                  ? tr(
                      widget.kssLinked
                          ? 'Connect Internet account'
                          : widget.embedded
                          ? 'AirLink Company'
                          : 'Client recharge',
                    )
                  : tr('Your internet service'),
              style: Theme.of(context).textTheme.headlineMedium,
              textAlign: TextAlign.center,
            ),
            if (!widget.kssLinked || account != null) ...[
              const SizedBox(height: 8),
              AppText(
                account == null
                    ? 'Sign in to recharge your internet account.'
                    : 'Your internet account, ready to recharge.',
                textAlign: TextAlign.center,
              ),
            ],
            const SizedBox(height: 24),
            if (widget.embedded && !widget.kssLinked && account == null) ...[
              OutlinedButton.icon(
                key: const ValueKey('airlink-public-packages'),
                onPressed: showPublicPackages,
                icon: const Icon(Icons.wifi_rounded),
                label: const AppText('Internet packages & prices'),
              ),
              const SizedBox(height: 16),
            ],
            if (account != null) homeActions(),
            Card.outlined(
              key: rechargeSectionKey,
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (busy) const LinearProgressIndicator(),
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    if (message != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(message!),
                      ),
                    if (account == null) ...[
                      if (loginStage != null) ...[
                        const SizedBox(height: 12),
                        Text(tr(loginStage!)),
                      ],
                      if (connectionInfo != null && !fixedPhonePassword) ...[
                        const SizedBox(height: 16),
                        const AppText('Connected to AirLink'),
                        Text(
                          '${tr('Connection IP seen by AirLink')}: ${connectionInfo!['source_ip'] ?? '—'}',
                        ),
                        if (connectionInfo!['internet_ip'] is String) ...[
                          const SizedBox(height: 6),
                          Text(
                            '${tr('Public internet IP')}: ${connectionInfo!['internet_ip']}',
                          ),
                          if (connectionInfo!['internet_ip_source'] ==
                              'cloudflare')
                            const AppText(
                              'Reported by Cloudflare. This address is not used as proof of your PPPoE account.',
                            ),
                        ],
                        const SizedBox(height: 6),
                        AppText(
                          connectionInfo!['auto_login_eligible'] == true
                              ? 'Your connection can be checked against AirLink. A matching active session is still required.'
                              : 'This connection does not provide an eligible PPPoE address for automatic login.',
                        ),
                      ],
                      const SizedBox(height: 16),
                      AutofillGroup(
                        child: Column(
                          children: [
                            TextField(
                              controller: username,
                              enabled: !busy,
                              keyboardType: phoneLogin
                                  ? TextInputType.phone
                                  : TextInputType.text,
                              autofillHints: phoneLogin
                                  ? const [AutofillHints.telephoneNumber]
                                  : const [AutofillHints.username],
                              decoration: InputDecoration(
                                labelText: tr(
                                  phoneLogin
                                      ? 'Phone number'
                                      : 'PPPoE username',
                                ),
                                helperText: phoneLogin && !fixedPhonePassword
                                    ? tr(
                                        'Use the phone number saved on your AirLink account.',
                                      )
                                    : null,
                                helperMaxLines: 2,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                              ),
                              textInputAction: fixedPhonePassword
                                  ? TextInputAction.done
                                  : TextInputAction.next,
                              onSubmitted: (_) {
                                if (fixedPhonePassword) signIn();
                              },
                            ),
                            if (!fixedPhonePassword) ...[
                              const SizedBox(height: 16),
                              TextField(
                                controller: password,
                                enabled: !busy,
                                readOnly: fixedPhonePassword,
                                obscureText: !fixedPhonePassword,
                                enableSuggestions: false,
                                autocorrect: false,
                                autofillHints: fixedPhonePassword
                                    ? null
                                    : const [AutofillHints.password],
                                decoration: InputDecoration(
                                  labelText: tr('Password'),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                ),
                                onSubmitted: (_) => signIn(),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (!fixedPhonePassword) ...[
                        const SizedBox(height: 8),
                        AppText(
                          phoneLogin &&
                                  options?['shared_phone_password'] == true
                              ? 'Use the client portal password provided by your ISP.'
                              : 'Use your existing AirLink account password.',
                        ),
                        if (!widget.kssLinked)
                          TextButton(
                            onPressed: busy
                                ? null
                                : () => setState(() {
                                    phoneLogin = !phoneLogin;
                                    username.clear();
                                    password.clear();
                                    prefillPhonePassword();
                                    error = null;
                                  }),
                            child: AppText(
                              phoneLogin
                                  ? 'Use username instead'
                                  : 'Use phone number instead',
                            ),
                          ),
                      ],
                      if (options?['captcha_image'] != null &&
                          !(phoneLogin &&
                              options?['shared_phone_password'] == true)) ...[
                        const SizedBox(height: 16),
                        Center(
                          child: imageData(
                            options!['captcha_image'],
                            size: 150,
                          ),
                        ),
                        TextField(
                          controller: captcha,
                          decoration: InputDecoration(
                            labelText: tr('Verification code'),
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                      FilledButton(
                        onPressed: busy || options == null ? null : signIn,
                        child: AppText(
                          busy
                              ? 'Connecting…'
                              : widget.kssLinked
                              ? 'Connect Internet account'
                              : 'Sign in',
                        ),
                      ),
                      if (options == null && !busy)
                        TextButton(
                          onPressed: restore,
                          child: const AppText('Retry connection'),
                        ),
                      if (autoLoginNotice != null && !fixedPhonePassword) ...[
                        const SizedBox(height: 16),
                        Text(autoLoginNotice!),
                      ],
                      if (!fixedPhonePassword && !widget.embedded) ...[
                        const SizedBox(height: 8),
                        TextButton.icon(
                          onPressed: busy
                              ? null
                              : () {
                                  signedOut = false;
                                  restore();
                                },
                          icon: const Icon(Icons.network_check),
                          label: const AppText(
                            'Check IP and sign in automatically',
                          ),
                        ),
                        const SizedBox(height: 16),
                        const AppText(
                          'On your ISP connection, we can sign you in automatically when your account is identified. On mobile data, use your username and password.',
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ] else ...[
                      const SizedBox(height: 16),
                      const AppText('Username'),
                      Text(
                        account!['username'],
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${tr('Service profile')}: ${detail(account!['profile'])}',
                      ),
                      const SizedBox(height: 8),
                      Text('${tr('Recharge cost')}: $rechargeCost'),
                      const SizedBox(height: 8),
                      Text('${tr('Expiry')}: ${account!['expiration'] ?? '—'}'),
                      const Divider(height: 32),
                      if (viewingCards)
                        availableCards()
                      else if (order != null)
                        payment()
                      else ...[
                        Wrap(
                          spacing: 12,
                          runSpacing: 8,
                          children: [
                            ChoiceChip(
                              label: const AppText(
                                'Recharge PIN',
                                style: TextStyle(height: 1.6),
                              ),
                              selected: !fib,
                              onSelected: busy
                                  ? null
                                  : (_) => setState(() {
                                      fib = false;
                                      error = null;
                                    }),
                            ),
                            ChoiceChip(
                              label: const AppText(
                                'FIB Bank',
                                style: TextStyle(height: 1.6),
                              ),
                              selected: fib,
                              onSelected:
                                  busy || account!['fib_configured'] != true
                                  ? null
                                  : (_) {
                                      setState(() => fib = true);
                                      loadQuote();
                                    },
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        if (fib && checkingPin)
                          const Padding(
                            padding: EdgeInsets.only(bottom: 16),
                            child: AppText(
                              'Checking AirLink for an unused PIN…',
                            ),
                          ),
                        if (!fib)
                          TextField(
                            controller: pin,
                            enabled: !busy,
                            obscureText: true,
                            enableSuggestions: false,
                            autocorrect: false,
                            decoration: InputDecoration(
                              labelText: tr('Card PIN'),
                              suffixIcon: IconButton(
                                tooltip: tr('Scan recharge card'),
                                onPressed: busy ? null : scanPin,
                                icon: const Icon(Icons.qr_code_scanner),
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                          ),
                        if (fib && card != null) ...[
                          const Row(
                            children: [
                              Icon(Icons.check_circle_outline, size: 20),
                              SizedBox(width: 8),
                              Expanded(child: AppText('Unused PIN available')),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Text(
                            '${displayPaymentAmount(card!['price_iqd'])} IQD',
                            style: Theme.of(context).textTheme.headlineMedium,
                          ),
                          const SizedBox(height: 8),
                          const AppText(
                            'An unused AirLink card will recharge your account after FIB confirms your payment.',
                          ),
                        ],
                        if (fib && card == null && !busy && error == null)
                          const AppText(
                            'No unused PIN is available for your service. Refresh availability or contact your internet provider.',
                          ),
                        if (account!['can_recharge'] != true)
                          const AppText(
                            'Self-service recharge is not enabled. Contact your internet provider.',
                          ),
                        const SizedBox(height: 20),
                        FilledButton(
                          onPressed:
                              busy ||
                                  account!['can_recharge'] != true ||
                                  (fib && card == null)
                              ? null
                              : submit,
                          child: AppText(
                            checkingPin
                                ? 'Checking unused PIN…'
                                : busy
                                ? 'Please wait…'
                                : fib
                                ? 'Continue to FIB payment'
                                : 'Recharge my account',
                          ),
                        ),
                        if (fib)
                          TextButton(
                            onPressed: busy ? null : loadQuote,
                            child: const AppText('Refresh card availability'),
                          ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            const AppText(
              'AirLink • Customer self-service',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    ),
  );

  /// Renews the current package: finds its card, then opens the FIB payment.
  Future<void> payCurrentWithFib() async {
    if (busy) return;
    setState(() {
      fib = true;
      selectedPackage = null;
    });
    await loadQuote();
    if (mounted && card != null) await submit();
  }

  /// KSS Renew: show the customer payment for the current package, so the
  /// price is seen before FIB Bank. A payment in progress is shown as it is.
  Future<void> showCustomerPayment() async {
    if (busy || order != null) return;
    if (account?['can_recharge'] != true ||
        account?['fib_configured'] != true) {
      return; // The panel explains why renewing is unavailable.
    }
    setState(() {
      fib = true;
      selectedPackage = null;
    });
    await loadQuote();
  }

  void backFromRecharge() {
    if (busy) return;
    if (order != null) {
      // Preserve the payment and its verification timer when leaving checkout.
      selectClientTab(1);
    } else if (fib) {
      setState(() {
        fib = false;
        selectedPackage = null;
        card = null;
        error = null;
      });
      // In KSS, Renew opened this step directly, so Back closes the panel.
      if (widget.kssLinked) dashboardKey.currentState?.showAccount();
    } else {
      dashboardKey.currentState?.showAccount();
    }
  }

  Widget rechargePanel(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const ValueKey('client-recharge-back'),
          onPressed: busy ? null : backFromRecharge,
          icon: const Icon(Icons.arrow_back),
          label: const AppText('Back'),
        ),
      ),
      if (order != null)
        payment(context)
      else if (fib) ...[
        const AppText('Selected package'),
        Text(
          '${selectedPackage?['name'] ?? account?['profile'] ?? '—'}',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        TextButton.icon(
          key: const ValueKey('client-change-package'),
          onPressed: busy ? null : () => selectClientTab(1),
          icon: const Icon(Icons.credit_card),
          label: const AppText('Choose package'),
        ),
        const SizedBox(height: 12),
        Text(
          '${tr('Customer payment')}: ${displayPaymentAmount(card?['price_iqd'] ?? 'Unavailable')} IQD',
          key: const ValueKey('customer-payment-price'),
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        if (checkingPin) const LinearProgressIndicator(),
        if (!checkingPin && !busy && card == null && error == null)
          const AppText(
            'No unused card is available for this package. Choose another package or contact your provider.',
          ),
        if (account!['can_recharge'] != true)
          const AppText(
            'Self-service recharge is not enabled. Contact your internet provider.',
          ),
        const SizedBox(height: 20),
        if (fibOnly)
          FilledButton.icon(
            key: const ValueKey('client-fib-continue'),
            onPressed:
                busy ||
                    checkingPin ||
                    account!['can_recharge'] != true ||
                    account!['fib_configured'] != true ||
                    card == null
                ? null
                : submit,
            icon: const Icon(Icons.account_balance),
            label: AppText(busy ? 'Please wait…' : 'Continue to FIB Bank'),
          )
        else
          FilledButton(
            onPressed:
                busy ||
                    checkingPin ||
                    account!['can_recharge'] != true ||
                    card == null
                ? null
                : submit,
            child: AppText(busy ? 'Please wait…' : 'Continue to FIB payment'),
          ),
      ] else if (fibOnly) ...[
        const AppText('Current package'),
        Text(
          '${account?['profile'] ?? '—'}',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 12),
        if (account!['can_recharge'] != true)
          const AppText(
            'Self-service recharge is not enabled. Contact your internet provider.',
          )
        else if (account!['fib_configured'] != true)
          const AppText(
            'FIB Bank recharge is not available right now. Please contact AirLink.',
          ),
        const SizedBox(height: 16),
        FilledButton.icon(
          key: const ValueKey('client-fib-current'),
          onPressed:
              busy ||
                  account!['can_recharge'] != true ||
                  account!['fib_configured'] != true
              ? null
              : payCurrentWithFib,
          icon: const Icon(Icons.account_balance),
          label: const AppText('Continue to FIB Bank'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: const ValueKey('client-choose-package'),
          onPressed: busy ? null : () => selectClientTab(1),
          icon: const Icon(Icons.credit_card),
          label: const AppText('Choose another package'),
        ),
      ] else ...[
        if (account!['bank_payments_available'] == false) ...[
          const AppText(
            'FIB payments are temporarily unavailable. You can recharge with a PIN.',
          ),
          const SizedBox(height: 12),
        ],
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            ChoiceChip(
              label: const AppText(
                'Recharge PIN',
                style: TextStyle(height: 1.6),
              ),
              selected: !fib,
              onSelected: busy
                  ? null
                  : (_) => setState(() {
                      fib = false;
                      selectedPackage = null;
                      card = null;
                      error = null;
                    }),
            ),
            ChoiceChip(
              label: const AppText('FIB Bank', style: TextStyle(height: 1.6)),
              selected: fib,
              onSelected: busy || account!['fib_configured'] != true
                  ? null
                  : (_) {
                      setState(() => fib = true);
                      loadQuote();
                    },
            ),
          ],
        ),
        const SizedBox(height: 20),
        if (fib && checkingPin)
          const Padding(
            padding: EdgeInsets.only(bottom: 16),
            child: AppText('Checking AirLink for an unused PIN…'),
          ),
        if (!fib)
          TextField(
            controller: pin,
            enabled: !busy,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: tr('Card PIN'),
              suffixIcon: IconButton(
                tooltip: tr('Scan recharge card'),
                onPressed: busy ? null : scanPin,
                icon: const Icon(Icons.qr_code_scanner),
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
        if (fib && card != null) ...[
          const Row(
            children: [
              Icon(Icons.check_circle_outline, size: 20),
              SizedBox(width: 8),
              Expanded(child: AppText('Unused PIN available')),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            '${displayPaymentAmount(card!['price_iqd'])} IQD',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 8),
          const AppText(
            'An unused AirLink card will recharge your account after FIB confirms your payment.',
          ),
        ],
        if (fib && card == null && !busy && error == null)
          AppText(
            selectedPackage == null
                ? 'No unused PIN is available for your service. Refresh availability or contact your internet provider.'
                : 'No unused PIN is available for this package. Choose another package or contact your internet provider.',
          ),
        if (account!['can_recharge'] != true)
          const AppText(
            'Self-service recharge is not enabled. Contact your internet provider.',
          ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed:
              busy || account!['can_recharge'] != true || (fib && card == null)
              ? null
              : submit,
          child: AppText(
            checkingPin
                ? 'Checking unused PIN…'
                : busy
                ? 'Please wait…'
                : fib
                ? 'Continue to FIB payment'
                : 'Recharge my account',
          ),
        ),
        if (fib)
          TextButton(
            onPressed: busy ? null : loadQuote,
            child: const AppText('Refresh card availability'),
          ),
      ],
    ],
  );

  /// Reads the antenna at most once a minute unless [force] is set. While the
  /// antenna is still being read, one more try follows a few seconds later.
  Future<void> loadAntenna({bool force = false, bool retry = true}) async {
    final last = antennaAt;
    if (antennaLoading ||
        (!force &&
            last != null &&
            DateTime.now().difference(last).inSeconds < 60)) {
      return;
    }
    antennaRetry?.cancel();
    setState(() => antennaLoading = true);
    try {
      final result = Map<String, dynamic>.from(await request('/connection'));
      if (!mounted || account == null) return;
      setState(() {
        antenna = result;
        antennaAt = DateTime.now();
      });
      if (retry &&
          result['online'] == true &&
          result['signal_dbm'] == null &&
          result['ethernet_mbps'] == null) {
        antennaRetry = Timer(const Duration(seconds: 5), () {
          if (mounted && account != null) {
            loadAntenna(force: true, retry: false);
          }
        });
      }
    } catch (_) {
      if (mounted) setState(() => antenna = null);
    } finally {
      if (mounted) setState(() => antennaLoading = false);
    }
  }

  Future<void> refreshDashboard() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await loadAccount();
      if (widget.kssLinked) unawaited(loadAntenna(force: true));
      if (selectedTab == 1) await loadCatalog();
    } catch (e) {
      if (mounted) setState(() => error = clientErrorMessage(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void selectClientTab(int index) {
    setState(() => selectedTab = index);
    if (index == 1) loadCatalog();
  }

  Widget aboutPage(BuildContext context) => const ClientSupport();

  @override
  Widget build(BuildContext context) {
    widget.tabs
      ?.._select = selectClientTab
      .._report(account != null, selectedTab);
    return account == null
        ? Scaffold(body: homePage())
        : ClientDashboard(
            key: dashboardKey,
            account: account!,
            embedded: widget.embedded,
            hasPayment: order != null,
            soft: widget.kssLinked,
            connection: antenna,
            connectionLoading: antennaLoading,
            navigation: widget.tabs == null,
            selectedTab: selectedTab,
            busy: busy,
            error: error,
            message: message,
            onRefresh: refreshDashboard,
            onSignOut: signOut,
            onTab: selectClientTab,
            onRenew: widget.kssLinked ? showCustomerPayment : null,
            recharge: rechargePanel,
            packages: (context) => availableCards(context),
            support: aboutPage,
          );
  }
}

/// Public retail catalog. Account and recharge endpoints still require sign-in.
class _PublicPackages extends StatefulWidget {
  const _PublicPackages({required this.api});
  final Api api;
  @override
  State<_PublicPackages> createState() => _PublicPackagesState();
}

class _PublicPackagesState extends State<_PublicPackages> {
  late Future<dynamic> catalog = load();
  Future<dynamic> load() =>
      widget.api.request('/client/packages', retry: false);
  @override
  Widget build(BuildContext context) => Column(
    children: [
      ListTile(
        title: const AppText('Internet packages & prices'),
        trailing: IconButton(
          tooltip: tr('Close'),
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.close),
        ),
      ),
      Expanded(
        child: FutureBuilder<dynamic>(
          future: catalog,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            final plans = snapshot.data?['items'] as List? ?? [];
            return ListView(
              padding: const EdgeInsets.all(20),
              children: [
                AirLinkPackageList(api: widget.api),
                if (snapshot.hasError)
                  const AppText(
                    'Packages could not be loaded. Please try again.',
                  ),
                if (!snapshot.hasError && plans.isEmpty)
                  const AppText(
                    'No AirLink plans are available. Please refresh or contact your provider.',
                  ),
                for (final plan in plans)
                  ClientPlanCard(
                    plan: Map<String, dynamic>.from(plan),
                    current: false,
                    showPurchase: false,
                  ),
                const AppText('Sign in to view your balance and recharge.'),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const AppText('Customer login'),
                ),
                TextButton(
                  onPressed: () => setState(() => catalog = load()),
                  child: const AppText('Refresh cards'),
                ),
              ],
            );
          },
        ),
      ),
    ],
  );
}

class _RechargeScanner extends StatefulWidget {
  const _RechargeScanner();
  @override
  State<_RechargeScanner> createState() => _RechargeScannerState();
}

class _RechargeScannerState extends State<_RechargeScanner> {
  final controller = MobileScannerController(autoStart: false);
  bool handled = false, active = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = TickerMode.valuesOf(context).enabled;
    if (active != next) {
      active = next;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        try {
          if (active && !handled) {
            await controller.start();
          } else {
            await controller.stop();
          }
        } catch (_) {}
      });
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('Scan recharge card'))),
    body: MobileScanner(
      controller: controller,
      onDetect: (capture) {
        final code = capture.barcodes.firstOrNull?.rawValue?.trim();
        if (!handled &&
            active &&
            code != null &&
            RegExp(r'^[a-zA-Z0-9-]{4,128}$').hasMatch(code)) {
          handled = true;
          controller.stop();
          Navigator.of(context).pop(code);
        }
      },
    ),
  );
}
