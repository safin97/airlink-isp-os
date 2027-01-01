import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'kss_design.dart';

class KssWebView extends StatefulWidget {
  const KssWebView({super.key, required this.url});
  final String url;
  @override
  State<KssWebView> createState() => _KssWebViewState();
}

class _KssWebViewState extends State<KssWebView> {
  WebViewController? controller;
  bool failed = false;
  @override
  void initState() {
    super.initState();
    if (const [
      TargetPlatform.android,
      TargetPlatform.iOS,
      TargetPlatform.macOS,
    ].contains(defaultTargetPlatform)) {
      final target = Uri.parse(widget.url);
      controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setNavigationDelegate(
          NavigationDelegate(
            onNavigationRequest: (request) {
              final uri = Uri.tryParse(request.url);
              return uri?.scheme == 'https' &&
                      uri?.host == target.host &&
                      uri?.port == target.port
                  ? NavigationDecision.navigate
                  : NavigationDecision.prevent;
            },
            onWebResourceError: (error) {
              if (error.isForMainFrame == true && mounted) {
                setState(() => failed = true);
              }
            },
          ),
        )
        ..loadRequest(target);
    }
  }

  @override
  Widget build(BuildContext context) => controller == null
      ? const KssEmpty('Open this external service in your browser.')
      : failed
      ? const KssEmpty(
          'This website could not be embedded. Open it in your browser.',
        )
      : WebViewWidget(controller: controller!);
}
