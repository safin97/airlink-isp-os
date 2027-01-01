import 'dart:async';

import 'package:flutter/material.dart';

import 'live_feed.dart';
import 'strings.dart';
import 'theme.dart';
import 'zos_app.dart';

/// The admin panel's first page: what the owner controls, with counts, and a
/// card for each page.
class AdminOverview extends StatefulWidget {
  const AdminOverview({
    super.key,
    required this.call,
    required this.pages,
    required this.onOpen,
  });

  final ZosCall call;

  /// The pages in the menu; a card opens one of them.
  final List<ZosPage> pages;
  final ValueChanged<ZosPage> onOpen;

  @override
  State<AdminOverview> createState() => _AdminOverviewState();
}

class _AdminOverviewState extends State<AdminOverview> {
  Map<String, dynamic>? staff, drivers, orders, prices, buses, apps;

  @override
  void initState() {
    super.initState();
    unawaited(load());
  }

  Future<Map<String, dynamic>?> read(String path) async {
    try {
      final data = await widget.call(path);
      return data is Map ? Map<String, dynamic>.from(data) : null;
    } catch (_) {
      return null; // That card shows no number.
    }
  }

  Future<void> load() async {
    final results = await Future.wait([
      read('/zos/staff'),
      read('/zos/drivers'),
      read('/zos/orders'),
      read('/zos/prices'),
      read('/zos/bus-lines'),
      read('/zos/kss/apps/manage'),
    ]);
    if (!mounted) return;
    Map<String, dynamic> got(int i) => results[i] ?? <String, dynamic>{};
    setState(() {
      staff = got(0);
      drivers = got(1);
      orders = got(2);
      prices = got(3);
      buses = got(4);
      apps = got(5);
    });
  }

  List<Map> rows(Map<String, dynamic>? data, String key) => [
    for (final row in data?[key] as List? ?? const [])
      if (row is Map) row,
  ];

  String count(Iterable<Object?> list) => '${list.length}';

  @override
  Widget build(BuildContext context) {
    final ready = staff != null;
    final people = rows(staff, 'staff');
    final taxi = rows(drivers, 'drivers');
    final waiting = taxi.where((d) => d['account'] == 'pending').length;
    const open = {'new', 'sent', 'accepted', 'picked_up'};
    final itemApps = rows(apps, 'apps').where((a) => a['mode'] == 'items');
    String role(String name) => count(
      people.where((p) => p['role'] == name && p['status'] != 'stopped'),
    );
    final cards = <(ZosPage, IconData, String, String, String?)>[
      (
        ZosPage.accounts,
        Icons.manage_accounts_outlined,
        'adminManagers',
        role('manager'),
        null,
      ),
      (
        ZosPage.accounts,
        Icons.visibility_outlined,
        'adminViewers',
        role('viewer'),
        null,
      ),
      (
        ZosPage.accounts,
        Icons.directions_bus_filled_outlined,
        'adminBusDrivers',
        role('bus_driver'),
        null,
      ),
      (
        ZosPage.drivers,
        Icons.local_taxi_outlined,
        'adminTaxiDrivers',
        count(taxi),
        waiting > 0
            ? context.zos('adminWaiting').replaceAll('{count}', '$waiting')
            : null,
      ),
      (
        ZosPage.orders,
        Icons.receipt_long_outlined,
        'adminOpenOrders',
        count(rows(orders, 'orders').where((o) => open.contains(o['status']))),
        null,
      ),
      (
        ZosPage.prices,
        Icons.sell_outlined,
        'adminPrices',
        '${prices?['currency'] ?? ''}',
        prices == null || prices!['start_price'] == null
            ? null
            : context
                  .zos('adminPriceLine')
                  .replaceAll('{start}', '${prices!['start_price']}')
                  .replaceAll('{km}', '${prices!['per_km']}')
                  .replaceAll('{min}', '${prices!['minimum']}'),
      ),
      (
        ZosPage.buses,
        Icons.route_outlined,
        'adminBusLines',
        count(rows(buses, 'lines')),
        null,
      ),
      (ZosPage.apps, Icons.apps_rounded, 'adminApps', count(itemApps), null),
      (
        ZosPage.advertisements,
        Icons.campaign_outlined,
        'adminOffers',
        '',
        null,
      ),
    ];
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.zos('adminTitle'),
            style: Theme.of(
              context,
            ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(
            context.zos('adminOverviewNote'),
            style: TextStyle(color: context.zosMuted),
          ),
          const SizedBox(height: 20),
          if (!ready) const LinearProgressIndicator(),
          Wrap(
            spacing: 14,
            runSpacing: 14,
            children: [
              for (final (page, icon, title, value, note) in cards)
                if (widget.pages.contains(page))
                  _Card(
                    key: ValueKey('admin-card-$title'),
                    icon: icon,
                    title: context.zos(title),
                    value: ready ? value : '',
                    note: note,
                    onOpen: () => widget.onOpen(page),
                  ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Icon(Icons.info_outline, size: 18, color: context.zosMuted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  context.zos('adminSettings'),
                  style: TextStyle(color: context.zosMuted),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.onOpen,
    this.note,
  });

  final IconData icon;
  final String title, value;
  final String? note;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 250,
    child: Material(
      color: context.zosSurface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onOpen,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: context.zosLine),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: ZosColors.yellow,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(icon, color: ZosColors.black),
                  ),
                  const Spacer(),
                  Text(
                    value,
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (note != null) ...[
                const SizedBox(height: 4),
                Text(note!, style: TextStyle(color: context.zosMuted)),
              ],
              const SizedBox(height: 10),
              Text(
                '${context.zos('adminOpen')} →',
                style: TextStyle(
                  color: context.zosInk,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
