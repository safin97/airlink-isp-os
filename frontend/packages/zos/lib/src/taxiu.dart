import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'strings.dart';
import 'theme.dart';
import 'place_picker.dart';
import 'map_words.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_map/flutter_map.dart' show TileProvider;

/// Places are taken from the signed-in customer's own trips, never invented.
class TaxiuPlace {
  const TaxiuPlace(this.name, this.point);
  final String name;
  final LatLng point;

  static List<TaxiuPlace> fromHistory(Object? rows) {
    final result = <TaxiuPlace>[];
    final seen = <String>{};
    for (final row in rows is List ? rows : const []) {
      if (row is! Map) continue;
      for (final key in ['destination', 'pickup']) {
        final place = row[key];
        if (place is! Map || place['lat'] is! num || place['lng'] is! num) {
          continue;
        }
        final name = '${place['name'] ?? ''}'.trim();
        final lat = (place['lat'] as num).toDouble();
        final lng = (place['lng'] as num).toDouble();
        if (name.isEmpty ||
            !lat.isFinite ||
            !lng.isFinite ||
            lat.abs() > 90 ||
            lng.abs() > 180) {
          continue;
        }
        if (seen.add('${lat.toStringAsFixed(5)},${lng.toStringAsFixed(5)}')) {
          result.add(TaxiuPlace(name, LatLng(lat, lng)));
        }
        if (result.length == 12) return result;
      }
    }
    return result;
  }
}

/// A typed outcome distinguishes a map choice from actual coordinates.
class TaxiuPlaceChoice {
  const TaxiuPlaceChoice({this.place, this.locate = false});
  final TaxiuPlace? place;
  final bool locate;
}

class TaxiuPlacePicker extends StatefulWidget {
  const TaxiuPlacePicker({
    super.key,
    required this.pickup,
    required this.recent,
    this.mapsBase,
    this.mapsClient,
    this.mapTileProvider,
    this.initialPoint,
  });
  final bool pickup;
  final String? mapsBase;
  final http.Client? mapsClient;
  final TileProvider? mapTileProvider;
  final LatLng? initialPoint;
  final List<TaxiuPlace> recent;
  @override
  State<TaxiuPlacePicker> createState() => _TaxiuPlacePickerState();
}

class _TaxiuPlacePickerState extends State<TaxiuPlacePicker> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final matches = widget.recent
        .where((p) => p.name.toLowerCase().contains(query.toLowerCase()))
        .toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .68,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      context.zos(
                        widget.pickup ? 'pickupPoint' : 'taxiuWhereTo',
                      ),
                      style: const TextStyle(
                        fontSize: 25,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    tooltip: MaterialLocalizations.of(
                      context,
                    ).closeButtonTooltip,
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TextField(
                key: const ValueKey('taxiu-place-search'),
                autofocus: false,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: context.zos('taxiuSearchRecent'),
                ),
                onChanged: (value) => setState(() => query = value),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 10),
                children: [
                  if (query.isEmpty && widget.mapsBase != null)
                    ListTile(
                      key: const ValueKey('taxiu-picker-search'),
                      leading: const Icon(Icons.search),
                      title: Text(mapText(context, 'Search map')),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () async {
                        final selected = await showMapPlacePicker(
                          context,
                          base: widget.mapsBase!,
                          client: widget.mapsClient,
                          tileProvider: widget.mapTileProvider,
                          pickup: widget.pickup,
                          initialPoint: widget.initialPoint,
                        );
                        if (context.mounted && selected != null) {
                          Navigator.pop(
                            context,
                            TaxiuPlaceChoice(
                              place: TaxiuPlace(selected.name, selected.point),
                            ),
                          );
                        }
                      },
                    ),
                  if (query.isEmpty && widget.pickup)
                    ListTile(
                      key: const ValueKey('taxiu-picker-gps'),
                      leading: const Icon(Icons.my_location),
                      title: Text(context.zos('useMyLocation')),
                      onTap: () => Navigator.pop(
                        context,
                        const TaxiuPlaceChoice(locate: true),
                      ),
                    ),
                  if (query.isEmpty)
                    ListTile(
                      key: const ValueKey('taxiu-picker-map'),
                      leading: const Icon(Icons.map_outlined),
                      title: Text(context.zos('taxiuChooseOnMap')),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () =>
                          Navigator.pop(context, const TaxiuPlaceChoice()),
                    ),
                  const Divider(indent: 20, endIndent: 20),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 8,
                    ),
                    child: Text(
                      context.zos('taxiuRecentPlaces'),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (matches.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        context.zos(
                          widget.recent.isEmpty
                              ? 'taxiuNoRecent'
                              : 'taxiuNoMatches',
                        ),
                        style: TextStyle(color: context.zosMuted),
                      ),
                    ),
                  for (final place in matches)
                    ListTile(
                      leading: const Icon(Icons.history),
                      title: Text(place.name),
                      trailing: const Icon(Icons.north_west, size: 18),
                      onTap: () => Navigator.pop(
                        context,
                        TaxiuPlaceChoice(place: place),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class TaxiuLocationButton extends StatelessWidget {
  const TaxiuLocationButton({
    super.key,
    required this.pickup,
    required this.value,
    required this.selected,
    required this.onPressed,
  });
  final bool pickup, selected;
  final String? value;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) => Material(
    color: context.zosGround,
    borderRadius: BorderRadius.circular(12),
    child: InkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsetsDirectional.fromSTEB(14, 13, 12, 13),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? context.zosInk : Colors.transparent,
            width: 1.5,
          ),
        ),
        child: Row(
          children: [
            Icon(
              pickup ? Icons.radio_button_checked : Icons.square_rounded,
              size: pickup ? 18 : 14,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.zos(pickup ? 'pickupPoint' : 'destinationPoint'),
                    style: TextStyle(fontSize: 11, color: context.zosMuted),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    value ??
                        context.zos(
                          pickup ? 'taxiuChoosePickup' : 'taxiuWhereTo',
                        ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const Icon(Icons.chevron_right, size: 20),
          ],
        ),
      ),
    ),
  );
}

class TaxiuVehicleChoice extends StatelessWidget {
  const TaxiuVehicleChoice({
    super.key,
    required this.category,
    required this.selected,
    required this.onPressed,
    this.fare,
  });
  final String category;
  final bool selected;
  final String? fare;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? context.zosGround : context.zosSurface,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected ? context.zosInk : context.zosLine,
                width: selected ? 2 : 1,
              ),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 69,
                  height: 43,
                  child: CustomPaint(
                    painter: _TaxiuCar(category, context.zosNight),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.zos('ride-$category'),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        context.zos('taxiu-$category'),
                        style: TextStyle(fontSize: 12, color: context.zosMuted),
                      ),
                      if (fare != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          fare!,
                          key: const ValueKey('taxiu-selected-fare'),
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  selected ? Icons.check_circle : Icons.radio_button_unchecked,
                  size: 21,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Small original category illustrations; actual driver vehicles use the map's
/// existing owner-managed 3D models, icons and license plates.
class _TaxiuCar extends CustomPainter {
  const _TaxiuCar(this.category, this.night);
  final String category;
  final bool night;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 120, size.height / 70);
    final body = Paint()
      ..color = category == 'comfort'
          ? const Color(0xff59616c)
          : const Color(0xffc1c8ce);
    final top = category == 'van' ? 13.0 : 23.0;
    final shell = Path()
      ..moveTo(8, 43)
      ..lineTo(26, 37)
      ..lineTo(40, top)
      ..lineTo(84, top)
      ..lineTo(101, 39)
      ..lineTo(113, 44)
      ..lineTo(113, 57)
      ..lineTo(8, 57)
      ..close();
    canvas.drawOval(
      const Rect.fromLTWH(5, 56, 112, 8),
      Paint()..color = night ? Colors.black38 : Colors.black12,
    );
    canvas.drawPath(shell, body);
    final window = Path()
      ..moveTo(36, 37)
      ..lineTo(45, top + 4)
      ..lineTo(64, top + 4)
      ..lineTo(64, 37)
      ..close();
    final rear = Path()
      ..moveTo(69, top + 4)
      ..lineTo(82, top + 4)
      ..lineTo(93, 37)
      ..lineTo(69, 37)
      ..close();
    canvas.drawPath(window, Paint()..color = const Color(0xff273545));
    canvas.drawPath(rear, Paint()..color = const Color(0xff273545));
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(9, 44, 10, 5),
        const Radius.circular(2),
      ),
      Paint()..color = const Color(0xfffff3d0),
    );
    for (final x in [28.0, 94.0]) {
      canvas.drawCircle(
        Offset(x, 56),
        10,
        Paint()..color = const Color(0xff21252a),
      );
      canvas.drawCircle(
        Offset(x, 56),
        5,
        Paint()..color = const Color(0xffaab3bd),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TaxiuCar old) =>
      old.category != category || old.night != night;
}
