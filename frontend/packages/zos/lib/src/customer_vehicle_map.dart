import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'client.dart';
import 'place_picker.dart';
import 'strings.dart';
import 'models.dart';
import 'vehicle_models_page.dart';
import 'vehicle_surface.dart';
import 'zos_map.dart';
import 'theme.dart';

/// One shared map state feeds both the 3D renderer and the native 2D fallback.
class CustomerVehicleMap extends StatefulWidget {
  const CustomerVehicleMap({
    super.key,
    required this.client,
    required this.controller,
    required this.markers,
    required this.onTap,
    required this.pins,
    this.route,
    this.tileProvider,
    this.onPlace,
    this.pickingFrom = false,
    this.focusPoint,
    this.focusRevision = 0,
  });
  final ZosClient client;
  final MapController controller;
  final List<Marker> markers;
  final List<Map<String, dynamic>> pins;
  final ValueChanged<LatLng> onTap;
  final ZosRoadRoute? route;
  final TileProvider? tileProvider;
  final ValueChanged<MapPlaceSelection>? onPlace;
  final bool pickingFrom;
  final LatLng? focusPoint;
  final int focusRevision;
  @override
  State<CustomerVehicleMap> createState() => _CustomerVehicleMapState();
}

class _CustomerVehicleMapState extends State<CustomerVehicleMap>
    with SingleTickerProviderStateMixin {
  List<Map<String, dynamic>> cars = [];
  Map<String, Map<String, dynamic>> previous = {};
  late final AnimationController motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );
  Timer? timer;
  bool reading = false;
  DateTime? received;
  @override
  void initState() {
    super.initState();
    read();
    timer = Timer.periodic(const Duration(seconds: 3), (_) => read());
  }

  @override
  void dispose() {
    timer?.cancel();
    motion.dispose();
    super.dispose();
  }

  Map<String, dynamic> interpolate(Map<String, dynamic> car) {
    final old = previous[car['id']];
    if (old == null) return car;
    final a = (old['lat'] as num).toDouble(),
        b = (old['lng'] as num).toDouble(),
        lat = (car['lat'] as num).toDouble(),
        lng = (car['lng'] as num).toDouble();
    if ((lat - a).abs() + (lng - b).abs() > .004) return car;
    final h = (old['heading'] as num?)?.toDouble() ?? 0,
        heading = (car['heading'] as num?)?.toDouble() ?? 0;
    return {
      ...car,
      'lat': a + (lat - a) * motion.value,
      'lng': b + (lng - b) * motion.value,
      'heading': h + ((heading - h + 540) % 360 - 180) * motion.value,
    };
  }

  Future<void> read() async {
    if (reading) return;
    reading = true;
    try {
      final data = await widget.client.call('/zos/customer/cars');
      if (mounted && data is Map && data['cars'] is List) {
        final old = {for (final c in cars) '${c['id']}': interpolate(c)};
        setState(() {
          previous = old;
          cars = (data['cars'] as List)
              .whereType<Map>()
              .map((c) => Map<String, dynamic>.from(c))
              .where((c) => c['lat'] is num && c['lng'] is num)
              .toList();
          received = DateTime.now();
        });
        motion.forward(from: 0);
      }
    } catch (_) {
      if (mounted &&
          received != null &&
          DateTime.now().difference(received!).inSeconds > 120) {
        setState(() => cars = []);
      }
    } finally {
      reading = false;
    }
  }

  Marker carMarker(Map<String, dynamic> car) {
    final c = interpolate(car), v = c['vehicle'], m = v?['model'];
    final color = '${v?['color'] ?? '#F5F5F5'}';
    final coloredIcon = m?['color_icons']?[color];
    final icon = coloredIcon ?? m?['assets']?['map_icon'];
    final image = Image.network(
      vehicleAssetUrl(
        widget.client.base,
        icon?['url'] ?? '/api/zos/vehicle-renderer/default-car.png',
      ),
      width: 30,
      height: 48,
      errorBuilder: (_, _, _) =>
          Icon(Icons.local_taxi, color: vehicleColor(color), size: 30),
    );
    return Marker(
      point: LatLng((c['lat'] as num).toDouble(), (c['lng'] as num).toDouble()),
      width: 180,
      height: 94,
      child: Column(
        children: [
          Transform.rotate(
            angle: ((c['heading'] as num?)?.toDouble() ?? 0) * math.pi / 180,
            child: coloredIcon == null
                ? ColorFiltered(
                    colorFilter: ColorFilter.mode(
                      vehicleColor(color),
                      BlendMode.modulate,
                    ),
                    child: image,
                  )
                : image,
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
            decoration: BoxDecoration(
              color: context.zosSurface,
              borderRadius: BorderRadius.circular(5),
            ),
            child: Column(
              children: [
                Text(
                  m == null
                      ? '${c['car']}'
                      : '${vehicleTitle(Map<String, dynamic>.from(m))} · ${context.zosLabel(v['color_name'] ?? '')}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 10),
                ),
                Text(
                  '${c['plate']}',
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fallback = AnimatedBuilder(
      animation: motion,
      builder: (context, _) => ZosMap(
        showSearch: false,
        controller: widget.controller,
        tileProvider: widget.tileProvider,
        minZoom: 8,
        onTap: widget.onTap,
        markers: [...widget.markers, ...cars.map(carMarker)],
        routes: [
          if (widget.route != null)
            Polyline(
              points: widget.route!.points,
              strokeWidth: 6,
              color: context.isTaxiu ? context.zosInk : const Color(0xff167adc),
              borderColor: Colors.white,
              borderStrokeWidth: 2,
            ),
        ],
      ),
    );
    if (widget.tileProvider != null) return fallback;
    return Column(
      children: [
        MapSearchBar(
          base: widget.client.base,
          client: widget.client.client,
          pickup: widget.pickingFrom,
          initialPoint: widget.focusPoint,
          onSelected: (place) {
            if (widget.onPlace != null) {
              widget.onPlace!(place);
            } else {
              widget.onTap(place.point);
            }
          },
        ),
        Expanded(
          child: VehicleSurface(
            base: widget.client.base,
            mode: 'map',
            state: {
              if (widget.focusPoint case final point?)
                'focus': [point.longitude, point.latitude],
              'focusRevision': widget.focusRevision,
              'cars': cars,
              'pins': widget.pins,
              'route':
                  widget.route?.points
                      .map((p) => [p.longitude, p.latitude])
                      .toList() ??
                  [],
            },
            onTap: (lat, lng) => widget.onTap(LatLng(lat, lng)),
            fallback: fallback,
          ),
        ),
      ],
    );
  }
}
