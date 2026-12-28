import 'dart:async';

import 'models.dart';

/// Calls the ZOS server: GET [path] and return the decoded JSON.
/// The host app supplies it, with its own sign-in.
typedef ZosFetch = Future<dynamic> Function(String path);

/// Where the live map gets its cars from.
abstract class ZosLiveFeed {
  Stream<ZosFeedUpdate> cars();
}

class ZosFeedUpdate {
  const ZosFeedUpdate(this.cars, {this.busLines = const [], this.error});
  final List<ZosCar> cars;

  /// Saved routes remain visible even when no vehicles are reporting GPS.
  final List<ZosBusLine> busLines;

  /// Set when the last read failed; [cars] then holds the last good reading.
  final Object? error;
}

/// Reads the cars from the server every [interval].
///
/// The ZOS server will push GPS updates live; until then this keeps the map
/// current. It stops reading while nobody listens.
class PollingLiveFeed implements ZosLiveFeed {
  PollingLiveFeed(
    this.fetch, {
    this.path = '/zos/cars',
    this.interval = const Duration(seconds: 3),
  });

  final ZosFetch fetch;
  final String path;
  final Duration interval;

  @override
  Stream<ZosFeedUpdate> cars() {
    late StreamController<ZosFeedUpdate> controller;
    Timer? timer;
    var last = <ZosCar>[];
    var lastLines = <ZosBusLine>[];
    var reading = false;

    Future<void> read() async {
      if (reading) return;
      reading = true;
      try {
        final data = await fetch(path);
        final rows = data is Map ? data['cars'] : data;
        final next = [
          for (final row in rows is List ? rows : const [])
            if (row is Map) ?ZosCar.fromJson(Map<String, dynamic>.from(row)),
        ];
        final lineRows = data is Map ? data['bus_lines'] : null;
        final nextLines = [
          for (final row in lineRows is List ? lineRows : const [])
            if (ZosBusLine.fromJson(row) case final line?) line,
        ];
        last = next;
        lastLines = nextLines;
        if (!controller.isClosed) {
          controller.add(ZosFeedUpdate(last, busLines: lastLines));
        }
      } catch (error) {
        if (!controller.isClosed) {
          controller.add(
            ZosFeedUpdate(last, busLines: lastLines, error: error),
          );
        }
      } finally {
        reading = false;
      }
    }

    controller = StreamController<ZosFeedUpdate>(
      onListen: () {
        unawaited(read());
        timer = Timer.periodic(interval, (_) => unawaited(read()));
      },
      onCancel: () => timer?.cancel(),
    );
    return controller.stream;
  }
}

/// Calls the ZOS server with any method and returns the decoded JSON.
/// It throws when the server refuses; the error's text is shown to the manager.
typedef ZosCall =
    Future<dynamic> Function(String path, {String method, Object? body});
