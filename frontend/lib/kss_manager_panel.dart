import 'dart:async';
import 'package:flutter/material.dart';
import 'package:zos/zos.dart';
import 'app_language.dart';
import 'airlink_offer.dart';
import 'kss_design.dart';
import 'kss_orders.dart';

const kssManagerModules = ['shop', 'items', 'orders', 'services', 'flights'];
const kssManagerLabels = {
  'shop': 'Shop details',
  'items': 'Items',
  'orders': 'Orders',
  'services': 'Mini-app management',
  'flights': 'Flight orders',
};
const kssManagerAccents = {
  'blue': Color(0xff225de8),
  'teal': Color(0xff007f80),
  'purple': Color(0xff7454c4),
  'orange': Color(0xffb85113),
};
Map<String, dynamic> panelMap(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : {};
String panelWords(Object? value) => offerText(panelMap(value));
String panelProblem(Object e) =>
    tr(e is ZosError ? e.message : 'Something went wrong. Try again.');

List<String> managerModules(Map<String, dynamic> app) {
  final panel = panelMap(app['panel']);
  return [
    for (final m in panel['modules'] as List? ?? kssManagerModules)
      if ((m == 'orders' || m == 'items') && app['mode'] == 'items' ||
          (m == 'shop' || m == 'services') && app['scope'] == 'app' ||
          m == 'flights' && app['mode'] == 'flights' && app['scope'] == 'app')
        '$m',
  ];
}

/// The assigned shop is the manager's starting point after office sign-in.
class KssManagerDashboard extends StatefulWidget {
  const KssManagerDashboard({
    super.key,
    required this.client,
    required this.apps,
    required this.title,
    required this.actions,
    required this.toolbar,
    required this.onRefresh,
    this.error,
    this.busy = false,
  });
  final ZosClient client;
  final List<Map<String, dynamic>> apps;
  final String Function(Map<String, dynamic>) title;
  final List<Widget> Function(Map<String, dynamic>, String) actions;
  final Widget toolbar;
  final Future<void> Function() onRefresh;
  final String? error;
  final bool busy;
  @override
  State<KssManagerDashboard> createState() => _KssManagerDashboardState();
}

class _KssManagerDashboardState extends State<KssManagerDashboard> {
  String? selected;
  @override
  Widget build(BuildContext context) {
    final app =
        widget.apps.where((a) => a['id'] == selected).firstOrNull ??
        widget.apps.firstOrNull;
    final panel = panelMap(app?['panel']);
    final accent =
        kssManagerAccents[panel['accent']] ?? kssManagerAccents['blue']!;
    final modules = app == null ? <String>[] : managerModules(app);
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.surfaceContainerLowest,
      child: RefreshIndicator(
        onRefresh: widget.onRefresh,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1120),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    tr('Manager workspace'),
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(tr('Your shop, orders and daily tools in one place.')),
                  const SizedBox(height: 16),
                  widget.toolbar,
                  if (widget.error != null)
                    Text(widget.error!, style: TextStyle(color: scheme.error)),
                  if (widget.busy) const LinearProgressIndicator(),
                  const SizedBox(height: 20),
                  Text(
                    tr('My apps'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  if (widget.apps.length > 1) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final a in widget.apps)
                          ChoiceChip(
                            key: ValueKey('manager-select-${a['id']}'),
                            label: Text(widget.title(a)),
                            selected: a['id'] == app?['id'],
                            onSelected: (_) =>
                                setState(() => selected = '${a['id']}'),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  if (app == null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 32),
                      child: Text(
                        tr(
                          'Create your first app or ask the owner to assign one.',
                        ),
                        key: const ValueKey('kss-my-apps-empty'),
                      ),
                    )
                  else ...[
                    Container(
                      key: ValueKey('kss-my-app-${app['id']}'),
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            accent,
                            Color.lerp(accent, const Color(0xff071a34), .5)!,
                          ],
                        ),
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          KssLogoImage(
                            '${app['icon_image'] ?? ''}',
                            size: 56,
                            fallback: Icons.storefront_rounded,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  widget.title(app),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 24,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                if (panelWords(panel['title']).isNotEmpty)
                                  Text(
                                    panelWords(panel['title']),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 16,
                                    ),
                                  ),
                                const SizedBox(height: 6),
                                Text(
                                  tr(
                                    app['hidden'] == true ||
                                            app['active'] == false
                                        ? 'Hidden from customers'
                                        : 'Published',
                                  ),
                                  style: const TextStyle(color: Colors.white),
                                ),
                                if (app['scope'] == 'items')
                                  Text(
                                    tr(
                                      'Add new items and edit the items assigned to you.',
                                    ),
                                    style: const TextStyle(color: Colors.white),
                                  ),
                                if (panelWords(panel['message']).isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 10),
                                    child: Text(
                                      panelWords(panel['message']),
                                      style: const TextStyle(
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (modules.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          tr('No dashboard tools enabled for this shop.'),
                        ),
                      ),
                    const SizedBox(height: 16),
                    LayoutBuilder(
                      builder: (context, constraints) => Wrap(
                        spacing: 16,
                        runSpacing: 16,
                        children: [
                          for (final module in modules)
                            SizedBox(
                              width:
                                  module == 'orders' ||
                                      constraints.maxWidth < 760
                                  ? constraints.maxWidth
                                  : (constraints.maxWidth - 16) / 2,
                              child: module == 'orders'
                                  ? KssManagerInbox(
                                      key: ValueKey(
                                        'manager-inbox-${app['id']}',
                                      ),
                                      client: widget.client,
                                      appId: '${app['id']}',
                                    )
                                  : Card(
                                      margin: EdgeInsets.zero,
                                      elevation: 0,
                                      color: scheme.surfaceContainerLow,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.all(16),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            Text(
                                              tr(kssManagerLabels[module]!),
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .titleMedium
                                                  ?.copyWith(
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                            ),
                                            const SizedBox(height: 12),
                                            Wrap(
                                              spacing: 8,
                                              runSpacing: 8,
                                              children: widget.actions(
                                                app,
                                                module,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 32),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class KssManagerInbox extends StatefulWidget {
  const KssManagerInbox({super.key, required this.client, required this.appId});
  final ZosClient client;
  final String appId;
  @override
  State<KssManagerInbox> createState() => _KssManagerInboxState();
}

class _KssManagerInboxState extends State<KssManagerInbox> {
  List<Map<String, dynamic>>? orders;
  String filter = 'new';
  String? error;
  bool loading = false;
  Timer? timer;
  @override
  void initState() {
    super.initState();
    unawaited(load());
    timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (ModalRoute.of(context)?.isCurrent != false) unawaited(load());
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> load() async {
    if (loading || !mounted) return;
    loading = true;
    try {
      final result = await widget.client.call(
        '/zos/kss/orders/manage?app_id=${Uri.encodeQueryComponent(widget.appId)}',
      );
      if (mounted) {
        setState(() {
          orders = [
            for (final o in result['orders'] as List? ?? [])
              if (o['app_id'] == widget.appId) panelMap(o),
          ];
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = panelProblem(e));
    } finally {
      loading = false;
    }
  }

  Future<void> open(Map<String, dynamic> order) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => KssOrderChat(
          client: widget.client,
          orderId: '${order['id']}',
          office: true,
        ),
      ),
    );
    await load();
  }

  @override
  Widget build(BuildContext context) {
    final rows = orders ?? <Map<String, dynamic>>[];
    final filters = {
      'new': 'New orders',
      'accepted': 'In preparation',
      'messages': 'Messages',
      'all': 'All',
    };
    bool matches(Map<String, dynamic> o, String f) =>
        f == 'all' ||
        (f == 'messages' ? (o['unread'] as num? ?? 0) > 0 : o['status'] == f);
    final shown = rows.where((o) => matches(o, filter)).take(5).toList();
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    tr('Order inbox'),
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: tr('Refresh'),
                  onPressed: load,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            Text(tr('Updates every 15 seconds · Latest 200 orders')),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final f in filters.entries)
                  ChoiceChip(
                    key: ValueKey('manager-orders-${f.key}'),
                    label: Text(
                      '${tr(f.value)}${orders == null ? '' : ' · ${rows.where((o) => matches(o, f.key)).length}'}',
                    ),
                    selected: filter == f.key,
                    onSelected: (_) => setState(() => filter = f.key),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (error != null)
              Text(
                tr('Could not refresh orders. Try again.'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (orders == null && error == null)
              const LinearProgressIndicator()
            else if (shown.isEmpty && error == null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(tr('No orders in this view.')),
              )
            else
              for (final o in shown)
                KssOrderTile(order: o, office: true, onTap: () => open(o)),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const ValueKey('manager-all-orders'),
              onPressed: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => KssOrdersOffice(
                      client: widget.client,
                      appId: widget.appId,
                    ),
                  ),
                );
                await load();
              },
              icon: const Icon(Icons.receipt_long_outlined),
              label: Text(tr('View all shop orders')),
            ),
          ],
        ),
      ),
    );
  }
}

/// Owner-only editor. Module visibility never changes account permissions.
class KssManagerPanelSettings extends StatefulWidget {
  const KssManagerPanelSettings({super.key, required this.client});
  final ZosClient client;
  @override
  State<KssManagerPanelSettings> createState() =>
      _KssManagerPanelSettingsState();
}

class _KssManagerPanelSettingsState extends State<KssManagerPanelSettings> {
  List<Map<String, dynamic>>? apps;
  String search = '';
  String? error;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final data = await widget.client.call('/zos/kss/apps/manage');
      if (mounted) {
        setState(() {
          apps = [
            for (final a in data['apps'] as List? ?? [])
              if (a['mode'] != 'section') panelMap(a),
          ];
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = panelProblem(e));
    }
  }

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 900),
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            tr('Manager panels'),
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          Text(
            tr(
              'Choose the tools, order and welcome message for each shop. Account permissions stay unchanged.',
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            decoration: InputDecoration(
              labelText: tr('Search apps'),
              prefixIcon: const Icon(Icons.search),
            ),
            onChanged: (v) => setState(() => search = v.toLowerCase()),
          ),
          const SizedBox(height: 16),
          if (error != null) ...[
            Text(error!),
            TextButton(onPressed: load, child: Text(tr('Try again'))),
          ] else if (apps == null)
            const LinearProgressIndicator()
          else if (apps!.isEmpty)
            Text(tr('Add an app first.'))
          else
            for (final app in apps!)
              if ('${panelWords(app['name'])} ${app['id']}'
                  .toLowerCase()
                  .contains(search))
                Card(
                  child: ListTile(
                    key: ValueKey('manager-panel-settings-${app['id']}'),
                    leading: KssLogoImage(
                      '${app['icon_image'] ?? ''}',
                      size: 44,
                      fallback: Icons.storefront_outlined,
                    ),
                    title: Text(
                      panelWords(app['name']).isEmpty
                          ? '${app['id']}'
                          : panelWords(app['name']),
                    ),
                    trailing: const Icon(Icons.tune),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => KssManagerPanelEditor(
                          client: widget.client,
                          app: app,
                        ),
                      ),
                    ),
                  ),
                ),
        ],
      ),
    ),
  );
}

class KssManagerPanelEditor extends StatefulWidget {
  const KssManagerPanelEditor({
    super.key,
    required this.client,
    required this.app,
  });
  final ZosClient client;
  final Map<String, dynamic> app;
  @override
  State<KssManagerPanelEditor> createState() => _KssManagerPanelEditorState();
}

class _KssManagerPanelEditorState extends State<KssManagerPanelEditor> {
  static const languages = {
    'en': 'English',
    'ku': 'کوردی (بادینی)',
    'ckb': 'کوردی (سۆرانی)',
    'ar': 'العربية',
  };
  final titles = {for (final l in languages.keys) l: TextEditingController()};
  final messages = {for (final l in languages.keys) l: TextEditingController()};
  List<String> modules = [...kssManagerModules];
  String accent = 'blue';
  int? version;
  String? error;
  bool busy = false, dirty = false;
  String get path => '/zos/kss/apps/${widget.app['id']}/panel';
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    for (final c in [...titles.values, ...messages.values]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> load() async {
    setState(() => busy = true);
    try {
      final data = await widget.client.call(path);
      if (!mounted) return;
      for (final l in languages.keys) {
        titles[l]!.text = '${panelMap(data['title'])[l] ?? ''}';
        messages[l]!.text = '${panelMap(data['message'])[l] ?? ''}';
      }
      setState(() {
        modules = List<String>.from(data['modules']);
        accent = '${data['accent']}';
        version = data['version'] as int;
        error = null;
        dirty = false;
      });
    } catch (e) {
      if (mounted) setState(() => error = panelProblem(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    setState(() => busy = true);
    try {
      final data = await widget.client.call(
        path,
        method: 'PUT',
        body: {
          'title': {for (final l in languages.keys) l: titles[l]!.text.trim()},
          'message': {
            for (final l in languages.keys) l: messages[l]!.text.trim(),
          },
          'modules': modules,
          'accent': accent,
          'version': version,
        },
      );
      if (mounted) {
        setState(() {
          version = data['version'] as int;
          error = null;
          dirty = false;
        });
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(tr('Manager panel saved.'))));
      }
    } catch (e) {
      if (mounted) setState(() => error = panelProblem(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void change(VoidCallback fn) => setState(() {
    fn();
    dirty = true;
  });
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(
        title: Text(
          panelWords(widget.app['name']).isEmpty
              ? '${widget.app['id']}'
              : panelWords(widget.app['name']),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: FilledButton.icon(
            key: const ValueKey('manager-panel-save'),
            onPressed: !busy && version != null ? save : null,
            icon: const Icon(Icons.check),
            label: Text(tr('Save manager panel')),
          ),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 800),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (busy) const LinearProgressIndicator(),
              if (error != null) ...[
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                TextButton(
                  onPressed: busy
                      ? null
                      : () async {
                          if (dirty) {
                            final discard = await showDialog<bool>(
                              context: context,
                              builder: (c) => AlertDialog(
                                title: Text(tr('Discard unsaved changes?')),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(c, false),
                                    child: Text(tr('Cancel')),
                                  ),
                                  FilledButton(
                                    onPressed: () => Navigator.pop(c, true),
                                    child: Text(tr('Reload')),
                                  ),
                                ],
                              ),
                            );
                            if (discard != true) return;
                          }
                          await load();
                        },
                  child: Text(tr('Reload')),
                ),
              ],
              if (version != null) ...[
                Text(
                  tr('Dashboard tools'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Text(
                  tr(
                    'Remove tools to hide them. Add them again at any time. Only tools supported by the shop and manager role appear.',
                  ),
                ),
                const SizedBox(height: 12),
                for (var i = 0; i < modules.length; i++)
                  Card(
                    child: ListTile(
                      key: ValueKey('panel-tool-${modules[i]}'),
                      title: Text(tr(kssManagerLabels[modules[i]]!)),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            key: ValueKey('panel-up-${modules[i]}'),
                            tooltip: tr('Move up'),
                            onPressed: busy || i == 0
                                ? null
                                : () => change(() {
                                    final m = modules.removeAt(i);
                                    modules.insert(i - 1, m);
                                  }),
                            icon: const Icon(Icons.arrow_upward),
                          ),
                          IconButton(
                            key: ValueKey('panel-remove-${modules[i]}'),
                            tooltip: tr('Remove'),
                            onPressed: busy
                                ? null
                                : () => change(() => modules.removeAt(i)),
                            icon: const Icon(Icons.remove_circle_outline),
                          ),
                        ],
                      ),
                    ),
                  ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final m in kssManagerModules)
                      if (!modules.contains(m))
                        ActionChip(
                          key: ValueKey('panel-add-$m'),
                          avatar: const Icon(Icons.add),
                          label: Text(tr(kssManagerLabels[m]!)),
                          onPressed: busy
                              ? null
                              : () => change(() => modules.add(m)),
                        ),
                  ],
                ),
                const SizedBox(height: 24),
                Text(
                  tr('Accent colour'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final c in kssManagerAccents.entries)
                      ChoiceChip(
                        key: ValueKey('panel-accent-${c.key}'),
                        label: Icon(Icons.circle, color: c.value),
                        tooltip: tr(
                          '${c.key[0].toUpperCase()}${c.key.substring(1)}',
                        ),
                        selected: accent == c.key,
                        onSelected: busy
                            ? null
                            : (_) => change(() => accent = c.key),
                      ),
                  ],
                ),
                const SizedBox(height: 20),
                for (final l in languages.entries)
                  ExpansionTile(
                    key: PageStorageKey('panel-language-${l.key}'),
                    maintainState: true,
                    title: Text(l.value),
                    initiallyExpanded: l.key == appLanguage.value.code,
                    children: [
                      TextField(
                        key: ValueKey('panel-title-${l.key}'),
                        controller: titles[l.key],
                        enabled: !busy,
                        maxLength: 120,
                        textDirection: l.key == 'en'
                            ? TextDirection.ltr
                            : TextDirection.rtl,
                        onChanged: (_) => dirty = true,
                        decoration: InputDecoration(
                          labelText: tr('Panel title'),
                        ),
                      ),
                      TextField(
                        key: ValueKey('panel-message-${l.key}'),
                        controller: messages[l.key],
                        enabled: !busy,
                        maxLength: 400,
                        maxLines: 3,
                        textDirection: l.key == 'en'
                            ? TextDirection.ltr
                            : TextDirection.rtl,
                        onChanged: (_) => dirty = true,
                        decoration: InputDecoration(
                          labelText: tr('Welcome message'),
                        ),
                      ),
                    ],
                  ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}
