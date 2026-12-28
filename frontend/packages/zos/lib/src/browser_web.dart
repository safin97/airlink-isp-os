import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

/// Keeps small values such as a sign-in in the browser.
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

class _LocalStore implements ZosStore {
  @override
  String? read(String key) {
    try {
      return web.window.localStorage.getItem(key);
    } catch (_) {
      return null;
    }
  }

  @override
  void write(String key, String? value) {
    try {
      if (value == null) {
        web.window.localStorage.removeItem(key);
      } else {
        web.window.localStorage.setItem(key, value);
      }
    } catch (_) {
      // Private browsing: the sign-in lasts until the page closes.
    }
  }
}

final ZosStore browserStore = _LocalStore();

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

/// The phone's GPS, while someone listens.
Stream<ZosFix> watchPosition() {
  late final StreamController<ZosFix> out;
  int? watch;
  out = StreamController<ZosFix>(
    onListen: () {
      final geolocation = web.window.navigator.geolocation;
      watch = geolocation.watchPosition(
        ((web.GeolocationPosition p) {
          final heading = p.coords.heading;
          final speed = p.coords.speed;
          out.add(
            ZosFix(
              p.coords.latitude,
              p.coords.longitude,
              heading: heading == null || heading.isNaN ? null : heading,
              speed: speed == null || speed.isNaN ? null : speed,
            ),
          );
        }).toJS,
        ((web.GeolocationPositionError e) {
          out.addError(ZosGpsError(e.code == 1));
        }).toJS,
        web.PositionOptions(
          enableHighAccuracy: true,
          maximumAge: 5000,
          timeout: 30000,
        ),
      );
    },
    onCancel: () {
      if (watch != null) web.window.navigator.geolocation.clearWatch(watch!);
    },
  );
  return out.stream;
}

/// Gmail sign-in uses Google's own button, loaded from Google.
bool get googleAvailable => true;

Future<void>? _googleScript;

Future<void> _loadGoogle() => _googleScript ??= () {
  final done = Completer<void>();
  final script = web.HTMLScriptElement()
    ..src = 'https://accounts.google.com/gsi/client'
    ..async = true;
  script.onload = ((web.Event _) => done.complete()).toJS;
  script.onerror = ((web.Event _) {
    _googleScript = null;
    if (!done.isCompleted) done.completeError(StateError('google'));
  }).toJS;
  web.document.head!.append(script);
  return done.future;
}();

void renderGoogleButton(
  Object element, {
  required String clientId,
  required String locale,
  required void Function(String credential) onCredential,
  required void Function() onFailed,
}) {
  _loadGoogle().then((_) {
    final id = (globalContext['google'] as JSObject?)
        ?.getProperty<JSObject?>('accounts'.toJS)
        ?.getProperty<JSObject?>('id'.toJS);
    if (id == null) return onFailed();
    final config = JSObject()
      ..setProperty('client_id'.toJS, clientId.toJS)
      ..setProperty(
        'callback'.toJS,
        ((JSObject response) {
          final credential = response
              .getProperty<JSString?>('credential'.toJS)
              ?.toDart;
          if (credential == null || credential.isEmpty) return onFailed();
          onCredential(credential);
        }).toJS,
      );
    id.callMethod('initialize'.toJS, config);
    final options = JSObject()
      ..setProperty('type'.toJS, 'standard'.toJS)
      ..setProperty('theme'.toJS, 'outline'.toJS)
      ..setProperty('size'.toJS, 'large'.toJS)
      ..setProperty('text'.toJS, 'continue_with'.toJS)
      ..setProperty('shape'.toJS, 'rectangular'.toJS)
      ..setProperty('width'.toJS, 300.toJS)
      ..setProperty('locale'.toJS, locale.toJS);
    id.callMethod('renderButton'.toJS, element as web.HTMLElement, options);
  }, onError: (_) => onFailed());
}
