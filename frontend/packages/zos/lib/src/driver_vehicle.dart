import 'package:flutter/material.dart';
import 'client.dart';
import 'strings.dart';
import 'frame.dart';
import 'vehicle_models_page.dart';
import 'vehicle_surface.dart';

class DriverVehicleDialog extends StatefulWidget {
  const DriverVehicleDialog({
    super.key,
    required this.client,
    required this.me,
  });
  final ZosClient client;
  final Map<String, dynamic> me;
  @override
  State<DriverVehicleDialog> createState() => _DriverVehicleDialogState();
}

class _DriverVehicleDialogState extends State<DriverVehicleDialog> {
  List<Map<String, dynamic>> models = [];
  Map<String, dynamic>? selected;
  String color = '#F5F5F5';
  late final plate = TextEditingController(text: '${widget.me['plate'] ?? ''}');
  String? error;
  bool loading = true, busy = false;
  final form = GlobalKey<FormState>();
  @override
  void initState() {
    super.initState();
    read();
  }

  @override
  void dispose() {
    plate.dispose();
    super.dispose();
  }

  Future<void> read() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final data = await widget.client.call('/zos/driver/vehicle-models');
      if (!mounted) return;
      setState(() {
        models = (data['models'] as List)
            .map((m) => Map<String, dynamic>.from(m))
            .toList();
        selected =
            models
                .where((m) => m['id'] == widget.me['vehicle']?['model']?['id'])
                .firstOrNull ??
            models.firstOrNull;
        if (selected != null) {
          color =
              widget.me['vehicle']?['color'] ?? selected!['colors'][0]['hex'];
          ensureColor();
        }
      });
    } catch (e) {
      if (mounted) setState(() => error = zosReason(context, e));
    }
    if (mounted) setState(() => loading = false);
  }

  void ensureColor() {
    if (!(selected!['colors'] as List).any((c) => c['hex'] == color)) {
      color = selected!['colors'][0]['hex'];
    }
  }

  Future<void> save() async {
    if (selected == null || !form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final data = await widget.client.call(
        '/zos/driver/vehicle',
        method: 'PUT',
        body: {
          'model_id': selected!['id'],
          'color': color,
          'plate': plate.text.trim(),
        },
      );
      if (mounted) Navigator.pop(context, data);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = zosReason(context, e);
        });
      }
    }
  }

  Widget select(String key, String label, List<String> parents) {
    final possible = models
        .where((m) => parents.every((p) => m[p] == selected![p]))
        .toList();
    final choices = possible.map((m) => '${m[key]}').toSet().toList()..sort();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DropdownButtonFormField<String>(
        key: ValueKey('$key-${selected![key]}'),
        initialValue: '${selected![key]}',
        isExpanded: true,
        decoration: InputDecoration(
          labelText: context.zosLabel(label),
          border: const OutlineInputBorder(),
        ),
        items: choices
            .map(
              (v) => DropdownMenuItem(
                value: v,
                child: Text(
                  ['region', 'fuel_type'].contains(key)
                      ? context.zosLabel(v)
                      : v,
                ),
              ),
            )
            .toList(),
        onChanged: busy
            ? null
            : (value) => setState(() {
                selected = possible.firstWhere((m) => '${m[key]}' == value);
                ensureColor();
              }),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Dialog(
    insetPadding: const EdgeInsets.all(16),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 600, maxHeight: 850),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Row(
              children: [
                const Expanded(
                  child: ZosText(
                    'My vehicle',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  onPressed: busy ? null : () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            if (loading || busy) const LinearProgressIndicator(),
            if (error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: ZosText(
                  error!,
                  style: const TextStyle(color: Colors.red),
                ),
              ),
            Expanded(
              child: SingleChildScrollView(
                child: Form(
                  key: form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!loading && selected == null) ...[
                        const ZosText(
                          'No active vehicle models are available. Ask the owner to add your vehicle.',
                        ),
                        TextButton(
                          onPressed: read,
                          child: const ZosText('Retry'),
                        ),
                      ],
                      if (selected != null) ...[
                        SizedBox(
                          height: 220,
                          child: VehicleSurface(
                            base: widget.client.base,
                            state: {
                              'vehicle': {
                                'model': selected,
                                'color': color,
                                'plate': plate.text,
                              },
                            },
                            fallback: VehicleFallback(
                              model: selected!,
                              base: widget.client.base,
                              color: color,
                              plate: plate.text,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        select('manufacturer', 'Manufacturer', []),
                        select('model', 'Model', ['manufacturer']),
                        select('year', 'Manufacturing year', [
                          'manufacturer',
                          'model',
                        ]),
                        select('trim', 'Trim', [
                          'manufacturer',
                          'model',
                          'year',
                        ]),
                        select('region', 'Regional version', [
                          'manufacturer',
                          'model',
                          'year',
                          'trim',
                        ]),
                        select('fuel_type', 'Fuel', [
                          'manufacturer',
                          'model',
                          'year',
                          'trim',
                          'region',
                        ]),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: (selected!['colors'] as List)
                              .map(
                                (c) => ChoiceChip(
                                  avatar: CircleAvatar(
                                    radius: 9,
                                    backgroundColor: vehicleColor(c['hex']),
                                  ),
                                  label: Text(context.zosLabel(c['name'])),
                                  selected: color == c['hex'],
                                  onSelected: busy
                                      ? null
                                      : (_) => setState(() => color = c['hex']),
                                ),
                              )
                              .toList(),
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          errorBuilder: zosValidationError,
                          controller: plate,
                          textDirection: TextDirection.ltr,
                          maxLength: 24,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            labelText: context.zosLabel(
                              'Your actual license plate',
                            ),
                            hintText: '24 G 17950',
                            border: OutlineInputBorder(),
                          ),
                          validator: (v) => (v ?? '').trim().length < 2
                              ? context.zosLabel('Enter your license plate')
                              : null,
                        ),
                        const ZosText(
                          'Your vehicle, color and plate appear automatically on the customer map while you are on duty.',
                          style: TextStyle(color: Colors.blueGrey),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: busy || loading || selected == null ? null : save,
                child: const ZosText('Save my vehicle'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
