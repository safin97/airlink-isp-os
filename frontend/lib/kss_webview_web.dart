import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

class KssWebView extends StatelessWidget {
  const KssWebView({super.key, required this.url});
  final String url;
  @override
  Widget build(BuildContext context) => HtmlElementView.fromTagName(
    tagName: 'iframe',
    onElementCreated: (element) {
      final frame = element as web.HTMLIFrameElement;
      frame.src = url;
      frame.title = 'KSS external service';
      frame.referrerPolicy = 'no-referrer';
      frame.setAttribute('sandbox', 'allow-scripts allow-forms allow-popups');
      frame.setAttribute(
        'allow',
        'camera \'none\'; microphone \'none\'; geolocation \'none\'',
      );
      frame.style.border = '0';
      frame.style.width = '100%';
      frame.style.height = '100%';
    },
  );
}
