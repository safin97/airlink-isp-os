import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:zos/zos.dart';
import 'app_language.dart';
import 'airlink_advertisements.dart';
import 'kss_ads.dart';
import 'kss_design.dart';
import 'kss_session.dart';
import 'kss_service_admin.dart';
import 'kss_wallet_withdrawals.dart';

class KssOwnerDashboard extends StatefulWidget {
  const KssOwnerDashboard({
    super.key,
    required this.client,
    required this.catalogBuilder,
  });
  final ZosClient client;
  final WidgetBuilder catalogBuilder;
  @override
  State<KssOwnerDashboard> createState() => _KssOwnerDashboardState();
}

class _KssOwnerDashboardState extends State<KssOwnerDashboard> {
  Map<String, dynamic>? report;
  String? error;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final data = await widget.client.call('/zos/kss/superapp/report');
      if (mounted) setState(() => report = kssMap(data));
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  Future<void> open(String title, WidgetBuilder builder) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text(tr(title))),
          body: builder(context),
        ),
      ),
    );
    await load();
  }

  @override
  Widget build(BuildContext context) {
    final sections = <({String title, IconData icon, WidgetBuilder builder})>[
      (
        title: 'Applications & sectors',
        icon: Icons.apps_rounded,
        builder: widget.catalogBuilder,
      ),
      (
        title: 'Home layout',
        icon: Icons.dashboard_customize_outlined,
        builder: (_) => KssShellSettings(client: widget.client),
      ),
      (
        title: 'Customers',
        icon: Icons.people_outline,
        builder: (_) => KssCustomerAdmin(client: widget.client),
      ),
      (
        title: 'Managers & permissions',
        icon: Icons.admin_panel_settings_outlined,
        builder: (_) => AccountsPage(call: widget.client.call),
      ),
      (
        title: 'Mini-app management',
        icon: Icons.design_services_outlined,
        builder: (_) => KssServicesAdmin(client: widget.client),
      ),
      (
        title: 'Promotional banners',
        icon: Icons.view_carousel_outlined,
        builder: (_) => KssAdsAdmin(client: widget.client),
      ),
      (
        title: 'AirLink offers',
        icon: Icons.local_offer_outlined,
        builder: (_) => AirLinkAdvertisements(client: widget.client),
      ),
      (
        title: 'Notifications',
        icon: Icons.notifications_none,
        builder: (_) => KssNotificationAdmin(client: widget.client),
      ),
      (
        title: 'Wallet & payments',
        icon: Icons.account_balance_wallet_outlined,
        builder: (_) => KssWalletAdmin(client: widget.client),
      ),
      (
        title: 'Cash withdrawals',
        icon: Icons.qr_code_scanner,
        builder: (_) => KssCashWithdrawals(client: widget.client),
      ),
      (
        title: 'Languages & appearance',
        icon: Icons.language,
        builder: (_) => KssShellSettings(client: widget.client),
      ),
      (
        title: 'Maintenance mode',
        icon: Icons.settings_suggest_outlined,
        builder: (_) => KssShellSettings(client: widget.client),
      ),
      (
        title: 'Analytics & reports',
        icon: Icons.insights,
        builder: (_) => KssReportPage(client: widget.client),
      ),
      (
        title: 'Audit log',
        icon: Icons.history_edu_outlined,
        builder: (_) => KssReportPage(client: widget.client, audit: true),
      ),
    ];
    return KssPageBody(
      children: [
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: kssNavy,
            borderRadius: BorderRadius.circular(24),
            image: const DecorationImage(
              image: AssetImage('assets/kss/kurdistan-hero.png'),
              fit: BoxFit.cover,
              opacity: .35,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const KssLogo(small: true),
              const SizedBox(height: 20),
              Text(
                tr('KSS Owner Dashboard'),
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                tr('Manage your apps, services and customer experience.'),
                style: const TextStyle(color: Colors.white70),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        if (error != null) KssEmpty(error!, retry: load),
        if (report != null)
          LayoutBuilder(
            builder: (context, box) {
              final columns = box.maxWidth < 650
                  ? (MediaQuery.textScalerOf(context).scale(1) > 1.3 ? 1 : 2)
                  : 4;
              return GridView.count(
                padding: EdgeInsets.zero,
                crossAxisCount: columns,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisExtent:
                    84 + 48 * MediaQuery.textScalerOf(context).scale(1),
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                children: [
                  for (final entry in [
                    ('Applications', 'apps', Icons.apps),
                    ('Sections', 'sectors', Icons.layers_outlined),
                    ('Customers', 'customers', Icons.people_outline),
                    ('Orders', 'orders', Icons.shopping_bag_outlined),
                  ])
                    KssCard(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Icon(entry.$3, color: kssBlue),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${report![entry.$2]}',
                                  style: const TextStyle(
                                    fontSize: 23,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  tr(entry.$1),
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        const SizedBox(height: 24),
        Text(tr('Management'), style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, box) {
            final columns = box.maxWidth < 650
                ? (MediaQuery.textScalerOf(context).scale(1) > 1.3 ? 1 : 2)
                : box.maxWidth < 1000
                ? 3
                : 4;
            return GridView.count(
              crossAxisCount: columns,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisExtent:
                  108 + 80 * MediaQuery.textScalerOf(context).scale(1),
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              children: [
                for (final item in sections)
                  KssCard(
                    padding: const EdgeInsets.all(12),
                    onTap: () => open(item.title, item.builder),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: kssBlue.withValues(alpha: .08),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Icon(item.icon, color: kssBlue, size: 28),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          tr(item.title),
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class KssShellSettings extends StatefulWidget {
  const KssShellSettings({super.key, required this.client});
  final ZosClient client;
  @override
  State<KssShellSettings> createState() => _KssShellSettingsState();
}

class _KssShellSettingsState extends State<KssShellSettings> {
  Map<String, dynamic>? config;
  List<Map<String, dynamic>> apps = [];
  String? error;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final data = await widget.client.call('/zos/kss/superapp/manage');
      final catalog = await widget.client.call('/zos/kss/apps/manage');
      if (mounted) {
        setState(() {
          config = kssMap(data);
          apps = kssRows(catalog['apps']);
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  Future<void> save() async {
    if (config == null || busy) return;
    setState(() => busy = true);
    try {
      final data = await widget.client.call(
        '/zos/kss/superapp/manage',
        method: 'PUT',
        body: config,
      );
      if (mounted) {
        setState(() => config = kssMap(data));
        kssError(
          context,
          tr('Published. Customer devices refresh automatically.'),
        );
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> edit([int? index]) async {
    final rows = kssRows(config!['shortcuts']);
    final old = index == null ? <String, dynamic>{} : rows[index];
    final names = {
      for (final code in ['en', 'ku', 'ckb', 'ar'])
        code: TextEditingController(text: '${kssMap(old['name'])[code] ?? ''}'),
    };
    String action = '${old['action'] ?? 'app'}', app = '${old['app_id'] ?? ''}';
    int illustration = (old['illustration'] as num?)?.toInt() ?? 11;
    String? problem;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, set) => AlertDialog(
          title: Text(tr(index == null ? 'Add shortcut' : 'Edit shortcut')),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final entry in names.entries)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: TextField(
                        controller: entry.value,
                        decoration: InputDecoration(
                          labelText:
                              '${tr('Name')} · ${offerLanguages[entry.key]}',
                        ),
                      ),
                    ),
                  DropdownButtonFormField<String>(
                    initialValue: action,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: tr('Action')),
                    items: [
                      for (final a in [
                        'app',
                        'section',
                        'taxi',
                        'bus',
                        'wallet',
                        'apps',
                      ])
                        DropdownMenuItem(
                          value: a,
                          child: Text(
                            tr(
                              {
                                'app': 'Application',
                                'section': 'Section',
                                'taxi': 'Taxi',
                                'bus': 'Bus',
                                'wallet': 'Wallet',
                                'apps': 'All apps',
                              }[a]!,
                            ),
                          ),
                        ),
                    ],
                    onChanged: (v) => set(() {
                      action = v!;
                      if (action == 'taxi' || action == 'bus') app = 'zos';
                      if (['wallet', 'apps', 'section'].contains(action)) {
                        app = '';
                      }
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
                        for (final a in apps.where(
                          (a) =>
                              (a['mode'] == 'section') == (action == 'section'),
                        ))
                          DropdownMenuItem(
                            value: '${a['id']}',
                            child: Text(
                              kssWords(a['name']).isEmpty
                                  ? '${a['id']}'
                                  : kssWords(a['name']),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) => set(() => app = v!),
                    ),
                  const SizedBox(height: 18),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (var i = 0; i < 12; i++)
                        InkWell(
                          onTap: () => set(() => illustration = i),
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
                  if (problem != null) Text(problem!),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('Cancel')),
            ),
            FilledButton(
              onPressed: () {
                if (names['en']!.text.trim().isEmpty ||
                    (action == 'app' || action == 'section') && app.isEmpty) {
                  set(
                    () =>
                        problem = tr('Write a name and choose an application.'),
                  );
                  return;
                }
                Navigator.pop(context, {
                  'id':
                      old['id'] ??
                      'shortcut-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}',
                  'name': {
                    for (final e in names.entries) e.key: e.value.text.trim(),
                  },
                  'app_id': app,
                  'action': action,
                  'illustration': illustration,
                });
              },
              child: Text(tr('Save')),
            ),
          ],
        ),
      ),
    );
    for (final c in names.values) {
      c.dispose();
    }
    if (result == null || !mounted) return;
    setState(() {
      if (index == null) {
        rows.add(result);
      } else {
        rows[index] = result;
      }
      config!['shortcuts'] = rows;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cfg = config;
    if (cfg == null) {
      return error == null
          ? const Center(child: CircularProgressIndicator())
          : KssEmpty(error!, retry: load);
    }
    final shortcuts = kssRows(cfg['shortcuts']);
    final popular = List<String>.from(cfg['popular'] as List? ?? []);
    return KssPageBody(
      title: 'Home layout',
      actions: [
        FilledButton.icon(
          onPressed: busy ? null : save,
          icon: const Icon(Icons.publish),
          label: Text(tr('Publish')),
        ),
      ],
      children: [
        if (error != null)
          Text(
            tr(error!),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (busy) const LinearProgressIndicator(),
        KssCard(
          child: Column(
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('Maintenance mode')),
                value: cfg['maintenance'] == true,
                onChanged: (v) => setState(() => cfg['maintenance'] = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('Default promotional banner')),
                value: cfg['default_banner'] != false,
                onChanged: (v) => setState(() => cfg['default_banner'] = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('Popular services from real usage')),
                value: cfg['use_popularity'] == true,
                onChanged: (v) => setState(() => cfg['use_popularity'] = v),
              ),
              DropdownButtonFormField<String>(
                initialValue: '${cfg['default_appearance'] ?? 'system'}',
                decoration: InputDecoration(
                  labelText: tr('Default appearance'),
                ),
                items: [
                  for (final m in ['system', 'day', 'night'])
                    DropdownMenuItem(
                      value: m,
                      child: Text(
                        tr(
                          {
                            'system': 'System',
                            'day': 'Light',
                            'night': 'Dark',
                          }[m]!,
                        ),
                      ),
                    ),
                ],
                onChanged: (v) => setState(() => cfg['default_appearance'] = v),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                children: [
                  for (final entry in offerLanguages.entries)
                    FilterChip(
                      label: Text(entry.value),
                      selected: (cfg['languages'] as List).contains(entry.key),
                      onSelected: (v) => setState(() {
                        final codes = List<String>.from(
                          cfg['languages'] as List,
                        );
                        if (v) {
                          codes.add(entry.key);
                        } else if (codes.length > 1) {
                          codes.remove(entry.key);
                        }
                        cfg['languages'] = codes;
                      }),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        for (final code in offerLanguages.keys)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: TextFormField(
              initialValue: '${kssMap(cfg['maintenance_message'])[code] ?? ''}',
              decoration: InputDecoration(
                labelText:
                    '${tr('Maintenance message')} · ${offerLanguages[code]}',
              ),
              onChanged: (v) {
                cfg['maintenance_message'] = {
                  ...kssMap(cfg['maintenance_message']),
                  code: v,
                };
              },
            ),
          ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: Text(
                tr('Home shortcuts'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            TextButton.icon(
              onPressed: () => edit(),
              icon: const Icon(Icons.add),
              label: Text(tr('Add shortcut')),
            ),
          ],
        ),
        Text(tr('Drag to reorder. Select the star to feature a service.')),
        const SizedBox(height: 12),
        ReorderableListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          itemCount: shortcuts.length,
          onReorderItem: (old, next) => setState(() {
            final row = shortcuts.removeAt(old);
            shortcuts.insert(next, row);
            cfg['shortcuts'] = shortcuts;
          }),
          itemBuilder: (context, index) {
            final row = shortcuts[index];
            return Padding(
              key: ValueKey(row['id']),
              padding: const EdgeInsets.only(bottom: 8),
              child: KssCard(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Row(
                  children: [
                    ReorderableDragStartListener(
                      index: index,
                      child: const Padding(
                        padding: EdgeInsets.all(10),
                        child: Icon(Icons.drag_indicator),
                      ),
                    ),
                    KssIllustration(
                      (row['illustration'] as num).toInt(),
                      size: 44,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        kssWords(row['name']),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    IconButton(
                      tooltip: tr('Popular Services'),
                      onPressed: () => setState(() {
                        if (popular.contains(row['id'])) {
                          popular.remove(row['id']);
                        } else {
                          popular.add('${row['id']}');
                        }
                        cfg['popular'] = popular;
                      }),
                      icon: Icon(
                        popular.contains(row['id'])
                            ? Icons.star
                            : Icons.star_border,
                        color: kssBlue,
                      ),
                    ),
                    IconButton(
                      tooltip: tr('Edit'),
                      onPressed: () => edit(index),
                      icon: const Icon(Icons.edit_outlined),
                    ),
                    IconButton(
                      tooltip: tr('Delete'),
                      onPressed: () async {
                        if (await kssConfirm(
                              context,
                              'Delete',
                              kssWords(row['name']),
                            ) &&
                            mounted) {
                          setState(() {
                            shortcuts.removeAt(index);
                            cfg['shortcuts'] = shortcuts;
                            cfg['popular'] = popular..remove(row['id']);
                          });
                        }
                      },
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class KssCustomerAdmin extends StatefulWidget {
  const KssCustomerAdmin({super.key, required this.client});
  final ZosClient client;
  @override
  State<KssCustomerAdmin> createState() => _KssCustomerAdminState();
}

class _KssCustomerAdminState extends State<KssCustomerAdmin> {
  final search = TextEditingController();
  List<Map<String, dynamic>> rows = [];
  String? error;
  int offset = 0, total = 0;
  bool busy = false;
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
    setState(() => busy = true);
    try {
      final data = await widget.client.call(
        '/zos/kss/superapp/customers?q=${Uri.encodeQueryComponent(search.text)}&offset=$offset',
      );
      if (mounted) {
        setState(() {
          rows = kssRows(data['customers']);
          total = (data['total'] as num).toInt();
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => KssPageBody(
    title: 'Customers',
    children: [
      TextField(
        controller: search,
        decoration: InputDecoration(
          labelText: tr('Search customers'),
          suffixIcon: IconButton(
            onPressed: () {
              offset = 0;
              load();
            },
            icon: const Icon(Icons.search),
          ),
        ),
        onSubmitted: (_) {
          offset = 0;
          load();
        },
      ),
      if (busy) const LinearProgressIndicator(),
      if (error != null) KssEmpty(error!, retry: load),
      const SizedBox(height: 16),
      for (final row in rows)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: KssCard(
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('${row['name']}'),
              subtitle: Text('${row['phone'] ?? ''}\n${row['email'] ?? ''}'),
              trailing: PopupMenuButton<bool>(
                onSelected: (disabled) async {
                  if (!await kssConfirm(
                    context,
                    disabled ? 'Deactivate account' : 'Activate account',
                    '${row['name']}',
                  )) {
                    return;
                  }
                  try {
                    await widget.client.call(
                      '/zos/kss/superapp/customers/${row['id']}/status',
                      method: 'PUT',
                      body: {'disabled': disabled},
                    );
                    await load();
                  } catch (e) {
                    if (context.mounted) kssError(context, e);
                  }
                },
                itemBuilder: (context) => [
                  PopupMenuItem(
                    value: false,
                    child: Text(tr('Activate account')),
                  ),
                  PopupMenuItem(
                    value: true,
                    child: Text(tr('Deactivate account')),
                  ),
                ],
              ),
            ),
          ),
        ),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text('$offset–${offset + rows.length} / $total'),
          IconButton(
            onPressed: offset > 0
                ? () {
                    offset = (offset - 50).clamp(0, total);
                    load();
                  }
                : null,
            icon: const Icon(Icons.chevron_left),
          ),
          IconButton(
            onPressed: offset + rows.length < total
                ? () {
                    offset += 50;
                    load();
                  }
                : null,
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    ],
  );
}

class KssNotificationAdmin extends StatefulWidget {
  const KssNotificationAdmin({super.key, required this.client});
  final ZosClient client;
  @override
  State<KssNotificationAdmin> createState() => _KssNotificationAdminState();
}

class _KssNotificationAdminState extends State<KssNotificationAdmin> {
  final titles = {
        for (final code in ['en', 'ku', 'ckb', 'ar'])
          code: TextEditingController(),
      },
      texts = {
        for (final code in ['en', 'ku', 'ckb', 'ar'])
          code: TextEditingController(),
      };
  List<Map<String, dynamic>> rows = [], apps = [];
  String app = '';
  bool busy = false;
  String? error;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    for (final c in [...titles.values, ...texts.values]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> load() async {
    try {
      final data = await widget.client.call('/zos/kss/superapp/report');
      final catalog = await widget.client.call('/zos/kss/apps/manage');
      if (mounted) {
        setState(() {
          rows = kssRows(data['notifications']);
          apps = kssRows(
            catalog['apps'],
          ).where((a) => a['mode'] != 'section').toList();
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  Future<void> publish() async {
    if (!await kssConfirm(
      context,
      'Publish notification',
      tr('Publish this message to all KSS customers?'),
    )) {
      return;
    }
    setState(() => busy = true);
    try {
      await widget.client.call(
        '/zos/kss/superapp/notifications/manage',
        method: 'POST',
        body: {
          'title': {for (final e in titles.entries) e.key: e.value.text},
          'text': {for (final e in texts.entries) e.key: e.value.text},
          'app_id': app,
        },
      );
      for (final c in [...titles.values, ...texts.values]) {
        c.clear();
      }
      await load();
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => KssPageBody(
    title: 'Notifications',
    children: [
      if (error != null) Text(tr(error!)),
      for (final code in offerLanguages.keys) ...[
        TextField(
          controller: titles[code],
          decoration: InputDecoration(
            labelText: '${tr('Title')} · ${offerLanguages[code]}',
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: texts[code],
          maxLines: 3,
          decoration: InputDecoration(
            labelText: '${tr('Message')} · ${offerLanguages[code]}',
          ),
        ),
        const SizedBox(height: 16),
      ],
      DropdownButtonFormField<String>(
        initialValue: app,
        isExpanded: true,
        decoration: InputDecoration(labelText: tr('Open application')),
        items: [
          DropdownMenuItem(value: '', child: Text(tr('None'))),
          for (final row in apps)
            DropdownMenuItem(
              value: '${row['id']}',
              child: Text(
                kssWords(row['name']).isEmpty
                    ? '${row['id']}'
                    : kssWords(row['name']),
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: (value) => setState(() => app = value!),
      ),
      const SizedBox(height: 16),
      FilledButton.icon(
        onPressed: busy ? null : publish,
        icon: const Icon(Icons.publish),
        label: Text(tr('Publish notification')),
      ),
      const SizedBox(height: 24),
      for (final row in rows)
        ListTile(
          title: Text(kssWords(row['title'])),
          subtitle: Text(kssWords(row['text'])),
          trailing: row['enabled'] == true
              ? IconButton(
                  tooltip: tr('Withdraw'),
                  onPressed: () async {
                    if (!await kssConfirm(
                      context,
                      'Withdraw',
                      kssWords(row['title']),
                    )) {
                      return;
                    }
                    try {
                      await widget.client.call(
                        '/zos/kss/superapp/notifications/manage/${row['id']}',
                        method: 'DELETE',
                      );
                      await load();
                    } catch (e) {
                      if (context.mounted) kssError(context, e);
                    }
                  },
                  icon: const Icon(Icons.visibility_off_outlined),
                )
              : Text(tr('Inactive')),
        ),
    ],
  );
}

class KssWalletAdmin extends StatefulWidget {
  const KssWalletAdmin({super.key, required this.client});
  final ZosClient client;
  @override
  State<KssWalletAdmin> createState() => _KssWalletAdminState();
}

class _KssWalletAdminState extends State<KssWalletAdmin> {
  Map<String, dynamic>? cfg;
  Map<String, dynamic> ledger = {};
  List<Map<String, dynamic>> apps = [];
  String? error;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final c = await widget.client.call('/zos/kss/wallet/config');
      final l = await widget.client.call('/zos/kss/wallet/manage/transactions');
      final a = await widget.client.call('/zos/kss/apps/manage');
      if (mounted) {
        setState(() {
          cfg = kssMap(c);
          ledger = kssMap(l);
          apps = kssRows(a['apps'])
              .where(
                (a) => ![
                  'section',
                  'soon',
                  'link',
                  'embedded',
                ].contains(a['mode']),
              )
              .toList();
          if (apps.any((a) => a['id'] == 'zos')) {
            apps.add({
              'id': 'kss-bus',
              'name': {'en': 'Bus', 'ku': 'پاس', 'ckb': 'پاس', 'ar': 'حافلة'},
            });
          }
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  Future<void> save() async {
    if (!await kssConfirm(
      context,
      'Publish wallet settings',
      tr('Apply these wallet limits and payment permissions?'),
    )) {
      return;
    }
    setState(() => busy = true);
    try {
      final value = await widget.client.call(
        '/zos/kss/wallet/manage',
        method: 'PUT',
        body: {
          for (final key in [
            'enabled',
            'deposits',
            'transfers',
            'withdrawals',
            'service_apps',
            'max_transaction_iqd',
            'version',
          ])
            key: cfg![key],
        },
      );
      if (mounted) setState(() => cfg = kssMap(value));
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = cfg;
    if (data == null) {
      return error == null
          ? const Center(child: CircularProgressIndicator())
          : KssEmpty(error!, retry: load);
    }
    return KssPageBody(
      title: 'Wallet & payments',
      actions: [
        IconButton(
          onPressed: load,
          icon: const Icon(Icons.refresh),
          tooltip: tr('Refresh'),
        ),
      ],
      children: [
        if (error != null)
          Text(
            tr(error!),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        KssCard(
          child: Column(
            children: [
              for (final entry in [
                ('enabled', 'Enable KSS Wallet'),
                ('deposits', 'Allow FIB funding'),
                ('transfers', 'Allow customer transfers'),
                ('withdrawals', 'Allow cash withdrawals'),
              ])
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr(entry.$2)),
                  value: data[entry.$1] == true,
                  onChanged: (v) => setState(() => data[entry.$1] = v),
                ),
              TextFormField(
                initialValue: '${data['max_transaction_iqd']}',
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: tr('Transaction limit in IQD'),
                ),
                onChanged: (v) =>
                    data['max_transaction_iqd'] = int.tryParse(v) ?? 0,
              ),
              const SizedBox(height: 14),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  data['provider_ready'] == true
                      ? Icons.check_circle
                      : Icons.account_balance,
                  color: kssBlue,
                ),
                title: Text(tr('FIB merchant integration')),
                subtitle: Text(
                  tr(
                    data['provider_ready'] == true
                        ? 'Production gateway configured'
                        : 'Configure an enabled production FIB gateway in AirLink OS → Payment integrations.',
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Text(
          tr('Applications accepting wallet payments'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        Text(
          tr(
            'Only accepted, priced orders can be paid. Payments are recorded in the KSS merchant ledger.',
          ),
        ),
        for (final app in apps)
          CheckboxListTile(
            title: Text(
              kssWords(app['name']).isEmpty
                  ? '${app['id']}'
                  : kssWords(app['name']),
            ),
            value: (data['service_apps'] as List).contains(app['id']),
            onChanged: (v) => setState(() {
              final selected = List<String>.from(data['service_apps'] as List);
              if (v == true) {
                selected.add('${app['id']}');
              } else {
                selected.remove(app['id']);
              }
              data['service_apps'] = selected;
            }),
          ),
        FilledButton.icon(
          onPressed: busy ? null : save,
          icon: const Icon(Icons.publish),
          label: Text(tr('Publish')),
        ),
        const SizedBox(height: 24),
        Text(
          '${tr('Merchant ledger balance')}: ${kssAmount(ledger['merchant_balance_iqd'])}',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 12),
        for (final row in kssRows(ledger['transactions']))
          ListTile(
            title: Text(
              '${tr('${row['kind']}')} · ${kssAmount(row['amount_iqd'])}',
            ),
            subtitle: SelectableText('${row['id']}\n${row['created_at']}'),
            trailing: row['kind'] == 'payment'
                ? TextButton(
                    onPressed: () async {
                      if (!await kssConfirm(
                        context,
                        'Refund payment',
                        kssAmount(row['amount_iqd']),
                      )) {
                        return;
                      }
                      try {
                        await widget.client.call(
                          '/zos/kss/wallet/manage/refund/${row['id']}',
                          method: 'POST',
                        );
                        await load();
                      } catch (e) {
                        if (context.mounted) kssError(context, e);
                      }
                    },
                    child: Text(tr('Refund')),
                  )
                : null,
          ),
        const SizedBox(height: 20),
        Text(tr('FIB payments'), style: Theme.of(context).textTheme.titleLarge),
        for (final row in kssRows(ledger['funding']))
          ListTile(
            title: Text(kssAmount(row['amount_iqd'])),
            subtitle: SelectableText('${row['id']}'),
            trailing: Text(tr('${row['status']}')),
          ),
      ],
    );
  }
}

class KssReportPage extends StatefulWidget {
  const KssReportPage({super.key, required this.client, this.audit = false});
  final ZosClient client;
  final bool audit;
  @override
  State<KssReportPage> createState() => _KssReportPageState();
}

class _KssReportPageState extends State<KssReportPage> {
  Map<String, dynamic>? data;
  String? error;
  int offset = 0;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final value = await widget.client.call(
        '/zos/kss/superapp/${widget.audit ? 'audit?offset=$offset' : 'report'}',
      );
      if (mounted) setState(() => data = kssMap(value));
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final report = data;
    return KssPageBody(
      title: widget.audit ? 'Audit log' : 'Analytics & reports',
      actions: [
        if (report != null)
          IconButton(
            tooltip: tr('Copy report'),
            onPressed: () => Clipboard.setData(
              ClipboardData(
                text: const JsonEncoder.withIndent('  ').convert(report),
              ),
            ),
            icon: const Icon(Icons.copy),
          ),
      ],
      children: [
        if (error != null) KssEmpty(error!, retry: load),
        if (report == null)
          const LinearProgressIndicator()
        else if (widget.audit) ...[
          for (final row in kssRows(report['entries']))
            ListTile(
              title: Text('${row['action']}'),
              subtitle: SelectableText(
                '${row['actor_kind']} · ${row['actor_id']}\n${row['subject']}\n${row['created_at']}',
              ),
            ),
          Row(
            children: [
              TextButton(
                onPressed: offset > 0
                    ? () {
                        offset -= 100;
                        load();
                      }
                    : null,
                child: Text(tr('Previous')),
              ),
              TextButton(
                onPressed: kssRows(report['entries']).length == 100
                    ? () {
                        offset += 100;
                        load();
                      }
                    : null,
                child: Text(tr('Next')),
              ),
            ],
          ),
        ] else ...[
          Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              for (final key in [
                'customers',
                'apps',
                'sectors',
                'orders',
                'bookings',
              ])
                SizedBox(
                  width: 160,
                  child: KssCard(
                    child: Column(
                      children: [
                        Text(
                          '${report[key]}',
                          style: const TextStyle(
                            fontSize: 30,
                            fontWeight: FontWeight.w800,
                            color: kssBlue,
                          ),
                        ),
                        Text(
                          tr(
                            {
                              'customers': 'Customers',
                              'apps': 'Applications',
                              'sectors': 'Sections',
                              'orders': 'Orders',
                              'bookings': 'My bookings',
                            }[key]!,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 24),
          Text(
            tr('Actual application launches'),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          for (final row in kssRows(report['usage']))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${row['app_id']} · ${row['launches']}'),
                  const SizedBox(height: 6),
                  LinearProgressIndicator(
                    value:
                        (row['launches'] as num).toDouble() /
                        (kssRows(report['usage']).first['launches'] as num)
                            .toDouble(),
                    minHeight: 8,
                    borderRadius: BorderRadius.circular(8),
                  ),
                ],
              ),
            ),
          if (kssRows(report['usage']).isEmpty)
            const KssEmpty('No application usage has been recorded yet.'),
        ],
      ],
    );
  }
}
