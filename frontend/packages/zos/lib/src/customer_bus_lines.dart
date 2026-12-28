import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import 'bus_lines_page.dart'
    show ZosBusLegend, ZosStationBadge, zosBusPin, zosLineRoutes, zosStationPin;
import 'client.dart';
import 'frame.dart';
import 'models.dart';
import 'orders_page.dart' show money;
import 'strings.dart';
import 'theme.dart';
import 'transport_layout.dart';
import 'zos_map.dart';

/// The customer's bus map: every working line, blue going to the final
/// destination and orange coming back. Tap a line to see its stations.
class ZosCustomerBusLines extends StatefulWidget {
  const ZosCustomerBusLines({
    super.key,
    required this.client,
    this.tileProvider,
    this.interval = const Duration(seconds: 5),
  });

  final ZosClient client;
  final TileProvider? tileProvider;

  /// How often moving buses are read again.
  final Duration interval;

  @override
  State<ZosCustomerBusLines> createState() => _ZosCustomerBusLinesState();
}

class _ZosCustomerBusLinesState extends State<ZosCustomerBusLines> {
  final map = MapController();
  List<ZosBusLine> lines = [];
  List<ZosBusSpot> live = [];
  int? selected;
  bool loaded = false;
  Object? error;
  Timer? timer;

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
    try {
      final data = await widget.client.call('/zos/customer/bus-lines');
      if (!mounted) return;
      setState(() {
        lines = [
          for (final row
              in data is Map && data['lines'] is List
                  ? data['lines'] as List
                  : const [])
            if (ZosBusLine.fromJson(row) case final line?) line,
        ];
        live = [
          for (final row
              in data is Map && data['live'] is List
                  ? data['live'] as List
                  : const [])
            if (ZosBusSpot.fromJson(row) case final spot?) spot,
        ];
        if (!lines.any((l) => l.id == selected)) selected = null;
        loaded = true;
        error = null;
      });
    } catch (e) {
      if (mounted) setState(() => error = e);
    }
  }

  ZosBusLine? get line {
    for (final l in lines) {
      if (l.id == selected) return l;
    }
    return null;
  }

  void pick(ZosBusLine value) {
    final again = selected == value.id;
    setState(() => selected = again ? null : value.id);
    if (again || value.stations.length < 2) return;
    try {
      map.fitCamera(
        CameraFit.coordinates(
          coordinates: [
            for (final s in [...value.stations, ...value.backStations]) s.point,
          ],
          padding: const EdgeInsets.all(48),
          maxZoom: 16,
        ),
      );
    } catch (_) {
      // The map is not drawn yet; it stays where it is.
    }
  }

  @override
  Widget build(BuildContext context) {
    final chosen = line;
    final shown = chosen == null ? lines : [chosen];
    return ZosMapPanel(
      map: Stack(
        children: [
          ZosMap(
            controller: map,
            tileProvider: widget.tileProvider,
            routes: [
              for (final l in lines)
                ...zosLineRoutes(l, faded: chosen != null && l.id != chosen.id),
            ],
            markers: [
              for (final l in shown)
                for (final (i, s) in l.stations.indexed)
                  zosStationPin(s, i, l.stations.length),
              for (final spot in live)
                if (chosen == null || spot.lineId == chosen.id) zosBusPin(spot),
            ],
          ),
          const PositionedDirectional(
            start: 10,
            top: 10,
            child: ZosBusLegend(),
          ),
        ],
      ),
      panel: ListView(
        key: const ValueKey('zos-customer-bus-list'),
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        children: [
          Text(
            context.zos('busLines'),
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            context.zos('customerBusNote'),
            style: TextStyle(color: context.zosMuted),
          ),
          const SizedBox(height: 12),
          if (error != null) ...[
            ZosNotice(zosReason(context, error!), error: true),
            ZosButton(
              outlined: true,
              label: context.zos('tryAgain'),
              onPressed: read,
            ),
          ],
          if (loaded && lines.isEmpty) Text(context.zos('noLinesForCustomers')),
          for (final l in lines) _lineTile(context, l),
        ],
      ),
    );
  }

  Widget _lineTile(BuildContext context, ZosBusLine l) {
    final open = l.id == selected;
    final moving = [
      for (final spot in live)
        if (spot.lineId == l.id) spot,
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: open ? context.zosSelected : context.zosSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: open ? context.zosInk : context.zosLine,
            width: 2,
          ),
        ),
        child: InkWell(
          key: ValueKey('zos-customer-line-${l.id}'),
          borderRadius: BorderRadius.circular(14),
          onTap: () => pick(l),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.directions_bus),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        l.name,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Icon(open ? Icons.expand_less : Icons.expand_more),
                  ],
                ),
                const SizedBox(height: 4),
                Text('${l.stations.first.name} ⇄ ${l.stations.last.name}'),
                Text(
                  l.fare == null
                      ? context.zos('busFareUnset')
                      : context
                            .zos('busFareEach')
                            .replaceAll(
                              '{fare}',
                              '${money(l.fare!)} ${l.fareCurrency}',
                            ),
                  key: ValueKey('zos-customer-line-fare-${l.id}'),
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: l.fare == null ? context.zosMuted : context.zosInk,
                  ),
                ),
                Text(
                  l.buses > 0
                      ? context
                            .zos('busesWorking')
                            .replaceAll('{n}', '${l.buses}')
                      : context.zos('noBusWorking'),
                  style: TextStyle(color: context.zosMuted),
                ),
                if (moving.isNotEmpty)
                  Text(
                    context
                        .zos('busesOnMap')
                        .replaceAll('{n}', '${moving.length}'),
                    key: ValueKey('zos-customer-line-live-${l.id}'),
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                if (open)
                  for (final spot in moving)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(
                        children: [
                          Icon(
                            Icons.directions_bus,
                            color: spot.going
                                ? ZosColors.busGoing
                                : ZosColors.busBack,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${context.zos('busHere').replaceAll('{number}', spot.number)} · ${context.zos(spot.going ? 'goingTo' : 'comingBackTo').replaceAll('{name}', spot.going ? l.stations.last.name : l.backStations.last.name)}',
                              style: TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
                if (open) ...[
                  const SizedBox(height: 10),
                  for (final (i, s) in l.stations.indexed)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          SizedBox.square(
                            dimension: 34,
                            child: ZosStationBadge(
                              index: i,
                              count: l.stations.length,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(s.name, style: TextStyle(fontSize: 16)),
                          ),
                          if (i == 0)
                            Text(
                              context.zos('firstStation'),
                              style: TextStyle(color: context.zosMuted),
                            ),
                          if (i == l.stations.length - 1)
                            Text(
                              context.zos('finalStation'),
                              style: TextStyle(color: context.zosMuted),
                            ),
                        ],
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
