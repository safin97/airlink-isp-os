import 'dart:async';
import 'package:flutter/material.dart';
import 'app_language.dart';
import 'branding.dart';
import 'client_dashboard_style.dart';
import 'kss_subscription_soft.dart';

/// AirLink timestamps without an offset use the ISP's Iraq time zone.
DateTime? clientSubscriptionExpiry(dynamic value) {
  var text = value?.toString().trim() ?? '';
  if (text.isEmpty) return null;
  if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(text)) text += 'T00:00:00';
  if (!RegExp(r'(Z|[+-]\d{2}:?\d{2})$', caseSensitive: false).hasMatch(text)) {
    text += '+03:00';
  }
  return DateTime.tryParse(text);
}

class ClientDashboard extends StatefulWidget {
  final Map<String, dynamic> account;
  final int selectedTab;
  final bool busy;
  final bool embedded;
  final bool hasPayment;

  /// KSS shows the Soft design with the antenna's Wi-Fi and Ethernet reading.
  final bool soft;
  final Map<String, dynamic>? connection;
  final bool connectionLoading;

  /// False when the host shows these tabs in its own navigation bar.
  final bool navigation;
  final String? error, message;
  final Future<void> Function() onRefresh;
  final Future<void> Function() onSignOut;
  final ValueChanged<int> onTab;

  /// Soft's Renew button: after opening the recharge panel, the host loads
  /// what the customer pays for the current package.
  final Future<void> Function()? onRenew;
  final WidgetBuilder recharge, packages, support;
  const ClientDashboard({
    super.key,
    required this.account,
    required this.selectedTab,
    required this.busy,
    this.embedded = false,
    this.hasPayment = false,
    this.soft = false,
    this.connection,
    this.connectionLoading = false,
    this.navigation = true,
    this.error,
    this.message,
    required this.onRefresh,
    required this.onSignOut,
    required this.onTab,
    this.onRenew,
    required this.recharge,
    required this.packages,
    required this.support,
  });
  @override
  State<ClientDashboard> createState() => ClientDashboardState();
}

class ClientDashboardState extends State<ClientDashboard> {
  final rechargeKey = GlobalKey();
  final accountKey = GlobalKey();
  bool rechargeExpanded = false;
  Timer? ticker;
  @override
  void initState() {
    super.initState();
    ticker = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    ticker?.cancel();
    super.dispose();
  }

  String detail(dynamic value) =>
      value == null || value.toString().trim().isEmpty ? '—' : value.toString();
  DateTime? get expiry =>
      clientSubscriptionExpiry(widget.account['expiration']);
  bool get expired => expiry != null && !expiry!.isAfter(DateTime.now());
  String get status => expiry == null
      ? 'Status unavailable'
      : expired
      ? 'Expired'
      : 'Active';
  String get remaining {
    if (expiry == null) return '—';
    final duration = expiry!.difference(DateTime.now());
    if (duration.isNegative) return tr('Expired');
    final units = switch (appLanguage.value) {
      AppLanguage.english => ('d', 'h', 'm'),
      AppLanguage.badini => ('ڕ', 'د', 'خ'),
      AppLanguage.arabic => ('ي', 'س', 'د'),
      AppLanguage.sorani => ('ڕ', 'ک', 'خ'),
    };
    return '${duration.inDays}${units.$1} ${duration.inHours % 24}${units.$2} ${duration.inMinutes % 60}${units.$3}';
  }

  String get expiryLabel {
    final date = expiry?.toLocal();
    if (date == null) return '—';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${date.year}-${two(date.month)}-${two(date.day)} · ${two(date.hour)}:${two(date.minute)}';
  }

  void showAccount() {
    if (!mounted) return;
    if (widget.embedded) setState(() => rechargeExpanded = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) reveal(accountKey);
    });
  }

  void showRecharge() {
    if (!mounted) return;
    if (widget.embedded) setState(() => rechargeExpanded = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) reveal(rechargeKey);
    });
  }

  void reveal(GlobalKey key) {
    final context = key.currentContext;
    if (context != null) {
      Scrollable.ensureVisible(
        context,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void notices(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr('Account notifications'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 20),
              Text('${tr('Subscription')}: ${tr(status)}'),
              const SizedBox(height: 8),
              Text('${tr('Expiry')}: $expiryLabel'),
              if (expired)
                const AppText(
                  'Your subscription has expired. Recharge from Home to renew your service.',
                ),
              const Divider(height: 32),
              if ((widget.account['payments'] as List? ?? []).isEmpty)
                const AppText('No recent payment updates.'),
              for (final payment
                  in (widget.account['payments'] as List? ?? []).take(5))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.receipt_long_outlined),
                  title: Text(
                    '${detail(payment['amount'])} ${detail(payment['currency'])}',
                  ),
                  subtitle: Text(
                    '${tr('Payment status')}: ${tr(detail(payment['status']).replaceAll('_', ' '))}',
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget header(BuildContext context) {
    final compact =
        MediaQuery.sizeOf(context).height < 600 ||
        MediaQuery.viewInsetsOf(context).bottom > 0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            textDirection: TextDirection.ltr,
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) => Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: AirLinkLogo(
                      width: constraints.maxWidth.clamp(0, 112),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (!widget.embedded) ...[
                const LanguageSelector(),
                const ThemeToggle(),
              ],
              IconButton.filledTonal(
                tooltip: tr('Sign out'),
                onPressed: widget.busy ? null : widget.onSignOut,
                icon: const Icon(Icons.logout_rounded),
              ),
            ],
          ),
          if (!compact) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('Welcome back'),
                        style: TextStyle(
                          color: clientMutedFor(context),
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        detail(widget.account['username']),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: tr('Refresh account'),
                  onPressed: widget.busy ? null : widget.onRefresh,
                  icon: const Icon(Icons.refresh_rounded),
                ),
                IconButton(
                  tooltip: tr('Notifications'),
                  onPressed: () => notices(context),
                  icon: const Icon(Icons.notifications_none_rounded),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget accountField(String label, String value, {bool prominent = false}) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr(label),
            style: TextStyle(color: clientMutedFor(context), fontSize: 12),
          ),
          const SizedBox(height: 5),
          Text(
            value,
            style: TextStyle(
              fontSize: prominent ? 19 : 15,
              fontWeight: FontWeight.w600,
              height: 1.35,
              letterSpacing: prominent ? -.4 : 0,
            ),
          ),
        ],
      );

  Widget detailGrid(List<(String, String)> fields, {bool prominent = false}) =>
      LayoutBuilder(
        builder: (context, constraints) {
          final twoColumns =
              constraints.maxWidth >= 300 &&
              MediaQuery.textScalerOf(context).scale(15) <= 19;
          final width = twoColumns
              ? (constraints.maxWidth - 20) / 2
              : constraints.maxWidth;
          return Wrap(
            spacing: 20,
            runSpacing: 18,
            children: [
              for (final field in fields)
                SizedBox(
                  width: width,
                  child: accountField(field.$1, field.$2, prominent: prominent),
                ),
            ],
          );
        },
      );

  Widget statusBadge(Color color) => Container(
    key: const ValueKey('client-subscription-status'),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .1),
      borderRadius: BorderRadius.circular(30),
      border: Border.all(color: color.withValues(alpha: .25)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          expired
              ? Icons.schedule_rounded
              : expiry == null
              ? Icons.help_outline_rounded
              : Icons.check_circle_rounded,
          size: 14,
          color: color,
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            tr(status),
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    ),
  );

  Widget subscription(BuildContext context) {
    final statusColor = expired
        ? clientColor(0xffff8294, 0xffb4233d, context: context)
        : expiry == null
        ? clientMutedFor(context)
        : clientColor(0xff69efc5, 0xff087858, context: context);
    return ClientGlass(
      key: accountKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: clientCyanFor(context).withValues(alpha: .1),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  Icons.wifi_rounded,
                  color: clientCyanFor(context),
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  tr('Your subscription'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          Text(
            tr('Service profile'),
            style: TextStyle(color: clientMutedFor(context), fontSize: 12),
          ),
          const SizedBox(height: 6),
          Text(
            detail(widget.account['profile']),
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 12),
          if (widget.embedded)
            Row(
              // Keep the action physically left of the status in every language.
              textDirection: TextDirection.ltr,
              children: [
                Flexible(
                  flex: 3,
                  child: FilledButton.icon(
                    key: const ValueKey('client-open-recharge'),
                    onPressed: widget.busy ? null : showRecharge,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                    ),
                    icon: const Icon(Icons.account_balance, size: 18),
                    label: const AppText(
                      'Continue to FIB Bank',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(flex: 2, child: statusBadge(statusColor)),
              ],
            )
          else
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: statusBadge(statusColor),
            ),
          const Divider(height: 36),
          detailGrid([
            ('First name', detail(widget.account['first_name'])),
            ('Last name', detail(widget.account['last_name'])),
            ('Phone number', detail(widget.account['phone'])),
            ('Username', detail(widget.account['username'])),
          ]),
          const Divider(height: 36),
          detailGrid([
            (
              'Account balance',
              widget.account['balance'] == null
                  ? tr('Unavailable')
                  : '${widget.account['balance']} ${widget.account['currency'] ?? ''}'
                        .trim(),
            ),
            (
              'Recharge cost',
              '${detail(widget.account['recharge_cost'])} ${widget.account['currency'] ?? ''}'
                  .trim(),
            ),
            ('Time remaining', remaining),
          ], prominent: true),
          const SizedBox(height: 18),
          accountField('Expiry', expiryLabel),
          if (expired && !widget.embedded) ...[
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () => reveal(rechargeKey),
              icon: const Icon(Icons.add_card),
              label: const AppText('Recharge now'),
            ),
          ],
        ],
      ),
    );
  }

  Widget home(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wide = constraints.maxWidth >= 760;
      final showRechargePanel =
          !widget.embedded || rechargeExpanded || widget.hasPayment;
      final recharge = ClientGlass(
        key: rechargeKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!widget.embedded) ...[
              Text(
                tr('Recharge your service'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
            ],
            AppText(
              widget.embedded
                  ? 'Choose a package and pay with FIB Bank.'
                  : 'Stay connected with a PIN or FIB Bank.',
            ),
            const SizedBox(height: 20),
            widget.recharge(context),
          ],
        ),
      );
      return SingleChildScrollView(
        key: const PageStorageKey('dashboard-home'),
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(
          constraints.maxWidth < 600 ? 16 : 24,
          4,
          constraints.maxWidth < 600 ? 16 : 24,
          24,
        ),
        child: Column(
          children: [
            if (wide && showRechargePanel)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: subscription(context)),
                  const SizedBox(width: 22),
                  Expanded(child: recharge),
                ],
              )
            else ...[
              subscription(context),
              if (showRechargePanel) ...[const SizedBox(height: 22), recharge],
            ],
          ],
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) => widget.soft
      ? KssSoftSubscription(
          account: widget.account,
          connection: widget.connection,
          connectionLoading: widget.connectionLoading,
          expiry: expiry,
          expiryLabel: expiryLabel,
          selectedTab: widget.selectedTab,
          busy: widget.busy,
          error: widget.error,
          message: widget.message,
          rechargeOpen: rechargeExpanded || widget.hasPayment,
          rechargeKey: rechargeKey,
          accountKey: accountKey,
          onRenew: () {
            showRecharge();
            widget.onRenew?.call();
          },
          onTab: widget.onTab,
          onNotifications: () => notices(context),
          onRefresh: widget.onRefresh,
          onDisconnect: widget.onSignOut,
          recharge: widget.recharge,
          packages: widget.packages,
          support: widget.support,
        )
      : classic(context);

  Widget classic(BuildContext context) => Theme(
    data: clientDashboardTheme(
      brightness: widget.embedded ? Theme.of(context).brightness : null,
    ),
    child: Builder(
      builder: (context) => Scaffold(
        body: Container(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: Alignment.topRight,
              radius: 1.4,
              colors: [
                clientColor(0xff13375d, 0xffe0efff, context: context),
                clientNavyFor(context),
              ],
              stops: [0, .75],
            ),
          ),
          child: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1100),
                child: Column(
                  children: [
                    header(context),
                    if (widget.busy)
                      const LinearProgressIndicator(minHeight: 2),
                    if (widget.error != null || widget.message != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 8,
                        ),
                        child: Text(
                          tr(widget.error ?? widget.message!),
                          style: TextStyle(
                            color: widget.error != null
                                ? clientColor(
                                    0xffff8294,
                                    0xffb4233d,
                                    context: context,
                                  )
                                : clientCyanFor(context),
                          ),
                        ),
                      ),
                    Expanded(
                      child: RefreshIndicator(
                        onRefresh: widget.onRefresh,
                        child: switch (widget.selectedTab) {
                          1 => SingleChildScrollView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.all(20),
                            child: widget.packages(context),
                          ),
                          2 => widget.support(context),
                          _ => home(context),
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        bottomNavigationBar:
            !widget.navigation || MediaQuery.viewInsetsOf(context).bottom > 0
            ? null
            : SafeArea(
                top: false,
                minimum: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border(
                        top: BorderSide(
                          color: clientColor(
                            0xff234563,
                            0xffcddce9,
                            context: context,
                          ),
                        ),
                      ),
                    ),
                    child: NavigationBarTheme(
                      data: const NavigationBarThemeData(
                        labelTextStyle: WidgetStatePropertyAll(
                          TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ),
                      child: NavigationBar(
                        height: 72,
                        elevation: 0,
                        maintainBottomViewPadding: true,
                        backgroundColor: clientColor(
                          0xff091a2d,
                          0xffffffff,
                          context: context,
                        ),
                        indicatorColor: clientColor(
                          0xff1d466c,
                          0xffd4e8fc,
                          context: context,
                        ),
                        selectedIndex: widget.selectedTab,
                        onDestinationSelected: widget.onTab,
                        labelBehavior:
                            MediaQuery.textScalerOf(context).scale(12) > 16
                            ? NavigationDestinationLabelBehavior
                                  .onlyShowSelected
                            : NavigationDestinationLabelBehavior.alwaysShow,
                        destinations: [
                          for (final item in [
                            ('Home', Icons.home_rounded),
                            ('Packages', Icons.credit_card_rounded),
                            ('Support', Icons.support_agent_rounded),
                          ])
                            NavigationDestination(
                              icon: Icon(item.$2),
                              label: tr(item.$1),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
      ),
    ),
  );
}
