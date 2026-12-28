import 'dart:async';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' show Distance, LengthUnit;

import 'live_feed.dart';
import 'stars.dart';
import 'models.dart';
import 'strings.dart';
import 'frame.dart';
import 'theme.dart';

/// Red of the order pins in the ZOS design.
const orderRed = Color(0xFFC8321F);

/// Orders: new orders with pickup, destination, km and price.
/// The manager sends a free car; the server checks it is still free.
class OrdersPage extends StatefulWidget {
  const OrdersPage({
    super.key,
    required this.call,
    this.interval = const Duration(seconds: 3),
    this.canSend = true,
  });

  final ZosCall call;
  final Duration interval;

  /// False for a view-only account: no Send car or Cancel buttons.
  final bool canSend;

  @override
  State<OrdersPage> createState() => _OrdersPageState();
}

class _OrdersPageState extends State<OrdersPage> {
  Timer? timer;
  bool reading = false;
  bool loaded = false;
  Object? error;
  List<ZosOrder> orders = [];
  List<ZosCar> cars = [];

  /// The car the manager picked for each order; else the server's suggestion.
  final picked = <int, String>{};

  /// Orders with a send or cancel still on its way to the server.
  final working = <int>{};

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
      final results = await Future.wait([
        widget.call('/zos/orders'),
        widget.call('/zos/cars'),
      ]);
      List rows(Object? data, String key) {
        final value = data is Map ? data[key] : data;
        return value is List ? value : const [];
      }

      final nextOrders = [
        for (final row in rows(results[0], 'orders'))
          if (row is Map) ?ZosOrder.fromJson(Map<String, dynamic>.from(row)),
      ];
      final nextCars = [
        for (final row in rows(results[1], 'cars'))
          if (row is Map) ?ZosCar.fromJson(Map<String, dynamic>.from(row)),
      ];
      if (!mounted) return;
      setState(() {
        orders = nextOrders;
        cars = nextCars;
        loaded = true;
        error = null;
      });
    } catch (e) {
      if (mounted) setState(() => error = e);
    } finally {
      reading = false;
    }
  }

  /// Free cars for [order], nearest first. A car already offered an order is
  /// left out: it cannot take two, and resending to the same car changes nothing.
  List<(ZosCar, double)> freeCars(ZosOrder order) {
    final offered = {
      for (final o in orders)
        if (o.status == 'sent' && o.driverId != null) o.driverId,
    };
    const distance = Distance();
    final list = [
      for (final car in cars)
        if (car.status == CarStatus.free && !offered.contains(car.id))
          (
            car,
            distance.as(LengthUnit.Meter, car.position, order.pickup) / 1000,
          ),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    return list;
  }

  Future<void> run(
    ZosOrder order,
    String path,
    Object? body,
    String failKey,
  ) async {
    setState(() => working.add(order.id));
    try {
      await widget.call(path, method: 'POST', body: body);
      picked.remove(order.id);
      await read();
    } catch (e) {
      if (mounted) {
        final message = zosActionReason(context, e);
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: ZosText('${context.zos(failKey)}: $message')),
        );
      }
      await read();
    } finally {
      if (mounted) setState(() => working.remove(order.id));
    }
  }

  Future<void> send(ZosOrder order, String driverId) => run(
    order,
    '/zos/orders/${order.id}/send',
    {'driver_id': driverId},
    'sendFailed',
  );

  Future<void> cancel(ZosOrder order) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(dialog.zos('cancelAsk').replaceAll('{n}', '${order.id}')),
        content: Text('${order.pickupName} → ${order.destinationName}'),
        actions: [
          TextButton(
            key: const ValueKey('zos-cancel-keep'),
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(dialog.zos('keep')),
          ),
          FilledButton(
            key: const ValueKey('zos-cancel-yes'),
            style: FilledButton.styleFrom(backgroundColor: orderRed),
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(dialog.zos('cancel')),
          ),
        ],
      ),
    );
    if (yes == true && mounted) {
      await run(order, '/zos/orders/${order.id}/cancel', null, 'cancelFailed');
    }
  }

  @override
  Widget build(BuildContext context) {
    final waiting = [
      for (final o in orders)
        if (o.waiting) o,
    ]..sort((a, b) => a.id.compareTo(b.id)); // Oldest first: it waited longest.
    final moving = [
      for (final o in orders)
        if (o.onTrip) o,
    ];
    final closed = [
      for (final o in orders)
        if (o.closed) o,
    ];
    return ColoredBox(
      color: context.zosSurface,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(32, 28, 32, 40),
        children: [
          Wrap(
            spacing: 16,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                context.zos('taxiOrders'),
                style: const TextStyle(
                  fontSize: 34,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                ),
              ),
              if (error != null || !loaded)
                Container(
                  key: const ValueKey('zos-orders-status'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: context.zosGround,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    context.zos(error != null ? 'ordersOffline' : 'connecting'),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 24),
          _Heading(context.zos('newOrders'), waiting.length),
          if (loaded && waiting.isEmpty) _Empty(context.zos('noNewOrders')),
          for (final order in waiting) waitingRow(order),
          const SizedBox(height: 32),
          _Heading(context.zos('onTrip'), moving.length),
          if (loaded && moving.isEmpty) _Empty(context.zos('nothingHere')),
          for (final order in moving)
            _OrderRow(
              order: order,
              trailing: [
                _StatusText(
                  context
                      .zos(order.status == 'accepted' ? 'onTheWay' : 'driving')
                      .replaceAll('{name}', order.driverName),
                ),
                if (order.status == 'accepted' && widget.canSend)
                  cancelButton(order),
              ],
            ),
          const SizedBox(height: 32),
          _Heading(context.zos('finished'), closed.length),
          if (loaded && closed.isEmpty) _Empty(context.zos('nothingHere')),
          for (final order in closed)
            _OrderRow(
              order: order,
              faded: true,
              trailing: [
                _StatusText(
                  order.status == 'done'
                      ? '${context.zos('done')}${order.driverName.isEmpty ? '' : ' · ${order.driverName}'}'
                      : context.zos('cancelled'),
                ),
                if (order.rating != null) ZosStars(order.rating!.toDouble()),
              ],
            ),
        ],
      ),
    );
  }

  Widget cancelButton(ZosOrder order) => OutlinedButton(
    key: ValueKey('zos-cancel-${order.id}'),
    onPressed: working.contains(order.id) ? null : () => cancel(order),
    style: OutlinedButton.styleFrom(
      foregroundColor: context.zosInk,
      side: BorderSide(color: context.zosInk, width: 2),
      minimumSize: const Size(0, 44),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
    ),
    child: Text(context.zos('cancel')),
  );

  Widget waitingRow(ZosOrder order) {
    final free = freeCars(order);
    final ids = {for (final (car, _) in free) car.id};
    var choice = picked[order.id];
    if (choice == null || !ids.contains(choice)) {
      choice = ids.contains(order.suggestedDriverId)
          ? order.suggestedDriverId
          : (free.isEmpty ? null : free.first.$1.id);
    }
    final busy = working.contains(order.id);
    return _OrderRow(
      order: order,
      trailing: [
        if (order.status == 'sent')
          _StatusText(
            context.zos('waitingFor').replaceAll('{name}', order.driverName),
          ),
        if (!widget.canSend)
          const SizedBox.shrink()
        else if (free.isEmpty)
          _StatusText(context.zos('noFreeCar'), muted: true)
        else ...[
          Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              border: Border.all(color: const Color(0xFF7D8891), width: 2),
              borderRadius: BorderRadius.circular(10),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                key: ValueKey('zos-car-pick-${order.id}'),
                value: choice,
                isDense: true,
                hint: Text(context.zos('pickCar')),
                onChanged: busy
                    ? null
                    : (value) => setState(() {
                        if (value != null) picked[order.id] = value;
                      }),
                items: [
                  for (final (car, km) in free)
                    DropdownMenuItem(
                      value: car.id,
                      child: Text(
                        '${car.driverName} · ${car.plate} · ${km.toStringAsFixed(1)} ${context.zos('km')}'
                        '${car.id == free.first.$1.id ? ' · ${context.zos('nearest')}' : ''}',
                      ),
                    ),
                ],
              ),
            ),
          ),
          FilledButton(
            key: ValueKey('zos-send-${order.id}'),
            onPressed: busy || choice == null
                ? null
                : () => send(order, choice!),
            style: FilledButton.styleFrom(
              backgroundColor: ZosColors.yellow,
              foregroundColor: ZosColors.black,
              disabledBackgroundColor: context.zosLine,
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: 18),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              textStyle: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            child: Text(context.zos('sendCar')),
          ),
        ],
        if (widget.canSend) cancelButton(order),
      ],
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text, this.count);
  final String text;
  final int count;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Semantics(
      header: true,
      child: Text(
        '$text  $count',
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

class _StatusText extends StatelessWidget {
  const _StatusText(this.text, {this.muted = false});
  final String text;
  final bool muted;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      fontWeight: FontWeight.w600,
      color: muted ? context.zosMuted : context.zosInk,
    ),
  );
}

String money(int value) {
  final digits = '$value';
  final out = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0 && digits[i - 1] != '-') {
      out.write(',');
    }
    out.write(digits[i]);
  }
  return '$out';
}

class _OrderRow extends StatelessWidget {
  const _OrderRow({
    required this.order,
    required this.trailing,
    this.faded = false,
  });

  final ZosOrder order;
  final List<Widget> trailing;
  final bool faded;

  @override
  Widget build(BuildContext context) {
    final time = order.createdAt?.toLocal();
    final clock = time == null
        ? ''
        : '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
    final who = [
      if (order.customerName.isNotEmpty) order.customerName,
      if (clock.isNotEmpty) clock,
    ].join(' · ');
    return Container(
      key: ValueKey('zos-order-${order.id}'),
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: context.zosLine)),
      ),
      child: Wrap(
        spacing: 16,
        runSpacing: 12,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 280, maxWidth: 460),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 32,
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: faded ? context.zosMuted : orderRed,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '${order.id}',
                    style: const TextStyle(
                      color: ZosColors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        order.pickupName,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${context.zos('to')} ${order.destinationName}',
                        style: TextStyle(color: context.zosMuted),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${order.km.toStringAsFixed(1)} ${context.zos('km')} · ${money(order.price)} ${order.currency}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      if (who.isNotEmpty)
                        Text(who, style: TextStyle(color: context.zosMuted)),
                      if (order.customerPhone.isNotEmpty)
                        Text(
                          order.customerPhone,
                          textDirection: TextDirection.ltr,
                          style: TextStyle(color: context.zosMuted),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          ...trailing,
        ],
      ),
    );
  }
}
