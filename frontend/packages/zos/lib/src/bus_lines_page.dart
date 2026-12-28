import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'frame.dart';
import 'live_feed.dart';
import 'models.dart';
import 'strings.dart';
import 'theme.dart';
import 'zos_map.dart';

/// Bus lines: each line has stations from the first to the final
/// destination. On the map the way there is blue and the way back orange.
/// Only accounts with edit_buses (the owner) add and change lines and buses.
class BusLinesPage extends StatefulWidget {
  const BusLinesPage({
    super.key,
    required this.call,
    this.canEdit = false,
    this.tileProvider,
    this.interval = const Duration(seconds: 5),
  });

  final ZosCall call;
  final bool canEdit;
  final TileProvider? tileProvider;

  /// How often moving buses are read again.
  final Duration interval;

  @override
  State<BusLinesPage> createState() => _BusLinesPageState();
}

/// A line being made or changed.
class _Draft {
  _Draft({
    this.id,
    String name = '',
    List<ZosStation> stations = const [],
    List<ZosStation> returningStations = const [],
  }) : name = TextEditingController(text: name),
       going = [
         for (final s in stations)
           (TextEditingController(text: s.name), s.point),
       ],
       back = [
         for (final s in returningStations)
           (TextEditingController(text: s.name), s.point),
       ];

  final int? id;
  final TextEditingController name;
  final List<(TextEditingController, LatLng)> going;
  final List<(TextEditingController, LatLng)> back;
  bool returning = false;
  bool working = true;
  final roads = <List<LatLng>?>[null, null];
  final routing = [false, false];
  final routeFailed = [false, false];
  final routeRevision = [0, 0];
  final routeTimers = <Timer?>[null, null];
  int get direction => returning ? 1 : 0;

  List<(TextEditingController, LatLng)> get stations =>
      returning ? back : going;
  List<ZosStation> get points => named(stations);
  List<ZosStation> named(List<(TextEditingController, LatLng)> items) => [
    for (final (name, point) in items) ZosStation(name.text.trim(), point),
  ];

  List<Polyline> get routes => [
    if (going.length >= 2)
      Polyline(
        points: roads[0] ?? [for (final s in going) s.$2],
        pattern: roads[0] == null
            ? StrokePattern.dashed(segments: const [8, 6])
            : const StrokePattern.solid(),
        strokeWidth: 6,
        color: ZosColors.busGoing,
      ),
    if (back.length >= 2)
      Polyline(
        points: roads[1] ?? [for (final s in back) s.$2],
        pattern: roads[1] == null
            ? StrokePattern.dashed(segments: const [8, 6])
            : const StrokePattern.solid(),
        strokeWidth: 6,
        color: ZosColors.busBack,
      ),
  ];

  void dispose() {
    for (final timer in routeTimers) {
      timer?.cancel();
    }
    name.dispose();
    for (final (c, _) in [...going, ...back]) {
      c.dispose();
    }
  }
}

class _BusLinesPageState extends State<BusLinesPage> {
  final map = MapController();
  List<ZosBusLine> lines = [];
  List<ZosBusInfo> buses = [];
  bool loaded = false;
  Object? error;
  int? selected;
  _Draft? draft;
  bool saving = false;
  String? problem;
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
    draft?.dispose();
    super.dispose();
  }

  Future<void> read() async {
    try {
      final data = await widget.call('/zos/bus-lines');
      if (!mounted) return;
      setState(() {
        lines = [
          for (final row
              in data is Map && data['lines'] is List
                  ? data['lines'] as List
                  : const [])
            if (ZosBusLine.fromJson(row) case final line?) line,
        ];
        buses = [
          for (final row
              in data is Map && data['buses'] is List
                  ? data['buses'] as List
                  : const [])
            if (ZosBusInfo.fromJson(row) case final bus?) bus,
        ];
        if (!lines.any((l) => l.id == selected)) {
          selected = lines.isEmpty ? null : lines.first.id;
        }
        loaded = true;
        error = null;
      });
    } catch (e) {
      if (mounted) setState(() => error = e);
    }
  }

  void say(String text) => ScaffoldMessenger.maybeOf(
    context,
  )?.showSnackBar(SnackBar(content: ZosText(text)));

  ZosBusLine? get line {
    for (final l in lines) {
      if (l.id == selected) return l;
    }
    return null;
  }

  /// The stations on the map: the draft while editing, else the chosen line.
  List<ZosStation> get shown => draft?.points ?? line?.stations ?? const [];

  void startDraft([ZosBusLine? from]) {
    draft?.dispose();
    setState(() {
      problem = null;
      draft = _Draft(
        id: from?.id,
        name: from?.name ?? '',
        stations: from?.stations ?? const [],
        returningStations: from?.backStations ?? const [],
      )..working = from == null || from.status == 'active';
      draft!.roads[0] = from?.roadGoing;
      draft!.roads[1] = from?.roadBack;
    });
    for (var direction = 0; direction < 2; direction++) {
      if (draft!.roads[direction] == null) scheduleRoad(draft!, direction);
    }
  }

  void scheduleRoad(_Draft d, int direction) {
    d.routeTimers[direction]?.cancel();
    final revision = ++d.routeRevision[direction];
    final stops = direction == 0 ? d.going : d.back;
    setState(() {
      d.roads[direction] = null;
      d.routeFailed[direction] = false;
      d.routing[direction] = stops.length >= 2;
    });
    if (stops.length < 2) return;
    final points = [
      for (final s in stops) {'lat': s.$2.latitude, 'lng': s.$2.longitude},
    ];
    d.routeTimers[direction] = Timer(const Duration(milliseconds: 350), () {
      unawaited(previewRoad(d, direction, revision, points));
    });
  }

  Future<void> previewRoad(
    _Draft d,
    int direction,
    int revision,
    List<Map<String, double>> points,
  ) async {
    bool current() =>
        mounted &&
        identical(draft, d) &&
        d.routeRevision[direction] == revision;
    try {
      final data = await widget.call(
        '/zos/bus-lines/preview-route',
        method: 'POST',
        body: {'points': points},
      );
      if (!current()) return;
      final rows = data is Map ? data['path'] : null;
      if (rows is! List || rows.length < 2) {
        throw const FormatException('Missing road path');
      }
      final path = <LatLng>[];
      for (final row in rows) {
        if (row is! List ||
            row.length != 2 ||
            row[0] is! num ||
            row[1] is! num) {
          throw const FormatException('Invalid road point');
        }
        final lat = (row[0] as num).toDouble();
        final lng = (row[1] as num).toDouble();
        if (!lat.isFinite ||
            !lng.isFinite ||
            lat.abs() > 90 ||
            lng.abs() > 180) {
          throw const FormatException('Invalid road coordinates');
        }
        path.add(LatLng(lat, lng));
      }
      setState(() => d.roads[direction] = path);
    } catch (_) {
      if (current()) setState(() => d.routeFailed[direction] = true);
    } finally {
      if (current()) setState(() => d.routing[direction] = false);
    }
  }

  void endDraft() {
    draft?.dispose();
    setState(() {
      draft = null;
      problem = null;
    });
  }

  void addStation(LatLng point) {
    final d = draft;
    if (d == null || saving) return;
    setState(() {
      d.stations.add((
        TextEditingController(
          text: context
              .zos('stationN')
              .replaceAll('{n}', '${d.stations.length + 1}'),
        ),
        point,
      ));
      problem = null;
    });
    scheduleRoad(d, d.direction);
  }

  void moveStation(int index, int by) {
    final d = draft!;
    final to = index + by;
    if (to < 0 || to >= d.stations.length) return;
    setState(() {
      final item = d.stations.removeAt(index);
      d.stations.insert(to, item);
    });
    scheduleRoad(d, d.direction);
  }

  void removeStation(int index) {
    final d = draft!;
    setState(() => d.stations.removeAt(index).$1.dispose());
    scheduleRoad(d, d.direction);
  }

  String? validateStations(List<(TextEditingController, LatLng)> stations) =>
      stations.length < 2
      ? 'lineNeedsStations'
      : stations.any((s) => s.$1.text.trim().isEmpty)
      ? 'stationNeedsName'
      : null;

  void nextDirection() {
    final d = draft!;
    final key = d.name.text.trim().isEmpty
        ? 'lineNeedsName'
        : validateStations(d.going);
    if (key != null) {
      setState(() => problem = context.zos(key));
      return;
    }
    setState(() {
      if (d.back.isEmpty) {
        final end = d.going.last;
        d.back.add((TextEditingController(text: end.$1.text), end.$2));
      }
      d.returning = true;
      problem = null;
    });
  }

  Future<void> saveDraft() async {
    final d = draft;
    if (d == null || saving) return;
    final name = d.name.text.trim();
    final problemKey = name.isEmpty
        ? 'lineNeedsName'
        : validateStations(d.going) ?? validateStations(d.back);
    if (problemKey != null) {
      return setState(() => problem = context.zos(problemKey));
    }
    setState(() {
      saving = true;
      problem = null;
    });
    try {
      final data = await widget.call(
        d.id == null ? '/zos/bus-lines' : '/zos/bus-lines/${d.id}',
        method: d.id == null ? 'POST' : 'PUT',
        body: {
          'name': name,
          'status': d.working ? 'active' : 'stopped',
          'stations': [for (final s in d.named(d.going)) s.toJson()],
          'return_stations': [for (final s in d.named(d.back)) s.toJson()],
        },
      );
      if (!mounted) return;
      final saved = ZosBusLine.fromJson(data);
      say(context.zos('lineSaved').replaceAll('{name}', name));
      endDraft();
      selected = saved?.id ?? selected;
      await read();
    } catch (e) {
      if (mounted) setState(() => problem = zosReason(context, e));
    }
    if (mounted) setState(() => saving = false);
  }

  Future<bool> ask(String title, String note) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: ZosText(title),
          content: ZosText(note),
          actions: [
            TextButton(
              key: const ValueKey('zos-bus-ask-no'),
              onPressed: () => Navigator.pop(dialog, false),
              child: Text(dialog.zos('close')),
            ),
            FilledButton(
              key: const ValueKey('zos-bus-ask-yes'),
              onPressed: () => Navigator.pop(dialog, true),
              style: FilledButton.styleFrom(
                backgroundColor: ZosColors.black,
                foregroundColor: ZosColors.white,
              ),
              child: Text(dialog.zos('delete')),
            ),
          ],
        ),
      ) ==
      true;

  Future<void> remove(String path, String title, String note) async {
    if (!await ask(title, note) || !mounted) return;
    try {
      await widget.call(path, method: 'DELETE');
    } catch (e) {
      if (mounted) {
        say('${context.zos('actionFailed')}: ${zosReason(context, e)}');
      }
    }
    await read();
  }

  Future<void> findRoads(ZosBusLine l) async {
    try {
      await widget.call('/zos/bus-lines/${l.id}/roads', method: 'POST');
      if (mounted) {
        say(context.zos('roadsFound').replaceAll('{name}', l.name));
      }
    } catch (e) {
      if (mounted) {
        say('${context.zos('actionFailed')}: ${zosReason(context, e)}');
      }
    }
    await read();
  }

  Future<void> editBus([ZosBusInfo? bus]) async {
    final body = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => _BusDialog(bus: bus, lines: lines),
    );
    if (body == null || !mounted) return;
    try {
      await widget.call(
        bus == null ? '/zos/buses' : '/zos/buses/${bus.id}',
        method: bus == null ? 'POST' : 'PUT',
        body: body,
      );
      if (mounted) {
        say(
          context.zos('busSaved').replaceAll('{number}', '${body['number']}'),
        );
      }
    } catch (e) {
      if (mounted) {
        say('${context.zos('actionFailed')}: ${zosReason(context, e)}');
      }
    }
    await read();
  }

  void pick(ZosBusLine value) {
    setState(() => selected = value.id);
    if (value.stations.length >= 2) {
      map.fitCamera(
        CameraFit.coordinates(
          coordinates: [
            for (final s in [...value.stations, ...value.backStations]) s.point,
          ],
          padding: const EdgeInsets.all(60),
          maxZoom: 16,
        ),
      );
    } else if (value.stations.isNotEmpty) {
      map.move(value.stations.first.point, 15);
    }
  }

  @override
  Widget build(BuildContext context) {
    final stations = shown;
    final mapView = Stack(
      children: [
        ZosMap(
          controller: map,
          tileProvider: widget.tileProvider,
          onTap: draft == null ? null : addStation,
          routes:
              draft?.routes ?? (line == null ? const [] : zosLineRoutes(line!)),
          markers: [
            for (final (i, s) in stations.indexed)
              zosStationPin(s, i, stations.length),
            if (draft == null)
              for (final b in buses)
                if (b.live case final spot?
                    when line == null || b.lineId == line!.id)
                  zosBusPin(spot),
          ],
        ),
        PositionedDirectional(start: 12, top: 12, child: const ZosBusLegend()),
        if (draft != null)
          PositionedDirectional(
            start: 12,
            bottom: 12,
            end: 140,
            child: Container(
              key: const ValueKey('zos-bus-tap-hint'),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: ZosColors.black,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                context.zos('tapForStation'),
                style: const TextStyle(
                  color: ZosColors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
      ],
    );
    final panel = draft != null ? _editor(context) : _lists(context);
    return LayoutBuilder(
      builder: (context, size) {
        if (size.maxWidth >= 1000) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(width: 460, child: panel),
              Expanded(child: mapView),
            ],
          );
        }
        return Column(
          children: [
            SizedBox(
              height: math.min(380, size.maxHeight * 0.45),
              child: mapView,
            ),
            Expanded(child: panel),
          ],
        );
      },
    );
  }

  Widget _lists(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(28, 28, 28, 40),
    children: [
      Text(
        context.zos('busLines'),
        style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 6),
      Text(
        context.zos(widget.canEdit ? 'busLinesNote' : 'busLinesViewNote'),
        style: TextStyle(fontSize: 16, color: context.zosMuted),
      ),
      const SizedBox(height: 16),
      if (error != null) ZosNotice(zosReason(context, error!), error: true),
      if (widget.canEdit)
        ZosButton(
          key: const ValueKey('zos-line-new'),
          icon: Icons.add_road,
          label: context.zos('newLine'),
          onPressed: () => startDraft(),
        ),
      const SizedBox(height: 12),
      if (loaded && lines.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(context.zos('noLines')),
        ),
      for (final l in lines) _lineCard(context, l),
      const SizedBox(height: 28),
      Wrap(
        spacing: 12,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            context.zos('buses'),
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
          ),
          if (widget.canEdit)
            OutlinedButton.icon(
              key: const ValueKey('zos-bus-new'),
              onPressed: () => editBus(),
              icon: const Icon(Icons.directions_bus),
              label: Text(context.zos('addBus')),
              style: OutlinedButton.styleFrom(
                foregroundColor: context.zosInk,
                side: BorderSide(color: context.zosInk, width: 2),
                minimumSize: const Size(0, 44),
              ),
            ),
        ],
      ),
      const SizedBox(height: 4),
      Text(context.zos('busesNote'), style: TextStyle(color: context.zosMuted)),
      const SizedBox(height: 8),
      if (loaded && buses.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(context.zos('noBuses')),
        ),
      for (final b in buses) _busRow(context, b),
    ],
  );

  Widget _lineCard(BuildContext context, ZosBusLine l) {
    final chosen = l.id == selected;
    final route = l.stations.isEmpty
        ? ''
        : '${l.stations.first.name} → ${l.stations.last.name}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: chosen ? context.zosSelected : context.zosSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: chosen ? context.zosInk : context.zosLine,
            width: 2,
          ),
        ),
        child: InkWell(
          key: ValueKey('zos-line-${l.id}'),
          borderRadius: BorderRadius.circular(14),
          onTap: () => pick(l),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l.name,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (route.isNotEmpty) Text(route),
                      Text(
                        context
                            .zos('lineFacts')
                            .replaceAll('{stations}', '${l.stations.length}')
                            .replaceAll('{km}', l.km.toStringAsFixed(1))
                            .replaceAll('{buses}', '${l.buses}'),
                        style: TextStyle(color: context.zosMuted),
                      ),
                      if (l.status != 'active')
                        Text(
                          context.zos('lineStopped'),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      if (!l.onRoads && l.stations.length >= 2) ...[
                        Text(
                          context.zos('roadNotFound'),
                          key: ValueKey('zos-line-straight-${l.id}'),
                          style: TextStyle(color: context.zosMuted),
                        ),
                        if (widget.canEdit)
                          TextButton.icon(
                            key: ValueKey('zos-line-roads-${l.id}'),
                            icon: const Icon(Icons.route_outlined),
                            label: Text(context.zos('findRoads')),
                            onPressed: () => findRoads(l),
                          ),
                      ],
                    ],
                  ),
                ),
                if (widget.canEdit) ...[
                  IconButton(
                    key: ValueKey('zos-line-edit-${l.id}'),
                    tooltip: context.zos('edit'),
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () => startDraft(l),
                  ),
                  IconButton(
                    key: ValueKey('zos-line-delete-${l.id}'),
                    tooltip: context.zos('delete'),
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => remove(
                      '/zos/bus-lines/${l.id}',
                      context.zos('deleteLineAsk').replaceAll('{name}', l.name),
                      context.zos('deleteLineNote'),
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

  Widget _busRow(BuildContext context, ZosBusInfo b) => Container(
    key: ValueKey('zos-bus-${b.number}'),
    padding: const EdgeInsets.symmetric(vertical: 10),
    decoration: BoxDecoration(
      border: Border(top: BorderSide(color: context.zosLine)),
    ),
    child: Row(
      children: [
        const Icon(Icons.directions_bus, size: 30),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${b.number} · ${b.plate}',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(b.lineName ?? context.zos('noLine')),
              if (b.driverName.isNotEmpty || b.driverPhone.isNotEmpty)
                Text(
                  [
                    b.driverName,
                    b.driverPhone,
                  ].where((t) => t.isNotEmpty).join(' · '),
                  style: TextStyle(color: context.zosMuted),
                ),
              if (b.status != 'active')
                Text(
                  context.zos('busStopped'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                )
              else
                Row(
                  key: ValueKey('zos-bus-gps-${b.number}'),
                  children: [
                    Icon(
                      b.live != null ? Icons.gps_fixed : Icons.gps_off,
                      size: 16,
                      color: b.live == null
                          ? context.zosMuted
                          : b.live!.going
                          ? ZosColors.busGoing
                          : ZosColors.busBack,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        context.zos(
                          b.live != null
                              ? 'busLiveNow'
                              : b.gpsLink
                              ? 'busGpsOff'
                              : 'busNoGpsLink',
                        ),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
        if (widget.canEdit) ...[
          IconButton(
            key: ValueKey('zos-bus-link-${b.number}'),
            tooltip: context.zos('gpsLink'),
            icon: const Icon(Icons.share_location_outlined),
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => _GpsLinkDialog(call: widget.call, bus: b),
            ).then((_) => read()),
          ),
          IconButton(
            key: ValueKey('zos-bus-edit-${b.number}'),
            tooltip: context.zos('edit'),
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => editBus(b),
          ),
          IconButton(
            key: ValueKey('zos-bus-delete-${b.number}'),
            tooltip: context.zos('delete'),
            icon: const Icon(Icons.delete_outline),
            onPressed: () => remove(
              '/zos/buses/${b.id}',
              context.zos('deleteBusAsk').replaceAll('{number}', b.number),
              context.zos('deleteBusNote'),
            ),
          ),
        ],
      ],
    ),
  );

  Widget _editor(BuildContext context) {
    final d = draft!;
    return ListView(
      key: const ValueKey('zos-line-editor'),
      padding: const EdgeInsets.fromLTRB(28, 28, 28, 40),
      children: [
        Text(
          context.zos(d.id == null ? 'newLine' : 'editLine'),
          style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        Text(
          context.zos(d.returning ? 'drawBackNote' : 'drawGoingNote'),
          style: TextStyle(fontSize: 16, color: context.zosMuted),
        ),
        Text(
          context.zos('automaticRoads'),
          style: TextStyle(fontSize: 16, color: context.zosMuted),
        ),
        if (d.routing[d.direction])
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              context.zos('findingRoadRoute'),
              key: const ValueKey('zos-road-preview-loading'),
            ),
          ),
        if (d.routeFailed[d.direction]) ...[
          ZosNotice(context.zos('roadPreviewFailed'), error: true),
          TextButton(
            key: const ValueKey('zos-road-preview-retry'),
            onPressed: saving ? null : () => scheduleRoad(d, d.direction),
            child: Text(context.zos('tryAgain')),
          ),
        ],
        const SizedBox(height: 16),
        if (problem != null) ZosNotice(problem!, error: true),
        TextField(
          key: const ValueKey('zos-line-name'),
          controller: d.name,
          enabled: !saving,
          decoration: InputDecoration(
            labelText: context.zos('lineName'),
            hintText: context.zos('lineNameHint'),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          context.zos(d.returning ? 'lineStepBack' : 'lineStepGoing'),
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        if (d.stations.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(context.zos('tapForStation')),
          ),
        for (final (i, (controller, _)) in d.stations.indexed)
          Padding(
            key: ValueKey('zos-station-row-$i'),
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                ZosStationBadge(index: i, count: d.stations.length),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    key: ValueKey('zos-station-name-$i'),
                    controller: controller,
                    enabled: !saving,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      isDense: true,
                      helperText: i == 0
                          ? context.zos('firstStation')
                          : i == d.stations.length - 1
                          ? context.zos('finalStation')
                          : null,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ),
                IconButton(
                  key: ValueKey('zos-station-up-$i'),
                  tooltip: context.zos('moveUp'),
                  icon: const Icon(Icons.arrow_upward),
                  onPressed: i == 0 || saving ? null : () => moveStation(i, -1),
                ),
                IconButton(
                  key: ValueKey('zos-station-down-$i'),
                  tooltip: context.zos('moveDown'),
                  icon: const Icon(Icons.arrow_downward),
                  onPressed: i == d.stations.length - 1 || saving
                      ? null
                      : () => moveStation(i, 1),
                ),
                IconButton(
                  key: ValueKey('zos-station-remove-$i'),
                  tooltip: context.zos('delete'),
                  icon: const Icon(Icons.close),
                  onPressed: saving ? null : () => removeStation(i),
                ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        SwitchListTile(
          key: const ValueKey('zos-line-working'),
          value: d.working,
          contentPadding: EdgeInsets.zero,
          title: Text(context.zos('lineWorks')),
          onChanged: saving ? null : (v) => setState(() => d.working = v),
        ),
        const SizedBox(height: 12),
        ZosButton(
          key: ValueKey(d.returning ? 'zos-line-save' : 'zos-line-next'),
          label: context.zos(
            saving
                ? 'saving'
                : d.returning
                ? 'saveLine'
                : 'nextComingBack',
          ),
          onPressed: saving
              ? null
              : d.returning
              ? saveDraft
              : nextDirection,
        ),
        const SizedBox(height: 10),
        if (d.returning)
          TextButton(
            key: const ValueKey('zos-line-back'),
            onPressed: saving
                ? null
                : () => setState(() {
                    d.returning = false;
                    problem = null;
                  }),
            child: Text(context.zos('editGoingRoute')),
          ),
        TextButton(
          key: const ValueKey('zos-line-cancel'),
          onPressed: saving ? null : endDraft,
          child: Text(context.zos('cancel')),
        ),
      ],
    );
  }
}

/// A line on the map: along the roads when the road path was found,
/// otherwise straight from station to station.
List<Polyline> zosLineRoutes(ZosBusLine line, {bool faded = false}) =>
    zosBusRoutes(
      [for (final s in line.stations) s.point],
      faded: faded,
      going: line.roadGoing,
      back: line.roadBack ?? [for (final s in line.backStations) s.point],
    );

/// The way there in blue and the way back in orange, side by side.
/// [going] and [back] are road paths; without them the stations are joined
/// with straight lines.
List<Polyline> zosBusRoutes(
  List<LatLng> points, {
  bool faded = false,
  List<LatLng>? going,
  List<LatLng>? back,
}) => [
  if (points.length >= 2) ...[
    Polyline(
      points: sideways(going ?? points, 14),
      strokeWidth: faded ? 4 : 6,
      color: ZosColors.busGoing.withValues(alpha: faded ? 0.45 : 1),
    ),
    Polyline(
      points: sideways(back ?? points.reversed.toList(), 14),
      strokeWidth: faded ? 4 : 6,
      color: ZosColors.busBack.withValues(alpha: faded ? 0.45 : 1),
    ),
  ],
];

/// A bus on the map now: blue going to the final station, orange coming
/// back, with its number under it.
Marker zosBusPin(ZosBusSpot spot) => Marker(
  point: spot.point,
  width: 72,
  height: 62,
  child: Builder(
    builder: (context) => Semantics(
      label: context.zos('busHere').replaceAll('{number}', spot.number),
      child: Column(
        key: ValueKey('zos-bus-pin-${spot.number}'),
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: spot.going ? ZosColors.busGoing : ZosColors.busBack,
              shape: BoxShape.circle,
              border: Border.all(color: ZosColors.white, width: 3),
              boxShadow: const [
                BoxShadow(color: Color(0x55000000), blurRadius: 6),
              ],
            ),
            child: const Icon(
              Icons.directions_bus,
              color: ZosColors.white,
              size: 22,
            ),
          ),
          if (spot.number.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 2),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: ZosColors.black,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                spot.number,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textDirection: TextDirection.ltr,
                style: const TextStyle(
                  color: ZosColors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
        ],
      ),
    ),
  ),
);

Marker zosStationPin(ZosStation s, int index, int count) => Marker(
  point: s.point,
  width: 34,
  height: 34,
  child: Semantics(
    label: s.name,
    child: ZosStationBadge(index: index, count: count),
  ),
);

/// A numbered station: blue at the first station, orange at the final one.
class ZosStationBadge extends StatelessWidget {
  const ZosStationBadge({super.key, required this.index, required this.count});
  final int index;
  final int count;

  @override
  Widget build(BuildContext context) {
    final first = index == 0;
    final last = index == count - 1 && count > 1;
    final fill = first
        ? ZosColors.busGoing
        : last
        ? ZosColors.busBack
        : ZosColors.white;
    return Container(
      width: 34,
      height: 34,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: fill,
        shape: BoxShape.circle,
        border: Border.all(color: ZosColors.black, width: 2.5),
      ),
      child: Text(
        '${index + 1}',
        style: TextStyle(
          fontWeight: FontWeight.w800,
          color: first || last ? ZosColors.white : ZosColors.black,
        ),
      ),
    );
  }
}

class ZosBusLegend extends StatelessWidget {
  const ZosBusLegend({super.key});

  @override
  Widget build(BuildContext context) => Container(
    key: const ValueKey('zos-bus-legend'),
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: context.zosSurface,
      borderRadius: BorderRadius.circular(12),
      boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 6)],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (color, key) in [
          (ZosColors.busGoing, 'legendGoing'),
          (ZosColors.busBack, 'legendBack'),
        ])
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 28,
                  height: 6,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  context.zos(key),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 28,
                child: Icon(Icons.directions_bus, size: 20),
              ),
              const SizedBox(width: 8),
              Text(
                context.zos('legendBusNow'),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// The secret GPS link for one bus driver's phone: show, copy, renew, stop.
class _GpsLinkDialog extends StatefulWidget {
  const _GpsLinkDialog({required this.call, required this.bus});
  final ZosCall call;
  final ZosBusInfo bus;

  @override
  State<_GpsLinkDialog> createState() => _GpsLinkDialogState();
}

class _GpsLinkDialogState extends State<_GpsLinkDialog> {
  String? linkKey;
  bool loading = true;
  bool busy = false;
  String? problem;

  String get path => '/zos/buses/${widget.bus.id}/gps-link';

  String link(String value) =>
      Uri.base.resolve('/KSS/bus?key=$value').toString();

  @override
  void initState() {
    super.initState();
    unawaited(run(() async => widget.call(path)));
  }

  Future<void> run(Future<dynamic> Function() work) async {
    setState(() {
      busy = true;
      problem = null;
    });
    try {
      final data = await work();
      if (mounted) {
        setState(() => linkKey = data is Map ? data['key'] as String? : null);
      }
    } catch (e) {
      if (mounted) setState(() => problem = zosReason(context, e));
    }
    if (mounted) {
      setState(() {
        busy = false;
        loading = false;
      });
    }
  }

  Future<void> copy() async {
    await Clipboard.setData(ClipboardData(text: link(linkKey!)));
    if (mounted) {
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: ZosText(context.zos('linkCopied'))));
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    key: const ValueKey('zos-gps-link-dialog'),
    title: Text(
      '${context.zos('gpsLink')} · ${widget.bus.number}',
      style: const TextStyle(fontWeight: FontWeight.w800),
    ),
    content: SizedBox(
      width: 480,
      child: loading
          ? const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(context.zos('gpsLinkNote')),
                const SizedBox(height: 14),
                if (problem != null) ZosNotice(problem!, error: true),
                if (linkKey case final value?) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: ZosColors.panel,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: SelectableText(
                      link(value),
                      key: const ValueKey('zos-gps-link-text'),
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(color: ZosColors.white),
                    ),
                  ),
                  const SizedBox(height: 12),
                  ZosButton(
                    key: const ValueKey('zos-gps-link-copy'),
                    label: context.zos('copyLink'),
                    onPressed: busy ? null : copy,
                  ),
                  const SizedBox(height: 8),
                  ZosButton(
                    key: const ValueKey('zos-gps-link-new'),
                    outlined: true,
                    label: context.zos('newGpsLink'),
                    onPressed: busy
                        ? null
                        : () => run(() => widget.call(path, method: 'POST')),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 8),
                    child: Text(
                      context.zos('newGpsLinkNote'),
                      style: TextStyle(color: context.zosMuted),
                    ),
                  ),
                  ZosButton(
                    key: const ValueKey('zos-gps-link-stop'),
                    outlined: true,
                    label: context.zos('stopGpsLink'),
                    onPressed: busy
                        ? null
                        : () => run(() => widget.call(path, method: 'DELETE')),
                  ),
                ] else
                  ZosButton(
                    key: const ValueKey('zos-gps-link-make'),
                    label: context.zos('makeGpsLink'),
                    onPressed: busy
                        ? null
                        : () => run(() => widget.call(path, method: 'POST')),
                  ),
              ],
            ),
    ),
    actions: [
      TextButton(
        key: const ValueKey('zos-gps-link-close'),
        onPressed: () => Navigator.pop(context),
        child: Text(context.zos('close')),
      ),
    ],
  );
}

/// Moves a path to the right of its travel direction by [metres], so the
/// way there and the way back sit side by side instead of on top.
List<LatLng> sideways(List<LatLng> path, double metres) {
  if (path.length < 2) return path;
  final lat0 = path.first.latitude * math.pi / 180;
  const perLat = 110540.0;
  final perLng = 111320.0 * math.cos(lat0);
  final xy = [
    for (final p in path)
      (
        (p.longitude - path.first.longitude) * perLng,
        (p.latitude - path.first.latitude) * perLat,
      ),
  ];
  (double, double) normal(int a, int b) {
    final dx = xy[b].$1 - xy[a].$1;
    final dy = xy[b].$2 - xy[a].$2;
    final length = math.sqrt(dx * dx + dy * dy);
    if (length == 0) return (0, 0);
    return (dy / length, -dx / length); // right-hand side
  }

  return [
    for (var i = 0; i < path.length; i++)
      () {
        final before = i > 0 ? normal(i - 1, i) : normal(i, i + 1);
        final after = i < path.length - 1 ? normal(i, i + 1) : before;
        var nx = before.$1 + after.$1;
        var ny = before.$2 + after.$2;
        final length = math.sqrt(nx * nx + ny * ny);
        if (length == 0) return path[i];
        nx /= length;
        ny /= length;
        return LatLng(
          path[i].latitude + ny * metres / perLat,
          path[i].longitude + nx * metres / perLng,
        );
      }(),
  ];
}

/// Add or change a bus: number, plate, its one line, and its driver.
class _BusDialog extends StatefulWidget {
  const _BusDialog({required this.bus, required this.lines});
  final ZosBusInfo? bus;
  final List<ZosBusLine> lines;

  @override
  State<_BusDialog> createState() => _BusDialogState();
}

class _BusDialogState extends State<_BusDialog> {
  final form = GlobalKey<FormState>();
  late final number = TextEditingController(text: widget.bus?.number ?? '');
  late final plate = TextEditingController(text: widget.bus?.plate ?? '');
  late final driverName = TextEditingController(
    text: widget.bus?.driverName ?? '',
  );
  late final driverPhone = TextEditingController(
    text: widget.bus?.driverPhone ?? '',
  );
  late int? lineId = widget.lines.any((l) => l.id == widget.bus?.lineId)
      ? widget.bus?.lineId
      : (widget.bus == null && widget.lines.isNotEmpty
            ? widget.lines.first.id
            : null);
  late bool working = (widget.bus?.status ?? 'active') == 'active';

  @override
  void dispose() {
    for (final c in [number, plate, driverName, driverPhone]) {
      c.dispose();
    }
    super.dispose();
  }

  void save() {
    if (!(form.currentState?.validate() ?? false)) return;
    Navigator.pop(context, {
      'number': number.text.trim(),
      'plate': plate.text.trim(),
      'line_id': lineId,
      'driver_name': driverName.text.trim(),
      'driver_phone': driverPhone.text.trim(),
      'status': working ? 'active' : 'stopped',
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.zos(widget.bus == null ? 'addBus' : 'editBus')),
    content: SizedBox(
      width: 420,
      child: Form(
        key: form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ZosField(
                fieldKey: 'bus-number',
                label: context.zos('busNumber'),
                controller: number,
              ),
              ZosField(
                fieldKey: 'bus-plate',
                label: context.zos('plate'),
                controller: plate,
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: DropdownButtonFormField<int?>(
                  key: const ValueKey('zos-bus-line'),
                  initialValue: lineId,
                  decoration: InputDecoration(
                    labelText: context.zos('busLine'),
                    helperText: context.zos('oneLineOnly'),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  items: [
                    DropdownMenuItem<int?>(
                      value: null,
                      child: Text(context.zos('noLine')),
                    ),
                    for (final l in widget.lines)
                      DropdownMenuItem<int?>(
                        key: ValueKey('zos-bus-line-${l.id}'),
                        value: l.id,
                        child: Text(l.name),
                      ),
                  ],
                  onChanged: (v) => setState(() => lineId = v),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: TextFormField(
                  errorBuilder: zosValidationError,
                  key: const ValueKey('zos-field-bus-driver'),
                  controller: driverName,
                  decoration: InputDecoration(
                    labelText: context.zos('busDriverOptional'),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: TextFormField(
                  errorBuilder: zosValidationError,
                  key: const ValueKey('zos-field-bus-driver-phone'),
                  controller: driverPhone,
                  keyboardType: TextInputType.phone,
                  textDirection: TextDirection.ltr,
                  validator: (v) {
                    final text = (v ?? '').trim();
                    if (text.isEmpty || zosPhoneOk(text)) return null;
                    return context.zos('badPhone');
                  },
                  decoration: InputDecoration(
                    labelText: context.zos('busDriverPhoneOptional'),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              SwitchListTile(
                key: const ValueKey('zos-bus-working'),
                value: working,
                contentPadding: EdgeInsets.zero,
                title: Text(context.zos('busWorks')),
                onChanged: (v) => setState(() => working = v),
              ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        key: const ValueKey('zos-bus-cancel'),
        onPressed: () => Navigator.pop(context),
        child: Text(context.zos('cancel')),
      ),
      FilledButton(
        key: const ValueKey('zos-bus-save'),
        onPressed: save,
        style: FilledButton.styleFrom(
          backgroundColor: ZosColors.yellow,
          foregroundColor: ZosColors.black,
        ),
        child: Text(context.zos('save')),
      ),
    ],
  );
}
