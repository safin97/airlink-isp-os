import 'package:flutter/material.dart';
import 'package:zos/zos.dart';

import 'airlink_advertisements.dart' show offerLanguages, emptyOfferText;
import 'airlink_offer.dart';
import 'api.dart' show ApiException;
import 'airlink_promotions.dart' show packageColors, packageIcons;
import 'app_language.dart';

/// Sends one request to the server: KSS (ZosClient.call) or AirLink OS (Api.request).
typedef AirLinkCall =
    Future<dynamic> Function(String path, {String method, Object? body});

bool _status(Object error, int status) =>
    (error is ZosError && error.status == status) ||
    (error is ApiException && error.status == status);

String packageProblem(Object error) => tr(
  _status(error, 409)
      ? 'This changed on another device. Refresh and try again.'
      : _status(error, 422)
      ? 'Check the fields: an English name is needed, and badge text for a featured package.'
      : 'It could not be saved. Try again.',
);

/// Text in the four page languages, edited together.
class _Words {
  _Words([dynamic value])
    : fields = {
        for (final code in offerLanguages.keys)
          code: TextEditingController(
            text: value is Map ? '${value[code] ?? ''}' : '',
          ),
      };
  final Map<String, TextEditingController> fields;
  Map<String, String> get value => {
    for (final e in fields.entries) e.key: e.value.text.trim(),
  };
  bool get isEmpty => fields['en']!.text.trim().isEmpty;
  void dispose() {
    for (final c in fields.values) {
      c.dispose();
    }
  }
}

Widget _wordFields(
  String label,
  _Words words, {
  String keyPrefix = '',
  bool required = false,
}) => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    for (final MapEntry(key: code, value: language) in offerLanguages.entries)
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          key: keyPrefix.isEmpty ? null : ValueKey('$keyPrefix-$code'),
          controller: words.fields[code],
          textDirection: code == 'en' ? TextDirection.ltr : TextDirection.rtl,
          decoration: InputDecoration(
            labelText:
                '${tr(label)} · $language${required && code == 'en' ? ' *' : ''}',
            border: const OutlineInputBorder(),
          ),
        ),
      ),
  ],
);

/// The owner's list of monthly package cards.
class AirLinkPackagesAdmin extends StatefulWidget {
  const AirLinkPackagesAdmin({
    super.key,
    required this.call,
    this.base = '/zos/airlink/packages',
  });
  final AirLinkCall call;

  /// Where the packages live: /zos/airlink/packages for the KSS owner,
  /// /airlink-packages for the AirLink OS owner. Both are the same list.
  final String base;
  @override
  State<AirLinkPackagesAdmin> createState() => _AirLinkPackagesAdminState();
}

class _AirLinkPackagesAdminState extends State<AirLinkPackagesAdmin>
    with LanguageRebuild {
  bool busy = true;
  String? error;
  List<Map<String, dynamic>> rows = [];

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final data = await widget.call(widget.base);
      if (mounted) {
        setState(
          () => rows = [
            for (final row in data['packages'] as List)
              Map<String, dynamic>.from(row),
          ],
        );
      }
    } catch (e) {
      if (mounted) setState(() => error = packageProblem(e));
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> edit([Map<String, dynamic>? row]) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => AirLinkPackageEditor(
          call: widget.call,
          base: widget.base,
          package: row,
          nextSort: rows.length,
        ),
      ),
    );
    if (saved == true && mounted) load();
  }

  Future<void> put(
    Map<String, dynamic> row,
    Map<String, dynamic> change,
  ) async {
    setState(() => busy = true);
    try {
      await widget.call(
        '${widget.base}/${row['id']}',
        method: 'PUT',
        body: {...packageBody(row), ...change},
      );
      await load();
    } catch (e) {
      if (mounted) {
        setState(() {
          error = packageProblem(e);
          busy = false;
        });
      }
    }
  }

  Future<void> remove(Map<String, dynamic> row) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(tr('Delete this package?')),
        content: Text(tr('It is removed from all customer devices.')),
        actions: [
          TextButton(
            key: const ValueKey('airlink-package-delete-no'),
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            key: const ValueKey('airlink-package-delete-yes'),
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(tr('Delete package')),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => busy = true);
    try {
      await widget.call(
        '${widget.base}/${row['id']}?version=${row['version']}',
        method: 'DELETE',
      );
      await load();
    } catch (e) {
      if (mounted) {
        setState(() {
          error = packageProblem(e);
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(24),
    children: [
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        runSpacing: 12,
        children: [
          Text(
            tr('Monthly internet packages'),
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          FilledButton.icon(
            key: const ValueKey('airlink-package-new'),
            onPressed: busy ? null : () => edit(),
            icon: const Icon(Icons.add),
            label: Text(tr('Add package')),
          ),
        ],
      ),
      const SizedBox(height: 8),
      Text(tr('Published changes appear automatically on customer devices.')),
      const SizedBox(height: 16),
      if (busy) const LinearProgressIndicator(),
      if (error != null)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      for (final row in rows)
        Card.outlined(
          key: ValueKey('airlink-package-row-${row['id']}'),
          margin: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                CircleAvatar(
                  backgroundColor:
                      packageColors[row['color']] ?? packageColors['blue'],
                  foregroundColor: Colors.white,
                  child: Icon(packageIcons[row['icon']] ?? Icons.wifi_rounded),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 160),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        offerText(row['name']),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        '${offerPrice(row['price_iqd'])} IQD / ${tr('month')}',
                      ),
                      if (row['featured'] == true)
                        Text(
                          '★ ${offerText(row['badge'])}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                    ],
                  ),
                ),
                Switch(
                  key: ValueKey('airlink-package-enabled-${row['id']}'),
                  value: row['enabled'] == true,
                  onChanged: busy ? null : (on) => put(row, {'enabled': on}),
                ),
                Text(tr(row['enabled'] == true ? 'Published' : 'Hidden')),
                TextButton.icon(
                  key: ValueKey('airlink-package-edit-${row['id']}'),
                  onPressed: busy ? null : () => edit(row),
                  icon: const Icon(Icons.edit_outlined),
                  label: Text(tr('Edit')),
                ),
                IconButton(
                  key: ValueKey('airlink-package-delete-${row['id']}'),
                  tooltip: tr('Delete package'),
                  onPressed: busy ? null : () => remove(row),
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
          ),
        ),
    ],
  );
}

Map<String, dynamic> packageBody(Map<String, dynamic> row) => {
  for (final key in [
    'name',
    'description',
    'benefits',
    'price_iqd',
    'color',
    'icon',
    'featured',
    'badge',
    'enabled',
    'sort',
    'version',
  ])
    if (row.containsKey(key)) key: row[key],
};

/// Change one package: names, price, colour, icon, badge and benefits.
class AirLinkPackageEditor extends StatefulWidget {
  const AirLinkPackageEditor({
    super.key,
    required this.call,
    this.base = '/zos/airlink/packages',
    this.package,
    this.nextSort = 0,
  });
  final AirLinkCall call;
  final String base;
  final Map<String, dynamic>? package;
  final int nextSort;
  @override
  State<AirLinkPackageEditor> createState() => _AirLinkPackageEditorState();
}

class _AirLinkPackageEditorState extends State<AirLinkPackageEditor>
    with LanguageRebuild {
  late final row = widget.package ?? const <String, dynamic>{};
  late final name = _Words(row['name']);
  late final description = _Words(row['description']);
  late final badge = _Words(row['badge']);
  late final benefits = [
    for (final b in row['benefits'] as List? ?? const []) _Words(b),
  ];
  late final price = TextEditingController(
    text: row['price_iqd'] == null ? '' : '${row['price_iqd']}',
  );
  late final sort = TextEditingController(
    text: '${row['sort'] ?? widget.nextSort}',
  );
  late String color = '${row['color'] ?? 'blue'}';
  late String icon = '${row['icon'] ?? 'wifi'}';
  late bool featured = row['featured'] == true;
  late bool enabled = row['enabled'] ?? true;
  bool saving = false;
  String? problem;

  @override
  void dispose() {
    for (final w in [name, description, badge, ...benefits]) {
      w.dispose();
    }
    price.dispose();
    sort.dispose();
    super.dispose();
  }

  Future<void> save() async {
    final amount = int.tryParse(price.text.replaceAll(RegExp(r'[^0-9]'), ''));
    if (name.isEmpty || amount == null || amount < 1) {
      setState(() => problem = tr('Write an English name and a price.'));
      return;
    }
    if (featured && badge.isEmpty) {
      setState(() => problem = tr('Write the featured badge text.'));
      return;
    }
    setState(() {
      saving = true;
      problem = null;
    });
    final body = {
      'name': name.value,
      'description': description.value,
      'benefits': [
        for (final b in benefits)
          if (!b.isEmpty) b.value,
      ],
      'price_iqd': amount,
      'color': color,
      'icon': icon,
      'featured': featured,
      'badge': featured ? badge.value : emptyOfferText(),
      'enabled': enabled,
      'sort': int.tryParse(sort.text) ?? 0,
      if (widget.package != null) 'version': row['version'],
    };
    try {
      await widget.call(
        widget.package == null ? widget.base : '${widget.base}/${row['id']}',
        method: widget.package == null ? 'POST' : 'PUT',
        body: body,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          problem = packageProblem(e);
          saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(tr(widget.package == null ? 'Add package' : 'Edit package')),
    ),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (problem != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      problem!,
                      key: const ValueKey('airlink-package-problem'),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                _wordFields(
                  'Package name',
                  name,
                  keyPrefix: 'airlink-package-name',
                  required: true,
                ),
                TextField(
                  key: const ValueKey('airlink-package-price'),
                  controller: price,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: '${tr('Monthly price')} (IQD) *',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 18),
                Text(tr('Colour')),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final MapEntry(key: value, value: shade)
                        in packageColors.entries)
                      ChoiceChip(
                        key: ValueKey('airlink-package-color-$value'),
                        avatar: CircleAvatar(backgroundColor: shade),
                        label: Text(tr(_colorNames[value] ?? value)),
                        selected: color == value,
                        onSelected: (_) => setState(() => color = value),
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                Text(tr('Icon')),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final MapEntry(key: value, value: glyph)
                        in packageIcons.entries)
                      ChoiceChip(
                        key: ValueKey('airlink-package-icon-$value'),
                        label: Icon(glyph),
                        selected: icon == value,
                        onSelected: (_) => setState(() => icon = value),
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                SwitchListTile(
                  key: const ValueKey('airlink-package-featured'),
                  contentPadding: EdgeInsets.zero,
                  value: featured,
                  onChanged: (on) => setState(() => featured = on),
                  title: Text(tr('Featured package')),
                  subtitle: Text(tr('Shows a badge and raises the card.')),
                ),
                if (featured)
                  _wordFields(
                    'Badge text',
                    badge,
                    keyPrefix: 'airlink-package-badge',
                    required: true,
                  ),
                const SizedBox(height: 8),
                _wordFields('Description', description),
                const SizedBox(height: 8),
                Text(
                  tr('Benefits'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(
                  tr(
                    'Add only benefits you have checked. Customers see them on the card.',
                  ),
                ),
                const SizedBox(height: 10),
                for (final (i, b) in benefits.indexed)
                  Card.outlined(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 12, 4, 2),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: _wordFields(
                              '${tr('Benefit')} ${i + 1}',
                              b,
                              keyPrefix: 'airlink-package-benefit-$i',
                            ),
                          ),
                          IconButton(
                            tooltip: tr('Remove'),
                            onPressed: () =>
                                setState(() => benefits.removeAt(i).dispose()),
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (benefits.length < 8)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      key: const ValueKey('airlink-package-benefit-add'),
                      onPressed: () => setState(() => benefits.add(_Words())),
                      icon: const Icon(Icons.add),
                      label: Text(tr('Add benefit')),
                    ),
                  ),
                const SizedBox(height: 12),
                TextField(
                  controller: sort,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: tr('Order on the page (0 is first)'),
                    border: const OutlineInputBorder(),
                  ),
                ),
                SwitchListTile(
                  key: const ValueKey('airlink-package-enabled'),
                  contentPadding: EdgeInsets.zero,
                  value: enabled,
                  onChanged: (on) => setState(() => enabled = on),
                  title: Text(tr('Show on the AirLink Company page')),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  key: const ValueKey('airlink-package-save'),
                  onPressed: saving ? null : save,
                  icon: const Icon(Icons.save_outlined),
                  label: Text(tr('Save package')),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

const _colorNames = {
  'blue': 'Blue',
  'green': 'Green',
  'orange': 'Orange',
  'purple': 'Purple',
  'navy': 'Dark blue',
};

/// The owner's list of covered areas, shown under Network Coverage.
class AirLinkCoverageAdmin extends StatefulWidget {
  const AirLinkCoverageAdmin({super.key, required this.client});
  final ZosClient client;
  @override
  State<AirLinkCoverageAdmin> createState() => _AirLinkCoverageAdminState();
}

class _AirLinkCoverageAdminState extends State<AirLinkCoverageAdmin>
    with LanguageRebuild {
  bool busy = true;
  String? message;
  bool failed = false;
  int version = 0;
  List<_Words> areas = [];
  _Words note = _Words();

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    for (final w in [...areas, note]) {
      w.dispose();
    }
    super.dispose();
  }

  Future<void> load() async {
    setState(() => busy = true);
    try {
      final data = await widget.client.call('/zos/airlink/coverage');
      if (!mounted) return;
      setState(() {
        for (final w in [...areas, note]) {
          w.dispose();
        }
        areas = [for (final a in data['areas'] as List) _Words(a)];
        note = _Words(data['note']);
        version = (data['version'] as num?)?.toInt() ?? 0;
        message = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          message = packageProblem(e);
          failed = true;
        });
      }
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> save() async {
    setState(() => busy = true);
    try {
      final data = await widget.client.call(
        '/zos/airlink/coverage',
        method: 'PUT',
        body: {
          'areas': [
            for (final a in areas)
              if (!a.isEmpty) a.value,
          ],
          'note': note.value,
          'version': version,
        },
      );
      if (!mounted) return;
      setState(() {
        version = (data['version'] as num?)?.toInt() ?? version + 1;
        message = tr('Saved');
        failed = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          message = packageProblem(e);
          failed = true;
        });
      }
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(24),
    children: [
      Text(
        tr('Network Coverage'),
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      const SizedBox(height: 8),
      Text(
        tr(
          'List the areas AirLink covers. Tower positions are never shown to customers.',
        ),
      ),
      const SizedBox(height: 16),
      if (busy) const LinearProgressIndicator(),
      if (message != null)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            message!,
            key: const ValueKey('airlink-coverage-message'),
            style: TextStyle(
              color: failed ? Theme.of(context).colorScheme.error : null,
            ),
          ),
        ),
      for (final (i, area) in areas.indexed)
        Card.outlined(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 4, 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _wordFields(
                    '${tr('Area')} ${i + 1}',
                    area,
                    keyPrefix: 'airlink-area-$i',
                    required: true,
                  ),
                ),
                IconButton(
                  tooltip: tr('Remove'),
                  onPressed: () => setState(() => areas.removeAt(i).dispose()),
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
          ),
        ),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          key: const ValueKey('airlink-area-add'),
          onPressed: () => setState(() => areas.add(_Words())),
          icon: const Icon(Icons.add_location_alt_outlined),
          label: Text(tr('Add area')),
        ),
      ),
      const SizedBox(height: 12),
      _wordFields('Note for customers', note),
      const SizedBox(height: 8),
      FilledButton.icon(
        key: const ValueKey('airlink-coverage-save'),
        onPressed: busy ? null : save,
        icon: const Icon(Icons.save_outlined),
        label: Text(tr('Save coverage')),
      ),
    ],
  );
}
