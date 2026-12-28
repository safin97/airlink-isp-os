import 'package:geolocator/geolocator.dart';

/// Keeps small values such as a sign-in. Tests and phones without a
/// browser keep them in memory.
abstract class ZosStore {
  String? read(String key);
  void write(String key, String? value);
}

class MemoryStore implements ZosStore {
  final values = <String, String>{};
  @override
  String? read(String key) => values[key];
  @override
  void write(String key, String? value) =>
      value == null ? values.remove(key) : values[key] = value;
}

final ZosStore browserStore = MemoryStore();

/// Foreground GPS; switching duty off cancels the location subscription.
Stream<ZosFix> watchPosition() async* {
  if (!await Geolocator.isLocationServiceEnabled()) {
    throw const ZosGpsError(false);
  }
  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied) {
    permission = await Geolocator.requestPermission();
  }
  if (permission == LocationPermission.denied ||
      permission == LocationPermission.deniedForever) {
    throw const ZosGpsError(true);
  }
  yield* Geolocator.getPositionStream(
    locationSettings: const LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 3,
    ),
  ).map(
    (p) => ZosFix(
      p.latitude,
      p.longitude,
      heading: p.heading >= 0 ? p.heading : null,
      speed: p.speed >= 0 ? p.speed : null,
    ),
  );
}

class ZosFix {
  const ZosFix(this.lat, this.lng, {this.heading, this.speed});
  final double lat;
  final double lng;
  final double? heading;
  final double? speed;
}

class ZosGpsError implements Exception {
  const ZosGpsError(this.denied);

  /// True when the person said no to sharing location.
  final bool denied;
}

/// Gmail sign-in: without a browser it is not available.
bool get googleAvailable => false;
void renderGoogleButton(
  Object element, {
  required String clientId,
  required String locale,
  required void Function(String credential) onCredential,
  required void Function() onFailed,
}) {}
