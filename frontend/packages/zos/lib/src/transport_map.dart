import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'map_attribution.dart';
import 'map_words.dart';
import 'place_picker.dart';
import 'theme.dart';

class ZosMapsEndpoint extends InheritedWidget {
  const ZosMapsEndpoint({super.key, required this.base, required super.child});
  final String base;
  static String of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ZosMapsEndpoint>()?.base ??
      const String.fromEnvironment('API_BASE');
  @override
  bool updateShouldNotify(ZosMapsEndpoint oldWidget) => base != oldWidget.base;
}

class TransportMap extends StatefulWidget {
  const TransportMap({
    super.key,
    this.controller,
    this.tileProvider,
    this.minZoom = 11,
    this.onTap,
    required this.children,
    this.overlays = const [],
    this.client,
    this.showSearch = true,
    this.initialCenter,
  });
  final MapController? controller;
  final TileProvider? tileProvider;
  final double minZoom;
  final ValueChanged<LatLng>? onTap;
  final List<Widget> children, overlays;
  final http.Client? client;
  final bool showSearch;
  final LatLng? initialCenter;
  @override
  State<TransportMap> createState() => _TransportMapState();
}

class _TransportMapState extends State<TransportMap> {
  late final ownController = MapController();
  MapController get controller => widget.controller ?? ownController;
  late final client = widget.client ?? http.Client();
  late final networkTiles = NetworkTileProvider(
    httpClient: client,
    headers: kIsWeb
        ? {}
        : {'User-Agent': 'KSS/1.0 (+https://kss.airlinkcom.online)'},
  );
  String base = '', tileUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  String attribution = '© OpenStreetMap contributors';
  String? loadedBase;
  MapPlaceSelection? searchPlace;
  bool ready = false, failed = false;
  int revision = 0, generation = 0;
  bool get fixture => widget.tileProvider != null;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    base = ZosMapsEndpoint.of(context);
    if (!fixture && loadedBase != base) {
      loadedBase = base;
      unawaited(loadConfig());
    }
  }

  Future<void> loadConfig() async {
    final request = ++generation;
    try {
      final response = await client
          .get(Uri.parse('$base/api/zos/maps/config'))
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return;
      final data = jsonDecode(response.body) as Map;
      final url = '${data['tile_url']}';
      if (Uri.tryParse(url)?.scheme != 'https' ||
          !['{z}', '{x}', '{y}'].every(url.contains)) {
        return;
      }
      if (mounted && request == generation) {
        setState(() {
          tileUrl = url;
          attribution = '${data['attribution'] ?? attribution}';
        });
      }
    } catch (_) {
      /* The standard OpenStreetMap layer remains usable if config is offline. */
    }
  }

  void tileError() {
    if (!mounted || failed) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => failed = true);
    });
  }

  @override
  void dispose() {
    ownController.dispose();
    if (widget.client == null) client.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      if (!fixture && widget.showSearch)
        MapSearchBar(
          base: base,
          client: client,
          initialPoint: ready ? controller.camera.center : null,
          onSelected: (place) {
            setState(() => searchPlace = place);
            controller.move(place.point, 16);
            widget.onTap?.call(place.point);
          },
        ),
      Expanded(
        child: Stack(
          children: [
            FlutterMap(
              mapController: controller,
              options: MapOptions(
                initialCenter:
                    widget.initialCenter ?? const LatLng(37.1436, 42.6820),
                initialZoom: 14,
                minZoom: widget.minZoom,
                maxZoom: 19,
                backgroundColor: context.zosGround,
                onMapReady: () => ready = true,
                onTap: widget.onTap == null
                    ? null
                    : (_, point) => widget.onTap!(point),
              ),
              children: [
                TileLayer(
                  key: ValueKey('$tileUrl:$revision'),
                  urlTemplate: tileUrl,
                  tileProvider: widget.tileProvider ?? networkTiles,
                  userAgentPackageName: 'com.airlink.kss',
                  maxNativeZoom: 19,
                  panBuffer: 0,
                  keepBuffer: 0,
                  tileBuilder: context.zosNight ? darkModeTileBuilder : null,
                  errorTileCallback: (_, _, _) => tileError(),
                ),
                ...widget.children,
                if (searchPlace != null)
                  MarkerLayer(
                    markers: [
                      Marker(
                        key: const ValueKey('map-search-marker'),
                        point: searchPlace!.point,
                        width: 180,
                        height: 80,
                        alignment: Alignment.topCenter,
                        child: Tooltip(
                          message: searchPlace!.address,
                          child: Column(
                            children: [
                              const Icon(
                                Icons.place,
                                color: Color(0xff1769e0),
                                size: 30,
                              ),
                              Material(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(6),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 3,
                                  ),
                                  child: Text(
                                    searchPlace!.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.black87,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
            ...widget.overlays,
            if (failed)
              Positioned(
                top: 8,
                left: 8,
                right: 8,
                child: Material(
                  color: context.zosSurface,
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(mapText(context, 'Map unavailable. Try again.')),
                        TextButton(
                          onPressed: () {
                            setState(() {
                              failed = false;
                              revision++;
                            });
                            unawaited(loadConfig());
                          },
                          child: Text(mapText(context, 'Try again')),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            Positioned(
              bottom: 0,
              right: 0,
              child: ZosMapAttribution(label: attribution),
            ),
          ],
        ),
      ),
    ],
  );
}
