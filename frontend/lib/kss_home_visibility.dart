import 'package:flutter/material.dart';
import 'app_language.dart';
import 'app_workspace.dart';
import 'kss_design.dart';

/// Home presentation is independent of catalog publishing and app permissions.
class KssHomeVisibility extends StatefulWidget {
  const KssHomeVisibility({
    super.key,
    required this.apps,
    required this.config,
    required this.onChanged,
    this.busy = false,
  });
  final List<Map<String, dynamic>> apps;
  final Map<String, dynamic> config;
  final ValueChanged<Map<String, dynamic>> onChanged;
  final bool busy;
  @override
  State<KssHomeVisibility> createState() => _KssHomeVisibilityState();
}

class _KssHomeVisibilityState extends State<KssHomeVisibility> {
  String query = '';
  String name(Map<String, dynamic> row) {
    final label = kssWords(row['name'] ?? {});
    if (label.isNotEmpty) return label;
    final source = row['mode'] == 'section' ? row['source_app'] : row['id'];
    return workspaceApps.where((a) => a.id == source).firstOrNull?.title ??
        '${row['id']}';
  }

  bool available(Map<String, dynamic> row) {
    final parent = widget.apps
        .where((a) => a['id'] == row['parent'])
        .firstOrNull;
    return row['hidden'] != true &&
        row['active'] != false &&
        parent?['hidden'] != true &&
        parent?['active'] != false;
  }

  bool selected(Map<String, dynamic> row) {
    final explicit = kssMap(widget.config['home_visibility'])[row['id']];
    if (explicit is bool) return explicit;
    return row['mode'] == 'section' ||
        row['id'] == 'airlink-company' ||
        kssRows(
          widget.config['shortcuts'],
        ).any((s) => s['app_id'] == row['id'] && s['action'] != 'taxi');
  }

  void change(String id, bool value) => widget.onChanged({
    ...kssMap(widget.config['home_visibility']),
    id: value,
  });
  @override
  Widget build(BuildContext context) {
    final rows = widget.apps
        .where((a) => name(a).toLowerCase().contains(query.toLowerCase()))
        .toList();
    return KssCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr('Show on Home'),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          Text(
            tr(
              'Choose the sections and apps shown on Home. They remain available in All apps.',
            ),
          ),
          const SizedBox(height: 8),
          Text(
            tr(
              'Turn on an app to add a direct Home shortcut. Save to apply your choices.',
            ),
          ),
          const SizedBox(height: 16),
          if (widget.apps.isEmpty)
            Text(tr('Add sections and apps in Applications & sectors first.'))
          else ...[
            TextField(
              key: const ValueKey('home-visibility-search'),
              decoration: InputDecoration(
                labelText: tr('Search sections and apps'),
                prefixIcon: const Icon(Icons.search),
              ),
              onChanged: (value) => setState(() => query = value),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final value in [true, false])
                  TextButton(
                    onPressed: widget.busy
                        ? null
                        : () => widget.onChanged({
                            ...kssMap(widget.config['home_visibility']),
                            for (final row in rows.where(available))
                              '${row['id']}': value,
                          }),
                    child: Text(
                      tr(value ? 'Show listed entries' : 'Hide listed entries'),
                    ),
                  ),
              ],
            ),
            for (final row in rows)
              SwitchListTile.adaptive(
                key: ValueKey('home-visibility-${row['id']}'),
                contentPadding: EdgeInsets.zero,
                secondary: Icon(
                  row['mode'] == 'section'
                      ? Icons.folder_outlined
                      : Icons.apps_rounded,
                ),
                title: Text(tr(name(row))),
                subtitle: Text(
                  !available(row)
                      ? tr('Hidden or disabled in the catalog')
                      : row['mode'] == 'section'
                      ? tr('Section')
                      : '${tr('Application')} · ${name(widget.apps.where((a) => a['id'] == row['parent']).firstOrNull ?? {'id': ''})}',
                ),
                value: available(row) && selected(row),
                onChanged: widget.busy || !available(row)
                    ? null
                    : (value) => change('${row['id']}', value),
              ),
          ],
        ],
      ),
    );
  }
}
