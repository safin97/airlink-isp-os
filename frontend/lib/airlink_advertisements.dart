import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:zos/zos.dart';
import 'app_language.dart';
import 'airlink_offer.dart';
import 'airlink_packages_admin.dart';
import 'airlink_promotions.dart';
import 'kss_ads.dart';

const offerLanguages = {
  'en': 'English',
  'ku': 'کوردی (بادینی)',
  'ckb': 'کوردی (سۆرانی)',
  'ar': 'العربية',
};
Map<String, String> emptyOfferText() => {
  for (final code in offerLanguages.keys) code: '',
};
Map<String, dynamic> offerBody(Map<String, dynamic> data) => {
  for (final key in [
    'title',
    'description',
    'price_iqd',
    'items',
    'enabled',
    'claims_verified',
    'verification_note',
    'starts_at',
    'expires_at',
    'version',
  ])
    if (data.containsKey(key)) key: data[key],
};
String offerProblem(Object error) => tr(
  error is ZosError && error.status == 409
      ? 'This offer changed. Refresh and try again.'
      : 'The offer could not be saved. Check the fields and try again.',
);

class AirLinkAdvertisements extends StatefulWidget {
  const AirLinkAdvertisements({super.key, required this.client});
  final ZosClient client;
  @override
  State<AirLinkAdvertisements> createState() => _AirLinkAdvertisementsState();
}

class _AirLinkAdvertisementsState extends State<AirLinkAdvertisements>
    with LanguageRebuild {
  bool busy = true;
  String? error;
  List<Map<String, dynamic>> offers = [];
  final search = TextEditingController();
  String filter = 'All';
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final data = await widget.client.call('/zos/airlink/advertisements');
      if (mounted) {
        setState(
          () => offers = (data['offers'] as List)
              .map((e) => Map<String, dynamic>.from(e))
              .toList(),
        );
      }
    } catch (e) {
      if (mounted) setState(() => error = offerProblem(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> edit([Map<String, dynamic>? offer]) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => AirLinkOfferEditor(client: widget.client, offer: offer),
      ),
    );
    if (saved == true && mounted) load();
  }

  Future<void> toggle(Map<String, dynamic> offer, bool enabled) async {
    if (enabled && offer['claims_verified'] != true) {
      edit(offer);
      return;
    }
    setState(() => busy = true);
    try {
      await widget.client.call(
        '/zos/airlink/advertisements/${offer['id']}',
        method: 'PUT',
        body: {...offerBody(offer), 'enabled': enabled},
      );
      await load();
    } catch (e) {
      if (mounted) {
        setState(() {
          error = offerProblem(e);
          busy = false;
        });
      }
    }
  }

  Future<void> remove(Map<String, dynamic> offer) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Delete this advertisement?')),
        content: Text(tr('This removes the offer from all customer devices.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Delete offer')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => busy = true);
    try {
      await widget.client.call(
        '/zos/airlink/advertisements/${offer['id']}?version=${offer['version']}',
        method: 'DELETE',
      );
      await load();
    } catch (e) {
      if (mounted) {
        setState(() {
          error = offerProblem(e);
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 4,
    child: Column(
      children: [
        Material(
          color: Theme.of(context).colorScheme.surface,
          child: TabBar(
            key: const ValueKey('airlink-admin-tabs'),
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(
                key: const ValueKey('airlink-admin-tab-offers'),
                icon: const Icon(Icons.local_offer_outlined),
                text: tr('Offers'),
              ),
              Tab(
                key: const ValueKey('airlink-admin-tab-packages'),
                icon: const Icon(Icons.wifi_rounded),
                text: tr('Packages'),
              ),
              Tab(
                key: const ValueKey('airlink-admin-tab-coverage'),
                icon: const Icon(Icons.cell_tower_rounded),
                text: tr('Network Coverage'),
              ),
              Tab(
                key: const ValueKey('airlink-admin-tab-kss-ads'),
                icon: const Icon(Icons.tv_rounded),
                text: tr('Home & TV ads'),
              ),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            children: [
              offersTab(context),
              AirLinkPackagesAdmin(call: widget.client.call),
              AirLinkCoverageAdmin(client: widget.client),
              KssAdsAdmin(client: widget.client),
            ],
          ),
        ),
      ],
    ),
  );

  Widget offersTab(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(24),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1100),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: 16,
              children: [
                Text(
                  tr('Advertisement & Offers'),
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                FilledButton.icon(
                  onPressed: busy ? null : () => edit(),
                  icon: const Icon(Icons.add),
                  label: Text(tr('Create offer')),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              tr('Published changes appear automatically on customer devices.'),
            ),
            const SizedBox(height: 24),
            TextField(
              controller: search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: tr('Search offers'),
                prefixIcon: const Icon(Icons.search),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final value in ['All', 'Published', 'Draft'])
                  ChoiceChip(
                    label: Text(tr(value)),
                    selected: filter == value,
                    onSelected: (_) => setState(() => filter = value),
                  ),
                IconButton(
                  onPressed: busy ? null : load,
                  tooltip: tr('Refresh'),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            if (busy) const LinearProgressIndicator(),
            if (error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: 16),
            for (final offer in offers.where(
              (e) =>
                  offerText(
                    e['title'],
                  ).toLowerCase().contains(search.text.trim().toLowerCase()) &&
                  (filter == 'All' ||
                      (filter == 'Published'
                          ? e['published'] == true
                          : e['enabled'] != true)),
            ))
              Card.outlined(
                margin: const EdgeInsets.only(bottom: 16),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        offerText(offer['title']),
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 8),
                      Text('${offerPrice(offer['price_iqd'])} IQD'),
                      const SizedBox(height: 8),
                      Text(
                        tr(
                          offer['published'] == true
                              ? 'Published'
                              : offer['enabled'] == true
                              ? 'Scheduled / expired'
                              : 'Draft',
                        ),
                      ),
                      const Divider(height: 28),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Switch(
                            value: offer['enabled'] == true,
                            onChanged: busy
                                ? null
                                : (value) => toggle(offer, value),
                          ),
                          Text(tr('Enabled')),
                          TextButton.icon(
                            onPressed: busy ? null : () => edit(offer),
                            icon: const Icon(Icons.edit_outlined),
                            label: Text(tr('Edit offer')),
                          ),
                          TextButton.icon(
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => Scaffold(
                                  appBar: AppBar(
                                    title: Text(tr('Preview offer')),
                                  ),
                                  body: AirLinkPromotions(
                                    preview: AirLinkOffer(offer),
                                  ),
                                ),
                              ),
                            ),
                            icon: const Icon(Icons.visibility_outlined),
                            label: Text(tr('Preview offer')),
                          ),
                          IconButton(
                            onPressed: busy ? null : () => remove(offer),
                            tooltip: tr('Delete offer'),
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _EditableItem {
  _EditableItem(Map<String, dynamic> value)
    : names = {
        for (final code in offerLanguages.keys)
          code: TextEditingController(
            text: '${(value['name'] as Map?)?[code] ?? ''}',
          ),
      },
      quantity = TextEditingController(text: '${value['quantity'] ?? 1}'),
      unit = '${value['unit'] ?? 'item'}',
      image = '${value['image'] ?? ''}';
  final Map<String, TextEditingController> names;
  final TextEditingController quantity;
  String unit, image;
  Map<String, dynamic> data() => {
    'name': names.map((k, v) => MapEntry(k, v.text.trim())),
    'quantity': int.parse(quantity.text),
    'unit': unit,
    'image': image,
  };
  void dispose() {
    for (final controller in names.values) {
      controller.dispose();
    }
    quantity.dispose();
  }
}

class AirLinkOfferEditor extends StatefulWidget {
  const AirLinkOfferEditor({super.key, required this.client, this.offer});
  final ZosClient client;
  final Map<String, dynamic>? offer;
  @override
  State<AirLinkOfferEditor> createState() => _AirLinkOfferEditorState();
}

class _AirLinkOfferEditorState extends State<AirLinkOfferEditor>
    with LanguageRebuild {
  final form = GlobalKey<FormState>();
  late final titles = {
    for (final code in offerLanguages.keys)
      code: TextEditingController(
        text: '${(widget.offer?['title'] as Map?)?[code] ?? ''}',
      ),
  };
  late final descriptions = {
    for (final code in offerLanguages.keys)
      code: TextEditingController(
        text: '${(widget.offer?['description'] as Map?)?[code] ?? ''}',
      ),
  };
  late final price = TextEditingController(
    text: '${widget.offer?['price_iqd'] ?? ''}',
  );
  late final note = TextEditingController(
    text: '${widget.offer?['verification_note'] ?? ''}',
  );
  late final starts = TextEditingController(
    text: dateText(widget.offer?['starts_at']),
  );
  late final expires = TextEditingController(
    text: dateText(widget.offer?['expires_at']),
  );
  late final List<_EditableItem> items =
      (widget.offer?['items'] as List? ?? [{}])
          .map((e) => _EditableItem(Map<String, dynamic>.from(e)))
          .toList();
  late bool enabled = widget.offer?['enabled'] == true;
  late bool verified = widget.offer?['claims_verified'] == true;
  bool busy = false;
  String language = 'en';
  String? error;
  String dateText(dynamic value) =>
      DateTime.tryParse('$value')?.toLocal().toString().substring(0, 16) ?? '';
  @override
  void dispose() {
    for (final c in [
      ...titles.values,
      ...descriptions.values,
      price,
      note,
      starts,
      expires,
    ]) {
      c.dispose();
    }
    for (final item in items) {
      item.dispose();
    }
    super.dispose();
  }

  void changed() {
    if (verified) setState(() => verified = false);
  }

  Widget field(
    String label,
    TextEditingController controller, {
    bool number = false,
    int lines = 1,
  }) => TextFormField(
    controller: controller,
    enabled: !busy,
    maxLines: lines,
    onChanged: (_) => changed(),
    keyboardType: number ? TextInputType.number : TextInputType.text,
    decoration: InputDecoration(
      labelText: tr(label),
      border: const OutlineInputBorder(),
    ),
  );
  Future<void> upload(_EditableItem item) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['png', 'jpg', 'jpeg', 'webp'],
      );
      if (files.isEmpty || !mounted) return;
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in files.first.readAsByteStream()) {
        bytes.add(chunk);
        if (bytes.length > 8 * 1024 * 1024) {
          throw const FormatException('Image too large');
        }
      }
      final data = await widget.client.upload('/zos/airlink/assets', [
        (name: files.first.name, bytes: bytes.takeBytes()),
      ]);
      if (mounted) {
        setState(() {
          item.image = data['image'];
          verified = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => error = tr('PNG, JPEG or WebP. Up to 8 MB.'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String? dateValue(TextEditingController c) {
    if (c.text.trim().isEmpty) return null;
    final raw = c.text.trim();
    if (!RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$').hasMatch(raw)) {
      throw const FormatException();
    }
    final value = DateTime.parse(raw);
    if (value.toString().substring(0, 16) != raw) throw const FormatException();
    return value.toUtc().toIso8601String();
  }

  Map<String, dynamic> data() {
    final amount = int.parse(price.text);
    if (amount < 1 ||
        amount > 1000000000 ||
        items.isEmpty ||
        items.length > 12 ||
        items.any(
          (i) =>
              (int.tryParse(i.quantity.text) ?? 0) < 1 ||
              (int.tryParse(i.quantity.text) ?? 0) > 10000,
        )) {
      throw const FormatException();
    }
    final start = dateValue(starts), end = dateValue(expires);
    if (start != null &&
        end != null &&
        !DateTime.parse(end).isAfter(DateTime.parse(start))) {
      throw const FormatException();
    }
    return {
      'title': titles.map((k, v) => MapEntry(k, v.text.trim())),
      'description': descriptions.map((k, v) => MapEntry(k, v.text.trim())),
      'price_iqd': amount,
      'items': items.map((i) => i.data()).toList(),
      'enabled': enabled,
      'claims_verified': verified,
      'verification_note': note.text.trim(),
      'starts_at': start,
      'expires_at': end,
      if (widget.offer != null) 'version': widget.offer!['version'],
    };
  }

  Future<void> save() async {
    if (busy) return;
    late Map<String, dynamic> body;
    try {
      body = data();
    } catch (_) {
      setState(
        () => error = tr('Enter a valid price, quantity and date range.'),
      );
      return;
    }
    if (enabled &&
        (!verified ||
            note.text.trim().isEmpty ||
            titles.values.any((c) => c.text.trim().isEmpty) ||
            items.any(
              (i) => i.names.values.any((c) => c.text.trim().isEmpty),
            ))) {
      setState(
        () => error = tr('Complete the required fields in all four languages.'),
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.client.call(
        '/zos/airlink/advertisements${widget.offer == null ? '' : '/${widget.offer!['id']}'}',
        method: widget.offer == null ? 'POST' : 'PUT',
        body: body,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = offerProblem(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(tr(widget.offer == null ? 'Create offer' : 'Edit offer')),
    ),
    bottomNavigationBar: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: FilledButton.icon(
          onPressed: busy ? null : save,
          icon: busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.check),
          label: Text(tr('Save offer')),
        ),
      ),
    ),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(22),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 850),
          child: Form(
            key: form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 20),
                    child: Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final entry in offerLanguages.entries)
                      ChoiceChip(
                        label: Text(entry.value),
                        selected: language == entry.key,
                        onSelected: busy
                            ? null
                            : (_) => setState(() => language = entry.key),
                      ),
                  ],
                ),
                const SizedBox(height: 22),
                Directionality(
                  textDirection: language == 'en'
                      ? TextDirection.ltr
                      : TextDirection.rtl,
                  child: Column(
                    children: [
                      field('Offer title', titles[language]!),
                      const SizedBox(height: 16),
                      field(
                        'Offer description',
                        descriptions[language]!,
                        lines: 3,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                field('Total price (IQD)', price, number: true),
                const SizedBox(height: 30),
                Text(
                  tr('Package items'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 16),
                for (final item in items)
                  Card.outlined(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Directionality(
                            textDirection: language == 'en'
                                ? TextDirection.ltr
                                : TextDirection.rtl,
                            child: field('Product name', item.names[language]!),
                          ),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              Expanded(
                                child: field(
                                  'Quantity',
                                  item.quantity,
                                  number: true,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: DropdownButtonFormField<String>(
                                  isExpanded: true,
                                  initialValue: item.unit,
                                  decoration: InputDecoration(
                                    labelText: tr('Unit'),
                                    border: const OutlineInputBorder(),
                                  ),
                                  items: [
                                    for (final unit in ['item', 'm', 'month'])
                                      DropdownMenuItem(
                                        value: unit,
                                        child: Text(
                                          tr(unit == 'm' ? 'meters' : unit),
                                        ),
                                      ),
                                  ],
                                  onChanged: busy
                                      ? null
                                      : (v) => setState(() {
                                          item.unit = v!;
                                          verified = false;
                                        }),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          if (item.image.isNotEmpty)
                            SizedBox(
                              height: 130,
                              child: OfferProductImage(source: item.image),
                            ),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed: busy ? null : () => upload(item),
                                icon: const Icon(Icons.upload),
                                label: Text(tr('Upload product image')),
                              ),
                              if (item.image.isNotEmpty)
                                TextButton(
                                  onPressed: busy
                                      ? null
                                      : () => setState(() {
                                          item.image = '';
                                          verified = false;
                                        }),
                                  child: Text(tr('Remove image')),
                                ),
                              TextButton.icon(
                                onPressed: busy || items.length < 2
                                    ? null
                                    : () => setState(() {
                                        items.remove(item);
                                        item.dispose();
                                        verified = false;
                                      }),
                                icon: const Icon(Icons.delete_outline),
                                label: Text(tr('Remove item')),
                              ),
                            ],
                          ),
                          Text(
                            tr('PNG, JPEG or WebP. Up to 8 MB.'),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: busy || items.length >= 12
                      ? null
                      : () => setState(() {
                          items.add(_EditableItem({}));
                          verified = false;
                        }),
                  icon: const Icon(Icons.add),
                  label: Text(tr('Add item')),
                ),
                const SizedBox(height: 26),
                field('Starts at (local time)', starts),
                const SizedBox(height: 8),
                Text(tr('YYYY-MM-DD HH:MM; leave empty for no limit')),
                const SizedBox(height: 18),
                field('Expires at (local time)', expires),
                const SizedBox(height: 26),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('Enable advertisement')),
                  value: enabled,
                  onChanged: busy ? null : (v) => setState(() => enabled = v),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    tr(
                      'I verified the price, package contents and advertised claims.',
                    ),
                  ),
                  value: verified,
                  onChanged: busy
                      ? null
                      : (v) => setState(() => verified = v == true),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: note,
                  enabled: !busy,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: tr('Verification source / notes'),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  tr(
                    'Published changes appear automatically on customer devices.',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
