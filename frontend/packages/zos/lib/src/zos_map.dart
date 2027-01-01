import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'live_map_page.dart' show zakho;
import 'theme.dart';

/// A map of Zakho with the OpenStreetMap credit, for the phone pages.
class ZosMap extends StatelessWidget {
  const ZosMap({
    super.key,
    required this.markers,
    this.onTap,
    this.controller,
    this.tileProvider,
    this.lines = const [],
    this.routes = const [],
    this.minZoom = 11,
  });

  final List<Marker> markers;
  final ValueChanged<LatLng>? onTap;
  final MapController? controller;
  final TileProvider? tileProvider;
  final double minZoom;

  /// Straight lines, for example pickup to destination.
  final List<(LatLng, LatLng)> lines;

  /// Drawn lines with their own colours, for example bus lines.
  final List<Polyline> routes;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      FlutterMap(
        mapController: controller,
        options: MapOptions(
          initialCenter: zakho,
          initialZoom: 14,
          minZoom: minZoom,
          maxZoom: 19,
          backgroundColor: context.zosGround,
          onTap: onTap == null ? null : (_, point) => onTap!(point),
        ),
        children: [
          TileLayer(
            urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
            userAgentPackageName: 'com.airlink.isp_os.zos',
            tileProvider: tileProvider,
            tileBuilder: context.zosNight ? darkModeTileBuilder : null,
            maxNativeZoom: 19,
          ),
          if (routes.isNotEmpty) PolylineLayer(polylines: routes),
          if (lines.isNotEmpty)
            PolylineLayer(
              polylines: [
                for (final (a, b) in lines)
                  Polyline(
                    points: [a, b],
                    strokeWidth: 4,
                    color: context.zosInk,
                    pattern: StrokePattern.dashed(segments: const [10, 8]),
                  ),
              ],
            ),
          MarkerLayer(markers: markers),
        ],
      ),
      // OpenStreetMap asks every map to show this.
      PositionedDirectional(
        end: 8,
        bottom: 8,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: context.zosSurface,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            '©️ OpenStreetMap',
            textDirection: TextDirection.ltr,
            style: TextStyle(fontSize: 12, color: context.zosMuted),
          ),
        ),
      ),
    ],
  );
}

/// A round pin with a letter: A for pickup (black), B for destination (yellow).
Marker zosPin(
  LatLng point,
  String letter, {
  required bool pickup,
  String? label,
  bool monochrome = false,
}) => Marker(
  point: point,
  width: 48,
  height: 56,
  alignment: Alignment.topCenter,
  child: Semantics(
    label: label,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: pickup
                ? ZosColors.black
                : monochrome
                ? ZosColors.white
                : ZosColors.yellow,
            shape: BoxShape.circle,
            border: Border.all(
              color: pickup ? ZosColors.white : ZosColors.black,
              width: 3,
            ),
            boxShadow: const [
              BoxShadow(color: Color(0x40000000), blurRadius: 6),
            ],
          ),
          child: Text(
            letter,
            style: TextStyle(
              color: pickup
                  ? (monochrome ? ZosColors.white : ZosColors.yellow)
                  : ZosColors.black,
              fontWeight: FontWeight.w900,
              fontSize: 18,
            ),
          ),
        ),
        Container(
          width: 4,
          height: 12,
          color: pickup ? ZosColors.black : ZosColors.black,
        ),
      ],
    ),
  ),
);

/// The taxi on the phone pages.
Marker zosTaxiPin(LatLng point, {String? label}) => Marker(
  point: point,
  width: 44,
  height: 44,
  child: Semantics(
    label: label,
    child: Container(
      decoration: BoxDecoration(
        color: ZosColors.yellow,
        shape: BoxShape.circle,
        border: Border.all(color: ZosColors.black, width: 3),
      ),
      child: const Icon(Icons.local_taxi, color: ZosColors.black, size: 24),
    ),
  ),
);
