import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:zos/zos.dart'
    show
        ZosLanguage,
        ZosLanguageDelegate,
        ZosLanguageControls,
        ZosMapsEndpoint,
        ZosAppearanceHost,
        ZosAppearanceToggle,
        zosAppearance,
        zosTheme;
import 'badini_localizations.dart';
import 'kss_design.dart';
import 'kss_mini_host.dart';

import 'app_language.dart';
import 'api.dart';
import 'workspace_theme.dart';
import 'zos_help_center.dart';

/// A new business app needs a catalog entry and a builder. Entries without a
/// builder are shown as planned apps and never navigate to an unfinished page.
class WorkspaceAppDefinition {
  const WorkspaceAppDefinition({
    required this.id,
    required this.name,
    required this.description,
    required this.path,
    required this.icon,
    required this.colors,
    this.logoAsset,
    this.names,
    this.descriptions,
    this.iconImage,
    this.coverImage,
    this.illustration,
    this.featured = false,
    this.maintenance = false,
    this.requiresLogin = false,
    this.supportedLanguages = const ['en', 'ku', 'ckb', 'ar'],
  });
  final String id, name, description, path;
  final IconData icon;
  final List<Color> colors;
  final String? logoAsset, iconImage, coverImage;
  final int? illustration;
  final bool featured, maintenance, requiresLogin;
  final List<String> supportedLanguages;

  /// The KSS owner's own name and text, in each language (KSS office → Apps).
  final Map<String, dynamic>? names, descriptions;

  String get title => _owned(names) ?? name;
  String get subtitle => _owned(descriptions) ?? description;
}

/// The owner's text in the chosen language, English when that is empty,
/// or null when the owner wrote nothing.
String? _owned(Map<String, dynamic>? text) {
  final english = '${text?['en'] ?? ''}'.trim();
  if (english.isEmpty) return null;
  final chosen = '${text?[appLanguage.value.code] ?? ''}'.trim();
  return chosen.isEmpty ? english : chosen;
}

const workspaceApps = [
  WorkspaceAppDefinition(
    id: 'airlink-company',
    name: 'AirLink Company',
    description: 'Internet & telecom services',
    path: '/KSS/airlink-company',
    icon: Icons.cell_tower_rounded,
    colors: [Color(0xffbac9ff), Color(0xff657fff)],
    logoAsset: 'assets/branding/airlink-stacked.png',
  ),
  WorkspaceAppDefinition(
    // Keep the existing identifier and address for saved Transport links.
    id: 'zos',
    name: 'Transport',
    description: 'Taxi & bus services',
    path: '/KSS/office',
    icon: Icons.local_taxi_rounded,
    colors: [Color(0xffffdf7b), Color(0xffffb92e)],
  ),
  WorkspaceAppDefinition(
    id: 'restaurant',
    name: 'Restaurant',
    description: 'Orders & dining',
    path: '/KSS/restaurant',
    icon: Icons.restaurant_rounded,
    colors: [Color(0xffffb897), Color(0xffed795e)],
  ),
  WorkspaceAppDefinition(
    id: 'barber',
    name: 'Barber',
    description: 'Bookings & appointments',
    path: '/KSS/barber',
    icon: Icons.content_cut_rounded,
    colors: [Color(0xffc7baff), Color(0xff9985ee)],
  ),
  WorkspaceAppDefinition(
    id: 'industry',
    name: 'Industry',
    description: 'Factories & services',
    path: '/KSS/industry',
    icon: Icons.factory_rounded,
    colors: [Color(0xffb3d5ff), Color(0xff73a4ed)],
  ),
  WorkspaceAppDefinition(
    id: 'jobs',
    name: 'Job Opportunities',
    description: 'Find work & hire',
    path: '/KSS/jobs',
    icon: Icons.work_rounded,
    colors: [Color(0xffb7e9c2), Color(0xff75c892)],
  ),
  WorkspaceAppDefinition(
    id: 'delivery',
    name: 'Delivery',
    description: 'Parcels & local delivery',
    path: '/KSS/delivery',
    icon: Icons.local_shipping_rounded,
    colors: [Color(0xffffb9d1), Color(0xffdf83a5)],
  ),
  WorkspaceAppDefinition(
    id: 'solar',
    name: 'Solar',
    description: 'Solar energy & services',
    path: '/KSS/solar',
    icon: Icons.solar_power_rounded,
    colors: [Color(0xffffedaa), Color(0xffe6c261)],
  ),
  WorkspaceAppDefinition(
    id: 'pharmacy',
    name: 'Pharmacy',
    description: 'Medicines & pharmacy services',
    path: '/KSS/pharmacy',
    icon: Icons.local_pharmacy_rounded,
    colors: [Color(0xffa4efdc), Color(0xff4bbda5)],
  ),
  WorkspaceAppDefinition(
    id: 'market',
    name: 'Market',
    description: 'Groceries & everyday essentials',
    path: '/KSS/market',
    icon: Icons.storefront_rounded,
    colors: [Color(0xffd0edaa), Color(0xff8dbf5e)],
  ),
  WorkspaceAppDefinition(
    id: 'apartments',
    name: 'Apartments',
    description: 'Apartment listings & properties',
    path: '/KSS/apartments',
    icon: Icons.apartment_rounded,
    colors: [Color(0xffb5e5f4), Color(0xff6baecb)],
  ),
  WorkspaceAppDefinition(
    id: 'home-rent',
    name: 'Home Rental',
    description: 'Homes & rental listings',
    path: '/KSS/home-rent',
    icon: Icons.cottage_rounded,
    colors: [Color(0xffffd6b0), Color(0xffdc9a66)],
  ),
  WorkspaceAppDefinition(
    id: 'hotels',
    name: 'Hotel & Motel',
    description: 'Rooms & short stays',
    path: '/KSS/hotels',
    icon: Icons.hotel_rounded,
    colors: [Color(0xffd9c6f4), Color(0xffa48acc)],
  ),
  WorkspaceAppDefinition(
    id: 'flights',
    name: 'Flight Tickets',
    description: 'Flights & ticket bookings',
    path: '/KSS/flights',
    icon: Icons.flight_takeoff_rounded,
    colors: [Color(0xffa9e5ff), Color(0xff5bade0)],
  ),
];

// Both audiences see the same app catalog, with their own entry points.
final customerWorkspaceApps = List<WorkspaceAppDefinition>.unmodifiable([
  for (final app in workspaceApps)
    WorkspaceAppDefinition(
      id: app.id,
      name: app.name,
      description: app.id == 'zos' ? 'Taxi & bus rides' : app.description,
      path: '/KSS/customer/${app.id}',
      icon: app.icon,
      colors: app.colors,
      logoAsset: app.logoAsset,
    ),
]);

class AppWorkspace extends StatefulWidget {
  const AppWorkspace({
    super.key,
    required this.appBuilders,
    this.initialAppId,
    this.apps = workspaceApps,
    this.onLocationChanged,
    this.homePath = '/KSS',
    this.title = 'KSS',
    this.headline = 'A home for every business.',
    this.footer = 'More apps can be added to your workspace.',
    this.banner,
    this.sectionsFirst = false,
    this.sections = const [],
    this.appSections = const {},
    this.initialSectionId,
    this.managementBuilder,
    this.initialManagement = false,
    this.onManagementClosed,
    this.homeBuilder,
    this.navigationBuilder,
    this.premium = false,
    this.maintenance = false,
    this.maintenanceMessage = '',
    this.miniColors = const {},
    this.onReturnHome,
  });

  /// App content uses this workspace navigator; do not nest a MaterialApp.
  final Map<String, WidgetBuilder> appBuilders;
  final String? initialAppId;
  final List<WorkspaceAppDefinition> apps;
  final List<WorkspaceAppDefinition> sections;
  final bool sectionsFirst;
  final Map<String, String> appSections;
  final String? initialSectionId;
  final WidgetBuilder? managementBuilder;
  final bool initialManagement;
  final VoidCallback? onManagementClosed;
  final Widget Function(
    BuildContext,
    ValueChanged<String>,
    ValueChanged<String?>,
    VoidCallback?,
  )?
  homeBuilder;
  final Widget Function(VoidCallback)? navigationBuilder;
  final bool premium, maintenance;
  final Map<String, Color> miniColors;
  final VoidCallback? onReturnHome;
  final String maintenanceMessage;
  final ValueChanged<String>? onLocationChanged;
  final String homePath, title, headline, footer;

  /// Shown above the app tiles (the KSS ads); it gets a way to open an app.
  final Widget Function(ValueChanged<String> openApp)? banner;

  @override
  State<AppWorkspace> createState() => _AppWorkspaceState();
}

class _AppWorkspaceState extends State<AppWorkspace> {
  String? selected;
  String? selectedSection;

  /// The section the open app was launched from; Back returns there.
  String? backSection;
  bool managing = false;
  Widget? managementContent;
  final openedApps = <String, Widget>{};
  final miniNavigators = <String, GlobalKey<NavigatorState>>{};
  late final _WorkspaceRouter router;
  late final PlatformRouteInformationProvider routeProvider;
  late final RouterConfig<Uri> routerConfig;

  String get path => managing
      ? '${widget.homePath}/manage'
      : selected == null
      ? selectedSection == null
            ? widget.homePath
            : Uri.parse(widget.homePath)
                  .replace(queryParameters: {'section': selectedSection!})
                  .toString()
      : widget.apps.firstWhere((app) => app.id == selected).path;

  @override
  void initState() {
    super.initState();
    if (widget.sections.any((s) => s.id == widget.initialSectionId)) {
      selectedSection = widget.initialSectionId;
    }
    if (widget.appBuilders.containsKey(widget.initialAppId)) {
      selected = widget.initialAppId;
      selectedSection = widget.appSections[selected] ?? selectedSection;
      remember(selected!);
    }
    if (widget.initialManagement && widget.managementBuilder != null) {
      managing = true;
      selected = selectedSection = null;
      managementContent = Builder(builder: widget.managementBuilder!);
    }
    router = _WorkspaceRouter(
      location: () => Uri.parse(path),
      body: buildWorkspace,
      navigate: (uri) {
        if (uri.path
                .toLowerCase()
                .replaceFirst(RegExp(r'/+$'), '')
                .endsWith('/manage') &&
            widget.managementBuilder != null) {
          openManagement(updateLocation: false);
          return;
        }
        final section = uri.queryParameters['section'];
        if (section != null) {
          openSection(section, updateLocation: false);
          return;
        }
        var normalized = uri.path.toLowerCase().replaceFirst(
          RegExp(r'/+$'),
          '',
        );
        // Apps the owner added open at /KSS?app=… or /KSS/customer?app=….
        final added = uri.queryParameters['app'];
        if (added != null) {
          normalized = '$normalized?app=${added.toLowerCase()}';
        }
        final app = widget.apps
            .where(
              (app) =>
                  app.path.toLowerCase() == normalized &&
                  widget.appBuilders.containsKey(app.id),
            )
            .firstOrNull;
        if (app == null) {
          openSection(null, updateLocation: false);
        } else {
          select(app.id, updateLocation: false);
        }
      },
      onBack: () {
        if (managing) {
          openSection(null);
          return true;
        }
        if (selected == null && selectedSection == null) return false;
        if (selected != null) {
          if (widget.premium) {
            back();
          } else {
            select(null);
          }
        } else {
          openSection(null);
        }
        return true;
      },
    );
    routeProvider = PlatformRouteInformationProvider(
      initialRouteInformation: RouteInformation(uri: Uri.parse(path)),
    );
    routerConfig = RouterConfig<Uri>(
      routerDelegate: router,
      routeInformationProvider: routeProvider,
      routeInformationParser: const _WorkspaceRouteParser(),
      backButtonDispatcher: RootBackButtonDispatcher(),
    );
  }

  void miniHome() {
    widget.onReturnHome?.call();
    openSection(null);
  }

  /// Back from an open app: its previous page, then the section it was opened
  /// from, then KSS Home.
  void back() {
    final navigator = miniNavigators[selected]?.currentState;
    if (navigator?.canPop() ?? false) {
      navigator!.pop();
      return;
    }
    final to = backSection;
    if (to != null && widget.sections.any((s) => s.id == to)) {
      openSection(to);
    } else {
      miniHome();
    }
  }

  void remember(String id) {
    openedApps.putIfAbsent(id, () => Builder(builder: widget.appBuilders[id]!));
  }

  void select(String? id, {bool updateLocation = true}) {
    if ((!managing && selected == id) ||
        id != null && !widget.appBuilders.containsKey(id)) {
      return;
    }
    final wasManaging = managing;
    setState(() {
      if (id != null && selected == null) {
        backSection = managing ? null : selectedSection;
      }
      managing = false;
      selected = id;
      if (id != null) {
        selectedSection = widget.appSections[id];
        remember(id);
      }
    });
    if (wasManaging) widget.onManagementClosed?.call();
    if (updateLocation) {
      router.refresh();
      widget.onLocationChanged?.call(path);
    }
  }

  void openSection(String? id, {bool updateLocation = true}) {
    if (id != null && !widget.sections.any((s) => s.id == id)) id = null;
    if (!managing && selected == null && selectedSection == id) return;
    final wasManaging = managing;
    setState(() {
      managing = false;
      selected = null;
      selectedSection = id;
    });
    if (wasManaging) widget.onManagementClosed?.call();
    if (updateLocation) {
      router.refresh();
      widget.onLocationChanged?.call(path);
    }
  }

  void openManagement({bool updateLocation = true}) {
    if (managing || widget.managementBuilder == null) return;
    setState(() {
      managing = true;
      selected = selectedSection = null;
      managementContent ??= Builder(builder: widget.managementBuilder!);
    });
    if (updateLocation) {
      router.refresh();
      widget.onLocationChanged?.call(path);
    }
  }

  @override
  void didUpdateWidget(AppWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    openedApps.removeWhere(
      (id, _) =>
          !widget.appBuilders.containsKey(id) ||
          widget.apps.any(
            (app) =>
                app.id == id &&
                app.requiresLogin !=
                    (oldWidget.apps
                            .where((a) => a.id == id)
                            .firstOrNull
                            ?.requiresLogin ??
                        false),
          ),
    );
    // New remote metadata rebuilds the same app element and preserves its State.
    openedApps.updateAll((id, _) => Builder(builder: widget.appBuilders[id]!));
    if (selected != null &&
        widget.appBuilders.containsKey(selected) &&
        !openedApps.containsKey(selected)) {
      remember(selected!);
    }
    if (selected != null && !widget.appBuilders.containsKey(selected)) {
      selected = null;
      selectedSection = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) router.refresh();
      });
    }
    if (selectedSection != null &&
        !widget.sections.any((s) => s.id == selectedSection)) {
      selectedSection = null;
    }
  }

  @override
  void dispose() {
    routeProvider.dispose();
    router.dispose();
    super.dispose();
  }

  Widget buildWorkspace(BuildContext context) =>
      ValueListenableBuilder<AppLanguage>(
        valueListenable: appLanguage,
        builder: (context, _, _) => _buildWorkspace(context),
      );

  Widget _buildWorkspace(BuildContext context) {
    final active = widget.apps.where((app) => app.id == selected).firstOrNull;
    final section = widget.sections
        .where((s) => s.id == selectedSection)
        .firstOrNull;
    final sectionHome = widget.sectionsFirst && section == null;
    final shown = sectionHome
        ? widget.sections
        : section == null
        ? widget.apps
        : widget.apps
              .where((app) => widget.appSections[app.id] == section.id)
              .toList();
    return Scaffold(
      bottomNavigationBar: managing || selected != null
          ? null
          : widget.navigationBuilder?.call(() => openSection(null)),
      body: Column(
        children: [
          if (managing)
            _AppBar(
              app: WorkspaceAppDefinition(
                id: 'kss-management',
                name: 'KSS management',
                description: 'Sections, apps and accounts',
                path: '${widget.homePath}/manage',
                icon: Icons.dashboard_outlined,
                colors: const [Color(0xffdce9ff), Color(0xff8cafff)],
              ),
              onHome: () => openSection(null),
              homeLabel: 'All sections',
            )
          else if (active != null && !widget.premium)
            _AppBar(
              app: active,
              onHome: () => select(null),
              homeLabel: section?.title ?? 'All apps',
            )
          else if (section != null && active == null)
            _AppBar(
              app: section,
              onHome: () => openSection(null),
              homeLabel: 'All sections',
            ),
          Expanded(
            // Keep each opened app's sign-in, page and unsaved form state.
            // Unopened apps do no work.
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (widget.homeBuilder != null)
                  Offstage(
                    offstage:
                        selected != null || managing || selectedSection != null,
                    child: TickerMode(
                      enabled:
                          selected == null &&
                          !managing &&
                          selectedSection == null,
                      child: widget.homeBuilder!(
                        context,
                        (id) => select(id),
                        (id) => openSection(id),
                        widget.managementBuilder == null
                            ? null
                            : () => openManagement(),
                      ),
                    ),
                  ),
                Offstage(
                  offstage:
                      selected != null ||
                      managing ||
                      (widget.homeBuilder != null && selectedSection == null),
                  child: _Launcher(
                    key: ValueKey('workspace-level-${section?.id ?? 'home'}'),
                    apps: shown,
                    available: sectionHome
                        ? shown.map((s) => s.id).toSet()
                        : widget.appBuilders.keys.toSet(),
                    onOpen: sectionHome ? openSection : select,
                    title: section?.title ?? widget.title,
                    headline: section == null
                        ? widget.headline
                        : 'Apps in this section',
                    footer: sectionHome
                        ? 'Sections contain apps. Apps contain items and services.'
                        : widget.footer,
                    banner: section == null
                        ? widget.banner?.call(select)
                        : null,
                    isSections: sectionHome,
                    showHeader: section == null,
                    onManage: sectionHome && widget.managementBuilder != null
                        ? () => openManagement()
                        : null,
                  ),
                ),
                for (final entry in openedApps.entries)
                  Offstage(
                    key: ValueKey('workspace-window-${entry.key}'),
                    offstage: selected != entry.key || managing,
                    child: TickerMode(
                      enabled: selected == entry.key && !managing,
                      child: ExcludeFocus(
                        excluding: selected != entry.key || managing,
                        child: ZosLanguageControls(
                          visible: ![
                            'zos',
                            'kss-taxi',
                            'kss-bus',
                          ].contains(entry.key),
                          child: widget.premium
                              ? KssMiniHost(
                                  id: entry.key,
                                  color: widget.miniColors[entry.key],
                                  title: widget.apps
                                      .firstWhere((a) => a.id == entry.key)
                                      .title,
                                  icon: widget.apps
                                      .firstWhere((a) => a.id == entry.key)
                                      .icon,
                                  navigatorKey: miniNavigators.putIfAbsent(
                                    entry.key,
                                    () => GlobalKey<NavigatorState>(),
                                  ),
                                  onHome: miniHome,
                                  onBack: back,
                                  child: entry.value,
                                )
                              : ZosAppearanceHost(child: entry.value),
                        ),
                      ),
                    ),
                  ),
                if (!managing &&
                    selected != null &&
                    (widget.maintenance || active?.maintenance == true))
                  ColoredBox(
                    color: Theme.of(context).colorScheme.surface,
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          KssEmpty(
                            widget.maintenanceMessage.isNotEmpty
                                ? widget.maintenanceMessage
                                : 'This service is undergoing maintenance. Please try later.',
                            icon: Icons.engineering_outlined,
                          ),
                          FilledButton.icon(
                            onPressed: miniHome,
                            icon: const Icon(Icons.home_outlined),
                            label: Text(tr('Back to KSS Home')),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (managementContent != null)
                  Offstage(
                    offstage: !managing,
                    child: TickerMode(
                      enabled: managing,
                      child: ExcludeFocus(
                        excluding: !managing,
                        child: ZosLanguageControls(
                          visible: false,
                          child: ZosAppearanceHost(child: managementContent!),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<AppLanguage>(
    valueListenable: appLanguage,
    builder: (context, language, _) {
      final active = widget.apps.where((app) => app.id == selected).firstOrNull;
      return ValueListenableBuilder<Brightness>(
        valueListenable: zosAppearance,
        builder: (context, brightness, _) => MaterialApp.router(
          routerConfig: routerConfig,
          builder: (_, child) => ZosMapsEndpoint(base: Api.base, child: child!),
          title: managing
              ? '${tr('KSS management')} · ${widget.title}'
              : active == null
              ? widget.title
              : '${tr(active.title)} · ${widget.title}',
          debugShowCheckedModeBanner: false,
          locale: Locale(language.rtl ? 'ar' : 'en'),
          supportedLocales: const [Locale('en'), Locale('ar')],
          localizationsDelegates: [
            ZosLanguageDelegate(ZosLanguage.fromCode(language.code)),
            ...zosLocalizations(language == AppLanguage.badini),
          ],
          theme: widget.premium ? kssTheme(brightness) : zosTheme(brightness),
        ),
      );
    },
  );
}

/// Let Flutter own browser history as well as native Back navigation. Manual
/// pushState conflicts with the framework's own web history entries.
class _WorkspaceRouteParser extends RouteInformationParser<Uri> {
  const _WorkspaceRouteParser();
  @override
  Future<Uri> parseRouteInformation(RouteInformation info) =>
      SynchronousFuture(info.uri);
  @override
  RouteInformation restoreRouteInformation(Uri configuration) =>
      RouteInformation(uri: configuration);
}

class _WorkspaceRouter extends RouterDelegate<Uri> with ChangeNotifier {
  _WorkspaceRouter({
    required this.location,
    required this.body,
    required this.navigate,
    required this.onBack,
  });
  final Uri Function() location;
  final WidgetBuilder body;
  final ValueChanged<Uri> navigate;
  final bool Function() onBack;
  final navigatorKey = GlobalKey<NavigatorState>();

  @override
  Uri get currentConfiguration => location();

  void refresh() => notifyListeners();

  @override
  Future<void> setNewRoutePath(Uri configuration) {
    if (configuration != currentConfiguration) {
      navigatorKey.currentState?.popUntil((route) => route.isFirst);
    }
    navigate(configuration);
    return SynchronousFuture(null);
  }

  @override
  Future<bool> popRoute() async {
    if (await navigatorKey.currentState?.maybePop() ?? false) return true;
    return onBack();
  }

  @override
  Widget build(BuildContext context) => Navigator(
    key: navigatorKey,
    pages: [
      MaterialPage<void>(
        key: const ValueKey('workspace-page'),
        child: body(context),
      ),
    ],
    onDidRemovePage: (_) {},
  );
}

class _AppBar extends StatelessWidget {
  const _AppBar({
    required this.app,
    required this.onHome,
    this.homeLabel = 'All apps',
  });
  final WorkspaceAppDefinition app;
  final VoidCallback onHome;
  final String homeLabel;

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: Container(
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: context.workspaceHeader,
        border: Border(bottom: BorderSide(color: context.workspaceBorder)),
      ),
      child: Row(
        key: const ValueKey('workspace-active-header'),
        children: [
          if (Directionality.of(context) == TextDirection.rtl)
            const ZosHelpButton(),
          if (MediaQuery.sizeOf(context).width < 400)
            IconButton(
              key: const ValueKey('workspace-home'),
              tooltip: tr(homeLabel),
              onPressed: onHome,
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              icon: const Icon(Icons.apps_rounded),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 160),
              child: TextButton.icon(
                key: const ValueKey('workspace-home'),
                onPressed: onHome,
                style: TextButton.styleFrom(
                  foregroundColor: context.workspaceInk,
                  minimumSize: const Size(96, 48),
                ),
                icon: const Icon(Icons.apps_rounded, size: 20),
                label: AppText(
                  homeLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          if (MediaQuery.sizeOf(context).width >= 400) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: SizedBox(
                height: 22,
                child: VerticalDivider(
                  color: context.workspaceBorder,
                  width: 1,
                ),
              ),
            ),
            Icon(
              app.icon,
              size: 20,
              color: context.workspaceNight
                  ? app.colors.first
                  : context.workspaceInk,
            ),
          ],
          const SizedBox(width: 8),
          Expanded(
            child: AppText(
              app.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          if (MediaQuery.sizeOf(context).width > 650) ...[
            const SizedBox(width: 12),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * .26,
              ),
              child: AppText(
                app.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: context.workspaceMuted, fontSize: 13),
              ),
            ),
          ],
          const ZosAppearanceToggle(compact: true),
          if (app.id != 'zos') const LanguageSelector(compact: true),
          if (Directionality.of(context) == TextDirection.ltr)
            const ZosHelpButton(),
        ],
      ),
    ),
  );
}

class _WorkspaceBackground extends StatelessWidget {
  const _WorkspaceBackground({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: context.workspaceBackground,
      ),
    ),
    child: Stack(
      fit: StackFit.expand,
      children: [
        Center(
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: AppText(
                    'Kurdistan Smart Services',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: context.workspaceInk.withValues(
                        alpha: MediaQuery.sizeOf(context).width < 600
                            ? .045
                            : .07,
                      ),
                      fontSize: 132,
                      fontWeight: FontWeight.w900,
                      height: 1.05,
                      letterSpacing: -4,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        child,
      ],
    ),
  );
}

class _ManageKssButton extends StatelessWidget {
  const _ManageKssButton({required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    key: const ValueKey('workspace-manage'),
    onPressed: onPressed,
    icon: const Icon(Icons.dashboard_outlined),
    label: AppText('Manage KSS'),
  );
}

class _Launcher extends StatelessWidget {
  const _Launcher({
    super.key,
    this.isSections = false,
    this.showHeader = true,
    required this.apps,
    required this.available,
    required this.onOpen,
    required this.title,
    required this.headline,
    required this.footer,
    this.banner,
    this.onManage,
  });
  final List<WorkspaceAppDefinition> apps;
  final Set<String> available;
  final ValueChanged<String> onOpen;
  final String title, headline, footer;
  final Widget? banner;
  final bool isSections, showHeader;
  final VoidCallback? onManage;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.sizeOf(context).width < 600) {
      return _phone(context);
    }
    return _WorkspaceBackground(
      child: SafeArea(
        child: SingleChildScrollView(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1120),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: MediaQuery.sizeOf(context).width < 600 ? 24 : 48,
                  vertical: 32,
                ),
                child: LayoutBuilder(
                  builder: (context, box) {
                    final compact = box.maxWidth < 600;
                    final columns = box.maxWidth >= 740
                        ? 3
                        : box.maxWidth >= 300
                        ? 2
                        : 1;
                    const gap = 20.0;
                    final width =
                        (box.maxWidth - gap * (columns - 1)) / columns;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (showHeader)
                          Row(
                            key: const ValueKey('workspace-launcher-header'),
                            children: [
                              if (Directionality.of(context) ==
                                  TextDirection.rtl)
                                const ZosHelpButton(),
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: context.workspaceInk.withValues(
                                    alpha: .08,
                                  ),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Icon(
                                  Icons.apps_rounded,
                                  size: 24,
                                  color: context.workspaceMuted,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    AppText(
                                      title,
                                      style: const TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    AppText(
                                      'Kurdistan Smart Services',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: context.workspaceMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const _WorkspacePreferences(),
                              if (Directionality.of(context) ==
                                  TextDirection.ltr)
                                const ZosHelpButton(),
                            ],
                          ),
                        if (onManage != null) ...[
                          const SizedBox(height: 20),
                          _ManageKssButton(onPressed: onManage!),
                        ],
                        SizedBox(height: showHeader ? (compact ? 48 : 80) : 16),
                        AppText(
                          isSections ? 'YOUR SECTIONS' : 'YOUR APPS',
                          style: TextStyle(
                            fontSize: 11,
                            letterSpacing: 3,
                            fontWeight: FontWeight.w700,
                            color: context.workspaceMuted,
                          ),
                        ),
                        const SizedBox(height: 16),
                        AppText(
                          headline,
                          style: TextStyle(
                            fontSize: compact ? 31 : 46,
                            height: 1.15,
                            letterSpacing: -1.2,
                            fontWeight: FontWeight.w700,
                            color: context.workspaceInk,
                          ),
                        ),
                        const SizedBox(height: 16),
                        AppText(
                          isSections
                              ? 'Choose a section to explore its apps.'
                              : 'Choose an app to get started.',
                          style: TextStyle(
                            fontSize: 16,
                            height: 1.5,
                            color: context.workspaceMuted,
                          ),
                        ),
                        SizedBox(height: compact ? 32 : 48),
                        ?banner,
                        if (apps.isEmpty)
                          AppText(
                            isSections
                                ? 'No sections yet.'
                                : 'No apps in this section yet.',
                          ),
                        Wrap(
                          spacing: gap,
                          runSpacing: gap,
                          children: [
                            for (final app in apps)
                              SizedBox(
                                width: width,
                                child: _AppTile(
                                  isSection: isSections,
                                  app: app,
                                  compact: compact,
                                  onOpen: available.contains(app.id)
                                      ? () => onOpen(app.id)
                                      : null,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 32),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.add_circle_outline_rounded,
                              size: 18,
                              color: context.workspaceMuted,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: AppText(
                                footer,
                                style: TextStyle(
                                  fontSize: 13,
                                  height: 1.5,
                                  color: context.workspaceMuted,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 32),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _phone(BuildContext context) {
    final featured = apps.firstOrNull;
    final remaining = apps.where((app) => app != featured);
    final scale = MediaQuery.textScalerOf(context);
    return _WorkspaceBackground(
      child: SafeArea(
        child: Column(
          children: [
            if (showHeader)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                child: Row(
                  key: const ValueKey('workspace-launcher-header'),
                  children: [
                    if (Directionality.of(context) == TextDirection.rtl)
                      const ZosHelpButton(),
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: const Color(0xffffd66b),
                        borderRadius: BorderRadius.circular(15),
                      ),
                      alignment: Alignment.center,
                      child: const Text(
                        'K',
                        style: TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w900,
                          color: Color(0xff182239),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          AppText(
                            'Kurdistan Smart Services',
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: context.workspaceMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const _WorkspacePreferences(),
                    if (Directionality.of(context) == TextDirection.ltr)
                      const ZosHelpButton(),
                  ],
                ),
              ),
            Expanded(
              child: SingleChildScrollView(
                key: const ValueKey('workspace-phone-scroll'),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
                child: LayoutBuilder(
                  builder: (context, box) {
                    const gap = 12.0;
                    final columns = box.maxWidth >= scale.scale(132) * 2 + gap
                        ? 2
                        : 1;
                    final width =
                        (box.maxWidth - gap * (columns - 1)) / columns;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (onManage != null) ...[
                          _ManageKssButton(onPressed: onManage!),
                          const SizedBox(height: 20),
                        ],
                        AppText(
                          headline,
                          style: const TextStyle(
                            fontSize: 27,
                            height: 1.15,
                            letterSpacing: -.7,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        AppText(
                          isSections
                              ? 'Choose a section to explore its apps.'
                              : 'Choose an app to get started.',
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.4,
                            color: context.workspaceMuted,
                          ),
                        ),
                        const SizedBox(height: 20),
                        ?banner,
                        if (apps.isEmpty)
                          AppText(
                            isSections
                                ? 'No sections yet.'
                                : 'No apps in this section yet.',
                          ),
                        if (featured != null) ...[
                          _AppTile(
                            isSection: isSections,
                            app: featured,
                            compact: true,
                            featured: true,
                            onOpen: available.contains(featured.id)
                                ? () => onOpen(featured.id)
                                : null,
                          ),
                          const SizedBox(height: 22),
                        ],
                        AppText(
                          isSections ? 'YOUR SECTIONS' : 'YOUR APPS',
                          style: TextStyle(
                            fontSize: 10,
                            letterSpacing: 2,
                            color: context.workspaceMuted,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: gap,
                          runSpacing: gap,
                          children: [
                            for (final app in remaining)
                              SizedBox(
                                width: width,
                                child: _AppTile(
                                  isSection: isSections,
                                  app: app,
                                  compact: true,
                                  onOpen: available.contains(app.id)
                                      ? () => onOpen(app.id)
                                      : null,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        AppText(
                          footer,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.5,
                            color: context.workspaceMuted,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AppTile extends StatefulWidget {
  const _AppTile({
    required this.app,
    required this.compact,
    this.onOpen,
    this.featured = false,
    this.isSection = false,
  });
  final WorkspaceAppDefinition app;
  final bool compact;
  final VoidCallback? onOpen;
  final bool featured, isSection;

  @override
  State<_AppTile> createState() => _AppTileState();
}

class _AppTileState extends State<_AppTile> {
  bool hover = false;

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final available = widget.onOpen != null;
    return Semantics(
      label:
          '${tr(app.title)}, ${tr(available ? (widget.isSection ? 'Open section' : 'Open app') : 'Coming soon')}',
      button: available,
      onTap: widget.onOpen,
      enabled: available,
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey(
            'workspace-${widget.isSection ? 'section' : 'app'}-${app.id}',
          ),
          onTap: widget.onOpen,
          onHover: (value) => setState(() => hover = value),
          onFocusChange: (value) => setState(() => hover = value),
          borderRadius: BorderRadius.circular(24),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: EdgeInsets.all(
              widget.compact ? (widget.featured ? 18 : 14) : 28,
            ),
            decoration: BoxDecoration(
              color: hover && available
                  ? Color.alphaBlend(
                      context.workspaceInk.withValues(alpha: .04),
                      context.workspaceSurface,
                    )
                  : context.workspaceSurface,
              gradient: widget.featured && available
                  ? LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: context.workspaceFeatured,
                    )
                  : null,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: widget.featured && available
                    ? context.workspaceAccent.withValues(alpha: .5)
                    : context.workspaceBorder,
              ),
            ),
            child: widget.compact
                ? _phoneContent(context, available)
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: widget.compact ? 68 : 88,
                        height: widget.compact ? 68 : 88,
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          color: app.logoAsset == null ? null : Colors.white,
                          gradient: app.logoAsset == null
                              ? LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: app.colors,
                                )
                              : null,
                          borderRadius: BorderRadius.circular(
                            widget.compact ? 20 : 26,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: app.colors.last.withValues(alpha: .15),
                              blurRadius: 28,
                              offset: const Offset(0, 10),
                            ),
                          ],
                        ),
                        child: app.iconImage?.isNotEmpty == true
                            ? KssLogoImage(
                                app.iconImage!,
                                size: widget.compact ? 68 : 88,
                                fallback: app.icon,
                              )
                            : app.illustration != null
                            ? KssIllustration(
                                app.illustration!,
                                size: widget.compact ? 70 : 86,
                              )
                            : app.logoAsset != null
                            ? Image.asset(app.logoAsset!, fit: BoxFit.contain)
                            : Icon(
                                app.icon,
                                size: widget.compact ? 34 : 43,
                                color: const Color(0xff242138),
                              ),
                      ),
                      const SizedBox(height: 24),
                      AppText(
                        app.title,
                        style: TextStyle(
                          fontSize: widget.compact ? 19 : 23,
                          fontWeight: FontWeight.w700,
                          color: context.workspaceInk,
                        ),
                      ),
                      const SizedBox(height: 8),
                      AppText(
                        app.subtitle,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.5,
                          color: context.workspaceMuted,
                        ),
                      ),
                      const SizedBox(height: 24),
                      Row(
                        children: [
                          Expanded(
                            child: AppText(
                              available
                                  ? (widget.isSection
                                        ? 'Open section'
                                        : 'Open app')
                                  : 'Coming soon',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: available
                                    ? context.workspaceAccent
                                    : context.workspaceMuted,
                              ),
                            ),
                          ),
                          if (available)
                            Icon(
                              Icons.arrow_forward_rounded,
                              size: 18,
                              color: context.workspaceAccent,
                            ),
                        ],
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  Widget _phoneIcon(double size) => Container(
    width: size,
    height: size,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: widget.app.logoAsset == null ? null : Colors.white,
      gradient: widget.app.logoAsset == null
          ? LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: widget.app.colors,
            )
          : null,
      borderRadius: BorderRadius.circular(size * .29),
    ),
    child: widget.app.iconImage?.isNotEmpty == true
        ? KssLogoImage(
            widget.app.iconImage!,
            size: size,
            fallback: widget.app.icon,
          )
        : widget.app.illustration != null
        ? KssIllustration(widget.app.illustration!, size: size)
        : widget.app.logoAsset != null
        ? Image.asset(widget.app.logoAsset!, fit: BoxFit.contain)
        : Icon(
            widget.app.icon,
            size: size * .5,
            color: const Color(0xff242138),
          ),
  );

  Widget _phoneContent(BuildContext context, bool available) {
    final status = AppText(
      available
          ? (widget.isSection ? 'Open section' : 'Open app')
          : 'Coming soon',
      style: TextStyle(
        fontSize: 12,
        height: 1.2,
        fontWeight: FontWeight.w600,
        color: available ? context.workspaceAccent : context.workspaceMuted,
      ),
    );
    if (widget.featured) {
      return Row(
        children: [
          _phoneIcon(56),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppText(
                  widget.app.title,
                  style: const TextStyle(
                    fontSize: 21,
                    height: 1.2,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 5),
                AppText(
                  widget.app.subtitle,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: context.workspaceMuted,
                  ),
                ),
                const SizedBox(height: 10),
                status,
              ],
            ),
          ),
          if (available) ...[
            const SizedBox(width: 8),
            Icon(
              Icons.arrow_forward_rounded,
              size: 22,
              color: context.workspaceAccent,
            ),
          ],
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _phoneIcon(42),
        const SizedBox(height: 10),
        SizedBox(
          height: MediaQuery.textScalerOf(context).scale(38),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: AppText(
              widget.app.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 16,
                height: 1.15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        status,
      ],
    );
  }
}

/// Keep the theme control beside Language on the app selection screen.
class _WorkspacePreferences extends StatelessWidget {
  const _WorkspacePreferences();
  @override
  Widget build(BuildContext context) => Row(
    key: const ValueKey('workspace-preferences'),
    mainAxisSize: MainAxisSize.min,
    children: [
      ZosAppearanceToggle(compact: MediaQuery.sizeOf(context).width < 600),
      LanguageSelector(
        compact:
            MediaQuery.sizeOf(context).width < 360 ||
            MediaQuery.textScalerOf(context).scale(13) > 18,
      ),
    ],
  );
}
