import 'package:flutter/material.dart';
import 'package:zos/zos.dart';
import 'app_language.dart';

class KssFlightConnection extends StatefulWidget {
  const KssFlightConnection({super.key, required this.client});
  final ZosClient client;
  @override
  State<KssFlightConnection> createState() => _KssFlightConnectionState();
}

class _KssFlightConnectionState extends State<KssFlightConnection> {
  final keyField = TextEditingController(),
      limit = TextEditingController(text: '50');
  Map<String, dynamic>? connection;
  bool enabled = false, busy = true, clearKey = false;
  String? message;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    keyField.dispose();
    limit.dispose();
    super.dispose();
  }

  void fill(Map<String, dynamic> value) {
    connection = value;
    enabled = value['enabled'] == true;
    limit.text = '${value['daily_limit'] ?? 50}';
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final data = await widget.client.call('/zos/kss/flights/connection');
      if (mounted) setState(() => fill(Map<String, dynamic>.from(data as Map)));
    } catch (e) {
      if (mounted) {
        setState(
          () => message = tr(
            e is ZosError ? e.message : 'Something went wrong. Try again.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    final cap = int.tryParse(limit.text.trim());
    if (cap == null || cap < 1 || cap > 10000) {
      setState(() => message = tr('Enter a daily limit from 1 to 10000.'));
      return;
    }
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final data = await widget.client.call(
        '/zos/kss/flights/connection',
        method: 'PUT',
        body: {
          'enabled': enabled,
          'version': connection?['version'] ?? 0,
          'daily_limit': cap,
          'clear_key': clearKey,
          if (keyField.text.trim().isNotEmpty) 'api_key': keyField.text.trim(),
        },
      );
      if (mounted) {
        setState(() {
          fill(Map<String, dynamic>.from(data as Map));
          keyField.clear();
          clearKey = false;
          message = tr('Connection saved.');
        });
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => message = tr(
            e is ZosError ? e.message : 'Something went wrong. Try again.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr('Google Flights connection'),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          Text(
            tr(
              'Google Flights results are supplied through SerpApi. Add your key to activate search.',
            ),
          ),
          const SizedBox(height: 12),
          if (busy && connection == null)
            const Center(child: CircularProgressIndicator())
          else if (connection != null) ...[
            Text(
              tr(
                connection!['enabled'] == true &&
                        connection!['key_saved'] == true
                    ? 'Connection enabled'
                    : 'Connection inactive',
              ),
            ),
            Text(
              '${tr('Provider searches today')}: ${connection!['searches_today'] ?? 0}',
            ),
            TextField(
              key: const ValueKey('google-flights-key'),
              controller: keyField,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: tr('SerpApi API key'),
                helperText: tr(
                  connection!['key_saved'] == true
                      ? 'Key saved. Leave blank to keep it.'
                      : 'The key is stored encrypted on the server.',
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('google-flights-limit'),
              controller: limit,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: tr('Maximum provider searches per day'),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr('Enable Google Flights search')),
              value: enabled,
              onChanged: busy ? null : (v) => setState(() => enabled = v),
            ),
            if (connection!['key_saved'] == true)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('Remove saved key')),
                value: clearKey,
                onChanged: busy
                    ? null
                    : (v) => setState(() {
                        clearKey = v ?? false;
                        if (clearKey) {
                          enabled = false;
                          keyField.clear();
                        }
                      }),
              ),
            FilledButton(
              key: const ValueKey('google-flights-save'),
              onPressed: busy ? null : save,
              child: Text(tr('Save connection')),
            ),
            Text(
              tr(
                'Google estimates are shown in USD. The manager confirms the final price in IQD.',
              ),
            ),
          ],
          if (message != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(message!),
            ),
          if (!busy && connection == null)
            TextButton(onPressed: load, child: Text(tr('Try again'))),
        ],
      ),
    ),
  );
}
