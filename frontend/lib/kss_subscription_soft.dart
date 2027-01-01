import 'package:flutter/material.dart';
import 'app_language.dart';
import 'client_dashboard_style.dart';

/// Colors of the Soft subscription design, light and dark.
class SoftPalette {
  const SoftPalette._({
    required this.background,
    required this.highlight,
    required this.shade,
    required this.text,
    required this.muted,
    required this.blue,
    required this.signal,
    required this.green,
    required this.red,
    required this.buttonShade,
  });
  final Color background, highlight, shade, text, muted;
  final Color blue, signal, green, red, buttonShade;

  static const light = SoftPalette._(
    background: Color(0xffe8edf4),
    highlight: Color(0xffffffff),
    shade: Color(0xffc5cedb),
    text: Color(0xff062653),
    muted: Color(0xff4a5a75),
    blue: Color(0xff0066ff),
    signal: Color(0xff0047b3),
    green: Color(0xff087858),
    red: Color(0xffb4233d),
    buttonShade: Color(0xffb5c3d8),
  );
  static const dark = SoftPalette._(
    background: Color(0xff1d2533),
    highlight: Color(0xff283245),
    shade: Color(0xff121822),
    text: Color(0xffe8eef8),
    muted: Color(0xffa3b3ca),
    blue: Color(0xff0066ff),
    signal: Color(0xff8db8ff),
    green: Color(0xff69efc5),
    red: Color(0xffff8294),
    buttonShade: Color(0xff121822),
  );
  static SoftPalette of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;

  /// A surface that stands out of the page.
  BoxDecoration raised(double radius, {double depth = 6}) => BoxDecoration(
    color: background,
    borderRadius: BorderRadius.circular(radius),
    boxShadow: [
      BoxShadow(
        color: shade,
        offset: Offset(depth, depth),
        blurRadius: depth * 2.3,
      ),
      BoxShadow(
        color: highlight,
        offset: Offset(-depth, -depth),
        blurRadius: depth * 2.3,
      ),
    ],
  );

  /// A surface pressed into the page.
  BoxDecoration pressed(double radius) => BoxDecoration(
    borderRadius: BorderRadius.circular(radius),
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        Color.lerp(background, shade, .55)!,
        Color.lerp(background, highlight, .55)!,
      ],
    ),
  );
}

/// Signal strength in four steps, as phones show it.
({int bars, String label}) softSignalQuality(num dbm) => dbm >= -55
    ? (bars: 4, label: 'Excellent')
    : dbm >= -65
    ? (bars: 3, label: 'Good')
    : dbm >= -75
    ? (bars: 2, label: 'Fair')
    : (bars: 1, label: 'Weak');

/// The package price as AirLink sends it, with thousands grouped: 25,000 IQD.
String? softPrice(dynamic amount, dynamic currency) {
  final raw = amount?.toString().trim() ?? '';
  if (raw.isEmpty) return null;
  final value = num.tryParse(raw.replaceAll(',', ''));
  var shown = raw;
  if (value != null && value >= 0) {
    final whole = value.truncate().toString();
    final grouped = whole.replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => ',',
    );
    final fraction = value % 1 == 0 ? '' : value.toString().split('.').last;
    shown = fraction.isEmpty ? grouped : '$grouped.$fraction';
  }
  final unit = currency?.toString().trim() ?? '';
  return unit.isEmpty ? shown : '$shown $unit';
}

String softLinkSpeed(num mbps) => mbps >= 1000 && mbps % 1000 == 0
    ? '${mbps ~/ 1000} Gbps'
    : '${mbps % 1 == 0 ? mbps.toInt() : mbps} Mbps';

/// The AirLink subscription in KSS, after the customer connects it.
class KssSoftSubscription extends StatelessWidget {
  const KssSoftSubscription({
    super.key,
    required this.account,
    required this.connection,
    required this.connectionLoading,
    required this.expiry,
    required this.expiryLabel,
    required this.selectedTab,
    required this.busy,
    required this.rechargeOpen,
    required this.rechargeKey,
    required this.accountKey,
    required this.onRenew,
    required this.onTab,
    required this.onNotifications,
    required this.onRefresh,
    required this.onDisconnect,
    required this.recharge,
    required this.packages,
    required this.support,
    this.error,
    this.message,
  });
  final Map<String, dynamic> account;
  final Map<String, dynamic>? connection;
  final bool connectionLoading, busy, rechargeOpen;
  final DateTime? expiry;
  final String expiryLabel;
  final int selectedTab;
  final Key rechargeKey, accountKey;
  final String? error, message;
  final VoidCallback onRenew, onNotifications;
  final ValueChanged<int> onTab;
  final Future<void> Function() onRefresh, onDisconnect;
  final WidgetBuilder recharge, packages, support;

  String text(dynamic value) => value?.toString().trim() ?? '';

  String get firstName {
    final first = text(account['first_name']);
    return first.isNotEmpty ? first : text(account['username']);
  }

  Future<void> confirmDisconnect(BuildContext context) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Disconnect subscription?')),
        content: Text(
          tr('You will need your phone number to connect it again.'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            key: const ValueKey('soft-disconnect-confirm'),
            style: FilledButton.styleFrom(
              backgroundColor: SoftPalette.of(context).red,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Disconnect')),
          ),
        ],
      ),
    );
    if (yes == true) await onDisconnect();
  }

  Widget roundButton(
    BuildContext context, {
    required Key key,
    required String tooltip,
    required IconData icon,
    required VoidCallback? onPressed,
    Color? color,
  }) {
    final soft = SoftPalette.of(context);
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        excludeSemantics: true,
        child: DecoratedBox(
          decoration: soft.raised(23, depth: 5),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: key,
              customBorder: const CircleBorder(),
              onTap: onPressed,
              child: SizedBox.square(
                dimension: 46,
                child: Icon(icon, size: 21, color: color ?? soft.text),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget header(BuildContext context) {
    final soft = SoftPalette.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(18, 14, 18, 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('AirLink Company'),
                  style: TextStyle(fontSize: 12, color: soft.muted),
                ),
                const SizedBox(height: 2),
                Text(
                  firstName.isEmpty
                      ? tr('My subscription')
                      : tr('Hi, {name}').replaceAll('{name}', firstName),
                  key: const ValueKey('soft-greeting'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: soft.text,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          roundButton(
            context,
            key: const ValueKey('soft-notifications'),
            tooltip: tr('Notifications'),
            icon: Icons.notifications_none_rounded,
            onPressed: onNotifications,
          ),
          const SizedBox(width: 12),
          roundButton(
            context,
            key: const ValueKey('soft-disconnect'),
            tooltip: tr('Disconnect subscription'),
            icon: Icons.logout_rounded,
            color: soft.red,
            onPressed: busy ? null : () => confirmDisconnect(context),
          ),
        ],
      ),
    );
  }

  Widget dial(BuildContext context) {
    final soft = SoftPalette.of(context);
    final left = expiry?.difference(DateTime.now());
    final expired = left != null && left.inSeconds <= 0;
    final (number, unit) = left == null
        ? ('—', '')
        : expired
        ? ('0', 'days left')
        : left.inDays < 1
        ? ('${left.inHours}', 'hours left')
        : ('${left.inDays}', 'days left');
    final (status, color) = left == null
        ? ('Status unavailable', soft.muted)
        : expired
        ? ('Expired', soft.red)
        : ('Active', soft.green);
    return Semantics(
      container: true,
      label: [number, if (unit.isNotEmpty) tr(unit), tr(status)].join(' '),
      excludeSemantics: true,
      child: Container(
        key: const ValueKey('soft-dial'),
        width: 220,
        height: 220,
        decoration: soft.raised(110, depth: 12),
        alignment: Alignment.center,
        child: Container(
          width: 168,
          height: 168,
          padding: const EdgeInsets.all(18),
          decoration: soft.pressed(84),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              FittedBox(
                child: Text(
                  number,
                  style: TextStyle(
                    fontSize: 52,
                    height: 1,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -2,
                    color: soft.text,
                  ),
                ),
              ),
              if (unit.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  tr(unit),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: soft.muted,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Text(
                '● ${tr(status)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget planSummary(BuildContext context) {
    final soft = SoftPalette.of(context);
    final phone = text(account['phone']);
    final profile = text(account['profile']);
    final price = softPrice(account['recharge_cost'], account['currency']);
    return Column(
      children: [
        // The package and, beside it, what renewing it costs.
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 6,
          children: [
            Text(
              profile.isEmpty ? '—' : profile,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: soft.text,
              ),
            ),
            if (price != null)
              Container(
                key: const ValueKey('soft-package-price'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: soft.pressed(20),
                child: Text(
                  price,
                  textDirection: TextDirection.ltr,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: soft == SoftPalette.dark ? soft.signal : soft.blue,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          '${tr('Expires')} $expiryLabel',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: soft.muted),
        ),
        if (phone.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            phone,
            key: const ValueKey('soft-phone'),
            textDirection: TextDirection.ltr,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: soft.text,
            ),
          ),
        ],
      ],
    );
  }

  Widget renewButton(BuildContext context) {
    final soft = SoftPalette.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: soft.buttonShade,
            offset: const Offset(6, 6),
            blurRadius: 14,
          ),
          BoxShadow(
            color: soft.highlight,
            offset: const Offset(-6, -6),
            blurRadius: 14,
          ),
        ],
      ),
      child: FilledButton(
        key: const ValueKey('client-open-recharge'),
        onPressed: busy ? null : onRenew,
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(56),
          shape: const StadiumBorder(),
          backgroundColor: soft.blue,
          foregroundColor: Colors.white,
          textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        child: Text(tr('Renew with FIB Bank'), textAlign: TextAlign.center),
      ),
    );
  }

  /// What a reading says when there is no number to show.
  String? missing() {
    if (connection == null) {
      return connectionLoading ? 'Checking…' : 'No reading';
    }
    if (connection!['online'] == false) return 'Offline';
    return null;
  }

  Widget readingCard(
    BuildContext context, {
    required Key key,
    required String title,
    required Widget badge,
    required String value,
    required String state,
    required Color stateColor,
  }) {
    final soft = SoftPalette.of(context);
    return Container(
      key: key,
      padding: const EdgeInsets.all(16),
      decoration: soft.raised(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tr(title),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: soft.muted,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              badge,
            ],
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              value,
              textDirection: TextDirection.ltr,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: soft.text,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            tr(state),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: stateColor,
            ),
          ),
        ],
      ),
    );
  }

  Widget readings(BuildContext context) {
    final soft = SoftPalette.of(context);
    final gap = missing();
    final signal = connection?['signal_dbm'];
    final speed = connection?['ethernet_mbps'];
    final quality = signal is num ? softSignalQuality(signal) : null;
    final wifi = readingCard(
      context,
      key: const ValueKey('soft-wifi'),
      title: 'Wi-Fi signal',
      badge: Semantics(
        label: '${quality?.bars ?? 0}/4',
        child: SizedBox(
          width: 22,
          height: 16,
          child: Row(
            textDirection: TextDirection.ltr,
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final (index, height) in [5.0, 9.0, 13.0, 16.0].indexed)
                Container(
                  width: 4,
                  height: height,
                  decoration: BoxDecoration(
                    color: index < (quality?.bars ?? 0)
                        ? soft.blue
                        : soft.shade,
                    borderRadius: BorderRadius.circular(1),
                  ),
                ),
            ],
          ),
        ),
      ),
      value: signal is num ? '${signal.round()} dBm' : '—',
      state: quality?.label ?? gap ?? 'No reading',
      stateColor: quality != null
          ? soft.signal
          : gap == 'Offline'
          ? soft.red
          : soft.muted,
    );
    final ethernet = readingCard(
      context,
      key: const ValueKey('soft-ethernet'),
      title: 'Ethernet',
      badge: Icon(
        Icons.settings_ethernet_rounded,
        size: 20,
        color: speed is num ? soft.green : soft.muted,
      ),
      value: speed is num ? softLinkSpeed(speed) : '—',
      state: speed is num ? 'Connected' : gap ?? 'No reading',
      stateColor: speed is num
          ? soft.green
          : gap == 'Offline'
          ? soft.red
          : soft.muted,
    );
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: wifi),
          const SizedBox(width: 14),
          Expanded(child: ethernet),
        ],
      ),
    );
  }

  Widget quickActions(BuildContext context) {
    final soft = SoftPalette.of(context);
    Widget action(Key key, String label, IconData icon, VoidCallback? onTap) =>
        Expanded(
          child: DecoratedBox(
            decoration: soft.raised(22),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                key: key,
                borderRadius: BorderRadius.circular(22),
                onTap: onTap,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 76),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 10,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(icon, size: 22, color: soft.blue),
                        const SizedBox(height: 6),
                        Text(
                          tr(label),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: soft.text,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          action(
            const ValueKey('soft-packages'),
            'Packages',
            Icons.credit_card_rounded,
            busy ? null : () => onTab(1),
          ),
          const SizedBox(width: 14),
          action(
            const ValueKey('soft-refresh'),
            'Refresh',
            Icons.refresh_rounded,
            busy ? null : onRefresh,
          ),
          const SizedBox(width: 14),
          action(
            const ValueKey('soft-support'),
            'Support',
            Icons.headset_mic_outlined,
            () => onTab(2),
          ),
        ],
      ),
    );
  }

  Widget home(BuildContext context) {
    final soft = SoftPalette.of(context);
    return ListView(
      key: const PageStorageKey('soft-home'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
      children: [
        Center(
          child: KeyedSubtree(key: accountKey, child: dial(context)),
        ),
        const SizedBox(height: 22),
        planSummary(context),
        const SizedBox(height: 22),
        renewButton(context),
        if (rechargeOpen) ...[
          const SizedBox(height: 22),
          Container(
            key: rechargeKey,
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 18),
            decoration: soft.raised(22),
            // The customer payment step, in Soft's blue.
            child: Theme(
              data: Theme.of(context).copyWith(
                colorScheme: Theme.of(context).colorScheme.copyWith(
                  primary: soft == SoftPalette.dark ? soft.signal : soft.blue,
                  onPrimary: soft == SoftPalette.dark
                      ? SoftPalette.light.text
                      : Colors.white,
                ),
              ),
              child: Builder(builder: recharge),
            ),
          ),
        ],
        const SizedBox(height: 22),
        readings(context),
        const SizedBox(height: 22),
        quickActions(context),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final soft = brightness == Brightness.dark
        ? SoftPalette.dark
        : SoftPalette.light;
    final base = clientDashboardTheme(brightness: brightness);
    return Theme(
      data: base.copyWith(scaffoldBackgroundColor: soft.background),
      child: Builder(
        builder: (context) => Scaffold(
          backgroundColor: soft.background,
          body: SafeArea(
            bottom: false,
            child: Column(
              children: [
                header(context),
                if (busy) const LinearProgressIndicator(minHeight: 2),
                if (error != null || message != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 6,
                    ),
                    child: Text(
                      tr(error ?? message!),
                      style: TextStyle(
                        color: error != null ? soft.red : soft.green,
                      ),
                    ),
                  ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: onRefresh,
                    child: switch (selectedTab) {
                      1 => SingleChildScrollView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
                        child: packages(context),
                      ),
                      2 => support(context),
                      _ => home(context),
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
