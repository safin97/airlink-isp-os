import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'app_language.dart';
import 'app_workspace.dart';
import 'kss_design.dart';
import 'kss_webview_native.dart'
    if (dart.library.js_interop) 'kss_webview_web.dart';

class KssEmbeddedPage extends StatelessWidget {
  const KssEmbeddedPage({super.key, required this.app, required this.url});
  final WorkspaceAppDefinition app;
  final String url;
  @override
  Widget build(BuildContext context) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || uri.userInfo.isNotEmpty) {
      return const KssEmpty('This service is unavailable.');
    }
    return Column(
      children: [
        Material(
          child: ListTile(
            dense: true,
            title: Text(uri.host),
            subtitle: Text(tr('External service')),
            trailing: TextButton.icon(
              onPressed: () =>
                  launchUrl(uri, mode: LaunchMode.externalApplication),
              icon: const Icon(Icons.open_in_new, size: 18),
              label: Text(tr('Open in browser')),
            ),
          ),
        ),
        Expanded(child: KssWebView(url: url)),
      ],
    );
  }
}

class KssInternalPage extends StatelessWidget {
  const KssInternalPage({
    super.key,
    required this.app,
    required this.route,
    this.builder,
  });
  final WorkspaceAppDefinition app;
  final String route;
  final WidgetBuilder? builder;
  @override
  Widget build(BuildContext context) => builder == null
      ? const KssEmpty('This service is unavailable.')
      : Builder(builder: builder!);
}
