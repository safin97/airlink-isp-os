import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import 'accounts_page.dart';
import 'admin_overview.dart';
import 'appearance.dart';
import 'client.dart';
import 'vehicle_models_page.dart';
import 'bus_lines_page.dart';
import 'bus_live_map_page.dart';
import 'drivers_page.dart';
import 'frame.dart';
import 'live_feed.dart';
import 'models.dart';
import 'office.dart' show zosNewPasswordFields;
import 'live_map_page.dart';
import 'orders_page.dart';
import 'prices_page.dart';
import 'strings.dart';
import 'theme.dart';

/// The ZOS section, full screen, after an office sign-in.
class ZosApp extends StatefulWidget {
  const ZosApp({
    super.key,
    required this.feed,
    this.call,
    this.client,
    this.account,
    this.language = ZosLanguage.english,
    this.onLanguageChanged,
    this.onSignOut,
    this.onAccountChanged,
    this.tileProvider,
    this.advertisementsBuilder,
    this.appsBuilder,
    this.admin = false,
    this.managementOnly = false,
  });

  final ZosLiveFeed feed;

  /// The owner's admin panel: an Overview page first, then every page.
  final bool admin;

  /// Global KSS pages have their own workspace, with no Transport tools.
  final bool managementOnly;
  final WidgetBuilder? advertisementsBuilder;

  /// KSS office → Apps: the owner's home app list and items (owner only).
  final WidgetBuilder? appsBuilder;

  /// Reads and changes orders, drivers and prices on the ZOS server.
  final ZosCall? call;
  final ZosClient? client;

  /// Who is signed in. Pages and buttons follow its permissions.
  /// Without one, everything is shown (tests).
  final ZosStaffAccount? account;
  final ZosLanguage language;

  /// Tells the host when another language is picked in ZOS.
  final ValueChanged<ZosLanguage>? onLanguageChanged;
  final VoidCallback? onSignOut;

  /// The server's newest account details, for example after a password change.
  final ValueChanged<Object?>? onAccountChanged;

  /// Map tiles; tests pass one that needs no network.
  final TileProvider? tileProvider;

  @override
  State<ZosApp> createState() => _ZosAppState();
}

enum ZosPage {
  overview,
  liveMap,
  busLiveMap,
  orders,
  drivers,
  prices,
  buses,
  vehicles,
  accounts,
  advertisements,
  apps,
}

class _ZosAppState extends State<ZosApp> {
  late ZosLanguage language = widget.language;
  // An account with no pages yet shows a message instead.
  late ZosPage page =
      pages.firstOrNull ??
      (widget.managementOnly ? ZosPage.apps : ZosPage.liveMap);

  ZosStaffAccount? get account => widget.account;
  bool can(String permission) => account?.can(permission) ?? true;
  bool get owner => account?.owner ?? false;

  List<ZosPage> get pages => widget.managementOnly
      ? [
          if ((owner || account?.kssApps == true) && widget.appsBuilder != null)
            ZosPage.apps,
          if (owner) ZosPage.accounts,
          if (owner && widget.advertisementsBuilder != null)
            ZosPage.advertisements,
        ]
      : [
          if (widget.admin && owner && widget.call != null) ZosPage.overview,
          if (can('map')) ZosPage.liveMap,
          if (can('orders')) ZosPage.orders,
          if (can('drivers')) ZosPage.drivers,
          if (can('prices')) ZosPage.prices,
          if (can('buses')) ZosPage.buses,
          if (can('buses')) ZosPage.busLiveMap,
          if (can('vehicle_models')) ZosPage.vehicles,
          if (owner) ZosPage.accounts,
          if (owner && widget.advertisementsBuilder != null)
            ZosPage.advertisements,
          // The server enables Apps for managers, including creating their first app.
          if ((owner || account?.kssApps == true) && widget.appsBuilder != null)
            ZosPage.apps,
        ];

  @override
  void didUpdateWidget(ZosApp old) {
    super.didUpdateWidget(old);
    if (old.language != widget.language) language = widget.language;
    final open = pages;
    if (!open.contains(page) && open.isNotEmpty) page = open.first;
  }

  void pickLanguage(ZosLanguage value) {
    setState(() => language = value);
    widget.onLanguageChanged?.call(value);
  }

  Future<void> changePassword() async {
    final call = widget.call;
    if (call == null) return;
    final data = await showDialog<Object?>(
      context: context,
      builder: (_) => _PasswordDialog(call: call),
    );
    if (data != null && mounted) {
      widget.onAccountChanged?.call(data);
      tell(context, context.zos('passwordSaved'));
    }
  }

  @override
  Widget build(BuildContext context) => ZosFrame(
    language: language,
    child: Builder(
      builder: (context) => Scaffold(
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, size) {
              final call = widget.call;
              final Widget body = pages.isEmpty
                  ? _Message(context.zos('noPages'))
                  : switch (page) {
                      ZosPage.liveMap => LiveMapPage(
                        feed: widget.feed,
                        tileProvider: widget.tileProvider,
                        showList: size.maxWidth >= 1000,
                      ),
                      ZosPage.orders when call != null => OrdersPage(
                        call: call,
                        canSend: can('send'),
                      ),
                      ZosPage.busLiveMap when call != null => BusLiveMapPage(
                        call: call,
                        tileProvider: widget.tileProvider,
                      ),
                      ZosPage.drivers when call != null => DriversPage(
                        call: call,
                        canManage: can('add_drivers'),
                        canAccess: can('driver_access'),
                      ),
                      ZosPage.prices when call != null => PricesPage(
                        call: call,
                        canEdit: can('edit_prices'),
                      ),
                      ZosPage.buses when call != null => BusLinesPage(
                        call: call,
                        canEdit: can('edit_buses'),
                        tileProvider: widget.tileProvider,
                      ),
                      ZosPage.vehicles when widget.client != null =>
                        VehicleModelsPage(
                          client: widget.client!,
                          canEdit:
                              can('edit_vehicle_models') &&
                              (owner || account?.role == 'manager'),
                        ),
                      ZosPage.overview when call != null => AdminOverview(
                        call: call,
                        pages: pages,
                        onOpen: (value) => setState(() => page = value),
                      ),
                      ZosPage.advertisements
                          when widget.advertisementsBuilder != null =>
                        widget.advertisementsBuilder!(context),
                      ZosPage.apps when widget.appsBuilder != null =>
                        widget.appsBuilder!(context),
                      ZosPage.accounts when call != null => AccountsPage(
                        call: call,
                        me: account,
                      ),
                      _ => _Message(context.zos('offline')),
                    };
              if (size.maxWidth < 700) {
                return Column(
                  children: [
                    _PhoneNavigation(
                      pages: pages,
                      page: page,
                      language: language,
                      account: account,
                      onPage: (value) => setState(() => page = value),
                      onLanguage: pickLanguage,
                      onPassword: widget.call == null ? null : changePassword,
                      onSignOut: widget.onSignOut,
                    ),
                    Expanded(
                      child: KeyedSubtree(
                        key: ValueKey(page.name),
                        child: body,
                      ),
                    ),
                  ],
                );
              }
              return Row(
                children: [
                  _Rail(
                    pages: pages,
                    page: page,
                    language: language,
                    account: account,
                    onPage: (value) => setState(() => page = value),
                    onLanguage: pickLanguage,
                    onPassword: widget.call == null ? null : changePassword,
                    onSignOut: widget.onSignOut,
                  ),
                  Expanded(
                    child: KeyedSubtree(key: ValueKey(page.name), child: body),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );
}

void tell(BuildContext context, String text) => ScaffoldMessenger.maybeOf(
  context,
)?.showSnackBar(SnackBar(content: ZosText(text)));

class _Message extends StatelessWidget {
  const _Message(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(text, style: const TextStyle(fontSize: 18)),
    ),
  );
}

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({required this.call});
  final ZosCall call;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final form = GlobalKey<FormState>();
  final current = TextEditingController();
  final password = TextEditingController();
  final again = TextEditingController();
  bool sending = false;
  String? problem;

  Future<void> save() async {
    if (sending || !(form.currentState?.validate() ?? false)) return;
    setState(() {
      sending = true;
      problem = null;
    });
    try {
      final data = await widget.call(
        '/zos/password',
        method: 'POST',
        body: {'current': current.text, 'password': password.text},
      );
      if (mounted) Navigator.pop(context, data);
      return;
    } catch (e) {
      if (mounted) setState(() => problem = zosReason(context, e));
    }
    if (mounted) setState(() => sending = false);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.zos('changePassword')),
    content: SizedBox(
      width: 380,
      child: Form(
        key: form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (problem != null) ZosNotice(problem!, error: true),
              ...zosNewPasswordFields(
                context,
                current: current,
                password: password,
                again: again,
                enabled: !sending,
              ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.zos('close')),
      ),
      FilledButton(
        key: const ValueKey('zos-password-save'),
        onPressed: sending ? null : save,
        style: FilledButton.styleFrom(
          backgroundColor: ZosColors.yellow,
          foregroundColor: ZosColors.black,
        ),
        child: Text(context.zos('savePassword')),
      ),
    ],
  );
}

class _PhoneNavigation extends StatelessWidget {
  const _PhoneNavigation({
    required this.pages,
    required this.page,
    required this.language,
    required this.account,
    required this.onPage,
    required this.onLanguage,
    required this.onPassword,
    required this.onSignOut,
  });

  final List<ZosPage> pages;
  final ZosPage page;
  final ZosLanguage language;
  final ZosStaffAccount? account;
  final ValueChanged<ZosPage> onPage;
  final ValueChanged<ZosLanguage> onLanguage;
  final VoidCallback? onPassword, onSignOut;

  @override
  Widget build(BuildContext context) => Material(
    color: context.zosSurface,
    elevation: 1,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: PopupMenuButton<ZosPage>(
              key: const ValueKey('zos-mobile-menu'),
              tooltip: context.zos(_Rail._items[page]!.$2),
              initialValue: page,
              onSelected: onPage,
              itemBuilder: (_) => [
                for (final value in pages)
                  PopupMenuItem(
                    key: ValueKey('zos-page-${value.name}'),
                    value: value,
                    child: Row(
                      children: [
                        Icon(_Rail._items[value]!.$1),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(context.zos(_Rail._items[value]!.$2)),
                        ),
                      ],
                    ),
                  ),
              ],
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(
                  children: [
                    const Icon(Icons.menu_rounded),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        context.zos(_Rail._items[page]!.$2),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const Icon(Icons.expand_more, size: 20),
                  ],
                ),
              ),
            ),
          ),
          const ZosAppearanceToggle(compact: true),
          if (ZosLanguageControls.isVisible(context))
            PopupMenuButton<ZosLanguage>(
              key: const ValueKey('zos-mobile-language'),
              tooltip: context.zos('language'),
              icon: const Icon(Icons.language),
              onSelected: onLanguage,
              itemBuilder: (_) => [
                for (final item in ZosLanguage.values)
                  CheckedPopupMenuItem(
                    value: item,
                    checked: item == language,
                    child: Text(item.label),
                  ),
              ],
            ),
          if (account != null)
            _AccountButton(
              account: account!,
              onPassword: onPassword,
              onSignOut: onSignOut,
              compact: true,
            ),
        ],
      ),
    ),
  );
}

class _Rail extends StatelessWidget {
  const _Rail({
    required this.pages,
    required this.page,
    required this.language,
    required this.account,
    required this.onPage,
    required this.onLanguage,
    required this.onPassword,
    required this.onSignOut,
  });

  final List<ZosPage> pages;
  final ZosPage page;
  final ZosLanguage language;
  final ZosStaffAccount? account;
  final ValueChanged<ZosPage> onPage;
  final ValueChanged<ZosLanguage> onLanguage;
  final VoidCallback? onPassword;
  final VoidCallback? onSignOut;

  static const _items = {
    ZosPage.overview: (Icons.dashboard_outlined, 'overview'),
    ZosPage.liveMap: (Icons.map_outlined, 'liveMap'),
    ZosPage.busLiveMap: (Icons.directions_bus, 'busLiveMap'),
    ZosPage.orders: (Icons.receipt_long_outlined, 'orders'),
    ZosPage.drivers: (Icons.person_add_alt, 'drivers'),
    ZosPage.prices: (Icons.sell_outlined, 'prices'),
    ZosPage.buses: (Icons.directions_bus_outlined, 'busLines'),
    ZosPage.vehicles: (Icons.view_in_ar_outlined, 'vehicleModels'),
    ZosPage.accounts: (Icons.admin_panel_settings_outlined, 'accounts'),
    ZosPage.advertisements: (Icons.campaign_outlined, 'advertisements'),
    ZosPage.apps: (Icons.apps_rounded, 'apps'),
  };

  @override
  Widget build(BuildContext context) => Container(
    width: 96,
    color: context.zosGround,
    child: LayoutBuilder(
      builder: (context, size) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: size.maxHeight),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  children: [
                    const ZosLogo(),
                    const SizedBox(height: 12),
                    for (final value in pages)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: _RailButton(
                          key: ValueKey('zos-page-${value.name}'),
                          icon: _items[value]!.$1,
                          label: context.zos(_items[value]!.$2),
                          selected: page == value,
                          onTap: () => onPage(value),
                        ),
                      ),
                  ],
                ),
                Column(
                  children: [
                    if (account != null)
                      _AccountButton(
                        account: account!,
                        onPassword: onPassword,
                        onSignOut: onSignOut,
                      ),
                    const SizedBox(height: 8),
                    const ZosAppearanceToggle(compact: true),
                    if (ZosLanguageControls.isVisible(context))
                      Semantics(
                        label: context.zos('language'),
                        container: true,
                        child: Column(
                          children: [
                            for (final item in ZosLanguage.values)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: _LanguageButton(
                                  language: item,
                                  selected: item == language,
                                  onTap: () => onLanguage(item),
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Who is signed in, with Change password and Sign out.
class _AccountButton extends StatelessWidget {
  const _AccountButton({
    required this.account,
    required this.onPassword,
    required this.onSignOut,
    this.compact = false,
  });

  final ZosStaffAccount account;
  final VoidCallback? onPassword;
  final VoidCallback? onSignOut;
  final bool compact;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    key: const ValueKey('zos-account'),
    tooltip: context.zos('myAccount'),
    onSelected: (value) =>
        value == 'password' ? onPassword?.call() : onSignOut?.call(),
    itemBuilder: (_) => [
      PopupMenuItem(
        enabled: false,
        child: Text(
          '${account.name} · ${context.zos('role_${account.role}')}',
          style: TextStyle(color: context.zosInk, fontWeight: FontWeight.w700),
        ),
      ),
      if (onPassword != null)
        PopupMenuItem(
          key: const ValueKey('zos-change-password'),
          value: 'password',
          child: Text(context.zos('changePassword')),
        ),
      if (onSignOut != null)
        PopupMenuItem(
          key: const ValueKey('zos-sign-out'),
          value: 'out',
          child: Text(context.zos('signOut')),
        ),
    ],
    child: compact
        ? const SizedBox(
            width: 48,
            height: 48,
            child: Icon(Icons.account_circle_outlined),
          )
        : SizedBox(
            width: 80,
            child: Column(
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: context.zosSurface,
                  child: Text(
                    account.name.isEmpty ? '?' : account.name.characters.first,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.w800,
                      fontSize: 18,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  account.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: context.zosMuted, fontSize: 12),
                ),
              ],
            ),
          ),
  );
}

class _RailButton extends StatelessWidget {
  const _RailButton({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    button: true,
    child: Material(
      color: selected ? context.zosSelected : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: SizedBox(
          width: 80,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
            child: Column(
              children: [
                Icon(
                  icon,
                  color: selected
                      ? Theme.of(context).colorScheme.primary
                      : context.zosMuted,
                ),
                const SizedBox(height: 6),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: selected ? context.zosInk : context.zosMuted,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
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

class _LanguageButton extends StatelessWidget {
  const _LanguageButton({
    required this.language,
    required this.selected,
    required this.onTap,
  });

  final ZosLanguage language;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    button: true,
    child: Material(
      color: selected ? ZosColors.yellow : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        key: ValueKey('zos-language-${language.code}'),
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: SizedBox(
          width: 80,
          height: 44,
          child: Center(
            child: Text(
              language.label,
              style: TextStyle(
                color: selected ? ZosColors.black : context.zosInk,
                fontWeight: FontWeight.w600,
                fontSize: 14,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
