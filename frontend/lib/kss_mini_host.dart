import 'package:flutter/material.dart';
import 'package:zos/zos.dart' show taxiuTheme;
import 'app_language.dart';
import 'zos_help_center.dart';

/// One Navigator per open application. The launcher keeps this subtree mounted,
/// so a checkout, map draft or nested route survives switching applications.
class KssMiniHost extends StatelessWidget {
  const KssMiniHost({
    super.key,
    required this.id,
    required this.title,
    required this.icon,
    required this.navigatorKey,
    required this.onHome,
    required this.child,
    this.color,
    this.onBack,
  });
  final String id, title;
  final IconData icon;
  final GlobalKey<NavigatorState> navigatorKey;
  final VoidCallback onHome;

  /// The previous page, the section the app was opened from, or KSS Home.
  final VoidCallback? onBack;
  final Widget child;
  final Color? color;

  static Color accent(String id) => switch (id) {
    'taxi' || 'zos' || 'kss-taxi' => const Color(0xffa97900),
    'bus' || 'kss-bus' => const Color(0xff2855df),
    'market' => const Color(0xff14784b),
    'restaurant' || 'food' => const Color(0xffcd4d0b),
    'delivery' => const Color(0xffd65a10),
    'pharmacy' => const Color(0xffbe3344),
    'airlink-company' || 'internet' => const Color(0xff0078af),
    'hotels' => const Color(0xff6841ba),
    'flights' || 'airport' => const Color(0xff087ca8),
    'jobs' => const Color(0xff784cb7),
    'wallet' || 'kss-wallet' => const Color(0xff087f6a),
    _ => const Color(0xff315bba),
  };

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    final taxiu = id == 'kss-taxi';
    final colors = ColorScheme.fromSeed(
      seedColor: color ?? accent(id),
      brightness: base.brightness,
    );
    return Theme(
      data: taxiu
          ? taxiuTheme(base.brightness)
          : base.copyWith(
              colorScheme: colors,
              scaffoldBackgroundColor: colors.surface,
              appBarTheme: AppBarTheme(
                backgroundColor: colors.surface,
                foregroundColor: colors.onSurface,
                elevation: 0,
              ),
              navigationBarTheme: NavigationBarThemeData(
                backgroundColor: colors.surfaceContainer,
                indicatorColor: colors.secondaryContainer,
              ),
            ),
      child: Scaffold(
        key: ValueKey('mini-app-$id'),
        appBar: AppBar(
          automaticallyImplyLeading: false,
          actions: const [ZosHelpButton()],
          titleSpacing: 8,
          title: Row(
            children: [
              if (onBack != null)
                IconButton(
                  key: ValueKey('mini-back-$id'),
                  onPressed: onBack,
                  icon: const BackButtonIcon(),
                  tooltip: tr('Back'),
                ),
              Tooltip(
                message: tr('Back to KSS Home'),
                child: IconButton(
                  key: ValueKey('mini-home-$id'),
                  onPressed: onHome,
                  icon: const Icon(Icons.home_rounded),
                  tooltip: tr('Back to KSS Home'),
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                icon,
                color: taxiu ? base.colorScheme.onSurface : colors.primary,
                size: 22,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  taxiu ? 'Taxiu' : tr(title),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'KSS',
                style: TextStyle(
                  color: taxiu ? base.colorScheme.onSurface : colors.primary,
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(width: 12),
            ],
          ),
        ),
        body: Navigator(
          key: navigatorKey,
          pages: [
            MaterialPage<void>(key: ValueKey('mini-root-$id'), child: child),
          ],
          onDidRemovePage: (_) {},
        ),
      ),
    );
  }
}

/// App-specific destinations retain their own forms and scroll positions.
class KssMiniTabs extends StatefulWidget {
  const KssMiniTabs({super.key, required this.pages});
  final List<({String label, IconData icon, WidgetBuilder builder})> pages;
  @override
  State<KssMiniTabs> createState() => _KssMiniTabsState();
}

class _KssMiniTabsState extends State<KssMiniTabs> {
  int selected = 0;
  final opened = <int>{0};
  @override
  Widget build(BuildContext context) => Scaffold(
    body: IndexedStack(
      index: selected,
      children: [
        for (var i = 0; i < widget.pages.length; i++)
          TickerMode(
            enabled: selected == i,
            child: opened.contains(i)
                ? Builder(builder: widget.pages[i].builder)
                : const SizedBox.shrink(),
          ),
      ],
    ),
    bottomNavigationBar: NavigationBar(
      key: const ValueKey('mini-app-navigation'),
      selectedIndex: selected,
      onDestinationSelected: (i) => setState(() {
        selected = i;
        opened.add(i);
      }),
      destinations: [
        for (final page in widget.pages)
          NavigationDestination(icon: Icon(page.icon), label: tr(page.label)),
      ],
    ),
  );
}
