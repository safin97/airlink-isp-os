import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:zos/zos.dart';
import 'app_language.dart';
import 'app_workspace.dart';
import 'branding.dart';
import 'kss_account.dart';
import 'kss_ads.dart';
import 'kss_design.dart';
import 'kss_scanner.dart';
import 'kss_session.dart';
import 'kss_wallet.dart';
import 'zos_help_center.dart';

class KssHome extends StatefulWidget {
  const KssHome({
    super.key,
    required this.apps,
    required this.sections,
    required this.appSections,
    required this.config,
    required this.session,
    required this.onOpenApp,
    required this.onSection,
    required this.onService,
    this.onManage,
    this.offline = false,
    this.onRefresh,
  });
  final List<WorkspaceAppDefinition> apps, sections;
  final Map<String, String> appSections;
  final Map<String, dynamic> config;
  final KssSession session;
  final ValueChanged<String> onOpenApp, onService;
  final ValueChanged<String?> onSection;
  final VoidCallback? onManage, onRefresh;
  final bool offline;
  @override
  State<KssHome> createState() => _KssHomeState();
}

class _KssHomeState extends State<KssHome> {
  final search = TextEditingController();
  String query = '', filter = '';
  final initialized = <int>{0};
  Map<String, dynamic> get homeVisibility =>
      kssMap(widget.config['home_visibility']);
  bool shownOnHome(String id) => homeVisibility[id] != false;
  // Taxiu is reached through Transport, never from the home shortcuts.
  List<Map<String, dynamic>> get shortcuts =>
      kssRows(widget.config['shortcuts'])
          .where(
            (s) => s['action'] != 'taxi' && shownOnHome('${s['app_id'] ?? ''}'),
          )
          .toList();
  List<WorkspaceAppDefinition> get apps => widget.apps
      .where((a) => a.supportedLanguages.contains(appLanguage.value.code))
      .toList();

  List<Map<String, dynamic>> get serviceTiles {
    final sections = widget.sections
        .where(
          (s) =>
              s.supportedLanguages.contains(appLanguage.value.code) &&
              shownOnHome(s.id),
        )
        .toList();
    final sectionIds = sections.map((s) => s.id).toSet();
    final shownSections = <String>{};
    final rows = <Map<String, dynamic>>[];
    for (final row in shortcuts) {
      if (row['action'] == 'section') {
        final id = '${row['app_id']}';
        if (sectionIds.contains(id) && shownSections.add(id)) rows.add(row);
      } else {
        rows.add(row);
      }
    }
    // Existing sections remain visible by default; owner choices take priority.
    for (final section in sections) {
      if (!shownSections.add(section.id)) continue;
      rows.add({
        'id': section.id,
        'name': {'en': tr(section.title)},
        'app_id': section.id,
        'action': 'section',
      });
    }
    // An explicitly selected app gets a direct Home tile even without an
    // editorial shortcut. Keep existing shortcut names, icons and order.
    for (final app in apps) {
      if (homeVisibility[app.id] != true ||
          rows.any((r) => r['action'] == 'app' && r['app_id'] == app.id)) {
        continue;
      }
      rows.add({
        'id': 'home-app-${app.id}',
        'name': {'en': tr(app.title)},
        'app_id': app.id,
        'action': 'app',
      });
    }
    return rows;
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> openApp(String id) async {
    final app = widget.apps.where((a) => a.id == id).firstOrNull;
    if (app == null) {
      kssError(context, tr('This service is unavailable.'));
      return;
    }
    if (app.maintenance || widget.config['maintenance'] == true) {
      kssError(
        context,
        tr('This service is undergoing maintenance. Please try later.'),
      );
      return;
    }
    if (app.requiresLogin && !await widget.session.signIn(context)) return;
    widget.session.visit(id);
    widget.onOpenApp(id);
  }

  Future<void> openShortcut(Map<String, dynamic> row) async {
    // Airport is a planned service; AL Flight Ticket stays available separately.
    if (_shortcutComingSoon(row)) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(_shortcutTitle(row)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.flight_rounded,
                size: 64,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(height: 16),
              Text(
                tr('Coming soon'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(tr('Close')),
            ),
          ],
        ),
      );
      return;
    }
    switch (row['action']) {
      case 'wallet':
        widget.onService('wallet');
      case 'apps':
        widget.session.show(1);
      case 'section':
        final id = '${row['app_id']}';
        if (!widget.sections.any((s) => s.id == id)) {
          kssError(context, tr('This service is unavailable.'));
          return;
        }
        widget.onSection(id);
      case 'taxi':
      case 'bus':
        final app = widget.apps.where((a) => a.id == row['app_id']).firstOrNull;
        if (app == null ||
            app.maintenance ||
            widget.config['maintenance'] == true) {
          kssError(
            context,
            tr('This service is undergoing maintenance. Please try later.'),
          );
          return;
        }
        if (app.requiresLogin && !await widget.session.signIn(context)) return;
        if (!mounted) return;
        widget.session.visit('${row['app_id']}');
        widget.onService('${row['action']}');
      default:
        openApp('${row['app_id']}');
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.session,
    builder: (context, _) {
      final tab = widget.session.tab;
      initialized.add(tab);
      return IndexedStack(
        index: tab,
        children: [
          TickerMode(enabled: tab == 0, child: home(context)),
          if (initialized.contains(1))
            appStore(context)
          else
            const SizedBox.shrink(),
          if (initialized.contains(2))
            KssScannerPage(
              session: widget.session,
              onOpenApp: openApp,
              active: tab == 2,
            )
          else
            const SizedBox.shrink(),
          if (initialized.contains(3))
            KssWalletPage(
              session: widget.session,
              onScan: () => widget.session.show(2),
              active: tab == 3,
            )
          else
            const SizedBox.shrink(),
          if (initialized.contains(4))
            KssAccountPage(
              session: widget.session,
              onOpenApp: openApp,
              onFavorites: () {
                setState(() => filter = 'favorites');
                widget.session.show(1);
              },
            )
          else
            const SizedBox.shrink(),
        ],
      );
    },
  );
  Widget home(BuildContext context) {
    final tiles = serviceTiles;
    final popular = [
      for (final id in widget.config['popular'] as List? ?? [])
        ...shortcuts.where((s) => s['id'] == id),
    ];
    final airlink =
        shownOnHome('airlink-company') &&
        widget.apps.any((a) => a.id == 'airlink-company');
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Theme(
      data: kssTheme(Theme.of(context).brightness),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        child: ColoredBox(
          color: KssGlass.of(context).background,
          child: CustomScrollView(
            key: const PageStorageKey('kss-home-scroll'),
            slivers: [
              SliverSafeArea(
                bottom: false,
                sliver: SliverToBoxAdapter(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 760),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            tools(context),
                            const SizedBox(height: 6),
                            header(context),
                            const SizedBox(height: 20),
                            if (widget.offline) ...[
                              MaterialBanner(
                                content: Text(
                                  tr(
                                    'Offline — showing your last saved catalog.',
                                  ),
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: widget.onRefresh,
                                    child: Text(tr('Try again')),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                            ],
                            if (widget.config['maintenance'] == true) ...[
                              KssCard(
                                child: Text(
                                  kssWords(
                                        widget.config['maintenance_message'],
                                      ).isEmpty
                                      ? tr(
                                          'This service is undergoing maintenance. Please try later.',
                                        )
                                      : kssWords(
                                          widget.config['maintenance_message'],
                                        ),
                                ),
                              ),
                              const SizedBox(height: 16),
                            ],
                            _WalletCard(
                              session: widget.session,
                              active: widget.session.tab == 0,
                              onWallet: () => widget.session.show(3),
                              onScan: () => widget.session.show(2),
                            ),
                            const SizedBox(height: 22),
                            heading('Services', () => widget.session.show(1)),
                            const SizedBox(height: 6),
                            if (tiles.isNotEmpty)
                              LayoutBuilder(
                                builder: (context, box) {
                                  final scale =
                                      MediaQuery.textScalerOf(
                                        context,
                                      ).scale(12) /
                                      12;
                                  return GridView.builder(
                                    padding: EdgeInsets.zero,
                                    shrinkWrap: true,
                                    physics:
                                        const NeverScrollableScrollPhysics(),
                                    gridDelegate:
                                        SliverGridDelegateWithFixedCrossAxisCount(
                                          crossAxisCount: box.maxWidth < 600
                                              ? 4
                                              : 6,
                                          mainAxisExtent:
                                              66 +
                                              (tiles.any(_shortcutComingSoon)
                                                      ? 62
                                                      : 34) *
                                                  scale,
                                          crossAxisSpacing: 12,
                                          mainAxisSpacing: 14,
                                        ),
                                    itemCount: tiles.length,
                                    itemBuilder: (context, i) {
                                      final row = tiles[i];
                                      return _Shortcut(
                                        key: ValueKey(
                                          'kss-home-service-${row['id']}',
                                        ),
                                        row: row,
                                        app:
                                            [...widget.apps, ...widget.sections]
                                                .where(
                                                  (a) => a.id == row['app_id'],
                                                )
                                                .firstOrNull,
                                        onTap: () => openShortcut(row),
                                      );
                                    },
                                  );
                                },
                              )
                            else
                              const KssEmpty(
                                'No home shortcuts have been published yet.',
                              ),
                            if (airlink) ...[
                              const SizedBox(height: 24),
                              _AirLinkCard(
                                onPay: () => openApp('airlink-company'),
                              ),
                            ],
                            const SizedBox(height: 24),
                            KssPromotionalCarousel(
                              hiddenApps: homeVisibility.entries
                                  .where((e) => e.value == false)
                                  .map((e) => e.key)
                                  .toSet(),
                              showDefault:
                                  widget.config['default_banner'] != false,
                              onOpen: openApp,
                              onAll: () => widget.session.show(1),
                            ),
                            if (popular.isNotEmpty) ...[
                              const SizedBox(height: 24),
                              heading(
                                'Popular Services',
                                () => widget.session.show(1),
                              ),
                              const SizedBox(height: 6),
                              SizedBox(
                                height:
                                    84 +
                                    (popular.any(_shortcutComingSoon)
                                            ? 70
                                            : 42) *
                                        MediaQuery.textScalerOf(
                                          context,
                                        ).scale(1),
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: popular.length,
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(width: 12),
                                  itemBuilder: (context, i) {
                                    final row = popular[i];
                                    final app =
                                        [...widget.apps, ...widget.sections]
                                            .where((a) => a.id == row['app_id'])
                                            .firstOrNull;
                                    final (icon, color) = _glassIcon(
                                      row,
                                      app,
                                      KssGlass.of(context),
                                    );
                                    return SizedBox(
                                      width: 140,
                                      child: KssCard(
                                        padding: const EdgeInsets.all(14),
                                        onTap: () => openShortcut(row),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Container(
                                              width: 44,
                                              height: 44,
                                              decoration: BoxDecoration(
                                                color: KssGlass.of(
                                                  context,
                                                ).raised,
                                                borderRadius:
                                                    BorderRadius.circular(14),
                                              ),
                                              child:
                                                  _shortcutLogo(
                                                    row,
                                                    app,
                                                  ).isNotEmpty
                                                  ? KssLogoImage(
                                                      _shortcutLogo(row, app),
                                                      size: 44,
                                                      fallback: icon,
                                                    )
                                                  : Icon(
                                                      icon,
                                                      color: color,
                                                      size: 23,
                                                    ),
                                            ),
                                            const SizedBox(height: 10),
                                            Text(
                                              _shortcutTitle(row),
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: KssGlass.of(
                                                  context,
                                                ).text,
                                                fontWeight: FontWeight.w700,
                                                fontSize: 13,
                                              ),
                                            ),
                                            if (_shortcutComingSoon(row))
                                              _comingSoonLabel(),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ],
                            const SizedBox(height: 24),
                            if (widget.onManage != null) footer(context),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget header(BuildContext context) => Row(
    children: [
      _GlassButton(
        tooltip: tr('My account'),
        icon: Icons.person_outline_rounded,
        color: KssGlass.of(context).yellow,
        onPressed: () => widget.session.show(4),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Semantics(
          header: true,
          label:
              '${tr(widget.session.user == null ? 'Welcome to' : 'Welcome back to')} KSS, Kurdistan Smart Services',
          child: ExcludeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  tr(
                    widget.session.user == null
                        ? 'Welcome to'
                        : 'Welcome back to',
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: KssGlass.of(context).muted,
                  ),
                ),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: 'KSS'),
                      TextSpan(
                        text: '.',
                        style: TextStyle(color: KssGlass.of(context).yellow),
                      ),
                    ],
                  ),
                  maxLines: 1,
                  textDirection: TextDirection.ltr,
                  style: TextStyle(
                    color: KssGlass.of(context).text,
                    fontSize: 20,
                    height: 1.2,
                    fontWeight: FontWeight.w800,
                    fontStyle: FontStyle.italic,
                    letterSpacing: -.3,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      const SizedBox(width: 8),
      _GlassButton(
        tooltip: tr('Search apps and services'),
        icon: Icons.search_rounded,
        onPressed: () => widget.session.show(1),
      ),
      const SizedBox(width: 8),
      Badge(
        isLabelVisible: (widget.session.user?['unread'] as num? ?? 0) > 0,
        backgroundColor: kssYellow,
        smallSize: 9,
        offset: const Offset(-6, 6),
        child: _GlassButton(
          tooltip: tr('Notifications'),
          icon: Icons.notifications_none_rounded,
          onPressed: () => kssNotifications(context, widget.session, openApp),
        ),
      ),
    ],
  );

  Widget footer(BuildContext context) => IconTheme(
    data: IconThemeData(color: KssGlass.of(context).label),
    child: DefaultTextStyle.merge(
      style: TextStyle(color: KssGlass.of(context).label),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (widget.onManage != null)
            OutlinedButton.icon(
              key: const ValueKey('workspace-manage-kss'),
              onPressed: widget.onManage,
              icon: const Icon(Icons.dashboard_outlined, size: 18),
              label: Text(tr('Manage KSS')),
            ),
        ],
      ),
    ),
  );

  /// Language, the Day/Night switch and Help Center, at the top end of the
  /// home. The switch shows the look it selects: a moon by day, a sun by night.
  Widget tools(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: IconTheme(
        data: IconThemeData(color: KssGlass.of(context).label),
        child: DefaultTextStyle.merge(
          style: TextStyle(color: KssGlass.of(context).label),
          child: Row(
            key: const ValueKey('kss-home-tools'),
            mainAxisSize: MainAxisSize.min,
            children: [
              const LanguageSelector(compact: true),
              IconButton(
                key: const ValueKey('kss-home-appearance'),
                tooltip: tr(dark ? 'Day style' : 'Night style'),
                onPressed: () => zosAppearance.setMode(dark ? 'day' : 'night'),
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                icon: Icon(
                  dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                  size: 21,
                ),
              ),
              ZosHelpButton(onDark: dark, icon: Icons.headphones_rounded),
            ],
          ),
        ),
      ),
    );
  }

  Widget heading(String label, VoidCallback action) => Row(
    children: [
      Expanded(
        child: Text(
          tr(label),
          style: TextStyle(
            color: KssGlass.of(context).text,
            fontSize: 18,
            fontWeight: FontWeight.w700,
            letterSpacing: -.2,
          ),
        ),
      ),
      TextButton(onPressed: action, child: Text(tr('See all'))),
    ],
  );
  Widget appStore(BuildContext context) {
    final matches = apps.where((a) {
      final text =
          '${a.title} ${a.subtitle} ${a.names?.values.join(' ') ?? ''}';
      return text.toLowerCase().contains(query.toLowerCase()) &&
          (filter.isEmpty ||
              filter == 'favorites' &&
                  widget.session.favorites.contains(a.id) ||
              filter == 'recent' && widget.session.recent.contains(a.id) ||
              filter == 'featured' && a.featured ||
              widget.appSections[a.id] == filter);
    }).toList();
    final matchingSections = widget.sections
        .where(
          (s) =>
              query.isNotEmpty &&
              '${s.title} ${s.names?.values.join(' ')}'.toLowerCase().contains(
                query.toLowerCase(),
              ),
        )
        .toList();
    return KssPageBody(
      title: 'Discover apps',
      children: [
        TextField(
          controller: search,
          decoration: InputDecoration(
            hintText: tr('Search apps and services'),
            prefixIcon: const Icon(Icons.search),
            suffixIcon: query.isEmpty
                ? null
                : IconButton(
                    onPressed: () {
                      search.clear();
                      setState(() => query = '');
                    },
                    icon: const Icon(Icons.close),
                  ),
          ),
          onChanged: (value) => setState(() => query = value),
        ),
        const SizedBox(height: 16),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final choice in [
                ('', tr('All apps')),
                ('favorites', tr('Favorites')),
                ('recent', tr('Recently used')),
                ('featured', tr('Featured')),
                ...widget.sections.map((s) => (s.id, tr(s.title))),
              ])
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: ChoiceChip(
                    label: Text(choice.$2),
                    selected: filter == choice.$1,
                    onSelected: (_) => setState(() => filter = choice.$1),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        for (final section in matchingSections)
          ListTile(
            leading: KssAppIcon(section, size: 44),
            title: Text(tr(section.title)),
            subtitle: Text(tr('Section')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => widget.onSection(section.id),
          ),
        if (matches.isEmpty) const KssEmpty('No matching apps.'),
        for (final section in widget.sections) ...[
          if (matches.any((a) => widget.appSections[a.id] == section.id)) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text(
                tr(section.title),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            LayoutBuilder(
              builder: (context, box) {
                final columns = box.maxWidth < 600
                    ? 1
                    : box.maxWidth < 950
                    ? 2
                    : 3;
                final width = (box.maxWidth - 12 * (columns - 1)) / columns;
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final app in matches.where(
                      (a) => widget.appSections[a.id] == section.id,
                    ))
                      SizedBox(width: width, child: appCard(app)),
                  ],
                );
              },
            ),
          ],
        ],
        for (final app in matches.where(
          (a) => !widget.sections.any((s) => widget.appSections[a.id] == s.id),
        ))
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: appCard(app),
          ),
      ],
    );
  }

  Widget appCard(WorkspaceAppDefinition app) => KssCard(
    padding: const EdgeInsets.all(12),
    onTap: () => openApp(app.id),
    child: Row(
      children: [
        KssAppIcon(app, size: 58),
        const SizedBox(width: 13),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(app.title),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                app.maintenance ? tr('Maintenance') : tr(app.subtitle),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: tr('Favorite applications'),
          onPressed: () => widget.session.favorite(context, app.id),
          icon: Icon(
            widget.session.favorites.contains(app.id)
                ? Icons.favorite
                : Icons.favorite_border,
            color: widget.session.favorites.contains(app.id)
                ? Colors.red
                : kssBlue,
            size: 21,
          ),
        ),
      ],
    ),
  );
}

String _shortcutTitle(Map<String, dynamic> row) =>
    row['action'] == 'taxi' ? 'Taxiu' : kssWords(row['name']);

String _shortcutLogo(Map<String, dynamic> row, WorkspaceAppDefinition? app) =>
    '${row['icon_image'] ?? ''}'.isNotEmpty
    ? '${row['icon_image']}'
    : app?.iconImage ?? '';

bool _shortcutComingSoon(Map<String, dynamic> row) => row['id'] == 'airport';

Widget _comingSoonLabel() => Builder(
  builder: (context) => Padding(
    padding: const EdgeInsets.only(top: 3),
    child: Text(
      tr('Coming soon'),
      textAlign: TextAlign.center,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: KssGlass.of(context).label, fontSize: 10),
    ),
  ),
);

/// The Midnight Glass line icon and tint for a home shortcut.
(IconData, Color) _glassIcon(
  Map<String, dynamic> row,
  WorkspaceAppDefinition? app,
  KssGlass g,
) => switch (['app', 'section'].contains(row['action'])
    ? '${row['id']}'
    : '${row['action']}') {
  'taxi' => (Icons.local_taxi_rounded, g.yellow),
  'bus' => (Icons.directions_bus_rounded, g.violet),
  'wallet' => (Icons.account_balance_wallet_outlined, g.yellow),
  'apps' => (Icons.apps_rounded, g.label),
  'internet' => (Icons.wifi_rounded, g.yellow),
  'airport' => (Icons.flight_rounded, g.blue),
  'delivery' => (Icons.delivery_dining_rounded, g.orange),
  'hotels' => (Icons.hotel_rounded, g.pink),
  'market' => (Icons.storefront_rounded, g.green),
  'pharmacy' => (Icons.local_pharmacy_rounded, g.green),
  'food' => (Icons.restaurant_rounded, g.orange),
  'jobs' => (Icons.work_outline_rounded, g.blue),
  _ => (app?.icon ?? Icons.widgets_outlined, g.blue),
};

class _Shortcut extends StatelessWidget {
  const _Shortcut({
    super.key,
    required this.row,
    required this.app,
    required this.onTap,
  });
  final Map<String, dynamic> row;
  final WorkspaceAppDefinition? app;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final (icon, color) = _glassIcon(row, app, KssGlass.of(context));
    return Semantics(
      button: true,
      label: _shortcutComingSoon(row)
          ? '${_shortcutTitle(row)}, ${tr('Coming soon')}'
          : _shortcutTitle(row),
      child: ExcludeSemantics(
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onTap,
            child: LayoutBuilder(
              builder: (context, box) {
                final size = box.maxWidth.clamp(44.0, 58.0);
                return Column(
                  children: [
                    Container(
                      width: size,
                      height: size,
                      decoration: BoxDecoration(
                        color: KssGlass.of(context).glass,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: KssGlass.of(context).border),
                      ),
                      child: _shortcutLogo(row, app).isNotEmpty
                          ? KssLogoImage(
                              _shortcutLogo(row, app),
                              size: size,
                              fallback: icon,
                            )
                          : Icon(icon, color: color, size: size * .43),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      _shortcutTitle(row),
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: KssGlass.of(context).text,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (_shortcutComingSoon(row)) _comingSoonLabel(),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassButton extends StatelessWidget {
  const _GlassButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.color,
  });
  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;
  final Color? color;
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onPressed,
    icon: Icon(icon, size: 22),
    style: IconButton.styleFrom(
      backgroundColor: KssGlass.of(context).glass,
      foregroundColor: color ?? KssGlass.of(context).text,
      fixedSize: const Size(44, 44),
      minimumSize: const Size(44, 44),
      side: BorderSide(color: KssGlass.of(context).border),
    ),
  );
}

/// The wallet hero: balance (hidden when the customer asked) and money actions.
class _WalletCard extends StatefulWidget {
  const _WalletCard({
    required this.session,
    required this.active,
    required this.onWallet,
    required this.onScan,
  });
  final KssSession session;
  final bool active;
  final VoidCallback onWallet, onScan;
  @override
  State<_WalletCard> createState() => _WalletCardState();
}

class _WalletCardState extends State<_WalletCard> {
  Object? balance;
  bool? signedIn;
  bool loading = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void didUpdateWidget(_WalletCard old) {
    super.didUpdateWidget(old);
    if ((widget.active && !old.active) ||
        widget.session.client.signedIn != signedIn) {
      load();
    }
  }

  Future<void> load() async {
    signedIn = widget.session.client.signedIn;
    if (signedIn != true) {
      if (balance != null) setState(() => balance = null);
      return;
    }
    if (loading) return;
    loading = true;
    try {
      final value = kssMap(await widget.session.client.call('/zos/kss/wallet'));
      if (mounted) setState(() => balance = value['balance_iqd']);
    } catch (_) {
      // Offline or wallet not ready: the card keeps its last known balance.
    } finally {
      loading = false;
    }
  }

  Future<void> toggleBalance() async {
    final session = widget.session;
    if (!await session.signIn(context)) return;
    try {
      await session.updatePreferences({
        'hide_balance': session.preferences['hide_balance'] != true,
      });
    } catch (e) {
      if (mounted) kssError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final hidden =
        session.preferences['hide_balance'] == true || !session.client.signedIn;
    final amount = hidden
        ? '••••••'
        : balance == null
        ? '—'
        : kssAmount(balance).replaceFirst(' IQD', '');
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: KssGlass.of(context).glass,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: KssGlass.of(context).border),
      ),
      child: Stack(
        children: [
          PositionedDirectional(
            end: -60,
            top: -60,
            child: IgnorePointer(
              child: Container(
                width: 180,
                height: 180,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: kssYellow.withValues(alpha: .14),
                    width: 26,
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 10, 8, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr('KSS Wallet'),
                        style: TextStyle(
                          color: KssGlass.of(context).muted,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('kss-home-balance-toggle'),
                      tooltip: tr(hidden ? 'Show balance' : 'Hide balance'),
                      onPressed: toggleBalance,
                      color: KssGlass.of(context).muted,
                      icon: Icon(
                        hidden
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        size: 21,
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 12),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: '$amount '),
                          TextSpan(
                            text: 'IQD',
                            style: TextStyle(
                              fontSize: 16,
                              color: KssGlass.of(context).muted,
                              letterSpacing: 0,
                            ),
                          ),
                        ],
                      ),
                      key: const ValueKey('kss-home-balance'),
                      style: TextStyle(
                        color: KssGlass.of(context).text,
                        fontSize: 32,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final (label, icon, onTap, primary) in [
                        ('Top up', Icons.add_rounded, widget.onWallet, true),
                        (
                          'Send',
                          Icons.north_east_rounded,
                          widget.onWallet,
                          false,
                        ),
                        (
                          'Receive',
                          Icons.south_west_rounded,
                          widget.onWallet,
                          false,
                        ),
                        (
                          'Scan & pay',
                          Icons.qr_code_scanner_rounded,
                          widget.onScan,
                          false,
                        ),
                      ])
                        Expanded(
                          child: _WalletAction(
                            label: tr(label),
                            icon: icon,
                            primary: primary,
                            onTap: onTap,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WalletAction extends StatelessWidget {
  const _WalletAction({
    required this.label,
    required this.icon,
    required this.primary,
    required this.onTap,
  });
  final String label;
  final IconData icon;
  final bool primary;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    child: ExcludeSemantics(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: Column(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: primary ? kssYellow : KssGlass.of(context).raised,
                ),
                child: Icon(
                  icon,
                  size: 23,
                  color: primary ? kssNavy : KssGlass.of(context).text,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: KssGlass.of(context).label,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _AirLinkCard extends StatelessWidget {
  const _AirLinkCard({required this.onPay});
  final VoidCallback onPay;
  @override
  Widget build(BuildContext context) => Material(
    key: const ValueKey('kss-home-airlink'),
    color: kssNavy,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(22),
      side: BorderSide(color: Colors.white.withValues(alpha: .12)),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onPay,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            const AirLinkLogo(width: 48, stacked: true),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('AirLink Company'),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    tr('Renew your plan in one tap'),
                    style: const TextStyle(
                      color: Color(0xffc9d4e6),
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            FilledButton(
              onPressed: onPay,
              style: FilledButton.styleFrom(
                backgroundColor: kssYellow,
                foregroundColor: kssNavy,
                minimumSize: const Size(64, 44),
                shape: const StadiumBorder(),
              ),
              child: Text(
                tr('Pay'),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class KssAppIcon extends StatelessWidget {
  const KssAppIcon(this.app, {super.key, this.size = 64});
  final WorkspaceAppDefinition app;
  final double size;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(size * .25),
    child: app.iconImage != null && app.iconImage!.isNotEmpty
        ? KssLogoImage(app.iconImage!, size: size, fallback: app.icon)
        : app.id == 'kss-taxi'
        ? _TaxiuIcon(size: size)
        : app.illustration != null
        ? KssIllustration(app.illustration!, size: size)
        : Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: app.colors,
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: app.logoAsset != null
                ? Padding(
                    padding: const EdgeInsets.all(8),
                    child: Image.asset(app.logoAsset!),
                  )
                : Icon(app.icon, color: kssNavy, size: size * .5),
          ),
  );
}

class _TaxiuIcon extends StatelessWidget {
  const _TaxiuIcon({required this.size});
  final double size;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: const Color(0xff111111),
      borderRadius: BorderRadius.circular(size * .25),
    ),
    child: Text(
      'T',
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.noScaling,
      style: TextStyle(
        color: Colors.white,
        fontSize: size * .58,
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}

class KssBottomNavigation extends StatelessWidget {
  const KssBottomNavigation({
    super.key,
    required this.session,
    required this.onHome,
  });
  final KssSession session;
  final VoidCallback onHome;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) => DecoratedBox(
      decoration: BoxDecoration(
        color: KssGlass.of(context).bar,
        border: Border(top: BorderSide(color: KssGlass.of(context).border)),
      ),
      child: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 660),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
              child: Row(
                children: [
                  for (var i = 0; i < 5; i++) Expanded(child: item(context, i)),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  Widget item(BuildContext context, int index) {
    final label = tr(
      ['Home', 'Apps', 'QR Scanner', 'Wallet', 'Account'][index],
    );
    final active = session.tab == index;
    void open() {
      session.show(index);
      onHome();
    }

    return Semantics(
      key: ValueKey('kss-tab-$index'),
      selected: active,
      button: true,
      label: label,
      onTap: open,
      child: ExcludeSemantics(
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: open,
          child: index == 2
              ? Center(
                  heightFactor: 1,
                  child: Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: kssYellow,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: kssYellow.withValues(alpha: .25),
                          blurRadius: 16,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.qr_code_scanner_rounded,
                      color: kssNavy,
                      size: 27,
                    ),
                  ),
                )
              : AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  decoration: BoxDecoration(
                    color: active
                        ? KssGlass.of(context).active.withValues(alpha: .12)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        [
                          Icons.home_rounded,
                          Icons.grid_view_rounded,
                          Icons.qr_code_scanner,
                          Icons.account_balance_wallet_outlined,
                          Icons.person_outline,
                        ][index],
                        color: active
                            ? KssGlass.of(context).active
                            : KssGlass.of(context).muted,
                        size: 24,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        label,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: active
                              ? FontWeight.w800
                              : FontWeight.w600,
                          color: active
                              ? KssGlass.of(context).active
                              : KssGlass.of(context).muted,
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

class KssPromotionalCarousel extends StatefulWidget {
  const KssPromotionalCarousel({
    super.key,
    this.showDefault = true,
    this.hiddenApps = const {},
    required this.onOpen,
    required this.onAll,
  });
  final ValueChanged<String> onOpen;
  final VoidCallback onAll;
  final bool showDefault;
  final Set<String> hiddenApps;
  @override
  State<KssPromotionalCarousel> createState() => _KssPromotionalCarouselState();
}

class _KssPromotionalCarouselState extends State<KssPromotionalCarousel> {
  final feed = KssAdsFeed(), controller = PageController();
  Timer? timer;
  int page = 0;
  int get defaultCount => widget.showDefault ? 1 : 0;
  List<KssAd> get ads => feed.ads
      .where((ad) => !widget.hiddenApps.contains(kssAdApps[ad.app] ?? ad.app))
      .toList();
  int get count => ads.length + defaultCount;
  @override
  void initState() {
    super.initState();
    feed.addListener(schedule);
    schedule();
  }

  void schedule() {
    timer?.cancel();
    timer = Timer.periodic(Duration(seconds: feed.secondsPerAd.clamp(3, 120)), (
      _,
    ) {
      if (mounted &&
          count > 1 &&
          controller.hasClients &&
          !MediaQuery.disableAnimationsOf(context) &&
          TickerMode.valuesOf(context).enabled) {
        controller.animateToPage(
          (page + 1) % count,
          duration: const Duration(milliseconds: 450),
          curve: Curves.easeInOut,
        );
      }
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    feed.removeListener(schedule);
    feed.dispose();
    controller.dispose();
    super.dispose();
  }

  double bannerHeight(BuildContext context, double width) {
    final textWidth = (width - 44) * .67;
    double measure(
      String value,
      double size,
      double height,
      FontWeight weight,
    ) {
      final painter = TextPainter(
        text: TextSpan(
          text: tr(value),
          style: DefaultTextStyle.of(
            context,
          ).style.copyWith(fontSize: size, height: height, fontWeight: weight),
        ),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout(maxWidth: textWidth);
      return painter.height;
    }

    final needed =
        measure('One app.', 24, 1.1, FontWeight.w800) +
        measure('Endless possibilities.', 22, 1.15, FontWeight.w800) +
        measure(
          'Taxi, Bus, Delivery, Airport Transfer and all city services in Kurdistan.',
          11,
          1.4,
          FontWeight.normal,
        ) +
        58;
    return needed.clamp(width < 600 ? 200 : 250, double.infinity);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => ListenableBuilder(
      listenable: feed,
      builder: (context, _) => count == 0
          ? const SizedBox.shrink()
          : Column(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: SizedBox(
                    height: bannerHeight(context, box.maxWidth),
                    child: PageView.builder(
                      controller: controller,
                      itemCount: count,
                      onPageChanged: (i) => setState(() => page = i),
                      itemBuilder: (context, i) {
                        if (widget.showDefault && i == 0) {
                          return Material(
                            color: kssNavy,
                            child: InkWell(
                              onTap: widget.onAll,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  Image.asset(
                                    'assets/kss/transport-promo.png',
                                    fit: BoxFit.cover,
                                    alignment: Alignment.centerRight,
                                  ),
                                  DecoratedBox(
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: AlignmentDirectional.centerStart,
                                        end: AlignmentDirectional.centerEnd,
                                        colors: [
                                          kssNavy.withValues(alpha: .8),
                                          Colors.transparent,
                                        ],
                                      ),
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.all(22),
                                    child: Align(
                                      alignment:
                                          AlignmentDirectional.centerStart,
                                      child: FractionallySizedBox(
                                        widthFactor: .67,
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              tr('One app.'),
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 24,
                                                fontWeight: FontWeight.w800,
                                                height: 1.1,
                                              ),
                                            ),
                                            Text(
                                              tr('Endless possibilities.'),
                                              style: const TextStyle(
                                                color: kssYellow,
                                                fontSize: 22,
                                                fontWeight: FontWeight.w800,
                                                height: 1.15,
                                              ),
                                            ),
                                            const SizedBox(height: 10),
                                            Text(
                                              tr(
                                                'Taxi, Bus, Delivery, Airport Transfer and all city services in Kurdistan.',
                                              ),
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 11,
                                                height: 1.4,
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
                          );
                        }
                        final ad = ads[i - defaultCount];
                        return Material(
                          color: kssNavy,
                          child: InkWell(
                            onTap: ad.app.isEmpty
                                ? null
                                : () => widget.onOpen(
                                    ad.app == 'transport' ? 'zos' : ad.app,
                                  ),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                kssAdPicture(ad.image),
                                Container(
                                  color: kssNavy.withValues(alpha: .48),
                                ),
                                Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        ad.title,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 24,
                                          fontWeight: FontWeight.w800,
                                        ),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      const SizedBox(height: 12),
                                      Text(
                                        ad.text,
                                        style: const TextStyle(
                                          color: Colors.white,
                                        ),
                                        maxLines: 3,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < count; i++)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: Semantics(
                          label: '${tr('Banner')} ${i + 1}',
                          button: true,
                          child: InkWell(
                            onTap: () => controller.animateToPage(
                              i,
                              duration: const Duration(milliseconds: 300),
                              curve: Curves.easeOut,
                            ),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              height: 7,
                              width: page == i ? 19 : 7,
                              decoration: BoxDecoration(
                                color: page == i
                                    ? kssBlue
                                    : const Color(0xffc4cfdf),
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
    ),
  );
}
