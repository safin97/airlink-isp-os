import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'map_words.dart';
import 'strings.dart';
import 'transport_map.dart';

class MapPlaceSelection {
  const MapPlaceSelection({
    required this.name,
    required this.address,
    required this.point,
  });
  final String name, address;
  final LatLng point;
  static MapPlaceSelection? parse(Map<String, dynamic>? data) {
    if (data == null || data['lat'] is! num || data['lng'] is! num) return null;
    final lat = (data['lat'] as num).toDouble(),
        lng = (data['lng'] as num).toDouble();
    final name = '${data['name'] ?? ''}'.trim();
    if (!lat.isFinite ||
        !lng.isFinite ||
        lat.abs() > 90 ||
        lng.abs() > 180 ||
        name.isEmpty) {
      return null;
    }
    return MapPlaceSelection(
      name: String.fromCharCodes(name.runes.take(120)),
      address: String.fromCharCodes('${data['address'] ?? ''}'.runes.take(350)),
      point: LatLng(lat, lng),
    );
  }
}

Future<MapPlaceSelection?> showMapPlacePicker(
  BuildContext context, {
  required String base,
  LatLng? initialPoint,
  bool pickup = false,
  http.Client? client,
  TileProvider? tileProvider,
}) {
  final language = ZosLocale.of(context);
  return Navigator.of(context).push<MapPlaceSelection>(
    MaterialPageRoute(
      builder: (_) => ZosLocale(
        language: language,
        child: Directionality(
          textDirection: language.direction,
          child: MapPlacePickerPage(
            base: base,
            initialPoint: initialPoint,
            pickup: pickup,
            client: client,
            tileProvider: tileProvider,
          ),
        ),
      ),
    ),
  );
}

class MapSearchBar extends StatefulWidget {
  const MapSearchBar({
    super.key,
    required this.base,
    required this.onSelected,
    this.initialPoint,
    this.pickup = false,
    this.client,
    this.tileProvider,
  });
  final String base;
  final ValueChanged<MapPlaceSelection> onSelected;
  final LatLng? initialPoint;
  final bool pickup;
  final http.Client? client;
  final TileProvider? tileProvider;
  @override
  State<MapSearchBar> createState() => _MapSearchBarState();
}

class _MapSearchBarState extends State<MapSearchBar> {
  bool opening = false;
  Future<void> open() async {
    setState(() => opening = true);
    try {
      final place = await showMapPlacePicker(
        context,
        base: widget.base,
        initialPoint: widget.initialPoint,
        pickup: widget.pickup,
        client: widget.client,
        tileProvider: widget.tileProvider,
      );
      if (mounted && place != null) widget.onSelected(place);
    } finally {
      if (mounted) setState(() => opening = false);
    }
  }

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surface,
    child: Container(
      constraints: const BoxConstraints(minHeight: 52),
      width: double.infinity,
      child: TextButton.icon(
        key: const ValueKey('transport-map-search'),
        onPressed: opening ? null : open,
        icon: const Icon(Icons.search),
        label: Text(mapText(context, 'Search map')),
      ),
    ),
  );
}

class MapPlacePickerPage extends StatefulWidget {
  const MapPlacePickerPage({
    super.key,
    required this.base,
    this.initialPoint,
    this.pickup = false,
    this.client,
    this.tileProvider,
  });
  final String base;
  final LatLng? initialPoint;
  final bool pickup;
  final http.Client? client;
  final TileProvider? tileProvider;
  @override
  State<MapPlacePickerPage> createState() => _MapPlacePickerPageState();
}

class _MapPlacePickerPageState extends State<MapPlacePickerPage> {
  final query = TextEditingController(), map = MapController();
  late final client = widget.client ?? http.Client();
  MapPlaceSelection? place;
  List<MapPlaceSelection> results = [];
  String? error;
  bool searching = false, searched = false;
  int generation = 0;
  void changed(String _) {
    setState(() {
      generation++;
      place = null;
      results = [];
      error = null;
      searching = false;
      searched = false;
    });
  }

  Future<void> search() async {
    FocusScope.of(context).unfocus();
    if (query.text.trim().length < 3) {
      setState(() => error = 'Enter at least three characters.');
      return;
    }
    final request = ++generation;
    setState(() {
      searching = true;
      place = null;
      error = null;
      results = [];
      searched = false;
    });
    final center = widget.initialPoint ?? const LatLng(37.1436, 42.682);
    try {
      final response = await client
          .get(
            Uri.parse('${widget.base}/api/zos/maps/search').replace(
              queryParameters: {
                'q': query.text.trim(),
                'lat': center.latitude.toString(),
                'lng': center.longitude.toString(),
              },
            ),
          )
          .timeout(const Duration(seconds: 15));
      if (!mounted || request != generation) return;
      if (response.statusCode != 200) {
        setState(
          () => error = response.statusCode == 429
              ? 'Please wait a moment before searching again.'
              : 'Address search is unavailable. Try again or choose a point on the map.',
        );
        return;
      }
      final data = jsonDecode(response.body) as Map;
      final found = (data['places'] as List)
          .whereType<Map>()
          .map((p) => MapPlaceSelection.parse(Map<String, dynamic>.from(p)))
          .whereType<MapPlaceSelection>()
          .toList();
      setState(() {
        results = found;
        searched = true;
      });
    } catch (_) {
      if (mounted && request == generation) {
        setState(
          () => error =
              'Address search is unavailable. Try again or choose a point on the map.',
        );
      }
    } finally {
      if (mounted && request == generation) setState(() => searching = false);
    }
  }

  void select(MapPlaceSelection selected) {
    setState(() => place = selected);
    map.move(selected.point, 16);
  }

  @override
  void dispose() {
    query.dispose();
    map.dispose();
    if (widget.client == null) client.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(mapText(context, 'Search map'))),
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('map-place-query'),
                        controller: query,
                        onChanged: changed,
                        textInputAction: TextInputAction.search,
                        onSubmitted: (_) => search(),
                        maxLength: 120,
                        decoration: InputDecoration(
                          counterText: '',
                          hintText: mapText(context, 'Enter an address'),
                          prefixIcon: const Icon(Icons.search),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      key: const ValueKey('map-place-search'),
                      onPressed: searching ? null : search,
                      tooltip: mapText(context, 'Search'),
                      icon: const Icon(Icons.search),
                    ),
                  ],
                ),
              ),
              if (searching) const LinearProgressIndicator(),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(mapText(context, error!)),
                ),
              if (searched && results.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    mapText(context, 'No places found. Try another name.'),
                  ),
                ),
              if (results.isNotEmpty)
                SizedBox(
                  height: (results.length * 72.0).clamp(72, 216),
                  child: ListView(
                    children: [
                      for (final result in results)
                        ListTile(
                          key: ValueKey(
                            'place-${result.point.latitude}-${result.point.longitude}',
                          ),
                          selected: identical(result, place),
                          leading: const Icon(Icons.place_outlined),
                          title: Text(
                            result.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            result.address,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () => select(result),
                        ),
                    ],
                  ),
                ),
              SizedBox(
                  key: const ValueKey('place-picker-map'),
                height: (constraints.maxHeight * .52).clamp(180, 500),
                child: ZosMapsEndpoint(
                  base: widget.base,
                  child: TransportMap(
                    controller: map,
                    initialCenter: widget.initialPoint,
                    tileProvider: widget.tileProvider,
                    client: widget.client,
                    showSearch: false,
                    minZoom: 2,
                    onTap: (point) => select(
                      MapPlaceSelection(
                        name: mapText(context, 'Selected location'),
                        address:
                            '${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)}',
                        point: point,
                      ),
                    ),
                    children: [
                      if (place != null)
                        MarkerLayer(
                          markers: [
                            Marker(
                              point: place!.point,
                              child: const Icon(
                                Icons.place,
                                color: Colors.blue,
                                size: 38,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (place != null) ...[
                      Text(
                        place!.name,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(place!.address),
                      const SizedBox(height: 8),
                    ],
                    FilledButton.icon(
                      key: const ValueKey('map-place-confirm'),
                      onPressed: place == null
                          ? null
                          : () => Navigator.pop(context, place),
                      icon: const Icon(Icons.check),
                      label: Text(mapText(context, 'Use this location')),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
