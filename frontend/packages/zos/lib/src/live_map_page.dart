import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import 'live_feed.dart';
import 'models.dart';
import 'strings.dart';
import 'theme.dart';

/// Zakho city centre.
const zakho = LatLng(37.1436, 42.6820);

/// Live map: every taxi moving by GPS. Free is yellow, on a trip black, stopped white.
class LiveMapPage extends StatefulWidget {
  const LiveMapPage({
    super.key,
    required this.feed,
    this.tileProvider,
    this.showList = true,
  });

  final ZosLiveFeed feed;
  final TileProvider? tileProvider;

  /// The driver list beside the map; hidden on narrow screens.
  final bool showList;

  @override
  State<LiveMapPage> createState() => _LiveMapPageState();
}

class _LiveMapPageState extends State<LiveMapPage>
    with SingleTickerProviderStateMixin {
  final map = MapController();
  late final AnimationController motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..addListener(() => setState(() {}));
  StreamSubscription<ZosFeedUpdate>? subscription;

  Map<String, ZosCar> cars = {};
  Map<String, LatLng> from = {};
  bool loaded = false;
  Object? error;
  String? selected;

  @override
  void initState() {
    super.initState();
    subscription = widget.feed.cars().listen(onUpdate);
  }

  @override
  void dispose() {
    unawaited(subscription?.cancel());
    motion.dispose();
    super.dispose();
  }

  void onUpdate(ZosFeedUpdate update) {
    if (!mounted) return;
    // Each car glides from where it is drawn now to its new GPS position.
    final now = {for (final id in cars.keys) id: drawnAt(id)};
    setState(() {
      from = now;
      cars = {for (final car in update.cars) car.id: car};
      loaded = loaded || update.error == null;
      error = update.error;
      if (selected != null && !cars.containsKey(selected)) selected = null;
    });
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      motion.value = 1;
    } else {
      motion.forward(from: 0);
    }
  }

  LatLng drawnAt(String id) {
    final car = cars[id]!;
    final start = from[id];
    if (start == null) return car.position;
    final t = Curves.easeInOut.transform(motion.value);
    return LatLng(
      start.latitude + (car.position.latitude - start.latitude) * t,
      start.longitude + (car.position.longitude - start.longitude) * t,
    );
  }

  void pick(ZosCar car) {
    setState(() => selected = car.id);
    map.move(drawnAt(car.id), math.max(map.camera.zoom, 15));
  }

  int count(CarStatus status) =>
      cars.values.where((car) => car.status == status).length;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 700;
    final sorted = cars.values.toList()
      ..sort((a, b) => a.driverName.compareTo(b.driverName));
    final chosen = selected == null ? null : cars[selected];
    final mapView = Stack(
      children: [
        FlutterMap(
          mapController: map,
          options: MapOptions(
            initialCenter: zakho,
            initialZoom: 14,
            minZoom: 11,
            maxZoom: 19,
            backgroundColor: context.zosGround,
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.airlink.isp_os.zos',
              tileProvider: widget.tileProvider,
              tileBuilder: context.zosNight ? darkModeTileBuilder : null,
              maxNativeZoom: 19,
            ),
            MarkerLayer(
              markers: [
                for (final car in sorted)
                  Marker(
                    key: ValueKey('zos-car-${car.id}'),
                    point: drawnAt(car.id),
                    width: 60,
                    height: 60,
                    child: _CarMarker(
                      car: car,
                      selected: car.id == selected,
                      onTap: () => pick(car),
                    ),
                  ),
              ],
            ),
          ],
        ),
        PositionedDirectional(
          start: compact ? 12 : 24,
          top: compact ? 12 : 24,
          end: compact ? 12 : 24,
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (!compact)
                _Pill(
                  dark: true,
                  child: Text(
                    context.zos('liveMap'),
                    style: const TextStyle(
                      color: ZosColors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              _Pill(
                child: Wrap(
                  spacing: 20,
                  runSpacing: 8,
                  children: [
                    _Legend(
                      CarStatus.free,
                      '${context.zos('free')} ${count(CarStatus.free)}',
                    ),
                    _Legend(
                      CarStatus.onTrip,
                      '${context.zos('onTrip')} ${count(CarStatus.onTrip)}',
                    ),
                    _Legend(
                      CarStatus.stopped,
                      '${context.zos('stopped')} ${count(CarStatus.stopped)}',
                    ),
                  ],
                ),
              ),
              if (!loaded || error != null || cars.isEmpty)
                _Pill(
                  child: Text(
                    !loaded && error == null
                        ? context.zos('connecting')
                        : error != null
                        ? context.zos('offline')
                        : context.zos('noCars'),
                    key: const ValueKey('zos-map-status'),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
            ],
          ),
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
        if (chosen != null)
          PositionedDirectional(
            start: compact ? 12 : 24,
            end: compact ? 12 : null,
            bottom: compact ? 12 : 24,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * .45,
              ),
              child: SingleChildScrollView(
                child: _DriverCard(
                  car: chosen,
                  onClose: () => setState(() => selected = null),
                ),
              ),
            ),
          ),
      ],
    );
    if (!widget.showList) return mapView;
    return Row(
      children: [
        Expanded(child: mapView),
        SizedBox(
          width: 340,
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text(
                context.zos('drivers'),
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              for (final car in sorted)
                _DriverRow(
                  car: car,
                  selected: car.id == selected,
                  onTap: () => pick(car),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

Color paintFor(CarStatus status) => switch (status) {
  CarStatus.free => ZosColors.yellow,
  CarStatus.onTrip => ZosColors.black,
  CarStatus.stopped => ZosColors.white,
};

String statusWord(
  BuildContext context,
  CarStatus status, {
  bool long = false,
}) => context.zos(switch (status) {
  CarStatus.free => long ? 'freeLong' : 'free',
  CarStatus.onTrip => long ? 'onTripLong' : 'onTrip',
  CarStatus.stopped => long ? 'stoppedLong' : 'stopped',
});

class _CarMarker extends StatelessWidget {
  const _CarMarker({
    required this.car,
    required this.selected,
    required this.onTap,
  });

  final ZosCar car;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: '${car.driverName} ${statusWord(context, car.status)}',
    excludeSemantics: true,
    child: GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: selected ? const Color(0xD9FFFFFF) : Colors.transparent,
          border: Border.all(
            color: selected ? ZosColors.black : Colors.transparent,
            width: 3,
          ),
        ),
        child: Center(
          // The drawing points east; GPS heading counts from north.
          child: Transform.rotate(
            angle: (car.heading - 90) * math.pi / 180,
            child: CustomPaint(
              size: const Size(46, 46),
              painter: _CarPainter(paintFor(car.status)),
            ),
          ),
        ),
      ),
    ),
  );
}

/// A taxi seen from above, as in the design.
class _CarPainter extends CustomPainter {
  const _CarPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 46;
    final body = RRect.fromRectAndRadius(
      Rect.fromLTWH(3 * s, 12 * s, 40 * s, 22 * s),
      Radius.circular(7 * s),
    );
    canvas.drawRRect(body, Paint()..color = color);
    canvas.drawRRect(
      body,
      Paint()
        ..color = ZosColors.black
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2 * s,
    );
    final glass = Paint()..color = const Color(0xFF7F97A5);
    canvas.drawPath(
      Path()
        ..moveTo(29 * s, 15 * s)
        ..lineTo(34 * s, 17 * s)
        ..lineTo(34 * s, 29 * s)
        ..lineTo(29 * s, 31 * s)
        ..close(),
      glass,
    );
    canvas.drawPath(
      Path()
        ..moveTo(13 * s, 15 * s)
        ..lineTo(10 * s, 17 * s)
        ..lineTo(10 * s, 29 * s)
        ..lineTo(13 * s, 31 * s)
        ..close(),
      glass,
    );
    final sign = RRect.fromRectAndRadius(
      Rect.fromLTWH(18 * s, 18 * s, 6 * s, 10 * s),
      Radius.circular(1.5 * s),
    );
    canvas.drawRRect(sign, Paint()..color = ZosColors.white);
    canvas.drawRRect(
      sign,
      Paint()
        ..color = ZosColors.black
        ..style = PaintingStyle.stroke
        ..strokeWidth = s,
    );
  }

  @override
  bool shouldRepaint(_CarPainter oldDelegate) => oldDelegate.color != color;
}

class _Pill extends StatelessWidget {
  const _Pill({required this.child, this.dark = false});
  final Widget child;
  final bool dark;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
    decoration: BoxDecoration(
      color: dark ? ZosColors.black : context.zosSurface,
      borderRadius: BorderRadius.circular(12),
    ),
    child: child,
  );
}

class _Swatch extends StatelessWidget {
  const _Swatch(this.status, {this.size = 14});
  final CarStatus status;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: paintFor(status),
      borderRadius: BorderRadius.circular(size / 3.5),
      border: Border.all(color: context.zosInk, width: 2),
    ),
  );
}

class _Legend extends StatelessWidget {
  const _Legend(this.status, this.text);
  final CarStatus status;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      _Swatch(status),
      const SizedBox(width: 8),
      Text(text, style: const TextStyle(fontWeight: FontWeight.w600)),
    ],
  );
}

class _DriverCard extends StatelessWidget {
  const _DriverCard({required this.car, required this.onClose});
  final ZosCar car;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final time = car.updatedAt?.toLocal();
    return Container(
      key: const ValueKey('zos-driver-card'),
      width: 340,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: context.zosSurface,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 12)],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      car.driverName,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (car.car.isNotEmpty)
                      Text(car.car, style: TextStyle(color: context.zosMuted)),
                  ],
                ),
              ),
              IconButton(
                tooltip: context.zos('close'),
                onPressed: onClose,
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          if (car.plate.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                border: Border.all(color: context.zosInk, width: 2),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                car.plate,
                textDirection: TextDirection.ltr,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          const SizedBox(height: 12),
          Text(
            statusWord(context, car.status, long: true),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          if (car.phone.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: '${context.zos('phone')}: '),
                  TextSpan(
                    text: car.phone,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ],
          if (time != null) ...[
            const SizedBox(height: 4),
            Text(
              '${context.zos('lastGps')}: '
              '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}:${time.second.toString().padLeft(2, '0')}',
              style: TextStyle(color: context.zosMuted),
            ),
          ],
        ],
      ),
    );
  }
}

class _DriverRow extends StatelessWidget {
  const _DriverRow({
    required this.car,
    required this.selected,
    required this.onTap,
  });

  final ZosCar car;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    button: true,
    child: Material(
      color: selected ? context.zosSelected : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        key: ValueKey('zos-driver-${car.id}'),
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                _Swatch(car.status, size: 18),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        car.driverName,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (car.car.isNotEmpty)
                        Text(
                          car.car,
                          style: TextStyle(color: context.zosMuted),
                        ),
                    ],
                  ),
                ),
                Text(
                  statusWord(context, car.status),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
