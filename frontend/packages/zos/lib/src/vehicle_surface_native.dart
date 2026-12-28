import 'dart:async';
import 'strings.dart';
import 'vehicle_renderer_words.dart';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:webview_flutter/webview_flutter.dart';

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
  WebViewController? controller;
  bool ready = false, failed = false;
  Timer? timer;
  @override
  void initState() {
    super.initState();
    if (!(defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS) ||
        widget.base.isEmpty ||
        WebViewPlatform.instance == null) {
      failed = true;
      return;
    }
    final origin = Uri.parse(widget.base).origin;
    controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xffeef2f6))
      ..addJavaScriptChannel(
        'ZosVehicle',
        onMessageReceived: (message) {
          try {
            final data = jsonDecode(message.message);
            if (data['channel'] != 'zos-vehicles') return;
            if (data['type'] == 'ready') {
              ready = true;
              timer?.cancel();
              send();
            }
            if (data['type'] == 'error' && mounted) {
              setState(() => failed = true);
            }
            if (data['type'] == 'tap') {
              widget.onTap?.call(
                (data['lat'] as num).toDouble(),
                (data['lng'] as num).toDouble(),
              );
            }
          } catch (_) {}
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) =>
              Uri.tryParse(request.url)?.origin == origin
              ? NavigationDecision.navigate
              : NavigationDecision.prevent,
          onWebResourceError: (error) {
            if (error.isForMainFrame == true && mounted) {
              setState(() => failed = true);
            }
          },
        ),
      )
      ..loadRequest(
        Uri.parse(
          '$origin/api/zos/vehicle-renderer/index.html?mode=${widget.mode}',
        ),
      );
    timer = Timer(const Duration(seconds: 20), () {
      if (mounted && !ready) setState(() => failed = true);
    });
  }

  ZosLanguage language = ZosLanguage.english;
  bool night = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    language = ZosLocale.of(context);
    night = Theme.of(context).brightness == Brightness.dark;
    send();
  }

  void send() {
    if (ready) {
      controller?.runJavaScript(
        'window.zosUpdate(${jsonEncode(vehicleRendererState(language, widget.state, night: night))});',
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
    controller?.loadRequest(Uri.parse('about:blank'));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => failed || controller == null
      ? widget.fallback
      : WebViewWidget(
          controller: controller!,
          gestureRecognizers: {
            Factory<OneSequenceGestureRecognizer>(
              () => EagerGestureRecognizer(),
            ),
          },
        );
}
