import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:zos/zos.dart';
import 'app_language.dart';
import 'kss_design.dart';
import 'kss_service_pages.dart';

class KssServicesAdmin extends StatefulWidget {
  const KssServicesAdmin({super.key, required this.client, this.appId});
  final ZosClient client;
  final String? appId;
  @override
  State<KssServicesAdmin> createState() => _KssServicesAdminState();
}

class _KssServicesAdminState extends State<KssServicesAdmin> {
  List<Map<String, dynamic>> apps = [],
      resources = [],
      bookings = [],
      documents = [];
  Map<String, dynamic>? config;
  Map<String, dynamic> options = {}, report = {};
  int? nextOffset;
  String? selected, error;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    selected = widget.appId;
    load();
  }

  String get path => '/zos/kss/services/$selected/manage';
  Future<void> load() async {
    setState(() => busy = true);
    try {
      if (selected == null) {
        final catalog = kssMap(
          await widget.client.call('/zos/kss/apps/manage'),
        );
        apps = [
          for (final a in catalog['apps'] as List? ?? [])
            if (a['mode'] != 'section') kssMap(a),
        ];
        if (apps.any((a) => a['id'] == 'zos')) {
          apps.add({
            'id': 'kss-bus',
            'name': {'en': 'Bus', 'ku': 'پاس', 'ckb': 'پاس', 'ar': 'حافلة'},
          });
        }
      } else {
        config = kssMap(await widget.client.call('$path/settings'));
        final data = kssMap(await widget.client.call('$path/resources'));
        final records = kssMap(await widget.client.call('$path/bookings'));
        options = kssMap(await widget.client.call('$path/options'));
        report = kssMap(await widget.client.call('$path/report'));
        nextOffset = data['next_offset'] as int?;
        resources = [
          for (final r in data['resources'] as List? ?? []) kssMap(r),
        ];
        bookings = [
          for (final r in records['bookings'] as List? ?? []) kssMap(r),
        ];
        if (config?['kind'] == 'pharmacy') {
          try {
            final docs = kssMap(await widget.client.call('$path/documents'));
            documents = [
              for (final d in docs['documents'] as List? ?? []) kssMap(d),
            ];
          } catch (_) {
            documents = [];
          }
        }
      }
      error = null;
    } catch (e) {
      error = miniError(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> editor([Map<String, dynamic>? row]) async {
    await miniPush(
      context,
      row == null ? 'Add inventory' : 'Edit inventory',
      KssResourceEditor(
        client: widget.client,
        appId: selected!,
        kind: '${config?['kind']}',
        initial: row,
      ),
    );
    await load();
  }

  Future<void> action(Map<String, dynamic> booking) async {
    final options = switch ('${booking['kind']}:${booking['status']}') {
      'delivery:requested' => ['assigned', 'rejected'],
      'delivery:assigned' => ['in_transit', 'cancelled'],
      'delivery:in_transit' => ['delivered'],
      'bus:confirmed' || 'hotels:confirmed' => ['checked_in', 'cancelled'],
      'bus:checked_in' || 'hotels:checked_in' => ['completed'],
      'jobs:submitted' => ['reviewing', 'rejected'],
      'jobs:reviewing' => ['shortlisted', 'rejected'],
      'jobs:shortlisted' => ['hired', 'rejected'],
      _ => <String>[],
    };
    final note = TextEditingController(), driver = TextEditingController();
    String? chosen = options.firstOrNull;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text('${booking['tracking_number']}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${kssMap(booking['data'])['customer_name']} · ${kssMap(booking['data'])['phone']}',
                ),
                if (options.isNotEmpty)
                  DropdownButtonFormField<String>(
                    initialValue: chosen,
                    items: [
                      for (final s in options)
                        DropdownMenuItem(value: s, child: Text(tr(s))),
                    ],
                    onChanged: (v) => set(() => chosen = v),
                  ),
                if (chosen == 'assigned')
                  DropdownButtonFormField<String>(
                    decoration: InputDecoration(labelText: tr('Courier')),
                    items: [
                      for (final d in this.options['drivers'] as List? ?? [])
                        DropdownMenuItem(
                          value: '${d['id']}',
                          child: Text('${d['name']} · ${d['plate']}'),
                        ),
                    ],
                    onChanged: (v) => driver.text = v ?? '',
                  ),
                TextField(
                  controller: note,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: tr(
                      chosen == 'delivered'
                          ? 'Received by / delivery confirmation'
                          : 'Notes',
                    ),
                  ),
                ),
                if (kssMap(booking['data'])['document_id'] != null)
                  TextButton(
                    onPressed: () => viewDocument(
                      '${kssMap(booking['data'])['document_id']}',
                    ),
                    child: Text(tr('View CV')),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(tr('Close')),
            ),
            if (chosen != null)
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: Text(tr('Save')),
              ),
          ],
        ),
      ),
    );
    if (ok == true) {
      try {
        await widget.client.call(
          '$path/bookings/${booking['id']}',
          method: 'POST',
          body: {
            'status': chosen,
            'version': booking['version'],
            'note': note.text,
            if (driver.text.isNotEmpty) 'driver_id': driver.text.trim(),
          },
        );
        await load();
      } catch (e) {
        if (mounted) setState(() => error = miniError(e));
      }
    }
    note.dispose();
    driver.dispose();
  }

  Future<void> viewDocument(String id) async {
    try {
      final data = kssMap(await widget.client.call('$path/documents/$id'));
      final bytes = base64Decode('${data['content_base64']}');
      if (!mounted) return;
      if ('${data['mime']}'.startsWith('image/')) {
        await miniPush(
          context,
          'Private document',
          InteractiveViewer(child: Image.memory(bytes)),
        );
      } else {
        await FilePicker.saveFile(fileName: 'document.pdf', bytes: bytes);
      }
    } catch (e) {
      if (mounted) setState(() => error = miniError(e));
    }
  }

  Future<void> review(Map<String, dynamic> document) async {
    List<Map<String, dynamic>> items;
    try {
      final data = await widget.client.call(
        '/zos/kss/apps/$selected/items/manage',
      );
      items = [
        for (final i in data['items'] as List? ?? [])
          if (i['prescription_required'] == true) kssMap(i),
      ];
    } catch (e) {
      if (mounted) setState(() => error = miniError(e));
      return;
    }
    if (!mounted) return;
    final quantities = <String, int>{};
    String status = 'approved';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(tr('Review prescription')),
          content: SizedBox(
            width: 420,
            height: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton(
                    onPressed: () => viewDocument('${document['id']}'),
                    child: Text(tr('View document')),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: status,
                    items: [
                      for (final s in ['approved', 'rejected'])
                        DropdownMenuItem(value: s, child: Text(tr(s))),
                    ],
                    onChanged: (s) => set(() => status = s!),
                  ),
                  if (status == 'approved') ...[
                    Text(tr('Approve medicines and maximum quantities')),
                    for (final item in items) ...[
                      CheckboxListTile(
                        value: quantities.containsKey('${item['id']}'),
                        secondary: '${item['image'] ?? ''}'.isEmpty
                            ? null
                            : KssImage(
                                '${item['image']}',
                                width: 48,
                                height: 48,
                              ),
                        title: Text(
                          kssWords(item['name']).isEmpty
                              ? '${item['price_iqd']} IQD · ${item['id']}'
                              : kssWords(item['name']),
                        ),
                        onChanged: (v) => set(() {
                          if (v == true) {
                            quantities['${item['id']}'] = 1;
                          } else {
                            quantities.remove('${item['id']}');
                          }
                        }),
                      ),
                      if (quantities.containsKey('${item['id']}'))
                        TextFormField(
                          key: ValueKey(item['id']),
                          initialValue: '1',
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: tr('Maximum quantity'),
                          ),
                          onChanged: (v) => quantities['${item['id']}'] =
                              int.tryParse(v) ?? 0,
                        ),
                    ],
                    Text(
                      tr(
                        'Approval expires in 7 days and can be dispensed once.',
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(tr('Back')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(tr('Confirm')),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      try {
        await widget.client.call(
          '$path/documents/${document['id']}/review',
          method: 'POST',
          body: {
            'status': status,
            'item_ids': status == 'approved'
                ? quantities.keys.toList()
                : <String>[],
            'quantities': status == 'approved' ? quantities : <String, int>{},
            'expires_at': DateTime.now()
                .add(const Duration(days: 7))
                .toUtc()
                .toIso8601String(),
          },
        );
        await load();
      } catch (e) {
        if (mounted) setState(() => error = miniError(e));
      }
    }
  }

  Future<void> moreResources() async {
    if (nextOffset == null) return;
    try {
      final data = await widget.client.call(
        '$path/resources?offset=$nextOffset',
      );
      if (mounted) {
        setState(() {
          resources.addAll([
            for (final r in data['resources'] as List? ?? []) kssMap(r),
          ]);
          nextOffset = data['next_offset'] as int?;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = miniError(e));
    }
  }

  @override
  Widget build(BuildContext context) => KssPageBody(
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              tr('Mini-app management'),
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          ),
          IconButton(onPressed: load, icon: const Icon(Icons.refresh)),
        ],
      ),
      if (busy) const LinearProgressIndicator(),
      if (error != null)
        Text(
          error!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      if (selected == null) ...[
        for (final app in apps)
          Card(
            child: ListTile(
              leading: const Icon(Icons.widgets_outlined),
              title: Text(
                kssWords(app['name']).isEmpty
                    ? '${app['id']}'
                    : kssWords(app['name']),
              ),
              subtitle: Text('${app['id']}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => miniPush(
                context,
                'Mini-app management',
                KssServicesAdmin(client: widget.client, appId: '${app['id']}'),
              ),
            ),
          ),
      ] else if (config != null) ...[
        const SizedBox(height: 16),
        if (selected == 'zos')
          OutlinedButton.icon(
            onPressed: () => miniPush(
              context,
              'Bus',
              KssServicesAdmin(client: widget.client, appId: 'kss-bus'),
            ),
            icon: const Icon(Icons.directions_bus),
            label: Text(tr('Bus')),
          ),
        if (report.isNotEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('Application analytics'),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  Text(
                    '${tr('Completed service value')}: ${report['completed_gross_iqd']} IQD',
                  ),
                  Text(
                    '${tr('Service fees')}: ${report['completed_fees_iqd']} IQD',
                  ),
                  Text(
                    '${tr('Accrued commission')}: ${report['accrued_commission_iqd']} IQD',
                  ),
                  for (final group in ['bookings', 'orders'])
                    for (final e in kssMap(report[group]).entries)
                      Text(
                        '${tr(group == 'bookings' ? 'Bookings' : 'Orders')} · ${tr(e.key)}: ${e.value}',
                      ),
                  Text(
                    tr(
                      'Service value does not confirm cash collection or commission payout.',
                    ),
                  ),
                ],
              ),
            ),
          ),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            OutlinedButton.icon(
              onPressed: () async {
                await miniPush(
                  context,
                  'Service settings',
                  KssServiceSettingsEditor(
                    client: widget.client,
                    appId: selected!,
                    initial: config!,
                    options: options,
                  ),
                );
                await load();
              },
              icon: const Icon(Icons.tune),
              label: Text(tr('Service settings')),
            ),
            FilledButton.icon(
              onPressed: () => editor(),
              icon: const Icon(Icons.add),
              label: Text(tr('Add inventory')),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          tr('Inventory & providers'),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        if (resources.isEmpty)
          Text(tr('No published inventory yet. Please check again soon.')),
        for (final r in resources)
          Card(
            child: ListTile(
              title: Text(kssWords(r['title'])),
              subtitle: Text(
                '${tr('${r['kind']}')} · ${tr(r['active'] == true ? 'Active' : 'Disabled')}',
              ),
              onTap: () => editor(r),
              trailing: IconButton(
                tooltip: tr('Archive'),
                icon: const Icon(Icons.archive_outlined),
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (c) => AlertDialog(
                      title: Text(tr('Archive inventory?')),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(c, false),
                          child: Text(tr('Back')),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(c, true),
                          child: Text(tr('Archive')),
                        ),
                      ],
                    ),
                  );
                  if (ok == true) {
                    try {
                      await widget.client.call(
                        '$path/resources/${r['id']}',
                        method: 'DELETE',
                      );
                      await load();
                    } catch (e) {
                      if (mounted) setState(() => error = miniError(e));
                    }
                  }
                },
              ),
            ),
          ),
        if (nextOffset != null)
          TextButton(onPressed: moreResources, child: Text(tr('Load more'))),
        const SizedBox(height: 24),
        Text(
          tr('Bookings & applications'),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        for (final b in bookings)
          Card(
            child: ListTile(
              title: Text('${b['tracking_number']}'),
              subtitle: Text(
                '${tr('${b['status']}')} · ${kssMap(b['data'])['customer_name']}\n${b['total_iqd']} IQD',
              ),
              onTap: () => action(b),
            ),
          ),
        if (documents.isNotEmpty) ...[
          const SizedBox(height: 24),
          Text(
            tr('Prescription review'),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          for (final d in documents)
            ListTile(
              title: Text('${d['name']}'),
              trailing: const Icon(Icons.medical_information_outlined),
              onTap: () => review(d),
            ),
        ],
      ],
    ],
  );
}

class KssServiceSettingsEditor extends StatefulWidget {
  const KssServiceSettingsEditor({
    super.key,
    required this.client,
    required this.appId,
    required this.initial,
    this.options = const {},
  });
  final ZosClient client;
  final String appId;
  final Map<String, dynamic> initial, options;
  @override
  State<KssServiceSettingsEditor> createState() =>
      _KssServiceSettingsEditorState();
}

class _KssServiceSettingsEditorState extends State<KssServiceSettingsEditor> {
  late Map<String, dynamic> data = Map.of(widget.initial);
  late final fields = {
    for (final k in [
      'color',
      'service_fee_iqd',
      'commission_percent',
      'boarding_before_minutes',
      'boarding_after_minutes',
      'delivery_base_iqd',
      'delivery_per_km_iqd',
      'delivery_per_kg_iqd',
      'express_extra_iqd',
      'pharmacy_license',
      'license_expires',
    ])
      k: TextEditingController(text: '${data[k] ?? ''}'),
  };
  late final pharmacists = TextEditingController(
    text: (data['pharmacist_ids'] as List? ?? []).join(', '),
  );
  bool get owner => widget.options['owner'] == true;
  String? error;
  bool busy = false;
  @override
  void dispose() {
    for (final c in fields.values) {
      c.dispose();
    }
    pharmacists.dispose();
    super.dispose();
  }

  Future<void> save() async {
    setState(() => busy = true);
    try {
      final payload = {
        ...data,
        for (final e in fields.entries)
          e.key:
              (e.key.endsWith('_iqd') ||
                  e.key.endsWith('_minutes') ||
                  e.key == 'commission_percent')
              ? int.tryParse(e.value.text)
              : e.value.text,
        'pharmacist_ids': pharmacists.text
            .split(',')
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .toList(),
      };
      if (payload['license_expires'] == '') payload['license_expires'] = null;
      await widget.client.call(
        '/zos/kss/services/${widget.appId}/manage/settings',
        method: 'PUT',
        body: payload,
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => error = miniError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => KssPageBody(
    children: [
      DropdownButtonFormField<String>(
        initialValue: '${data['kind']}',
        decoration: InputDecoration(labelText: tr('Application type')),
        items: [
          for (final k in [
            'taxi',
            'bus',
            'market',
            'food',
            'delivery',
            'pharmacy',
            'internet',
            'hotels',
            'airport',
            'jobs',
            'wallet',
            'catalog',
          ])
            DropdownMenuItem(value: k, child: Text(tr(k))),
        ],
        onChanged: owner ? (v) => setState(() => data['kind'] = v) : null,
      ),
      SwitchListTile(
        title: Text(tr('Active')),
        value: data['enabled'] == true,
        onChanged: owner ? (v) => setState(() => data['enabled'] = v) : null,
      ),
      for (final entry in fields.entries)
        if (!entry.key.startsWith('delivery_') &&
                entry.key != 'express_extra_iqd' ||
            data['kind'] == 'delivery')
          if (!['pharmacy_license', 'license_expires'].contains(entry.key) ||
              data['kind'] == 'pharmacy')
            if (!entry.key.startsWith('boarding_') || data['kind'] == 'bus')
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: TextField(
                  controller: entry.value,
                  enabled:
                      owner ||
                      ![
                        'color',
                        'commission_percent',
                        'boarding_before_minutes',
                        'boarding_after_minutes',
                        'pharmacy_license',
                        'license_expires',
                      ].contains(entry.key),
                  decoration: InputDecoration(
                    labelText: tr(serviceFieldLabel(entry.key)),
                  ),
                ),
              ),
      if (data['kind'] == 'pharmacy') ...[
        Text(tr('Authorized pharmacists')),
        for (final staff in widget.options['pharmacists'] as List? ?? [])
          CheckboxListTile(
            title: Text('${staff['name']}'),
            value: pharmacists.text
                .split(',')
                .map((s) => s.trim())
                .contains(staff['id']),
            onChanged: !owner
                ? null
                : (v) => setState(() {
                    final ids = pharmacists.text
                        .split(',')
                        .map((s) => s.trim())
                        .where((s) => s.isNotEmpty)
                        .toSet();
                    v == true
                        ? ids.add('${staff['id']}')
                        : ids.remove('${staff['id']}');
                    pharmacists.text = ids.join(',');
                  }),
          ),
      ],
      Text(
        tr(
          'Only the owner can change publishing, commission and pharmacy verification settings.',
        ),
      ),
      if (error != null) Text(error!),
      const SizedBox(height: 20),
      FilledButton(onPressed: busy ? null : save, child: Text(tr('Save'))),
    ],
  );
}

String serviceFieldLabel(String key) =>
    const {
      'color': 'Theme color (#RRGGBB)',
      'service_fee_iqd': 'Service fee (IQD)',
      'commission_percent': 'Commission (%)',
      'boarding_before_minutes': 'Boarding opens before departure (minutes)',
      'boarding_after_minutes': 'Boarding closes after departure (minutes)',
      'delivery_base_iqd': 'Delivery starting price (IQD)',
      'delivery_per_km_iqd': 'Price per kilometer (IQD)',
      'delivery_per_kg_iqd': 'Price per kilogram (IQD)',
      'express_extra_iqd': 'Express surcharge (IQD)',
      'pharmacy_license': 'Verified pharmacy license',
      'license_expires': 'License expiry (YYYY-MM-DD)',
      'category': 'Category',
      'city': 'City',
      'address': 'Address',
      'phone': 'Phone',
      'price_iqd': 'Price (IQD)',
      'capacity': 'Inventory capacity',
      'guests': 'Guests per room',
      'lat': 'Latitude',
      'lng': 'Longitude',
      'provider_id': 'Provider ID',
      'line_id': 'Bus line ID',
      'bus_id': 'Bus ID',
      'origin': 'Departure station',
      'destination': 'Arrival station',
      'airline': 'Airline',
      'baggage': 'Baggage',
      'fare_rules': 'Fare rules',
      'stops': 'Stops',
      'flight_number': 'Flight number',
      'source': 'Verified source',
      'facilities': 'Facilities, separated by commas',
    }[key] ??
    key;

class KssResourceEditor extends StatefulWidget {
  const KssResourceEditor({
    super.key,
    required this.client,
    required this.appId,
    required this.kind,
    this.initial,
  });
  final ZosClient client;
  final String appId, kind;
  final Map<String, dynamic>? initial;
  @override
  State<KssResourceEditor> createState() => _KssResourceEditorState();
}

class _KssResourceEditorState extends State<KssResourceEditor> {
  Map<String, dynamic> options = {}, report = {};
  int? nextOffset;
  @override
  void initState() {
    super.initState();
    loadOptions();
  }

  Future<void> loadOptions() async {
    try {
      final data = kssMap(
        await widget.client.call(
          '/zos/kss/services/${widget.appId}/manage/options',
        ),
      );
      if (mounted) setState(() => options = data);
    } catch (e) {
      if (mounted) setState(() => error = miniError(e));
    }
  }

  Widget fieldInput(MapEntry<String, TextEditingController> entry) {
    final key = entry.key;
    if (['provider_id', 'line_id', 'bus_id'].contains(key) ||
        data['kind'] == 'departure' &&
            ['origin', 'destination'].contains(key)) {
      final line = (options['lines'] as List? ?? [])
          .where((l) => '${l['id']}' == fields['line_id']!.text)
          .firstOrNull;
      final rows = key == 'provider_id'
          ? options['providers'] as List? ?? []
          : key == 'line_id'
          ? options['lines'] as List? ?? []
          : key == 'bus_id'
          ? (options['buses'] as List? ?? [])
                .where((b) => '${b['line_id']}' == fields['line_id']!.text)
                .toList()
          : (line?['stations'] as List? ?? []);
      final stations = ['origin', 'destination'].contains(key);
      final choices = {
        for (final r in rows)
          '${stations ? r['name'] : r['id']}': key == 'provider_id'
              ? kssWords(r['name'])
              : '${r['name']}',
      };
      return DropdownButtonFormField<String>(
        key: ValueKey('$key-${entry.value.text}-${choices.keys.join(',')}'),
        initialValue: choices.containsKey(entry.value.text)
            ? entry.value.text
            : null,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: tr(switch (key) {
            'provider_id' => 'Provider',
            'line_id' => 'Bus line',
            'bus_id' => 'Bus',
            _ => serviceFieldLabel(key),
          }),
        ),
        items: [
          for (final c in choices.entries)
            DropdownMenuItem(
              value: c.key,
              child: Text(c.value, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (v) => setState(() {
          entry.value.text = v ?? '';
          if (key == 'line_id') {
            fields['bus_id']!.clear();
            fields['origin']!.clear();
            fields['destination']!.clear();
          }
        }),
      );
    }
    return TextField(
      controller: entry.value,
      decoration: InputDecoration(labelText: tr(serviceFieldLabel(key))),
    );
  }

  late final data = <String, dynamic>{
    'kind': switch (widget.kind) {
      'bus' => 'departure',
      'hotels' => 'room',
      'jobs' => 'job',
      'airport' => 'flight',
      _ => 'provider',
    },
    'active': true,
    'image': '',
    'version': 0,
    'employment': 'full-time',
    'flight_status': 'scheduled',
    'cabin': 'economy',
    ...?(widget.initial),
  };
  late final names = {
    for (final code in ['en', 'ku', 'ckb', 'ar'])
      code: TextEditingController(text: '${kssMap(data['title'])[code] ?? ''}'),
  };
  late final descriptions = {
    for (final code in ['en', 'ku', 'ckb', 'ar'])
      code: TextEditingController(
        text: '${kssMap(data['description'])[code] ?? ''}',
      ),
  };
  late final fields = {
    for (final k in [
      'category',
      'city',
      'address',
      'phone',
      'price_iqd',
      'capacity',
      'guests',
      'lat',
      'lng',
      'provider_id',
      'line_id',
      'bus_id',
      'origin',
      'destination',
      'flight_number',
      'airline',
      'baggage',
      'fare_rules',
      'stops',
      'source',
      'facilities',
    ])
      k: TextEditingController(
        text: k == 'facilities'
            ? (data[k] as List? ?? []).join(', ')
            : '${data[k] ?? (['price_iqd', 'stops'].contains(k)
                      ? 0
                      : ['capacity', 'guests'].contains(k)
                      ? 1
                      : '')}',
      ),
  };
  String? error;
  bool busy = false;
  @override
  void dispose() {
    for (final c in [
      ...names.values,
      ...descriptions.values,
      ...fields.values,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> upload() async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['png', 'jpg', 'jpeg', 'webp'],
      );
      if (files.isEmpty) return;
      final bytes = BytesBuilder();
      await for (final chunk in files.first.readAsByteStream()) {
        bytes.add(chunk);
        if (bytes.length > 8 * 1024 * 1024) throw const FormatException();
      }
      final result = await widget.client.upload('/zos/airlink/assets', [
        (name: files.first.name, bytes: bytes.takeBytes()),
      ]);
      if (mounted) setState(() => data['image'] = result['image']);
    } catch (e) {
      if (mounted) setState(() => error = miniError(e));
    }
  }

  Future<void> dateField(String key, bool withTime) async {
    final date = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse('${data[key]}') ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (date == null || !mounted) return;
    DateTime result = date;
    if (withTime) {
      final time = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.now(),
      );
      if (time == null || !mounted) return;
      result = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
    }
    setState(
      () => data[key] = withTime
          ? data['kind'] == 'flight'
                ? '${result.toIso8601String()}${result.timeZoneOffset.isNegative ? '-' : '+'}${result.timeZoneOffset.inHours.abs().toString().padLeft(2, '0')}:${(result.timeZoneOffset.inMinutes.abs() % 60).toString().padLeft(2, '0')}'
                : result.toUtc().toIso8601String()
          : result.toIso8601String().substring(0, 10),
    );
  }

  Future<void> save() async {
    setState(() => busy = true);
    try {
      final payload = <String, dynamic>{
        for (final k in [
          'kind',
          'active',
          'image',
          'version',
          'employment',
          'flight_status',
          'cabin',
          'departure_at',
          'arrival_at',
          'available_from',
          'available_until',
        ])
          if (data.containsKey(k)) k: data[k],
        'title': {for (final e in names.entries) e.key: e.value.text},
        'description': {
          for (final e in descriptions.entries) e.key: e.value.text,
        },
        for (final e in fields.entries)
          e.key: e.key == 'facilities'
              ? e.value.text
                    .split(',')
                    .map((v) => v.trim())
                    .where((v) => v.isNotEmpty)
                    .toList()
              : [
                  'price_iqd',
                  'capacity',
                  'guests',
                  'line_id',
                  'stops',
                ].contains(e.key)
              ? int.tryParse(e.value.text)
              : ['lat', 'lng'].contains(e.key)
              ? double.tryParse(e.value.text)
              : ['provider_id', 'bus_id'].contains(e.key) &&
                    e.value.text.isEmpty
              ? null
              : e.value.text,
      };
      await widget.client.call(
        '/zos/kss/services/${widget.appId}/manage/resources${widget.initial == null ? '' : '/${widget.initial!['id']}'}',
        method: widget.initial == null ? 'POST' : 'PUT',
        body: payload,
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => error = miniError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => KssPageBody(
    children: [
      DropdownButtonFormField<String>(
        initialValue: '${data['kind']}',
        decoration: InputDecoration(labelText: tr('Inventory type')),
        items: [
          for (final k in {
            'provider',
            switch (widget.kind) {
              'bus' => 'departure',
              'hotels' => 'room',
              'jobs' => 'job',
              'airport' => 'flight',
              _ => 'provider',
            },
          })
            DropdownMenuItem(value: k, child: Text(tr(k))),
        ],
        onChanged: widget.initial == null
            ? (v) => setState(() => data['kind'] = v)
            : null,
      ),
      const SizedBox(height: 16),
      for (final code in names.keys) ...[
        TextField(
          controller: names[code],
          decoration: InputDecoration(labelText: '${tr('Name')} · $code'),
        ),
        TextField(
          controller: descriptions[code],
          maxLines: 3,
          decoration: InputDecoration(
            labelText: '${tr('Description')} · $code',
          ),
        ),
        const SizedBox(height: 12),
      ],
      if ('${data['image']}'.isNotEmpty)
        KssImage('${data['image']}', height: 160),
      OutlinedButton.icon(
        onPressed: upload,
        icon: const Icon(Icons.add_photo_alternate_outlined),
        label: Text(tr('Upload photo')),
      ),
      for (final e in fields.entries)
        if (![
              'line_id',
              'bus_id',
              'origin',
              'destination',
              'flight_number',
              'airline',
              'baggage',
              'fare_rules',
              'stops',
              'source',
              'guests',
              'capacity',
            ].contains(e.key) ||
            data['kind'] == 'departure' &&
                [
                  'line_id',
                  'bus_id',
                  'origin',
                  'destination',
                  'capacity',
                ].contains(e.key) ||
            data['kind'] == 'flight' &&
                [
                  'origin',
                  'destination',
                  'flight_number',
                  'airline',
                  'baggage',
                  'fare_rules',
                  'stops',
                  'source',
                ].contains(e.key) ||
            data['kind'] == 'room' && ['guests', 'capacity'].contains(e.key))
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: fieldInput(e),
          ),
      if (['departure', 'flight'].contains(data['kind']))
        for (final key in ['departure_at', 'arrival_at'])
          OutlinedButton.icon(
            onPressed: () => dateField(key, true),
            icon: const Icon(Icons.schedule),
            label: Text(
              '${tr(key == 'departure_at' ? 'Departure time' : 'Arrival time')}: ${data[key] == null ? '—' : miniTime(data[key])}',
            ),
          ),
      if (['room', 'job'].contains(data['kind']))
        for (final key in ['available_from', 'available_until'])
          OutlinedButton.icon(
            onPressed: () => dateField(key, false),
            icon: const Icon(Icons.date_range),
            label: Text(
              '${tr(key == 'available_from' ? 'Available from' : 'Available until')}: ${data[key] ?? '—'}',
            ),
          ),
      if (data['kind'] == 'job')
        DropdownButtonFormField<String>(
          initialValue: '${data['employment']}',
          items: [
            for (final k in [
              'full-time',
              'part-time',
              'contract',
              'internship',
            ])
              DropdownMenuItem(value: k, child: Text(tr(k))),
          ],
          onChanged: (v) => setState(() => data['employment'] = v),
        ),
      if (data['kind'] == 'flight') ...[
        Text(
          tr(
            'Enter schedule times in your device time zone. The UTC offset is saved.',
          ),
        ),
        Text(
          tr(
            'Published fares are indicative per passenger. The office confirms the final total.',
          ),
        ),
        DropdownButtonFormField<String>(
          initialValue: '${data['cabin']}',
          decoration: InputDecoration(labelText: tr('Cabin')),
          items: [
            for (final entry in {
              'economy': 'Economy',
              'premium_economy': 'Premium economy',
              'business': 'Business',
              'first': 'First',
            }.entries)
              DropdownMenuItem(value: entry.key, child: Text(tr(entry.value))),
          ],
          onChanged: (v) => setState(() => data['cabin'] = v),
        ),
      ],
      if (data['kind'] == 'flight')
        DropdownButtonFormField<String>(
          initialValue: '${data['flight_status']}',
          items: [
            for (final k in [
              'scheduled',
              'boarding',
              'departed',
              'arrived',
              'delayed',
              'cancelled',
            ])
              DropdownMenuItem(value: k, child: Text(tr(k))),
          ],
          onChanged: (v) => setState(() => data['flight_status'] = v),
        ),
      SwitchListTile(
        title: Text(tr('Active')),
        value: data['active'] == true,
        onChanged: (v) => setState(() => data['active'] = v),
      ),
      if (error != null)
        Text(
          error!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      const SizedBox(height: 16),
      FilledButton(onPressed: busy ? null : save, child: Text(tr('Save'))),
    ],
  );
}
