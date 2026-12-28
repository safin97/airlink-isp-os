import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'client.dart';
import 'strings.dart';
import 'frame.dart';
import 'theme.dart';
import 'vehicle_surface.dart';

String vehicleTitle(Map<String, dynamic> m) =>
    '${m['manufacturer']} ${m['model']}';
String vehicleVariant(Map<String, dynamic> m, [BuildContext? context]) =>
    '${m['year']} · ${m['trim']} · ${context?.zosLabel(m['fuel_type']) ?? m['fuel_type']} · ${context?.zosLabel(m['region']) ?? m['region']}';
Color vehicleColor(String hex) =>
    Color(int.tryParse(hex.replaceFirst('#', 'ff'), radix: 16) ?? 0xffeeeeee);
String vehicleAssetUrl(String base, String path) => '$base$path';

class VehicleFallback extends StatelessWidget {
  const VehicleFallback({
    super.key,
    required this.model,
    required this.base,
    this.color = '#F5F5F5',
    this.plate = '',
  });
  final Map<String, dynamic> model;
  final String base, color, plate;
  @override
  Widget build(BuildContext context) {
    final icon = model['color_icons']?[color] ?? model['assets']?['map_icon'];
    return ColoredBox(
      color: context.zosGround,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null)
              Image.network(
                vehicleAssetUrl(base, '${icon['url']}'),
                height: 110,
                errorBuilder: (_, _, _) => Icon(
                  Icons.directions_car,
                  size: 96,
                  color: vehicleColor(color),
                ),
              )
            else
              Icon(
                Icons.directions_car,
                size: 96,
                color: vehicleColor(color).computeLuminance() > .8
                    ? Colors.blueGrey
                    : vehicleColor(color),
              ),
            Text(
              vehicleTitle(model),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            if (plate.isNotEmpty) Text(plate, textDirection: TextDirection.ltr),
            ZosText(
              '2D preview',
              style: TextStyle(color: context.zosMuted, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

class VehicleModelsPage extends StatefulWidget {
  const VehicleModelsPage({
    super.key,
    required this.client,
    required this.canEdit,
  });
  final ZosClient client;
  final bool canEdit;
  @override
  State<VehicleModelsPage> createState() => _VehicleModelsPageState();
}

class _VehicleModelsPageState extends State<VehicleModelsPage> {
  List<Map<String, dynamic>> models = [];
  String search = '', category = 'All categories', status = 'All statuses';
  String? error;
  bool loading = true;
  @override
  void initState() {
    super.initState();
    read();
  }

  Future<void> read() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final data = await widget.client.call('/zos/vehicle-models');
      if (mounted) {
        setState(
          () => models = (data['models'] as List)
              .map((e) => Map<String, dynamic>.from(e))
              .toList(),
        );
      }
    } catch (e) {
      if (mounted) setState(() => error = zosReason(context, e));
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> edit([Map<String, dynamic>? model]) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => VehicleEditor(
        client: widget.client,
        model: model,
        canEdit: widget.canEdit,
      ),
    );
    if (mounted) read();
  }

  @override
  Widget build(BuildContext context) {
    final visible = models
        .where(
          (m) =>
              '${vehicleTitle(m)} ${vehicleVariant(m)} ${vehicleVariant(m, context)}'
                  .toLowerCase()
                  .contains(search.toLowerCase()) &&
              (category == 'All categories' || m['category'] == category) &&
              (status == 'All statuses' || m['active'] == (status == 'Active')),
        )
        .toList();
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 16,
            runSpacing: 12,
            children: [
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ZosText(
                    'Vehicle Models & 3D Icons',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
                  ),
                  ZosText('Your fleet’s vehicles, colors and map appearance'),
                ],
              ),
              if (widget.canEdit)
                FilledButton.icon(
                  onPressed: () => edit(),
                  icon: const Icon(Icons.add),
                  label: const ZosText('Add vehicle model'),
                ),
            ],
          ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              SizedBox(
                width: 280,
                child: TextField(
                  onChanged: (v) => setState(() => search = v),
                  decoration: InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    labelText: context.zosLabel(
                      'Search manufacturer, model or year',
                    ),
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              _filter(category, [
                'All categories',
                'Sedan',
                'SUV',
                'Van',
                'Luxury',
              ], (v) => setState(() => category = v)),
              _filter(status, [
                'All statuses',
                'Active',
                'Inactive',
              ], (v) => setState(() => status = v)),
              IconButton(
                onPressed: loading ? null : read,
                tooltip: context.zosLabel('Refresh catalog'),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (loading) const LinearProgressIndicator(),
          if (error != null)
            Padding(
              padding: const EdgeInsets.all(20),
              child: ZosText(error!, style: const TextStyle(color: Colors.red)),
            ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, size) {
                if (!loading && error == null && visible.isEmpty) {
                  return const Center(
                    child: ZosText('No vehicle models match your filters.'),
                  );
                }
                return GridView.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: (size.maxWidth / 310).floor().clamp(1, 5),
                    mainAxisExtent: 310,
                    crossAxisSpacing: 16,
                    mainAxisSpacing: 16,
                  ),
                  itemCount: visible.length,
                  itemBuilder: (context, i) {
                    final m = visible[i], colors = m['colors'] as List;
                    final image =
                        m['assets']?['side'] ??
                        m['assets']?['front'] ??
                        m['assets']?['map_icon'];
                    return Card(
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => edit(m),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: ColoredBox(
                                color: context.zosGround,
                                child: image == null
                                    ? const Center(
                                        child: Icon(
                                          Icons.directions_car_outlined,
                                          size: 90,
                                          color: Color(0xff8294a8),
                                        ),
                                      )
                                    : Image.network(
                                        vehicleAssetUrl(
                                          widget.client.base,
                                          '${image['url']}',
                                        ),
                                        fit: BoxFit.contain,
                                        errorBuilder: (_, _, _) => const Icon(
                                          Icons.directions_car,
                                          size: 72,
                                        ),
                                      ),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          vehicleTitle(m),
                                          style: const TextStyle(
                                            fontSize: 19,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                      Icon(
                                        Icons.circle,
                                        size: 10,
                                        color: m['active'] == true
                                            ? Colors.green
                                            : Colors.grey,
                                      ),
                                      const SizedBox(width: 5),
                                      ZosText(
                                        m['active'] == true
                                            ? 'Active'
                                            : 'Inactive',
                                        style: const TextStyle(fontSize: 11),
                                      ),
                                    ],
                                  ),
                                  Text(
                                    vehicleVariant(m, context),
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: context.zosMuted,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Row(
                                    children: [
                                      const Icon(
                                        Icons.person_outline,
                                        size: 16,
                                      ),
                                      Text(' ${m['passenger_capacity']}   '),
                                      const Icon(
                                        Icons.luggage_outlined,
                                        size: 16,
                                      ),
                                      Text(' ${m['luggage_capacity']}'),
                                      const Spacer(),
                                      ...colors
                                          .take(6)
                                          .map(
                                            (c) => Container(
                                              margin: const EdgeInsets.only(
                                                left: 4,
                                              ),
                                              width: 16,
                                              height: 16,
                                              decoration: BoxDecoration(
                                                color: vehicleColor(c['hex']),
                                                shape: BoxShape.circle,
                                                border: Border.all(
                                                  color: Colors.black26,
                                                ),
                                              ),
                                            ),
                                          ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  ZosText(
                                    m['assets']?['model_3d'] == null
                                        ? 'Generic preview · add exact 3D asset'
                                        : '3D model ready',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: context.zosMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _filter(
    String value,
    List<String> values,
    ValueChanged<String> change,
  ) => DropdownButton<String>(
    value: value,
    items: values
        .map(
          (v) => DropdownMenuItem(value: v, child: Text(context.zosLabel(v))),
        )
        .toList(),
    onChanged: (v) => change(v!),
  );
}

Map<String, dynamic> newVehicle() => {
  'manufacturer': '',
  'model': '',
  'year': DateTime.now().year,
  'trim': '',
  'region': 'USA',
  'fuel_type': 'Hybrid',
  'category': 'Sedan',
  'passenger_capacity': 4,
  'luggage_capacity': 2,
  'active': true,
  'colors': [
    {'name': 'White', 'hex': '#F5F5F5'},
  ],
  'assets': <String, dynamic>{},
  'color_icons': <String, dynamic>{},
  'paint_materials': ['BodyPaint'],
  'length_m': 4.88,
  'model_yaw': 0,
  'front_plate': {
    'x': 0,
    'y': .48,
    'z': 2.48,
    'yaw': 0,
    'width': .52,
    'height': .14,
  },
  'rear_plate': {
    'x': 0,
    'y': .48,
    'z': -2.48,
    'yaw': 180,
    'width': .52,
    'height': .14,
  },
  'roof_sign': {
    'enabled': true,
    'text': 'TAXI',
    'x': 0,
    'y': 1.60,
    'z': 0,
    'yaw': 0,
    'width': .65,
    'height': .22,
  },
};

class VehicleEditor extends StatefulWidget {
  const VehicleEditor({
    super.key,
    required this.client,
    required this.canEdit,
    this.model,
  });
  final ZosClient client;
  final bool canEdit;
  final Map<String, dynamic>? model;
  @override
  State<VehicleEditor> createState() => _VehicleEditorState();
}

class _VehicleEditorState extends State<VehicleEditor> {
  late Map<String, dynamic> model = jsonDecode(
    jsonEncode(widget.model ?? newVehicle()),
  );
  final fields = <String, TextEditingController>{};
  final form = GlobalKey<FormState>();
  final plate = TextEditingController(text: '24 G 17950');
  String selectedColor = '#F5F5F5';
  String? error;
  bool busy = false, mapPreview = false, specificIcon = false;
  int tab = 0;
  @override
  void initState() {
    super.initState();
    for (final key in [
      'manufacturer',
      'model',
      'year',
      'trim',
      'passenger_capacity',
      'luggage_capacity',
      'length_m',
      'model_yaw',
    ]) {
      fields[key] = TextEditingController(text: '${model[key]}');
    }
    fields['colors'] = TextEditingController(
      text: (model['colors'] as List)
          .map((c) => '${c['name']} | ${c['hex']}')
          .join('\n'),
    );
    fields['paint_materials'] = TextEditingController(
      text: (model['paint_materials'] as List).join(', '),
    );
    for (final part in ['front_plate', 'rear_plate', 'roof_sign']) {
      for (final key in ['x', 'y', 'z', 'yaw', 'width', 'height']) {
        fields['$part.$key'] = TextEditingController(
          text: '${model[part][key]}',
        );
      }
    }
    fields['roof_sign.text'] = TextEditingController(
      text: model['roof_sign']['text'],
    );
    selectedColor = model['colors'][0]['hex'];
  }

  @override
  void dispose() {
    for (final f in fields.values) {
      f.dispose();
    }
    plate.dispose();
    super.dispose();
  }

  Map<String, dynamic> draft() {
    final value = Map<String, dynamic>.from(jsonDecode(jsonEncode(model)));
    for (final key in ['manufacturer', 'model', 'trim']) {
      value[key] = fields[key]!.text.trim();
    }
    for (final key in ['year', 'passenger_capacity', 'luggage_capacity']) {
      value[key] = int.tryParse(fields[key]!.text) ?? model[key];
    }
    for (final key in ['length_m', 'model_yaw']) {
      value[key] = double.tryParse(fields[key]!.text) ?? model[key];
    }
    value['colors'] = parseColors();
    value['paint_materials'] = fields['paint_materials']!.text
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    for (final part in ['front_plate', 'rear_plate', 'roof_sign']) {
      for (final key in ['x', 'y', 'z', 'yaw', 'width', 'height']) {
        value[part][key] =
            double.tryParse(fields['$part.$key']!.text) ?? model[part][key];
      }
    }
    value['roof_sign']['text'] = fields['roof_sign.text']!.text;
    return value;
  }

  List<Map<String, String>> parseColors() => fields['colors']!.text
      .split('\n')
      .where((s) => s.trim().isNotEmpty)
      .map((s) {
        final p = s.split('|');
        return {
          'name': p.first.trim(),
          'hex': p.length == 2 ? p.last.trim().toUpperCase() : '',
        };
      })
      .toList();
  Future<void> save() async {
    if (!form.currentState!.validate()) {
      setState(() => error = 'Check required fields and color values.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final body = draft()
        ..remove('id')
        ..remove('assets')
        ..remove('color_icons')
        ..remove('created_at')
        ..remove('updated_at');
      final result = await widget.client.call(
        '/zos/vehicle-models${model['id'] == null ? '' : '/${model['id']}'}',
        method: model['id'] == null ? 'POST' : 'PUT',
        body: body,
      );
      if (mounted) {
        setState(() => model = Map<String, dynamic>.from(result));
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: ZosText(context.zosLabel('Vehicle model saved'))),
        );
      }
    } catch (e) {
      if (mounted) setState(() => error = zosReason(context, e));
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> upload(String slot) async {
    if (model['id'] == null) {
      setState(() => error = 'Save this vehicle before uploading its assets.');
      return;
    }
    final pick = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: slot == 'model_3d'
          ? ['glb', 'gltf', 'bin', 'png', 'webp', 'jpg', 'jpeg', 'ktx2']
          : ['png', 'webp'],
    );
    if (pick.isEmpty || !mounted) return;
    if (pick.length > 32 || (slot != 'model_3d' && pick.length != 1)) {
      setState(
        () => error =
            'Choose up to 32 files with a combined size of 30 MB or less.',
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final color = slot == 'map_icon' && specificIcon
          ? '&color=${Uri.encodeComponent(selectedColor)}'
          : '';
      final result = await widget.client.upload(
        '/zos/vehicle-models/${model['id']}/assets/$slot?version=${model['version']}$color',
        await readUpload(pick),
      );
      if (mounted) {
        setState(() {
          model['assets'] = result['assets'];
          model['color_icons'] = result['color_icons'];
          model['version'] = result['version'];
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = zosReason(context, e));
    }
    if (mounted) setState(() => busy = false);
  }

  Future<List<({String name, Uint8List bytes})>> readUpload(
    List<PlatformFile> files,
  ) async {
    var total = 0;
    final result = <({String name, Uint8List bytes})>[];
    for (final file in files) {
      final buffer = BytesBuilder(copy: false);
      await for (final chunk in file.readAsByteStream()) {
        total += chunk.length;
        if (total > 30 * 1024 * 1024) {
          throw ZosError('Uploads must total 30 MB or less.', 413);
        }
        buffer.add(chunk);
      }
      result.add((name: file.name, bytes: buffer.takeBytes()));
    }
    return result;
  }

  Future<bool> confirm(String title, String message) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: ZosText(title),
          content: ZosText(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const ZosText('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const ZosText('Delete'),
            ),
          ],
        ),
      ) ??
      false;
  Future<void> remove([String? slot]) async {
    if (!await confirm(
      slot == null ? 'Delete vehicle model?' : 'Delete asset?',
      slot == null
          ? 'Drivers using this model must be reassigned before it can be deleted.'
          : 'The preview will use the remaining model or fallback icon.',
    )) {
      return;
    }
    if (!mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final color = slot == 'map_icon' && specificIcon
          ? '&color=${Uri.encodeComponent(selectedColor)}'
          : '';
      final result = await widget.client.call(
        '/zos/vehicle-models/${model['id']}${slot == null ? '' : '/assets/$slot'}?version=${model['version']}$color',
        method: 'DELETE',
      );
      if (mounted) {
        if (slot == null) {
          Navigator.pop(context);
        } else {
          setState(() {
            model['assets'] = result['assets'];
            model['color_icons'] = result['color_icons'];
            model['version'] = result['version'];
          });
        }
      }
    } catch (e) {
      if (mounted) setState(() => error = zosReason(context, e));
    }
    if (mounted) setState(() => busy = false);
  }

  Widget field(
    String key,
    String label, {
    bool numeric = false,
    int lines = 1,
    bool required = true,
  }) => TextFormField(
    errorBuilder: zosValidationError,
    controller: fields[key],
    enabled: widget.canEdit && !busy,
    maxLines: lines,
    keyboardType: numeric
        ? const TextInputType.numberWithOptions(decimal: true, signed: true)
        : null,
    onChanged: (_) => setState(() {}),
    decoration: InputDecoration(
      labelText: context.zosLabel(label),
      border: const OutlineInputBorder(),
      isDense: true,
    ),
    validator: (v) {
      if (required && (v ?? '').trim().isEmpty) {
        return context.zosLabel('Required');
      }
      if (numeric && double.tryParse(v ?? '') == null) {
        return context.zosLabel('Enter a number');
      }
      if (key == 'colors' &&
          (parseColors().isEmpty ||
              parseColors().any(
                (c) =>
                    c['name']!.isEmpty ||
                    !RegExp(r'^#[A-F0-9]{6}$').hasMatch(c['hex']!),
              ))) {
        return context.zosLabel('Use one Name | #RRGGBB per line');
      }
      return null;
    },
  );
  Widget dropdown(String key, String label, List<String> values) =>
      DropdownButtonFormField<String>(
        initialValue: model[key],
        isExpanded: true,
        decoration: InputDecoration(
          labelText: context.zosLabel(label),
          border: const OutlineInputBorder(),
          isDense: true,
        ),
        items: values
            .map(
              (v) =>
                  DropdownMenuItem(value: v, child: Text(context.zosLabel(v))),
            )
            .toList(),
        onChanged: widget.canEdit && !busy
            ? (v) => setState(() => model[key] = v)
            : null,
      );
  Widget pair(Widget a, Widget b) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: a),
        const SizedBox(width: 12),
        Expanded(child: b),
      ],
    ),
  );
  Widget details() => Column(
    children: [
      pair(field('manufacturer', 'Manufacturer'), field('model', 'Model')),
      pair(
        field('year', 'Manufacturing year', numeric: true),
        field('trim', 'Trim level'),
      ),
      pair(
        dropdown('region', 'Regional version', ['USA', 'Europe', 'GCC']),
        dropdown('fuel_type', 'Fuel', [
          'Hybrid',
          'Electric',
          'Petrol',
          'Diesel',
        ]),
      ),
      pair(
        dropdown('category', 'Category', ['Sedan', 'SUV', 'Van', 'Luxury']),
        field(
          'passenger_capacity',
          'Passengers (excluding driver)',
          numeric: true,
        ),
      ),
      pair(
        field('luggage_capacity', 'Luggage capacity', numeric: true),
        field('length_m', 'Model length (meters)', numeric: true),
      ),
      field('colors', 'Available colors: Name | #RRGGBB', lines: 4),
      const SizedBox(height: 14),
      field(
        'paint_materials',
        'Paint material names, separated by commas',
        required: false,
      ),
      const SizedBox(height: 8),
      ZosText(
        'Choose the model’s body paint materials. Glass, tires and lights keep their original materials.',
        style: TextStyle(fontSize: 12, color: context.zosMuted),
      ),
      const SizedBox(height: 14),
      field(
        'model_yaw',
        'Model orientation correction (degrees)',
        numeric: true,
      ),
    ],
  );
  Widget assets() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ZosText(
        'GLB or glTF with all referenced buffers and textures. Maximum 30 MB per upload; up to 300,000 triangles. PNG/WebP images are optimized automatically. Use a white body for the common map icon; it is tinted to the selected color.',
        style: TextStyle(color: context.zosMuted),
      ),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        title: const ZosText('Map icon for the selected preview color'),
        subtitle: Text(selectedColor),
        value: specificIcon,
        onChanged: (v) => setState(() => specificIcon = v!),
      ),
      for (final slot in [
        'model_3d',
        'map_icon',
        'front',
        'rear',
        'side',
        'top',
        'roof_sign',
      ])
        Builder(
          builder: (context) {
            final a = slot == 'map_icon' && specificIcon
                ? (model['color_icons'] as Map? ?? {})[selectedColor]
                : (model['assets'] as Map? ?? {})[slot];
            final label = {
              'model_3d': '3D vehicle model',
              'map_icon': 'Transparent map icon',
              'front': 'Front view',
              'rear': 'Rear view',
              'side': 'Side view',
              'top': 'Top view',
              'roof_sign': 'Taxi roof sign',
            }[slot]!;
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (a != null && slot != 'model_3d')
                          Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child: Image.network(
                              vehicleAssetUrl(
                                widget.client.base,
                                '${a['url']}',
                              ),
                              width: 44,
                              height: 44,
                              errorBuilder: (_, _, _) =>
                                  const Icon(Icons.broken_image_outlined),
                            ),
                          ),
                        Expanded(
                          child: Text(
                            context.zosLabel(label),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        if (widget.canEdit)
                          IconButton(
                            tooltip: context
                                .zosLabel('Upload {asset}')
                                .replaceAll('{asset}', context.zosLabel(label)),
                            onPressed: busy ? null : () => upload(slot),
                            icon: const Icon(Icons.upload),
                          ),
                        if (a != null && widget.canEdit)
                          IconButton(
                            tooltip: context
                                .zosLabel('Delete {asset}')
                                .replaceAll('{asset}', context.zosLabel(label)),
                            onPressed: busy ? null : () => remove(slot),
                            icon: const Icon(Icons.delete_outline),
                          ),
                      ],
                    ),
                    Text(
                      a == null
                          ? context.zosLabel('No asset uploaded')
                          : slot == 'model_3d'
                          ? context
                                .zosLabel(
                                  '{count} triangles · Materials: {materials}',
                                )
                                .replaceAll('{count}', '${a['triangles']}')
                                .replaceAll(
                                  '{materials}',
                                  (a['materials'] as List).join(', '),
                                )
                          : '${a['width']} × ${a['height']} · PNG + WebP',
                      style: TextStyle(fontSize: 12, color: context.zosMuted),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
    ],
  );
  Widget placements() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ZosText(
        'Coordinates are meters after model scaling: X left/right, Y height, Z front/back. Rotate and zoom the preview to check placement.',
        style: TextStyle(color: context.zosMuted),
      ),
      for (final part in ['front_plate', 'rear_plate', 'roof_sign']) ...[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: ZosText(
            {
              'front_plate': 'Front license plate',
              'rear_plate': 'Rear license plate',
              'roof_sign': 'Taxi roof sign',
            }[part]!,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
        ),
        if (part == 'roof_sign') ...[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const ZosText('Show roof sign'),
            value: model['roof_sign']['enabled'],
            onChanged: widget.canEdit && !busy
                ? (v) => setState(() => model['roof_sign']['enabled'] = v)
                : null,
          ),
          field('roof_sign.text', 'Roof sign text', required: false),
          const SizedBox(height: 14),
        ],
        pair(
          field('$part.x', 'X', numeric: true),
          field('$part.y', 'Height Y', numeric: true),
        ),
        pair(
          field('$part.z', 'Front/back Z', numeric: true),
          field('$part.yaw', 'Rotation (degrees)', numeric: true),
        ),
        pair(
          field('$part.width', 'Width (meters)', numeric: true),
          field('$part.height', 'Height (meters)', numeric: true),
        ),
      ],
    ],
  );
  Widget preview() {
    final m = draft(),
        colors = (m['colors'] as List)
            .where((c) => RegExp(r'^#[A-F0-9]{6}$').hasMatch(c['hex']))
            .toList();
    final appearance = {
      'model': m,
      'color': selectedColor,
      'color_name':
          colors.where((c) => c['hex'] == selectedColor).firstOrNull?['name'] ??
          '',
      'plate': plate.text,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(
              value: false,
              label: ZosText('360° preview'),
              icon: Icon(Icons.threed_rotation),
            ),
            ButtonSegment(
              value: true,
              label: ZosText('Map preview'),
              icon: Icon(Icons.map_outlined),
            ),
          ],
          selected: {mapPreview},
          onSelectionChanged: (v) => setState(() => mapPreview = v.first),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 320,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: VehicleSurface(
              key: ValueKey(mapPreview),
              base: widget.client.base,
              mode: mapPreview ? 'map' : 'preview',
              state: mapPreview
                  ? {
                      'cars': [
                        {
                          'id': 'preview',
                          'lat': 37.1436,
                          'lng': 42.6820,
                          'heading': 30,
                          'plate': plate.text,
                          'vehicle': appearance,
                        },
                      ],
                    }
                  : {'vehicle': appearance},
              fallback: VehicleFallback(
                model: m,
                base: widget.client.base,
                color: selectedColor,
                plate: plate.text,
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: colors
              .map(
                (c) => ChoiceChip(
                  avatar: CircleAvatar(
                    backgroundColor: vehicleColor(c['hex']),
                    radius: 9,
                  ),
                  label: Text(context.zosLabel(c['name'])),
                  selected: selectedColor == c['hex'],
                  onSelected: (_) => setState(() => selectedColor = c['hex']),
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: plate,
          textDirection: TextDirection.ltr,
          onChanged: (_) => setState(() {}),
          maxLength: 24,
          decoration: InputDecoration(
            labelText: context.zosLabel('Preview license plate'),
            helperText: context.zosLabel(
              'For preview only; drivers enter their own plate.',
            ),
            helperMaxLines: 3,
            border: OutlineInputBorder(),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Dialog(
    insetPadding: const EdgeInsets.all(16),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 1160, maxHeight: 880),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    model['id'] == null
                        ? context.zosLabel('Add vehicle model')
                        : vehicleTitle(model),
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: busy ? null : () => Navigator.pop(context),
                  tooltip: context.zosLabel('Close editor'),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: ZosText(
                  error!,
                  style: const TextStyle(color: Colors.red),
                ),
              ),
            if (busy) const LinearProgressIndicator(),
            const SizedBox(height: 12),
            Expanded(
              child: LayoutBuilder(
                builder: (context, size) {
                  final editor = Form(
                    key: form,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SegmentedButton<int>(
                          segments: const [
                            ButtonSegment(value: 0, label: ZosText('Details')),
                            ButtonSegment(value: 1, label: ZosText('Assets')),
                            ButtonSegment(
                              value: 2,
                              label: ZosText('Placement'),
                            ),
                          ],
                          selected: {tab},
                          onSelectionChanged: (v) =>
                              setState(() => tab = v.first),
                        ),
                        const SizedBox(height: 20),
                        // Keep all fields mounted so validation also checks the hidden details tab.
                        Offstage(offstage: tab != 0, child: details()),
                        Offstage(offstage: tab != 1, child: assets()),
                        Offstage(offstage: tab != 2, child: placements()),
                      ],
                    ),
                  );
                  if (size.maxWidth < 780) {
                    return SingleChildScrollView(
                      child: Column(
                        children: [
                          preview(),
                          const SizedBox(height: 24),
                          editor,
                        ],
                      ),
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: SingleChildScrollView(child: editor)),
                      const SizedBox(width: 24),
                      Expanded(child: SingleChildScrollView(child: preview())),
                    ],
                  );
                },
              ),
            ),
            const Divider(),
            Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                if (widget.canEdit) ...[
                  Switch(
                    value: model['active'],
                    onChanged: busy
                        ? null
                        : (v) => setState(() => model['active'] = v),
                  ),
                  ZosText(model['active'] ? 'Active' : 'Inactive'),
                ],
                if (widget.canEdit && model['id'] != null)
                  IconButton(
                    tooltip: context.zosLabel('Delete vehicle model'),
                    onPressed: busy ? null : () => remove(),
                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                  ),
                if (widget.canEdit)
                  FilledButton.icon(
                    onPressed: busy ? null : save,
                    icon: const Icon(Icons.save_outlined),
                    label: const ZosText('Save model'),
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
