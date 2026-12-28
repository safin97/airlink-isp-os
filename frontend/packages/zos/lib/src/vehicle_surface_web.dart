import 'dart:async';
import 'strings.dart';
import 'vehicle_renderer_words.dart';
import 'vehicle_interaction.dart';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

class VehicleSurface extends StatefulWidget {
  const VehicleSurface({
    super.key,
    required this.base,
    required this.state,
    required this.fallback,
    this.mode = 'preview',
    this.onTap,
  });
  final String base, mode;
  final Map<String, dynamic> state;
  final Widget fallback;
  final void Function(double lat, double lng)? onTap;
  @override
  State<VehicleSurface> createState() => _VehicleSurfaceState();
}

class _VehicleSurfaceState extends State<VehicleSurface> {
  final nonce =
      '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 30)}';
  web.HTMLIFrameElement? frame;
  late JSFunction listener;
  Timer? timer;
  bool failed = false, ready = false;
  late final origin = Uri.base
      .resolve(widget.base.isEmpty ? '/' : widget.base)
      .origin;
  @override
  void initState() {
    super.initState();
    listener = ((web.MessageEvent event) {
      if (event.origin != origin || event.source != frame?.contentWindow) {
        return;
      }
      try {
        final data = jsonDecode((event.data as JSString).toDart);
        if (data['channel'] != 'zos-vehicles' || data['nonce'] != nonce) return;
        if (data['type'] == 'ready') {
          ready = true;
          timer?.cancel();
          send();
        }
        if (data['type'] == 'error' && mounted) setState(() => failed = true);
        if (data['type'] == 'tap') {
          widget.onTap?.call(
            (data['lat'] as num).toDouble(),
            (data['lng'] as num).toDouble(),
          );
        }
      } catch (_) {}
    }).toJS;
    web.window.addEventListener('message', listener);
    timer = Timer(const Duration(seconds: 20), () {
      if (mounted && !ready) setState(() => failed = true);
    });
  }

  ZosLanguage language = ZosLanguage.english;
  bool night = false;
  bool interactive = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    language = ZosLocale.of(context);
    night = Theme.of(context).brightness == Brightness.dark;
    interactive = VehicleInteraction.of(context);
    frame?.style.pointerEvents = interactive ? 'auto' : 'none';
    frame?.title = zosUiText(
      language,
      widget.mode == 'map'
          ? 'Interactive vehicle map'
          : 'Interactive vehicle preview',
    );
    send();
  }

  void send() {
    if (ready) {
      frame?.contentWindow?.postMessage(
        jsonEncode({
          'channel': 'zos-vehicles',
          'nonce': nonce,
          'state': vehicleRendererState(language, widget.state, night: night),
        }).toJS,
        origin.toJS,
      );
    }
  }

  @override
  void didUpdateWidget(VehicleSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    send();
  }

  @override
  void dispose() {
    timer?.cancel();
    web.window.removeEventListener('message', listener);
    frame?.src = 'about:blank';
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => failed
      ? widget.fallback
      : HtmlElementView.fromTagName(
          tagName: 'iframe',
          onElementCreated: (element) {
            frame = element as web.HTMLIFrameElement;
            frame!
              ..title = zosUiText(
                language,
                widget.mode == 'map'
                    ? 'Interactive vehicle map'
                    : 'Interactive vehicle preview',
              )
              ..style.border = '0'
              ..style.width = '100%'
              ..style.height = '100%'
              ..style.pointerEvents = interactive ? 'auto' : 'none'
              ..src = Uri.parse('$origin/api/zos/vehicle-renderer/index.html')
                  .replace(
                    queryParameters: {
                      'mode': widget.mode,
                      'nonce': nonce,
                      'parent': Uri.base.origin,
                    },
                  )
                  .toString();
          },
        );
}
