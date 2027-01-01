import 'dart:async';
import 'package:flutter/material.dart';
import 'kss_design.dart';
import 'app_language.dart';
import 'app_workspace.dart';
import 'kss_internet.dart';
import 'kss_account.dart';
import 'kss_mini_host.dart';
import 'kss_orders.dart';
import 'kss_scanner.dart';
import 'kss_service_pages.dart';
import 'kss_session.dart';
import 'kss_wallet.dart';
import 'zos_help_center.dart';

String miniKind(String id, Map<String, dynamic> config) =>
    '${config['kind'] ?? switch (id) {
          'kss-taxi' || 'zos' => 'taxi',
          'kss-bus' => 'bus',
          'kss-wallet' => 'wallet',
          'airlink-company' => 'internet',
          'restaurant' => 'food',
          'flights' => 'airport',
          'market' || 'delivery' || 'pharmacy' || 'hotels' || 'jobs' => id,
          _ => 'catalog',
        }}';

class KssMiniApplication extends StatelessWidget {
  const KssMiniApplication({
    super.key,
    required this.app,
    required this.kind,
    required this.session,
    required this.content,
    required this.onOpenApp,
    this.transferBuilder,
  });
  final WorkspaceAppDefinition app;
  final String kind;
  final KssSession session;
  final WidgetBuilder content;
  final ValueChanged<String> onOpenApp;
  final WidgetBuilder? transferBuilder;
  @override
  Widget build(BuildContext context) {
    Widget scanner(BuildContext c) => KssScannerPage(
      session: session,
      onOpenApp: onOpenApp,
      active: TickerMode.valuesOf(c).enabled,
    );
    Widget account(BuildContext c) => KssAccountPage(
      session: session,
      onOpenApp: onOpenApp,
      onWallet: () => onOpenApp('kss-wallet'),
      onFavorites: () => miniPush(
        c,
        'Favorite applications',
        KssMiniFavorites(session: session, onOpenApp: onOpenApp),
      ),
    );
    Widget history(BuildContext c) =>
        KssBookingsPage(appId: app.id, session: session);
    Widget inventory(BuildContext c) =>
        KssServiceInventory(appId: app.id, kind: kind, session: session);
    // AirLink Company: Offers plus the subscription's tabs in one bar, no Account.
    if (kind == 'internet') {
      return KssInternetTabs(session: session, offers: content);
    }
    final pages = <({String label, IconData icon, WidgetBuilder builder})>[
      if (kind == 'external') ...[
        (label: 'Home', icon: Icons.home_outlined, builder: content),
      ] else if (kind == 'taxi') ...[
        (label: 'Ride', icon: Icons.local_taxi_outlined, builder: content),
        (
          label: 'Activity',
          icon: Icons.history,
          builder: (_) => KssTaxiHistory(session: session),
        ),
      ] else if (kind == 'bus') ...[
        (label: 'Journeys', icon: Icons.route_outlined, builder: inventory),
        (label: 'Live map', icon: Icons.map_outlined, builder: content),
        (
          label: 'Tickets',
          icon: Icons.confirmation_number_outlined,
          builder: history,
        ),
      ] else if (kind == 'hotels') ...[
        (label: 'Discover', icon: Icons.hotel_outlined, builder: inventory),
        (label: 'Bookings', icon: Icons.event_available, builder: history),
      ] else if (kind == 'jobs') ...[
        (label: 'Jobs', icon: Icons.work_outline, builder: inventory),
        (
          label: 'Applications',
          icon: Icons.assignment_outlined,
          builder: history,
        ),
        (
          label: 'Profile',
          icon: Icons.badge_outlined,
          builder: (_) =>
              KssProfessionalProfile(appId: app.id, session: session),
        ),
      ] else if (kind == 'delivery') ...[
        (
          label: 'Send parcel',
          icon: Icons.add_box_outlined,
          builder: (_) => KssDeliveryPage(appId: app.id, session: session),
        ),
        (
          label: 'Tracking',
          icon: Icons.local_shipping_outlined,
          builder: history,
        ),
      ] else if (kind == 'airport') ...[
        (label: 'Flights', icon: Icons.flight_takeoff, builder: content),
        (label: 'Flight status', icon: Icons.flight, builder: inventory),
        if (transferBuilder != null)
          (
            label: 'Transfers',
            icon: Icons.airport_shuttle,
            builder: transferBuilder!,
          ),
      ] else if (kind == 'wallet') ...[
        (
          label: 'Wallet',
          icon: Icons.account_balance_wallet_outlined,
          builder: (c) => KssWalletPage(
            session: session,
            onScan: () => miniPush(c, 'QR Scanner', Builder(builder: scanner)),
          ),
        ),
        (label: 'QR Pay', icon: Icons.qr_code_scanner, builder: scanner),
      ] else ...[
        (
          label: kind == 'food' ? 'Menu' : 'Shop',
          icon: kind == 'food'
              ? Icons.restaurant_menu
              : Icons.storefront_outlined,
          builder: (c) => kind != 'food'
              ? content(c)
              : Column(
                  children: [
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton.icon(
                        icon: const Icon(Icons.star_outline),
                        label: Text(tr('Restaurant reviews')),
                        onPressed: () => miniPush(
                          c,
                          'Restaurant reviews',
                          KssReviews(
                            client: session.client,
                            appId: app.id,
                            target: 'app:${app.id}',
                          ),
                        ),
                      ),
                    ),
                    Expanded(child: content(c)),
                  ],
                ),
        ),
        (
          label: 'Orders',
          icon: Icons.shopping_bag_outlined,
          builder: (_) => KssMyOrders(
            client: session.client,
            appId: app.id,
            title: app.title,
          ),
        ),
        if (['food', 'market', 'pharmacy'].contains(kind))
          (
            label: kind == 'food'
                ? 'Restaurants'
                : kind == 'pharmacy'
                ? 'Pharmacies'
                : 'Stores',
            icon: Icons.storefront_outlined,
            builder: (_) => KssServiceInventory(
              appId: app.id,
              kind: 'provider',
              session: session,
            ),
          ),
        if (kind == 'pharmacy')
          (
            label: 'Prescription',
            icon: Icons.medical_information_outlined,
            builder: (_) => Padding(
              padding: const EdgeInsets.all(20),
              child: SingleChildScrollView(
                child: KssDocumentPicker(
                  appId: app.id,
                  purpose: 'prescription',
                  session: session,
                  onSelected: (_) {},
                ),
              ),
            ),
          ),
        if (kind == 'food')
          (label: 'Scan menu', icon: Icons.qr_code_scanner, builder: scanner),
      ],
      (label: 'Account', icon: Icons.person_outline, builder: account),
    ];
    return Column(
      children: [Expanded(child: KssMiniTabs(pages: pages))],
    );
  }
}

class KssMiniFavorites extends StatefulWidget {
  const KssMiniFavorites({
    super.key,
    required this.session,
    required this.onOpenApp,
  });
  final KssSession session;
  final ValueChanged<String> onOpenApp;
  @override
  State<KssMiniFavorites> createState() => _KssMiniFavoritesState();
}

class _KssMiniFavoritesState extends State<KssMiniFavorites> {
  late final catalog = widget.session.client.call('/zos/kss/apps');
  @override
  Widget build(BuildContext context) => FutureBuilder<dynamic>(
    future: catalog,
    builder: (context, snapshot) {
      if (snapshot.hasError) return KssEmpty(miniError(snapshot.error!));
      if (!snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      final apps = [
        for (final row in snapshot.data['apps'] as List? ?? [])
          if (widget.session.favorites.contains(row['id'])) kssMap(row),
        if (widget.session.favorites.contains('kss-taxi') &&
            (snapshot.data['apps'] as List? ?? []).any(
              (row) => row['id'] == 'zos',
            ))
          {
            'id': 'kss-taxi',
            'name': {'en': 'Taxiu'},
          },
      ];
      return KssPageBody(
        children: [
          if (apps.isEmpty) KssEmpty(tr('No favorite applications yet.')),
          for (final app in apps)
            Card(
              child: ListTile(
                leading: const Icon(Icons.favorite),
                title: Text(kssWords(app['name'])),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => widget.onOpenApp('${app['id']}'),
              ),
            ),
        ],
      );
    },
  );
}

class KssTaxiHistory extends StatefulWidget {
  const KssTaxiHistory({super.key, required this.session});
  final KssSession session;
  @override
  State<KssTaxiHistory> createState() => _KssTaxiHistoryState();
}

class _KssTaxiHistoryState extends State<KssTaxiHistory> {
  List<Map<String, dynamic>>? rows;
  String? error;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    if (!widget.session.client.signedIn) return;
    try {
      final data = kssMap(
        await widget.session.client.call('/zos/customer/history'),
      );
      if (mounted) {
        setState(
          () =>
              rows = [for (final r in data['orders'] as List? ?? []) kssMap(r)],
        );
      }
    } catch (e) {
      if (mounted) setState(() => error = miniError(e));
    }
  }

  Widget? rowPaidAction(Map<String, dynamic> r) =>
      r['status'] == 'done' &&
          kssMap(r['mini_app'])['payment'] == 'wallet' &&
          kssMap(r['mini_app'])['wallet_paid'] != true
      ? IconButton(
          tooltip: tr('Pay with wallet'),
          onPressed: () => pay(r),
          icon: const Icon(Icons.account_balance_wallet_outlined),
        )
      : null;

  Future<void> pay(Map<String, dynamic> row) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('Confirm payment')),
        content: Text('${row['price']} IQD'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(tr('Back')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(tr('Confirm')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.session.client.call(
        '/zos/kss/taxi/${row['id']}/pay',
        method: 'POST',
        body: {'idempotency_key': 'taxi-payment-${row['id']}'},
      );
      await load();
    } catch (e) {
      if (mounted) setState(() => error = miniError(e));
    }
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: load,
    child: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const MiniHero(
          title: 'Your rides',
          subtitle: 'Trip history and receipts',
          illustration: 0,
        ),
        const SizedBox(height: 20),
        if (!widget.session.client.signedIn)
          FilledButton(
            onPressed: () async {
              await widget.session.signIn(context);
              await load();
            },
            child: Text(tr('Sign in to continue')),
          ),
        if (error != null) Text(error!),
        if (rows != null && rows!.isEmpty) Text(tr('No rides yet.')),
        for (final r in rows ?? <Map<String, dynamic>>[])
          Card(
            child: ListTile(
              leading: const Icon(Icons.local_taxi),
              trailing: rowPaidAction(r),
              title: Text('${r['pickup_name']} → ${r['destination_name']}'),
              subtitle: Text(
                '${tr('${r['status']}')} · ${miniTime(r['created_at'])}\n${r['price']} IQD',
              ),
              onTap: () => showDialog<void>(
                context: context,
                builder: (c) => AlertDialog(
                  title: Text('${tr('Receipt')} #${r['id']}'),
                  content: Text(
                    '${r['pickup_name']} → ${r['destination_name']}\n${r['km']} km\n${r['price']} IQD\n${tr('${r['status']}')}\n${miniTime(r['created_at'])}',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(c),
                      child: Text(tr('Close')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        const ZosHelpButton(),
      ],
    ),
  );
}

class KssSharedTripPage extends StatefulWidget {
  const KssSharedTripPage({
    super.key,
    required this.code,
    required this.session,
    required this.onClose,
  });
  final String code;
  final KssSession session;
  final VoidCallback onClose;
  @override
  State<KssSharedTripPage> createState() => _KssSharedTripPageState();
}

class _KssSharedTripPageState extends State<KssSharedTripPage> {
  Map<String, dynamic>? data;
  String? error;
  Timer? timer;
  @override
  void initState() {
    super.initState();
    load();
    timer = Timer.periodic(const Duration(seconds: 10), (_) => load());
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final row = kssMap(
        await widget.session.client.call(
          '/zos/kss/taxi/shared/${Uri.encodeComponent(widget.code)}',
        ),
      );
      if (mounted) setState(() => data = row);
    } catch (e) {
      if (mounted) {
        setState(() {
          data = null;
          error = miniError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final driver = kssMap(data?['driver']);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          onPressed: widget.onClose,
          tooltip: tr('Back to KSS Home'),
          icon: const Icon(Icons.home),
        ),
        title: Text(tr('Shared trip')),
      ),
      body: KssPageBody(
        children: [
          if (error != null) KssEmpty(error!),
          if (data == null && error == null)
            const Center(child: CircularProgressIndicator()),
          if (data != null) ...[
            Text(
              tr('${data!['status']}'),
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            Text('${driver['car'] ?? ''} · ${driver['plate'] ?? ''}'),
            const SizedBox(height: 20),
            if (driver['lat'] != null && driver['lng'] != null)
              MiniMap(
                lat: (driver['lat'] as num).toDouble(),
                lng: (driver['lng'] as num).toDouble(),
              )
            else
              Text(tr('Waiting for a current driver location.')),
          ],
          const ZosHelpButton(),
        ],
      ),
    );
  }
}
