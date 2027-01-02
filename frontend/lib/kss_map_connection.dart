import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:zos/zos.dart';
import 'app_language.dart';

class KssMapConnection extends StatefulWidget {
  const KssMapConnection({super.key, required this.client});
  final ZosClient client;
  @override
  State<KssMapConnection> createState() => _KssMapConnectionState();
}

class _KssMapConnectionState extends State<KssMapConnection> {
  Map<String, dynamic>? config;
  String? error;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() => error = null);
    try {
      final data = await widget.client.call('/zos/maps/config');
      if (mounted) {
        setState(() => config = Map<String, dynamic>.from(data as Map));
      }
    } catch (_) {
      if (mounted) {
        setState(() => error = tr('Something went wrong. Try again.'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final origin = widget.client.base.isEmpty
        ? (['http', 'https'].contains(Uri.base.scheme) ? Uri.base.origin : '')
        : widget.client.base;
    final url = '$origin/api/zos/maps/config';
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.map_outlined, size: 48),
                  Text(
                    'OpenStreetMap',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 12),
                  Text(tr('Maps and address search use the KSS API.')),
                  if (config == null && error == null)
                    const LinearProgressIndicator(),
                  if (error != null) ...[
                    Text(error!),
                    TextButton(onPressed: load, child: Text(tr('Try again'))),
                  ],
                  if (config != null) ...[
                    const SizedBox(height: 16),
                    Text(tr('Public maps API')),
                    SelectableText(url, textDirection: TextDirection.ltr),
                    TextButton.icon(
                      onPressed: () =>
                          Clipboard.setData(ClipboardData(text: url)),
                      icon: const Icon(Icons.copy),
                      label: Text(tr('Copy link')),
                    ),
                    const SizedBox(height: 12),
                    Text(tr('Address search API')),
                    SelectableText(
                      '$origin/api/zos/maps/search?q=Zakho',
                      textDirection: TextDirection.ltr,
                    ),
                    const SizedBox(height: 12),
                    Text('${config!['search_provider']}'),
                    Text('${config!['routing_provider']}'),
                    const SizedBox(height: 12),
                    Text(
                      tr(
                        'Public map and search services have usage limits. Dedicated providers can be configured on the server.',
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      icon: const Icon(Icons.search),
                      label: Text(tr('Search map')),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => Localizations.override(
                            context: context,
                            delegates: [
                              ZosLanguageDelegate(
                                ZosLanguage.fromCode(appLanguage.value.code),
                              ),
                            ],
                            child: Directionality(
                              textDirection: appLanguage.value.rtl
                                  ? TextDirection.rtl
                                  : TextDirection.ltr,
                              child: MapPlacePickerPage(
                                base: widget.client.base,
                                client: widget.client.client,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
