import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'bus_lines_page.dart' show zosBusPin, zosLineRoutes;
import 'live_feed.dart';
import 'models.dart';
import 'strings.dart';
import 'theme.dart';
import 'zos_map.dart';

/// All saved bus routes and current bus GPS positions, without taxi markers
/// or numbered station pins. Route editing stays on the Bus lines page.
class BusLiveMapPage extends StatefulWidget {
  const BusLiveMapPage({
    super.key,
    required this.call,
    this.tileProvider,
    this.interval = const Duration(seconds: 5),
  });

  final ZosCall call;
  final TileProvider? tileProvider;
  final Duration interval;

  @override
  State<BusLiveMapPage> createState() => _BusLiveMapPageState();
}

class _BusLiveMapPageState extends State<BusLiveMapPage> {
  List<ZosBusLine> lines = [];
  List<ZosBusInfo> buses = [];
  Timer? timer;
  bool reading = false;
  bool loaded = false;
  Object? error;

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
      final data = await widget.call('/zos/bus-lines');
      if (!mounted) return;
      if (data is! Map || data['lines'] is! List || data['buses'] is! List) {
        throw const FormatException('Invalid bus map response');
      }
      final nextLines = [
        for (final row in data['lines'] as List)
          if (ZosBusLine.fromJson(row) case final line?) line,
      ];
      final nextBuses = [
        for (final row in data['buses'] as List)
          if (ZosBusInfo.fromJson(row) case final bus?) bus,
      ];
      setState(() {
        lines = nextLines;
        buses = nextBuses;
        loaded = true;
        error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        error = e;
        // Keep saved routes, but do not present old positions as live GPS.
        buses = [];
      });
    } finally {
      reading = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final lineRoutes = {for (final line in lines) line: zosLineRoutes(line)};
    final live = [
      for (final bus in buses)
        if (bus.status == 'active' && bus.live != null) bus.live!,
    ];
    final status = error != null
        ? 'busMapOffline'
        : !loaded
        ? 'connecting'
        : lines.isEmpty && live.isEmpty
        ? 'noLines'
        : live.isEmpty
        ? 'noLiveBuses'
        : null;
    return Stack(
      key: const ValueKey('zos-bus-live-map'),
      children: [
        ZosMap(
          tileProvider: widget.tileProvider,
          routes: [for (final routes in lineRoutes.values) ...routes],
          markers: [
            for (final entry in lineRoutes.entries)
              if (entry.value.isNotEmpty && entry.key.name.trim().isNotEmpty)
                for (final (direction, route) in entry.value.indexed)
                  for (final (index, point) in busLineLabelPoints(
                    route.points,
                  ).indexed)
                    _lineNameMarker(entry.key, point, direction, index),
            for (final spot in live) zosBusPin(spot),
          ],
        ),
        PositionedDirectional(
          start: 16,
          end: 16,
          top: 16,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _MapLabel(
                    dark: true,
                    child: Text(
                      context.zos('busLiveMap'),
                      style: const TextStyle(
                        color: ZosColors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (loaded && error == null)
                    _MapLabel(
                      child: Text(
                        context
                            .zos('liveBusCount')
                            .replaceAll('{count}', '${live.length}'),
                        key: const ValueKey('zos-live-bus-count'),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              _MapLabel(
                child: Wrap(
                  spacing: 20,
                  runSpacing: 8,
                  children: [
                    for (final (color, label) in [
                      (ZosColors.busGoing, 'legendGoing'),
                      (ZosColors.busBack, 'legendBack'),
                    ])
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.horizontal_rule, color: color),
                          const SizedBox(width: 8),
                          Flexible(child: Text(context.zos(label))),
                        ],
                      ),
                  ],
                ),
              ),
              if (status != null) ...[
                const SizedBox(height: 12),
                _MapLabel(
                  child: Text(
                    context.zos(status),
                    key: const ValueKey('zos-bus-map-status'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Label the route at its start and every 3,000 metres of road travelled.
/// Distances carry across bends and repeated vertices, independently of zoom.
List<LatLng> busLineLabelPoints(List<LatLng> points) {
  if (points.isEmpty) return const [];
  const distance = Distance(roundResult: false);
  final labels = [points.first];
  var travelled = 0.0;
  var nextLabel = 3000.0;
  for (var i = 1; i < points.length; i++) {
    final a = points[i - 1], b = points[i];
    final length = distance(a, b);
    if (length <= 0) continue;
    while (nextLabel <= travelled + length) {
      final t = (nextLabel - travelled) / length;
      labels.add(
        LatLng(
          a.latitude + (b.latitude - a.latitude) * t,
          a.longitude + (b.longitude - a.longitude) * t,
        ),
      );
      nextLabel += 3000;
    }
    travelled += length;
  }
  return labels;
}

Marker _lineNameMarker(
  ZosBusLine line,
  LatLng point,
  int direction,
  int index,
) => Marker(
  key: ValueKey('zos-bus-line-label-${line.id}-$direction-$index'),
  point: point,
  width: 210,
  height: 64,
  alignment: direction == 0 ? Alignment.topCenter : Alignment.bottomCenter,
  rotate: true,
  child: IgnorePointer(
    child: Padding(
      padding: direction == 0
          ? const EdgeInsets.only(bottom: 10)
          : const EdgeInsets.only(top: 10),
      child: Align(
        alignment: direction == 0
            ? Alignment.bottomCenter
            : Alignment.topCenter,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: ZosColors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: direction == 0 ? ZosColors.busGoing : ZosColors.busBack,
              width: 1.5,
            ),
            boxShadow: const [
              BoxShadow(color: Color(0x33000000), blurRadius: 4),
            ],
          ),
          child: Text(
            line.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: ZosColors.black,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    ),
  ),
);

class _MapLabel extends StatelessWidget {
  const _MapLabel({required this.child, this.dark = false});

  final Widget child;
  final bool dark;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    decoration: BoxDecoration(
      color: dark ? ZosColors.black : context.zosSurface,
      borderRadius: BorderRadius.circular(12),
    ),
    child: child,
  );
}
