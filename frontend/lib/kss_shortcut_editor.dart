import 'package:flutter/material.dart';
import 'package:zos/zos.dart';
import 'app_language.dart';
import 'airlink_advertisements.dart';
import 'kss_design.dart';
import 'kss_image_upload.dart';

class KssShortcutEditor extends StatefulWidget {
  const KssShortcutEditor({
    super.key,
    required this.client,
    required this.apps,
    this.shortcut,
  });
  final ZosClient client;
  final List<Map<String, dynamic>> apps;
  final Map<String, dynamic>? shortcut;
  @override
  State<KssShortcutEditor> createState() => _KssShortcutEditorState();
}

class _KssShortcutEditorState extends State<KssShortcutEditor> {
  late final Map<String, TextEditingController> names;
  late String action, app, iconImage;
  late int illustration;
  bool uploading = false;
  String? problem;

  @override
  void initState() {
    super.initState();
    final old = widget.shortcut ?? {};
    names = {
      for (final code in offerLanguages.keys)
        code: TextEditingController(text: '${kssMap(old['name'])[code] ?? ''}'),
    };
    action = '${old['action'] ?? 'app'}';
    app = '${old['app_id'] ?? ''}';
    iconImage = '${old['icon_image'] ?? ''}';
    illustration = (old['illustration'] as num?)?.toInt() ?? 11;
    if ((action == 'app' || action == 'section') &&
        !targets.any((a) => a['id'] == app)) {
      app = '';
    }
  }

  List<Map<String, dynamic>> get targets => widget.apps
      .where((a) => (a['mode'] == 'section') == (action == 'section'))
      .toList();

  @override
  void dispose() {
    for (final controller in names.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> upload() async {
    if (uploading) return;
    setState(() {
      uploading = true;
      problem = null;
    });
    try {
      final images = await uploadKssPictures(
        widget.client,
        1,
        endpoint: '/zos/kss/superapp/assets',
      );
      if (mounted && images.isNotEmpty) {
        setState(() => iconImage = images.first);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => problem = tr(
            'The image could not be uploaded. Use PNG, JPG or WebP up to 8 MB and try again.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => uploading = false);
    }
  }

  void done() {
    if (uploading) return;
    if (names['en']!.text.trim().isEmpty ||
        (action == 'app' || action == 'section') && app.isEmpty) {
      setState(() => problem = tr('Write a name and choose an application.'));
      return;
    }
    Navigator.pop(context, {
      'id':
          widget.shortcut?['id'] ??
          'shortcut-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}',
      'name': {
        for (final entry in names.entries) entry.key: entry.value.text.trim(),
      },
      'app_id': app,
      'action': action,
      'illustration': illustration,
      'icon_image': iconImage,
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !uploading,
    child: AlertDialog(
      title: Text(
        tr(widget.shortcut == null ? 'Add shortcut' : 'Edit shortcut'),
      ),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (iconImage.isNotEmpty)
                    KssLogoImage(
                      iconImage,
                      key: const ValueKey('shortcut-logo-preview'),
                      size: 80,
                    )
                  else
                    KssIllustration(illustration, size: 80),
                  OutlinedButton.icon(
                    key: const ValueKey('shortcut-upload-logo'),
                    onPressed: uploading ? null : upload,
                    icon: const Icon(Icons.add_photo_alternate_outlined),
                    label: Text(
                      tr(iconImage.isEmpty ? 'Upload logo' : 'Replace logo'),
                    ),
                  ),
                  if (iconImage.isNotEmpty)
                    TextButton.icon(
                      key: const ValueKey('shortcut-remove-logo'),
                      onPressed: uploading
                          ? null
                          : () => setState(() => iconImage = ''),
                      icon: const Icon(Icons.delete_outline),
                      label: Text(tr('Remove logo')),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                tr(
                  'PNG, JPG or WebP up to 8 MB. Transparent logos are supported.',
                ),
              ),
              if (uploading) ...[
                const SizedBox(height: 8),
                const LinearProgressIndicator(
                  key: ValueKey('shortcut-logo-uploading'),
                ),
              ],
              const SizedBox(height: 18),
              for (final entry in names.entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: TextField(
                    key: ValueKey('shortcut-name-${entry.key}'),
                    controller: entry.value,
                    decoration: InputDecoration(
                      labelText: '${tr('Name')} · ${offerLanguages[entry.key]}',
                    ),
                  ),
                ),
              DropdownButtonFormField<String>(
                key: const ValueKey('shortcut-action'),
                initialValue: action,
                isExpanded: true,
                decoration: InputDecoration(labelText: tr('Action')),
                items: [
                  for (final entry in const {
                    'app': 'Application',
                    'section': 'Section',
                    'taxi': 'Taxi',
                    'bus': 'Bus',
                    'wallet': 'Wallet',
                    'apps': 'All apps',
                  }.entries)
                    DropdownMenuItem(
                      value: entry.key,
                      child: Text(tr(entry.value)),
                    ),
                ],
                onChanged: (value) => setState(() {
                  action = value!;
                  app = action == 'taxi' || action == 'bus' ? 'zos' : '';
                }),
              ),
              const SizedBox(height: 12),
              if (action == 'app' || action == 'section')
                DropdownButtonFormField<String>(
                  key: ValueKey('shortcut-target-$action'),
                  initialValue: app.isEmpty ? null : app,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: tr(
                      action == 'section' ? 'Section' : 'Application',
                    ),
                  ),
                  items: [
                    for (final target in targets)
                      DropdownMenuItem(
                        value: '${target['id']}',
                        child: Text(
                          kssWords(target['name']).isEmpty
                              ? '${target['id']}'
                              : kssWords(target['name']),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (value) => setState(() => app = value!),
                ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < 12; i++)
                    InkWell(
                      onTap: () => setState(() => illustration = i),
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: illustration == i
                                ? kssBlue
                                : Colors.transparent,
                            width: 2,
                          ),
                          borderRadius: BorderRadius.circular(17),
                        ),
                        child: KssIllustration(i, size: 51),
                      ),
                    ),
                ],
              ),
              if (problem != null)
                Text(
                  problem!,
                  key: const ValueKey('shortcut-error'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('shortcut-cancel'),
          onPressed: uploading ? null : () => Navigator.pop(context),
          child: Text(tr('Cancel')),
        ),
        FilledButton(
          key: const ValueKey('shortcut-save'),
          onPressed: uploading ? null : done,
          child: Text(tr('Save')),
        ),
      ],
    ),
  );
}
