import 'kss_manager_panel.dart';
import 'kss_image_upload.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:zos/zos.dart';
import 'api.dart';
import 'app_language.dart';
import 'app_workspace.dart';
import 'airlink_advertisements.dart' show offerLanguages;
import 'airlink_offer.dart';
import 'kss_ads.dart' show kssAdPicture;
import 'kss_flights.dart';
import 'kss_orders.dart';
import 'kss_home.dart';
import 'kss_design.dart';
import 'kss_session.dart';
import 'kss_wallet.dart';
import 'kss_wallet_withdrawals.dart';
import 'kss_owner.dart';
import 'kss_embedded.dart';
import 'kss_mini_apps.dart';
import 'kss_service_admin.dart';
import 'kss_service_pages.dart';

/// Sections → apps → items, managed in KSS office → Sections & Apps.
/// AirLink Company and Transport are built in; the owner can rename, hide and
/// move them. Other apps show "Coming soon", open a link, or list items.

const kssBuiltInApps = {'airlink-company', 'zos'};

const kssIcons = <String, IconData>{
  'store': Icons.storefront_rounded,
  'restaurant': Icons.restaurant_rounded,
  'cafe': Icons.local_cafe_rounded,
  'pharmacy': Icons.local_pharmacy_rounded,
  'market': Icons.shopping_basket_rounded,
  'cut': Icons.content_cut_rounded,
  'factory': Icons.factory_rounded,
  'work': Icons.work_rounded,
  'delivery': Icons.local_shipping_rounded,
  'solar': Icons.solar_power_rounded,
  'apartment': Icons.apartment_rounded,
  'home': Icons.cottage_rounded,
  'hotel': Icons.hotel_rounded,
  'flight': Icons.flight_takeoff_rounded,
  'car': Icons.directions_car_rounded,
  'school': Icons.school_rounded,
  'hospital': Icons.local_hospital_rounded,
  'gym': Icons.fitness_center_rounded,
  'phone': Icons.smartphone_rounded,
  'shopping': Icons.shopping_bag_rounded,
  'build': Icons.build_rounded,
  'pets': Icons.pets_rounded,
  'event': Icons.event_rounded,
  'star': Icons.star_rounded,
};

const kssColors = <String, List<Color>>{
  'blue': [Color(0xffbac9ff), Color(0xff657fff)],
  'yellow': [Color(0xffffdf7b), Color(0xffffb92e)],
  'orange': [Color(0xffffb897), Color(0xffed795e)],
  'purple': [Color(0xffc7baff), Color(0xff9985ee)],
  'sky': [Color(0xffb3d5ff), Color(0xff73a4ed)],
  'green': [Color(0xffb7e9c2), Color(0xff75c892)],
  'pink': [Color(0xffffb9d1), Color(0xffdf83a5)],
  'gold': [Color(0xffffedaa), Color(0xffe6c261)],
  'teal': [Color(0xffa4efdc), Color(0xff4bbda5)],
  'lime': [Color(0xffd0edaa), Color(0xff8dbf5e)],
  'cyan': [Color(0xffb5e5f4), Color(0xff6baecb)],
  'peach': [Color(0xffffd6b0), Color(0xffdc9a66)],
  'lavender': [Color(0xffd9c6f4), Color(0xffa48acc)],
  'red': [Color(0xffffb3b3), Color(0xffe06666)],
  'grey': [Color(0xffd9dee7), Color(0xff9aa3b2)],
};

Map<String, dynamic> _map(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

String _text(Object? value) {
  final words = _map(value);
  return '${words['en'] ?? ''}'.trim().isEmpty ? '' : offerText(words);
}

/// Every KSS app with its name and description in all four languages, for
/// KSS office → Sections & Apps → Add default sections. Built-in apps stay built in; the others
/// become item lists the owner fills.
const kssAppStarters = <String, Map<String, Map<String, String>>>{
  'airlink-company': {
    'name': {
      'en': 'AirLink Company',
      'ku': 'کۆمپانیا AirLink',
      'ckb': 'کۆمپانیای AirLink',
      'ar': 'شركة AirLink',
    },
    'description': {
      'en': 'Internet & telecom services',
      'ku': 'خزمەتگوزاریێن ئینتەرنێت و پەیوەندیان',
      'ckb': 'خزمەتگوزارییەکانی ئینتەرنێت و پەیوەندی',
      'ar': 'خدمات الإنترنت والاتصالات',
    },
  },
  'zos': {
    'name': {
      'en': 'Transport',
      'ku': 'ڤەگوهاستن',
      'ckb': 'گواستنەوە',
      'ar': 'النقل',
    },
    'description': {
      'en': 'Taxi & bus rides',
      'ku': 'گەشتێن تاکسی و پاسان',
      'ckb': 'گەشتی تاکسی و پاس',
      'ar': 'رحلات التاكسي والحافلات',
    },
  },
  'restaurant': {
    'name': {
      'en': 'Restaurant',
      'ku': 'خوارنگەه',
      'ckb': 'چێشتخانە',
      'ar': 'المطعم',
    },
    'description': {
      'en': 'Orders & dining',
      'ku': 'داخوازی و خوارن',
      'ckb': 'داواکاری و نانخواردن',
      'ar': 'الطلبات وتناول الطعام',
    },
  },
  'barber': {
    'name': {'en': 'Barber', 'ku': 'سەرتاش', 'ckb': 'سەرتاش', 'ar': 'الحلاق'},
    'description': {
      'en': 'Bookings & appointments',
      'ku': 'حجز و ژڤان',
      'ckb': 'حیجز و کاتی دیاریکراو',
      'ar': 'الحجوزات والمواعيد',
    },
  },
  'industry': {
    'name': {
      'en': 'Industry',
      'ku': 'پیشەسازی',
      'ckb': 'پیشەسازی',
      'ar': 'الصناعة',
    },
    'description': {
      'en': 'Factories & services',
      'ku': 'کارگەه و خزمەتگوزاری',
      'ckb': 'کارگە و خزمەتگوزاری',
      'ar': 'المصانع والخدمات',
    },
  },
  'jobs': {
    'name': {
      'en': 'Job Opportunities',
      'ku': 'دەرفەتێن کاری',
      'ckb': 'هەلی کار',
      'ar': 'فرص العمل',
    },
    'description': {
      'en': 'Find work & hire',
      'ku': 'دیتنا کاری و دامەزراندن',
      'ckb': 'دۆزینەوەی کار و دامەزراندن',
      'ar': 'البحث عن عمل والتوظيف',
    },
  },
  'delivery': {
    'name': {
      'en': 'Delivery',
      'ku': 'گەهاندن',
      'ckb': 'گەیاندن',
      'ar': 'التوصيل',
    },
    'description': {
      'en': 'Parcels & local delivery',
      'ku': 'پاکەت و گەهاندنا ناڤخۆیی',
      'ckb': 'پاکەت و گەیاندنی ناوخۆیی',
      'ar': 'الطرود والتوصيل المحلي',
    },
  },
  'solar': {
    'name': {
      'en': 'Solar',
      'ku': 'وزەیا ڕۆژێ',
      'ckb': 'وزەی خۆر',
      'ar': 'الطاقة الشمسية',
    },
    'description': {
      'en': 'Solar energy & services',
      'ku': 'وزەیا ڕۆژێ و خزمەتگوزاری',
      'ckb': 'وزەی خۆر و خزمەتگوزاری',
      'ar': 'الطاقة الشمسية وخدماتها',
    },
  },
  'pharmacy': {
    'name': {
      'en': 'Pharmacy',
      'ku': 'دەرمانخانە',
      'ckb': 'دەرمانخانە',
      'ar': 'الصيدلية',
    },
    'description': {
      'en': 'Medicines & pharmacy services',
      'ku': 'دەرمان و خزمەتگوزاریێن دەرمانخانێ',
      'ckb': 'دەرمان و خزمەتگوزارییەکانی دەرمانخانە',
      'ar': 'الأدوية وخدمات الصيدلية',
    },
  },
  'market': {
    'name': {'en': 'Market', 'ku': 'مارکێت', 'ckb': 'مارکێت', 'ar': 'السوق'},
    'description': {
      'en': 'Groceries & everyday essentials',
      'ku': 'خوارن و پێدڤیێن ڕۆژانە',
      'ckb': 'خواردەمەنی و پێداویستییە ڕۆژانەکان',
      'ar': 'البقالة والاحتياجات اليومية',
    },
  },
  'apartments': {
    'name': {'en': 'Apartments', 'ku': 'شوقە', 'ckb': 'شوقە', 'ar': 'الشقق'},
    'description': {
      'en': 'Apartment listings & properties',
      'ku': 'شوقە و موڵک',
      'ckb': 'شوقە و موڵک',
      'ar': 'إعلانات الشقق والعقارات',
    },
  },
  'home-rent': {
    'name': {
      'en': 'Home Rental',
      'ku': 'خانی ب کرێ',
      'ckb': 'خانووی بەکرێ',
      'ar': 'إيجار المنازل',
    },
    'description': {
      'en': 'Homes & rental listings',
      'ku': 'خانی بۆ کرێکرنێ',
      'ckb': 'خانوو بۆ بەکرێدان',
      'ar': 'منازل وعروض للإيجار',
    },
  },
  'hotels': {
    'name': {
      'en': 'Hotel & Motel',
      'ku': 'هوتێل و مۆتێل',
      'ckb': 'هوتێل و مۆتێل',
      'ar': 'الفنادق والموتيلات',
    },
    'description': {
      'en': 'Rooms & short stays',
      'ku': 'ژوور و مانا کورت',
      'ckb': 'ژوور و مانەوەی کورت',
      'ar': 'الغرف والإقامات القصيرة',
    },
  },
  'flights': {
    'name': {
      'en': 'Flight Tickets',
      'ku': 'بلێتێن فڕۆکێ',
      'ckb': 'بلیتی فڕۆکە',
      'ar': 'تذاكر الطيران',
    },
    'description': {
      'en': 'Flights & ticket bookings',
      'ku': 'گەشتێن ئاسمانی و حجزکرنا بلێتان',
      'ckb': 'گەشتی ئاسمانی و حیجزکردنی بلیت',
      'ar': 'الرحلات الجوية وحجز التذاكر',
    },
  },
};

/// What a starter app shows: Flight Tickets books flights, the rest list items.
String kssAppMode(Object? id) => id == 'flights' ? 'flights' : 'items';

/// [current] with every KSS app in [ids] added and every empty language
/// filled in. Text the owner wrote is kept.
List<Map<String, dynamic>> kssWithAllApps(
  List<Map<String, dynamic>> current,
  Iterable<String> ids,
) {
  Map<String, String> fill(Object? own, Map<String, String> start) {
    final words = _map(own);
    return {
      for (final language in start.keys)
        language: '${words[language] ?? ''}'.trim().isEmpty
            ? start[language]!
            : '${words[language]}',
    };
  }

  final next = [
    for (final app in current)
      if (kssAppStarters[app['mode'] == 'section'
              ? app['source_app']
              : app['id']]
          case final start?)
        {
          ...app,
          'name': fill(app['name'], start['name']!),
          'description': fill(app['description'], start['description']!),
          if (app['mode'] == 'soon') 'mode': kssAppMode(app['id']),
        }
      else
        app,
  ];
  final have = {
    for (final app in next) app['id'],
    for (final app in next)
      if (app['mode'] == 'section') app['source_app'],
  };
  for (final id in ids) {
    final start = kssAppStarters[id];
    if (start == null || have.contains(id)) continue;
    next.add({
      'id': id,
      'name': {...start['name']!},
      'description': {...start['description']!},
      'icon': '',
      'color': '',
      'mode': kssBuiltInApps.contains(id) ? 'built-in' : kssAppMode(id),
      'link': '',
      'hidden': false,
    });
  }
  return next;
}

/// Keep existing IDs and item/order/manager references while adding sections.
List<Map<String, dynamic>> kssSectionCatalog(List<Map<String, dynamic>> input) {
  final ids = {for (final row in input) '${row['id']}'};
  final result = <Map<String, dynamic>>[];
  for (final root in input.where((row) => '${row['parent'] ?? ''}'.isEmpty)) {
    final children = input.where((row) => row['parent'] == root['id']);
    if (root['mode'] == 'section') {
      result.addAll([
        {...root},
        for (final child in children) {...child},
      ]);
      continue;
    }
    final full = 'section-${root['id']}';
    final stem = full.substring(0, full.length.clamp(0, 31));
    var id = stem, suffix = 1;
    while (ids.contains(id)) {
      id = '${stem.substring(0, stem.length.clamp(0, 26))}-${suffix++}';
    }
    ids.add(id);
    result.add({
      ...root,
      'id': id,
      'mode': 'section',
      'parent': '',
      'source_app': root['id'],
      'link': '',
    });
    result.add({...root, 'parent': id});
    result.addAll([
      for (final child in children) {...child, 'parent': id},
    ]);
  }
  return result;
}

/// Root sections, their apps, and the existing pages inside each app.
class KssCatalog {
  KssCatalog(
    this.apps,
    this.entries, [
    this.inside = const {},
    this.sections = const [],
  ]);
  final List<WorkspaceAppDefinition> apps, sections;
  final Map<String, Map<String, dynamic>> entries;
  final Map<String, List<WorkspaceAppDefinition>> inside;
  Map<String, String> get appSections => {
    for (final app in apps) app.id: '${entries[app.id]?['parent'] ?? ''}',
  };

  factory KssCatalog.from(
    List<WorkspaceAppDefinition> defaults,
    List saved, {
    required String home,
    bool fallbackToDefaults = true,
  }) {
    final raw = saved.isEmpty && fallbackToDefaults
        ? [
            for (final app in defaults)
              {
                'id': app.id,
                'mode': kssBuiltInApps.contains(app.id) ? 'built-in' : 'soon',
              },
          ]
        : saved;
    final rows = kssSectionCatalog([for (final row in raw) _map(row)]);
    final hidden = {
      for (final row in rows)
        if (row['hidden'] == true || row['active'] == false) row['id'],
    };
    final apps = <WorkspaceAppDefinition>[];
    final sections = <WorkspaceAppDefinition>[];
    final entries = <String, Map<String, dynamic>>{};
    final inside = <String, List<WorkspaceAppDefinition>>{};
    for (final entry in rows) {
      final id = '${entry['id']}';
      if (hidden.contains(id) || hidden.contains(entry['parent'])) continue;
      final isSection = entry['mode'] == 'section';
      final source = isSection ? '${entry['source_app'] ?? ''}' : id;
      final base = defaults.where((app) => app.id == source).firstOrNull;
      final icon = kssIcons[entry['icon']];
      entries[id] = entry;
      final app = WorkspaceAppDefinition(
        id: id,
        name: base?.name ?? '',
        description: base?.description ?? '',
        names: _text(entry['name']).isEmpty
            ? _map(kssAppStarters[source]?['name'])
            : _map(entry['name']),
        descriptions: _text(entry['description']).isEmpty
            ? _map(kssAppStarters[source]?['description'])
            : _map(entry['description']),
        path: isSection
            ? '$home?section=$id'
            : base != null && kssBuiltInApps.contains(id)
            ? base.path
            : '$home?app=$id',
        icon: icon ?? base?.icon ?? Icons.apps_rounded,
        colors: kssColors[entry['color']] ?? base?.colors ?? kssColors['grey']!,
        logoAsset: icon == null ? base?.logoAsset : null,
        iconImage: entry['icon_image'] as String?,
        coverImage: entry['cover_image'] as String?,
        illustration: (entry['illustration'] as num?)?.toInt(),
        featured: entry['featured'] == true,
        maintenance: entry['maintenance'] == true,
        requiresLogin: entry['access'] == 'authenticated',
        supportedLanguages: [
          for (final code
              in entry['languages'] as List? ?? const ['en', 'ku', 'ckb', 'ar'])
            '$code',
        ],
      );
      if (isSection) {
        sections.add(app);
      } else {
        apps.add(app);
        inside.putIfAbsent('${entry['parent']}', () => []).add(app);
      }
    }
    return KssCatalog(apps, entries, inside, sections);
  }

  Map<String, WidgetBuilder> builders({
    Api? api,
    ZosClient? client,
    Map<String, WidgetBuilder> internalBuilders = const {},
  }) => {
    for (final app in apps)
      if (entries[app.id]?['mode'] == 'items')
        app.id: (_) => KssItemsPage(app: app, api: api, client: client)
      else if (entries[app.id]?['mode'] == 'flights')
        app.id: (_) => KssFlightsPage(app: app, client: client)
      else if (entries[app.id]?['mode'] == 'embedded')
        app.id: (_) =>
            KssEmbeddedPage(app: app, url: '${entries[app.id]!['link']}')
      else if (entries[app.id]?['mode'] == 'internal')
        app.id: (_) => KssInternalPage(
          app: app,
          route: '${entries[app.id]!['route']}',
          builder: internalBuilders[entries[app.id]!['route']],
        )
      else if (entries[app.id]?['mode'] == 'link')
        app.id: (_) =>
            KssLinkPage(app: app, link: '${entries[app.id]!['link']}'),
  };
}

/// Loads the owner's app list, then shows the KSS home page.
class KssWorkspace extends StatefulWidget {
  const KssWorkspace({
    super.key,
    required this.defaults,
    required this.appBuilders,
    required this.homePath,
    this.initialAppId,
    this.initialSectionId,
    this.headline,
    this.footer,
    this.banner,
    this.api,
    this.managementBuilder,
    this.initialManagement = false,
    this.store,
    this.serviceBuilders = const {},
  });
  final List<WorkspaceAppDefinition> defaults;

  /// AirLink Company and Transport.
  final Map<String, WidgetBuilder> appBuilders;
  final String homePath;
  final String? initialAppId, initialSectionId, headline, footer;
  final Widget Function(ValueChanged<String> openApp)? banner;
  final Api? api;
  final WidgetBuilder? managementBuilder;
  final bool initialManagement;
  final ZosStore? store;
  final Map<String, WidgetBuilder> serviceBuilders;

  @override
  State<KssWorkspace> createState() => _KssWorkspaceState();
}

class _KssWorkspaceState extends State<KssWorkspace> {
  KssCatalog? catalog;
  Map<String, dynamic> config = {};
  Map<String, dynamic> miniConfig = {};
  late final session = KssSession(
    client: ZosClient(
      storageKey: 'zos.customer',
      base: Api.base,
      store: widget.store,
    ),
  );
  Timer? refreshTimer;
  bool offline = false, loading = false, sharedTripClosed = false;
  int identityGeneration = 0;
  String? lastCustomerId;
  void identityChanged() {
    final id = session.user?['id'] as String?;
    if (lastCustomerId != null && lastCustomerId != id && mounted) {
      KssBasket.clearAll();
      setState(() => identityGeneration++);
    }
    lastCustomerId = id;
  }

  VoidCallback? showRoot;
  ValueChanged<String>? showApp;
  @override
  void dispose() {
    refreshTimer?.cancel();
    session.removeListener(identityChanged);
    session.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    session.addListener(identityChanged);
    load();
    refreshTimer = Timer.periodic(const Duration(seconds: 60), (_) => load());
  }

  Future<void> load() async {
    if (loading) return;
    loading = true;
    var next =
        catalog ??
        KssCatalog.from(widget.defaults, const [], home: widget.homePath);
    try {
      final data = await (widget.api ?? Api())
          .request('/zos/kss/apps', retry: false)
          .timeout(const Duration(seconds: 8));
      offline = false;
      session.client.store.write('kss.catalog.cache', jsonEncode(data));
      next = KssCatalog.from(
        widget.defaults,
        data['apps'] as List? ?? const [],
        home: widget.homePath,
        fallbackToDefaults: data['saved'] != true,
      );
      try {
        config = kssMap(
          await (widget.api ?? Api())
              .request('/zos/kss/superapp/config', retry: false)
              .timeout(const Duration(seconds: 8)),
        );
        session.client.store.write('kss.shell.cache', jsonEncode(config));
        try {
          miniConfig = kssMap(
            kssMap(
              await (widget.api ?? Api()).request(
                '/zos/kss/services/config',
                retry: false,
              ),
            )['apps'],
          );
        } catch (_) {}
        if (session.client.store.read(ZosAppearance.storageKey) == null) {
          zosAppearance.setMode('${config['default_appearance'] ?? 'system'}');
        }
      } catch (_) {}
    } catch (_) {
      offline = true;
      if (catalog == null) {
        try {
          final cached = jsonDecode(
            session.client.store.read('kss.catalog.cache') ?? '{}',
          );
          next = KssCatalog.from(
            widget.defaults,
            cached['apps'] as List? ?? [],
            home: widget.homePath,
            fallbackToDefaults: false,
          );
          config = kssMap(
            jsonDecode(session.client.store.read('kss.shell.cache') ?? '{}'),
          );
        } catch (_) {}
      }
    } finally {
      loading = false;
    }
    if (mounted) setState(() => catalog = next);
  }

  @override
  Widget build(BuildContext context) {
    final shared = Uri.base.queryParameters['trip'];
    if (shared != null && !sharedTripClosed) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: kssTheme(zosAppearance.value),
        home: KssSharedTripPage(
          code: shared,
          session: session,
          onClose: () => setState(() => sharedTripClosed = true),
        ),
      );
    }
    final ready = catalog;
    if (ready == null) {
      return const Directionality(
        textDirection: TextDirection.ltr,
        child: KssLoadingSkeleton(),
      );
    }
    final headline = widget.headline, footer = widget.footer;
    final builders = <String, WidgetBuilder>{
      for (final entry in widget.appBuilders.entries)
        if (ready.apps.any((app) => app.id == entry.key))
          entry.key: entry.value,
      ...ready.builders(
        api: widget.api,
        client: session.client,
        internalBuilders: {
          ...widget.serviceBuilders,
          if (widget.appBuilders['airlink-company'] != null)
            'airlink': widget.appBuilders['airlink-company']!,
          'wallet': (_) => KssWalletPage(
            session: session,
            onScan: () {
              session.show(2);
              showRoot?.call();
            },
          ),
        },
      ),
    };
    final miniApps = [
      ...ready.apps,
      if (ready.apps.any((a) => a.id == 'zos'))
        for (final kind in ['taxi', 'bus'])
          WorkspaceAppDefinition(
            id: 'kss-$kind',
            name: kind == 'taxi' ? 'Taxiu' : 'Bus',
            description: '',
            path: '${widget.homePath}?app=kss-$kind',
            icon: kind == 'taxi' ? Icons.local_taxi : Icons.directions_bus,
            colors: kind == 'taxi'
                ? const [Color(0xffeeeeee), Color(0xffb8b8b8)]
                : const [Color(0xff2855df), Color(0xff0abddd)],
            maintenance: ready.apps
                .firstWhere((a) => a.id == 'zos')
                .maintenance,
            requiresLogin: ready.apps
                .firstWhere((a) => a.id == 'zos')
                .requiresLogin,
            supportedLanguages: ready.apps
                .firstWhere((a) => a.id == 'zos')
                .supportedLanguages,
          ),
      WorkspaceAppDefinition(
        id: 'kss-wallet',
        name: 'Wallet',
        description: '',
        path: '${widget.homePath}?app=kss-wallet',
        icon: Icons.account_balance_wallet,
        colors: const [Color(0xff087f6a), Color(0xff092345)],
      ),
    ];
    for (final kind in ['taxi', 'bus']) {
      if (widget.serviceBuilders[kind] != null &&
          miniApps.any((a) => a.id == 'kss-$kind')) {
        builders['kss-$kind'] = widget.serviceBuilders[kind]!;
      }
    }
    builders['kss-wallet'] = (_) => const SizedBox.shrink();
    // Inventory-based applications can open before inventory is published; they
    // display an honest empty state while owners populate real service data.
    for (final app in ready.apps) {
      if ([
        'hotels',
        'jobs',
        'delivery',
      ].contains(miniKind(app.id, kssMap(miniConfig[app.id])))) {
        builders.putIfAbsent(
          app.id,
          () =>
              (_) => const SizedBox.shrink(),
        );
      }
    }
    return KssLanguageScope(
      allowed: (config['languages'] as List? ?? ['en', 'ku', 'ckb', 'ar'])
          .cast<String>(),
      child: AppWorkspace(
        key: ValueKey('kss-identity-$identityGeneration'),
        onReturnHome: () {
          session.refresh();
          session.show(0);
        },
        premium: true,
        maintenance: config['maintenance'] == true,
        maintenanceMessage: kssWords(config['maintenance_message'] ?? {}),
        homeBuilder: (context, openApp, openSection, openManagement) {
          void service(String route) {
            if (route == 'airlink') {
              openApp('airlink-company');
              return;
            }
            if (['wallet', 'taxi', 'bus'].contains(route)) {
              openApp('kss-$route');
            }
          }

          showRoot = () => openSection(null);
          showApp = openApp;
          return KssHome(
            apps: [...ready.apps, ...miniApps.where((a) => a.id == 'kss-taxi')],
            sections: ready.sections,
            appSections: {
              ...ready.appSections,
              if (ready.appSections['zos'] case final transport?)
                'kss-taxi': transport,
            },
            config: config,
            session: session,
            onOpenApp: openApp,
            onSection: openSection,
            onManage: openManagement,
            onService: service,
            offline: offline,
            onRefresh: load,
          );
        },
        navigationBuilder: (home) =>
            KssBottomNavigation(session: session, onHome: home),
        homePath: widget.homePath,
        managementBuilder: widget.managementBuilder,
        initialManagement: widget.initialManagement,
        onManagementClosed: load,
        apps: miniApps,
        miniColors: {
          for (final app in miniApps)
            if (RegExp(
              r'^#[0-9a-fA-F]{6}$',
            ).hasMatch('${kssMap(miniConfig[app.id])['color'] ?? ''}'))
              app.id: Color(
                int.parse(
                  'ff${kssMap(miniConfig[app.id])['color'].substring(1)}',
                  radix: 16,
                ),
              ),
        },
        sections: ready.sections,
        sectionsFirst: true,
        appSections: {
          ...ready.appSections,
          if (ready.appSections['zos'] case final transport?)
            'kss-taxi': transport,
        },
        initialSectionId: widget.initialSectionId,
        initialAppId: widget.initialAppId,
        banner: widget.banner,
        headline: headline ?? 'A home for every business.',
        footer: footer ?? 'More apps can be added to your workspace.',
        appBuilders: {
          for (final entry in builders.entries)
            entry.key: (context) {
              final app = miniApps.firstWhere((a) => a.id == entry.key);
              Widget content(BuildContext c) => KssMiniApplication(
                app: app,
                kind:
                    [
                      'link',
                      'embedded',
                    ].contains(ready.entries[app.id]?['mode'])
                    ? 'external'
                    : ready.entries[app.id]?['mode'] == 'flights'
                    ? 'airport'
                    : miniKind(app.id, kssMap(miniConfig[app.id])),
                session: session,
                content: entry.value,
                onOpenApp: (id) => showApp?.call(id),
                transferBuilder: widget.serviceBuilders['taxi'],
              );
              if (kssMap(miniConfig[app.id])['enabled'] == false) {
                return Center(
                  child: KssEmpty(
                    tr(
                      'This service is undergoing maintenance. Please try later.',
                    ),
                    icon: Icons.engineering_outlined,
                  ),
                );
              }
              return app.requiresLogin
                  ? KssAccessGate(session: session, builder: content)
                  : content(context);
            },
        },
      ),
    );
  }
}

Future<void> _open(String link) async {
  final uri = Uri.tryParse(link);
  if (uri != null) await launchUrl(uri, mode: LaunchMode.externalApplication);
}

String _digits(String phone) => phone.replaceAll(RegExp(r'[^0-9]'), '');

class KssAppHeader extends StatelessWidget {
  const KssAppHeader({super.key, required this.app});
  final WorkspaceAppDefinition app;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      KssAppIcon(app),
      const SizedBox(width: 16),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppText(
              app.title,
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
            ),
            if (app.subtitle.isNotEmpty)
              AppText(
                app.subtitle,
                style: TextStyle(color: Theme.of(context).hintColor),
              ),
          ],
        ),
      ),
    ],
  );
}

/// An app that opens a website or a phone number.
class KssLinkPage extends StatelessWidget {
  const KssLinkPage({super.key, required this.app, required this.link});
  final WorkspaceAppDefinition app;
  final String link;
  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            KssAppHeader(app: app),
            const SizedBox(height: 28),
            FilledButton.icon(
              key: const ValueKey('kss-link-open'),
              onPressed: () => _open(link),
              icon: Icon(
                link.startsWith('tel:') ? Icons.call : Icons.open_in_new,
              ),
              label: Text(tr(link.startsWith('tel:') ? 'Call' : 'Open')),
            ),
          ],
        ),
      ),
    ),
  );
}

/// What customers see in an app with items: pictures, names, prices,
/// with shared business information and a photo/price catalogue.
class KssItemsPage extends StatefulWidget {
  const KssItemsPage({
    super.key,
    required this.app,
    this.api,
    this.client,
    this.inside = const [],
  });
  final WorkspaceAppDefinition app;
  final Api? api;

  /// Apps inside this app: their items open on their own page; a link
  /// opens the link.
  final List<({WorkspaceAppDefinition app, String? link})> inside;

  /// The customer's KSS account, for the basket and orders.
  final ZosClient? client;
  @override
  State<KssItemsPage> createState() => _KssItemsPageState();
}

class _KssItemsPageState extends State<KssItemsPage> with LanguageRebuild {
  late final api = widget.api ?? Api();
  late final client =
      widget.client ?? ZosClient(storageKey: 'zos.customer', base: Api.base);
  late final basket = KssBasket.of(widget.app.id);
  List<Map<String, dynamic>>? items;
  Map<String, dynamic> details = {};
  String phone = '', whatsapp = '';
  bool failed = false;
  Timer? inventoryTimer;
  String search = '', category = '';
  bool savedOnly = false;
  Set<String> savedItems = {};
  Map<String, dynamic> savedProfile = {};

  @override
  void initState() {
    super.initState();
    load();
    inventoryTimer = Timer.periodic(const Duration(seconds: 60), (_) => load());
  }

  @override
  void dispose() {
    inventoryTimer?.cancel();
    super.dispose();
  }

  Future<void> load() async {
    setState(() => failed = false);
    try {
      client.token = client.store.read(client.storageKey);
      final data = widget.api != null
          ? await api.request(
              '/zos/kss/apps/${widget.app.id}/items',
              retry: false,
            )
          : await client.call('/zos/kss/apps/${widget.app.id}/items');
      if (client.signedIn) {
        try {
          savedProfile = _map(
            await client.call('/zos/kss/services/${widget.app.id}/profile'),
          );
          savedItems = {
            for (final x in savedProfile['saved'] as List? ?? []) '$x',
          };
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        items = [for (final row in data['items'] as List) _map(row)];
        details = _map(data['app']);
        phone = '${data['phone'] ?? ''}';
        whatsapp = '${data['whatsapp'] ?? ''}';
      });
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  Future<void> favorite(String id) async {
    if (!client.signedIn) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(tr('Sign in to continue'))));
      return;
    }
    try {
      final profile = _map(
        await client.call('/zos/kss/services/${widget.app.id}/profile'),
      );
      final next = {for (final x in profile['saved'] as List? ?? []) '$x'};
      next.contains(id) ? next.remove(id) : next.add(id);
      await client.call(
        '/zos/kss/services/${widget.app.id}/profile',
        method: 'PUT',
        body: {...profile, 'saved': next.toList()},
      );
      if (mounted) setState(() => savedItems = next);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = items
        ?.where(
          (i) =>
              (category.isEmpty || i['category'] == category) &&
              (!savedOnly || savedItems.contains(i['id'])) &&
              '${_text(i['name'])} ${_text(i['text'])} ${i['category'] ?? ''}'
                  .toLowerCase()
                  .contains(search.toLowerCase()),
        )
        .toList();
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.app.coverImage?.isNotEmpty ?? false)
                Padding(
                  padding: const EdgeInsets.only(bottom: 20),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(22),
                    child: KssImage(
                      widget.app.coverImage!,
                      width: double.infinity,
                      height: 200,
                    ),
                  ),
                ),
              KssAppHeader(app: widget.app),
              _AppBusinessInfo(
                details: details,
                phone: phone,
                whatsapp: whatsapp,
              ),
              if (widget.inside.isNotEmpty) ...[
                const SizedBox(height: 20),
                _InsideApps(page: this),
              ],
              const SizedBox(height: 18),
              TextField(
                onChanged: (v) => setState(() => search = v),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: tr('Search products and categories'),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilterChip(
                    label: Text(tr('Saved')),
                    selected: savedOnly,
                    onSelected: (v) => setState(() => savedOnly = v),
                  ),
                  for (final value in {
                    for (final i in items ?? <Map<String, dynamic>>[])
                      if ('${i['category'] ?? ''}'.isNotEmpty)
                        '${i['category']}',
                  })
                    ChoiceChip(
                      label: Text(value),
                      selected: category == value,
                      onSelected: (v) =>
                          setState(() => category = v ? value : ''),
                    ),
                ],
              ),
              // A sector with only shops inside has no basket of its own.
              if (widget.inside.isEmpty || (list?.isNotEmpty ?? false)) ...[
                const SizedBox(height: 16),
                KssBasketBar(
                  basket: basket,
                  client: client,
                  appId: widget.app.id,
                  title: tr(widget.app.title),
                ),
              ],
              const SizedBox(height: 20),
              if (failed)
                Row(
                  children: [
                    Expanded(child: Text(tr('This page could not be loaded.'))),
                    TextButton(onPressed: load, child: Text(tr('Try again'))),
                  ],
                )
              else if (list == null)
                const Center(child: CircularProgressIndicator())
              else if (list.isEmpty && widget.inside.isEmpty)
                Text(tr('Nothing here yet. Please check again soon.'))
              else if (list.isEmpty)
                const SizedBox.shrink()
              else
                LayoutBuilder(
                  builder: (context, box) {
                    final columns = box.maxWidth >= 900
                        ? 3
                        : box.maxWidth >= 560
                        ? 2
                        : 1;
                    const gap = 16.0;
                    final width =
                        (box.maxWidth - gap * (columns - 1)) / columns - .01;
                    return Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        for (final item in list)
                          SizedBox(width: width, child: _ItemCard(item, this)),
                      ],
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The shops, offices and companies inside this sector, as tiles.
class _InsideApps extends StatefulWidget {
  const _InsideApps({required this.page});
  final _KssItemsPageState page;

  @override
  State<_InsideApps> createState() => _InsideAppsState();
}

class _InsideAppsState extends State<_InsideApps> {
  String search = '';
  _KssItemsPageState get page => widget.page;

  void open(BuildContext context, WorkspaceAppDefinition app, String? link) {
    if (link != null) {
      _open(link);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(tr(app.title))),
          body: KssItemsPage(
            app: app,
            api: page.widget.api,
            client: page.client,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final words = search.trim().toLowerCase();
    final shown = [
      for (final entry in page.widget.inside)
        if (words.isEmpty ||
            '${tr(entry.app.title)} ${tr(entry.app.subtitle)} ${entry.app.names?.values.join(' ') ?? ''}'
                .toLowerCase()
                .contains(words))
          entry,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr('Shops and companies'),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 10),
        if (page.widget.inside.length > 6) ...[
          TextField(
            key: const ValueKey('kss-inside-search'),
            onChanged: (v) => setState(() => search = v),
            decoration: InputDecoration(
              hintText: tr('Search'),
              prefixIcon: const Icon(Icons.search),
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (shown.isEmpty) Text(tr('Nothing found.')),
        tiles(shown),
      ],
    );
  }

  Widget tiles(List<({WorkspaceAppDefinition app, String? link})> shown) =>
      Wrap(
        spacing: 14,
        runSpacing: 14,
        children: [
          for (final (:app, :link) in shown)
            InkWell(
              key: ValueKey('kss-inside-${app.id}'),
              borderRadius: BorderRadius.circular(18),
              onTap: () => open(context, app, link),
              child: Container(
                width: 168,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: app.colors,
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    KssAppIcon(app, size: 44),
                    const SizedBox(height: 10),
                    Text(
                      tr(app.title),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: Color(0xff182239),
                      ),
                    ),
                    if (tr(app.subtitle).isNotEmpty)
                      Text(
                        tr(app.subtitle),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Color(0xff2b3650)),
                      ),
                  ],
                ),
              ),
            ),
        ],
      );
}

/// Shared information is shown once, above the photo/price catalogue.
class _AppBusinessInfo extends StatelessWidget {
  const _AppBusinessInfo({
    required this.details,
    required this.phone,
    required this.whatsapp,
  });
  final Map<String, dynamic> details;
  final String phone, whatsapp;

  @override
  Widget build(BuildContext context) {
    final text = _text(details['details']);
    final address = _text(details['address']);
    final offer = _text(details['offer_text']);
    final day = kssOfferDay(details['offer_ends']);
    final lat = details['lat'], lng = details['lng'];
    return Column(
      key: const ValueKey('kss-app-business-info'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (text.isNotEmpty) ...[const SizedBox(height: 16), Text(text)],
        if (offer.isNotEmpty) ...[
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    offer,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  if (day.isNotEmpty)
                    Text(tr('Offer until {date}').replaceAll('{date}', day)),
                ],
              ),
            ),
          ),
        ],
        if (address.isNotEmpty) ...[const SizedBox(height: 12), Text(address)],
        if (phone.isNotEmpty ||
            whatsapp.isNotEmpty ||
            (lat is num && lng is num)) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (whatsapp.isNotEmpty)
                FilledButton.icon(
                  key: const ValueKey('kss-app-whatsapp'),
                  onPressed: () => _open('https://wa.me/${_digits(whatsapp)}'),
                  icon: const Icon(Icons.chat_rounded),
                  label: Text(tr('WhatsApp')),
                ),
              if (phone.isNotEmpty)
                OutlinedButton.icon(
                  key: const ValueKey('kss-app-phone'),
                  onPressed: () => _open('tel:$phone'),
                  icon: const Icon(Icons.call),
                  label: Text(tr('Call')),
                ),
              if (lat is num && lng is num)
                OutlinedButton.icon(
                  key: const ValueKey('kss-app-place'),
                  onPressed: () => _open(kssMapLink(lat, lng)),
                  icon: const Icon(Icons.map_outlined),
                  label: Text(tr('Location')),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _ItemCard extends StatelessWidget {
  const _ItemCard(this.item, this.page);
  final Map<String, dynamic> item;
  final _KssItemsPageState page;

  @override
  Widget build(BuildContext context) {
    final price = kssItemPrice(item);
    final pictures = kssItemImages(item);
    return Card(
      key: ValueKey('kss-item-${item['id']}'),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (pictures.isNotEmpty)
            _PhotoSlider(pictures, id: '${item['id']}')
          else
            const SizedBox(
              height: 150,
              child: Icon(Icons.photo_outlined, size: 48),
            ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_text(item['name']).isNotEmpty)
                  Text(
                    _text(item['name']),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                if (_text(item['text']).isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(_text(item['text'])),
                  ),
                if (item['prescription_required'] == true)
                  Chip(
                    avatar: const Icon(
                      Icons.medical_information_outlined,
                      size: 18,
                    ),
                    label: Text(tr('Prescription required')),
                  ),
                if (item['stock'] != null)
                  Text('${tr('Stock')}: ${item['stock']}'),
                Row(
                  children: [
                    Expanded(child: Text('${item['category'] ?? ''}')),
                    IconButton(
                      tooltip: tr('Saved'),
                      onPressed: () => page.favorite('${item['id']}'),
                      icon: Icon(
                        page.savedItems.contains(item['id'])
                            ? Icons.favorite
                            : Icons.favorite_border,
                      ),
                    ),
                  ],
                ),
                Text(
                  price == null
                      ? tr('price on request')
                      : '${offerPrice(price)} IQD',
                  key: ValueKey('kss-item-price-${item['id']}'),
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: () => miniPush(
                    context,
                    'Verified reviews',
                    KssReviews(
                      client: page.client,
                      appId: page.widget.app.id,
                      target: '${item['id']}',
                    ),
                  ),
                  child: Text(tr('Reviews')),
                ),
                ListenableBuilder(
                  listenable: page.basket,
                  builder: (context, _) {
                    final count = page.basket.quantityOf('${item['id']}');
                    if (count == 0) {
                      return FilledButton.tonalIcon(
                        key: ValueKey('kss-item-add-${item['id']}'),
                        onPressed: () async {
                          final options = [
                            for (final o in item['options'] as List? ?? [])
                              _map(o),
                          ];
                          if (options.isEmpty) {
                            page.basket.add(item);
                            return;
                          }
                          final chosen = <String>{};
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (c) => StatefulBuilder(
                              builder: (c, set) => AlertDialog(
                                title: Text(tr('Customize your order')),
                                content: SingleChildScrollView(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      for (final option in options)
                                        CheckboxListTile(
                                          value: chosen.contains(option['id']),
                                          title: Text(_text(option['name'])),
                                          subtitle: Text(
                                            '${option['price_iqd']} IQD',
                                          ),
                                          onChanged: (v) => set(() {
                                            v == true
                                                ? chosen.add('${option['id']}')
                                                : chosen.remove(option['id']);
                                          }),
                                        ),
                                    ],
                                  ),
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(c, false),
                                    child: Text(tr('Back')),
                                  ),
                                  FilledButton(
                                    onPressed: () => Navigator.pop(c, true),
                                    child: Text(tr('Add to basket')),
                                  ),
                                ],
                              ),
                            ),
                          );
                          if (ok == true) {
                            page.basket.add({
                              ...item,
                              'selected_options': chosen.toList(),
                              'options_extra_iqd': options
                                  .where((o) => chosen.contains(o['id']))
                                  .fold<int>(
                                    0,
                                    (sum, o) =>
                                        sum + (o['price_iqd'] as num).toInt(),
                                  ),
                            });
                          }
                        },
                        icon: const Icon(Icons.add_shopping_cart, size: 18),
                        label: Text(tr('Add to basket')),
                      );
                    }
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          key: ValueKey('kss-item-less-${item['id']}'),
                          onPressed: () => page.basket.change(item, count - 1),
                          icon: const Icon(Icons.remove_circle_outline),
                        ),
                        Text(
                          '$count ${tr('in basket')}',
                          key: ValueKey('kss-item-count-${item['id']}'),
                        ),
                        IconButton(
                          key: ValueKey('kss-item-more-${item['id']}'),
                          onPressed: () => page.basket.change(item, count + 1),
                          icon: const Icon(Icons.add_circle_outline),
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ───────────────────────── KSS office → Apps (owner) ─────────────────────────

String _problem(Object error) => tr(
  error is ZosError && error.status == 409
      ? 'This list changed. Refresh and try again.'
      : 'This could not be saved. Check the fields and try again.',
);

/// How many photos an item can have.
const kssItemPhotos = 8;

/// Zakho, where the location map starts.
const kssMapStart = LatLng(37.1436, 42.6820);

/// Map tiles; tests give pictures that need no internet.
@visibleForTesting
TileProvider? kssMapTiles;

final _phone = RegExp(r'^\+?[0-9 ]{5,20}$');

/// The item's photos: the photo list, or the one picture of an older item.
List<String> kssItemImages(Map<String, dynamic> item) {
  final list = item['images'];
  if (list is List && list.isNotEmpty) return [for (final p in list) '$p'];
  final one = '${item['image'] ?? ''}';
  return one.isEmpty ? [] : [one];
}

/// The offer end as the owner types it: the last day of the offer.
String kssOfferDay(Object? raw) {
  final value = DateTime.tryParse('${raw ?? ''}');
  if (value == null) return '';
  // Saved as the start of the next day; show the last day.
  final day = value.toLocal().subtract(const Duration(minutes: 1));
  String two(int n) => n.toString().padLeft(2, '0');
  return '${day.year}-${two(day.month)}-${two(day.day)}';
}

/// "2027-01-31" → the end of that day here, in UTC; null when empty.
String? kssOfferEnd(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return null;
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(text);
  if (match == null) throw const FormatException();
  final parts = [for (var i = 1; i <= 3; i++) int.parse(match[i]!)];
  final day = DateTime(parts[0], parts[1], parts[2]);
  if (day.month != parts[1] || day.day != parts[2]) {
    throw const FormatException();
  }
  return DateTime(parts[0], parts[1], parts[2] + 1).toUtc().toIso8601String();
}

/// Opens the place in the phone's map app.
String kssMapLink(num lat, num lng) =>
    'https://www.openstreetmap.org/?mlat=$lat&mlon=$lng#map=17/$lat/$lng';

Widget _osmCredit(BuildContext context) => PositionedDirectional(
  end: 8,
  bottom: 8,
  child: Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: .9),
      borderRadius: BorderRadius.circular(6),
    ),
    child: const Text(
      '© OpenStreetMap',
      textDirection: TextDirection.ltr,
      style: TextStyle(fontSize: 12, color: Color(0xff5b6474)),
    ),
  ),
);

Widget _languageFields(
  BuildContext context,
  Map<String, TextEditingController> controllers,
  String label, {
  String? required,
  int lines = 1,
  int maxLength = 400,
}) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    for (final entry in offerLanguages.entries)
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          key: ValueKey('kss-field-$label-${entry.key}'),
          controller: controllers[entry.key],
          minLines: lines,
          maxLines: lines,
          maxLength: maxLength,
          decoration: InputDecoration(
            labelText:
                '${tr(label)} · ${entry.value}'
                '${entry.key == 'en' && required != null ? ' (${tr(required)})' : ''}',
            border: const OutlineInputBorder(),
          ),
        ),
      ),
  ],
);

Map<String, TextEditingController> _controllers(Object? value) => {
  for (final code in offerLanguages.keys)
    code: TextEditingController(text: '${_map(value)[code] ?? ''}'),
};

Map<String, String> _words(Map<String, TextEditingController> controllers) => {
  for (final e in controllers.entries) e.key: e.value.text.trim(),
};

/// KSS office → Apps: the owner's home app list.
class KssAppsAdmin extends StatefulWidget {
  const KssAppsAdmin({super.key, required this.client, required this.defaults});
  final ZosClient client;
  final List<WorkspaceAppDefinition> defaults;
  @override
  State<KssAppsAdmin> createState() => _KssAppsAdminState();
}

class _KssAppsAdminState extends State<KssAppsAdmin> with LanguageRebuild {
  bool busy = true;
  String? error, saved;
  int version = 0;
  String catalogQuery = '';
  List<Map<String, dynamic>> apps = [];

  @override
  void initState() {
    super.initState();
    load();
  }

  WorkspaceAppDefinition? base(String id) {
    final row = apps.where((a) => a['id'] == id).firstOrNull;
    final source = row == null
        ? id
        : (row['mode'] == 'section' ? row['source_app'] : id);
    return widget.defaults.where((app) => app.id == source).firstOrNull;
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final data = await widget.client.call('/zos/kss/apps/manage');
      if (!mounted) return;
      final list = [for (final row in data['apps'] as List) _map(row)];
      setState(() {
        version = (data['version'] as num).toInt();
        // Before the first save, start from the list the home page shows now.
        apps = kssSectionCatalog(
          list.isNotEmpty
              ? list
              : [
                  for (final app in widget.defaults)
                    {
                      'id': app.id,
                      'mode': kssBuiltInApps.contains(app.id)
                          ? 'built-in'
                          : 'soon',
                    },
                ],
        );
      });
    } catch (_) {
      if (mounted) {
        setState(() => error = tr('The app list could not be loaded.'));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<bool> save(List<Map<String, dynamic>> next) async {
    setState(() {
      busy = true;
      error = null;
      saved = null;
    });
    var ok = false;
    try {
      final data = await widget.client.call(
        '/zos/kss/apps/manage',
        method: 'PUT',
        body: {'apps': next, 'version': version},
      );
      if (!mounted) return false;
      setState(() {
        apps = kssSectionCatalog([
          for (final row in data['apps'] as List) _map(row),
        ]);
        version = (data['version'] as num).toInt();
        saved = tr('Saved. The home page shows it on the next visit.');
      });
      ok = true;
    } catch (e) {
      if (mounted) setState(() => error = _problem(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
    return ok;
  }

  /// Bumped when the managers change, so the managers panel loads again.
  int managersShown = 0;

  /// Gives [appId] to exactly the [chosen] manager accounts.
  Future<void> giveManagers(String appId, Set<String> chosen) async {
    try {
      final data = _map(await widget.client.call('/zos/kss/apps/managers'));
      final given = {
        for (final e in _map(data['managers']).entries)
          e.key: [
            for (final id in e.value as List)
              if (id != appId) '$id',
          ],
      };
      for (final manager in chosen) {
        given.putIfAbsent(manager, () => []).add(appId);
      }
      await widget.client.call(
        '/zos/kss/apps/managers',
        method: 'PUT',
        body: {
          'managers': {
            for (final e in given.entries)
              if (e.value.isNotEmpty) e.key: e.value,
          },
          'version': data['version'],
        },
      );
      if (mounted) setState(() => managersShown++);
    } catch (e) {
      if (mounted) setState(() => error = _problem(e));
    }
  }

  String title(Map<String, dynamic> app) {
    final own = _text(app['name']);
    if (own.isNotEmpty) return own;
    final known = base('${app['id']}');
    return known == null ? '${app['id']}' : tr(known.name);
  }

  String parentOf(Map<String, dynamic> app) => '${app['parent'] ?? ''}';

  /// Adds an app, or one inside [parent], or changes the app at [index].
  Future<void> edit([int? index, String? parent]) async {
    final inside = parent ?? (index == null ? '' : parentOf(apps[index]));
    final result = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        builder: (_) => KssAppEditor(
          app: index == null ? null : apps[index],
          base: index == null ? null : base('${apps[index]['id']}'),
          client: widget.client,
          parent: inside,
          section: index == null
              ? inside.isEmpty
              : apps[index]['mode'] == 'section',
          sections: apps.where((a) => a['mode'] == 'section').toList(),
          parentTitle: inside.isEmpty
              ? null
              : title(apps.firstWhere((a) => a['id'] == inside)),
        ),
      ),
    );
    if (result == null || !mounted) return;
    final managers = result.remove('managers') as Set<String>?;
    final before = {for (final a in apps) a['id']};
    final next = [...apps];
    if (index != null) {
      next[index] = result;
    } else if (inside.isEmpty) {
      next.add(result);
    } else {
      // Right after the parent and the apps already inside it.
      final last = next.lastIndexWhere(
        (a) => a['id'] == inside || parentOf(a) == inside,
      );
      next.insert(last + 1, result);
    }
    if (!await save(next) || !mounted) return;
    final made = index != null
        ? apps.firstWhere(
            (a) => a['id'] == next[index]['id'],
            orElse: () => apps[index],
          )
        : apps.where((a) => !before.contains(a['id'])).firstOrNull;
    if (made == null) return;
    if (managers != null) await giveManagers('${made['id']}', managers);
    // A new shop in a section: add its items next.
    if (index == null &&
        inside.isNotEmpty &&
        made['mode'] == 'items' &&
        mounted) {
      openItems(made);
    }
  }

  Future<void> remove(int index) async {
    final id = apps[index]['id'];
    final children = apps.where((a) => parentOf(a) == id).length;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          tr(
            apps[index]['mode'] == 'section'
                ? 'Delete this section?'
                : 'Delete this app?',
          ),
        ),
        content: Text(
          children == 0
              ? tr('It disappears from the KSS home page.')
              : tr(
                  'It disappears from the KSS home page, with the {count} apps inside it.',
                ).replaceAll('{count}', '$children'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Delete')),
          ),
        ],
      ),
    );
    if (yes == true && mounted) {
      await save([
        for (final a in apps)
          if (a['id'] != id && parentOf(a) != id) a,
      ]);
    }
  }

  /// Adds every KSS app, with all four languages, and saves.
  Future<void> fillAll() =>
      save(kssWithAllApps(apps, [for (final app in widget.defaults) app.id]));

  /// The places in [apps] of the apps next to each other with this parent.
  List<int> siblings(String parent) => [
    for (var i = 0; i < apps.length; i++)
      if (parentOf(apps[i]) == parent) i,
  ];

  /// Moves an app before or after the next app with the same parent; an app
  /// on the home page takes the apps inside it along.
  void move(int index, int by) {
    final parent = parentOf(apps[index]);
    final row = siblings(parent);
    final at = row.indexOf(index);
    if (at + by < 0 || at + by >= row.length) return;
    List<Map<String, dynamic>> block(int i) => [
      apps[i],
      if (parent.isEmpty)
        for (final a in apps)
          if (parentOf(a) == apps[i]['id']) a,
    ];
    final order = [for (final i in row) block(i)];
    order.insert(at + by, order.removeAt(at));
    if (parent.isEmpty) {
      save([for (final b in order) ...b]);
      return;
    }
    final next = [...apps];
    for (var k = 0; k < row.length; k++) {
      next[row[k]] = order[k].first;
    }
    save(next);
  }

  void openItems(Map<String, dynamic> app) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => KssItemsAdmin(
        client: widget.client,
        appId: '${app['id']}',
        title: title(app),
      ),
    ),
  );

  String mode(Map<String, dynamic> app) => tr(switch (app['mode']) {
    'section' => 'Section',
    'built-in' => 'Built-in app',
    'items' => 'Items',
    'flights' => 'Flight tickets',
    'link' => 'Link',
    _ => 'Coming soon',
  });

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(24),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('Sections & Apps'),
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 6),
            Text(
              tr(
                'The KSS home page shows these sections. In a section, press the + box to add an app for each restaurant, shop, office or company, choose its managers, then add its items.',
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.icon(
                  key: const ValueKey('kss-apps-add'),
                  onPressed: busy ? null : () => edit(),
                  icon: const Icon(Icons.add),
                  label: Text(tr('Add section')),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  key: const ValueKey('kss-apps-fill'),
                  onPressed: busy ? null : fillAll,
                  icon: const Icon(Icons.library_add_outlined),
                  label: Text(tr('Add default sections')),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: tr('Refresh'),
                  onPressed: busy ? null : load,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            if (busy) const LinearProgressIndicator(),
            if (error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (saved != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(saved!),
              ),
            const SizedBox(height: 12),
            TextField(
              decoration: InputDecoration(
                hintText: tr('Search apps and services'),
                prefixIcon: const Icon(Icons.search),
              ),
              onChanged: (value) =>
                  setState(() => catalogQuery = value.toLowerCase()),
            ),
            const SizedBox(height: 12),
            ReorderableListView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              onReorderItem: (old, next) {
                final roots = apps.where((a) => parentOf(a).isEmpty).toList();

                final moved = roots.removeAt(old);
                roots.insert(next, moved);
                save([
                  for (final root in roots) ...[
                    root,
                    ...apps.where((a) => parentOf(a) == root['id']),
                  ],
                ]);
              },
              children: [
                for (final root in apps.where((a) => parentOf(a).isEmpty))
                  Column(
                    key: ValueKey('sector-${root['id']}'),
                    children: [
                      Row(
                        children: [
                          ReorderableDragStartListener(
                            index: apps
                                .where((a) => parentOf(a).isEmpty)
                                .toList()
                                .indexOf(root),
                            child: const Padding(
                              padding: EdgeInsets.all(8),
                              child: Icon(Icons.drag_indicator),
                            ),
                          ),
                          Expanded(child: _row(apps.indexOf(root))),
                        ],
                      ),
                      ReorderableListView(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        buildDefaultDragHandles: false,
                        onReorderItem: (old, next) {
                          final children = apps
                              .where((a) => parentOf(a) == root['id'])
                              .toList();

                          final moved = children.removeAt(old);
                          children.insert(next, moved);
                          save([
                            for (final a in apps)
                              if (parentOf(a) != root['id']) ...[
                                a,
                                if (a['id'] == root['id']) ...children,
                              ],
                          ]);
                        },
                        children: [
                          for (final child in apps.where(
                            (a) => parentOf(a) == root['id'],
                          ))
                            Row(
                              key: ValueKey('app-${child['id']}'),
                              children: [
                                ReorderableDragStartListener(
                                  index: apps
                                      .where((a) => parentOf(a) == root['id'])
                                      .toList()
                                      .indexOf(child),
                                  child: const Padding(
                                    padding: EdgeInsets.all(8),
                                    child: Icon(Icons.drag_indicator),
                                  ),
                                ),
                                Expanded(child: _row(apps.indexOf(child))),
                              ],
                            ),
                        ],
                      ),
                    ],
                  ),
              ],
            ),
            if (error == null && apps.isNotEmpty) ...[
              const SizedBox(height: 24),
              KssManagersPanel(
                key: ValueKey('kss-managers-$managersShown'),
                client: widget.client,
                prepareApps: version == 0 ? () => save(apps) : null,
                apps: [
                  for (final app in apps)
                    if (app['mode'] != 'section')
                      (
                        id: '${app['id']}',
                        title: parentOf(app).isEmpty
                            ? title(app)
                            : '${title(apps.firstWhere((a) => a['id'] == parentOf(app), orElse: () => app))} › ${title(app)}',
                      ),
                ],
              ),
            ],
            if (error == null &&
                apps.any((app) => app['mode'] == 'flights')) ...[
              const SizedBox(height: 24),
              KssFlightsAdmin(client: widget.client),
            ],
          ],
        ),
      ),
    ),
  );

  Widget _row(int i) {
    final app = apps[i];
    if (catalogQuery.isNotEmpty &&
        !title(app).toLowerCase().contains(catalogQuery) &&
        !apps.any(
          (a) =>
              a['parent'] == app['id'] &&
              title(a).toLowerCase().contains(catalogQuery),
        )) {
      return const SizedBox.shrink();
    }
    final known = base('${app['id']}');
    final hidden = app['hidden'] == true;
    final section = app['mode'] == 'section';
    final protected =
        kssBuiltInApps.contains(app['id']) ||
        apps.any(
          (a) => a['parent'] == app['id'] && kssBuiltInApps.contains(a['id']),
        );
    final parent = parentOf(app);
    final siblingsAtLevel = siblings(parent);
    return Card(
      key: ValueKey('kss-apps-row-$i'),
      margin: EdgeInsetsDirectional.only(
        bottom: 12,
        start: parent.isEmpty ? 0 : 20,
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Opacity(
                  opacity: hidden ? .4 : 1,
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors:
                            kssColors[app['color']] ??
                            known?.colors ??
                            kssColors['grey']!,
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: '${app['icon_image'] ?? ''}'.isNotEmpty
                        ? KssLogoImage(
                            '${app['icon_image']}',
                            size: 44,
                            fallback:
                                kssIcons[app['icon']] ??
                                known?.icon ??
                                Icons.apps_rounded,
                          )
                        : Icon(
                            kssIcons[app['icon']] ??
                                known?.icon ??
                                Icons.apps_rounded,
                            color: const Color(0xff182239),
                          ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title(app),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text([mode(app), if (hidden) tr('Hidden')].join(' · ')),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (section)
                  TextButton.icon(
                    key: ValueKey('kss-apps-add-inside-$i'),
                    onPressed: busy ? null : () => edit(null, '${app['id']}'),
                    icon: const Icon(Icons.add_box_outlined),
                    label: Text(tr('Add app')),
                  ),
                if (app['mode'] == 'items')
                  TextButton.icon(
                    key: ValueKey('kss-apps-items-$i'),
                    onPressed: busy ? null : () => openItems(app),
                    icon: const Icon(Icons.inventory_2_outlined),
                    label: Text(tr('Items')),
                  ),
                IconButton(
                  tooltip: tr(hidden ? 'Show' : 'Hide'),
                  onPressed: busy
                      ? null
                      : () {
                          final next = [...apps];
                          next[i] = {...app, 'hidden': !hidden};
                          save(next);
                        },
                  icon: Icon(hidden ? Icons.visibility_off : Icons.visibility),
                ),
                IconButton(
                  tooltip: tr('Move up'),
                  onPressed: busy || siblingsAtLevel.first == i
                      ? null
                      : () => move(i, -1),
                  icon: const Icon(Icons.arrow_upward),
                ),
                IconButton(
                  tooltip: tr('Move down'),
                  onPressed: busy || siblingsAtLevel.last == i
                      ? null
                      : () => move(i, 1),
                  icon: const Icon(Icons.arrow_downward),
                ),
                IconButton(
                  key: ValueKey('kss-apps-edit-$i'),
                  tooltip: tr('Edit'),
                  onPressed: busy ? null : () => edit(i),
                  icon: const Icon(Icons.edit_outlined),
                ),
                if (!protected)
                  IconButton(
                    key: ValueKey('kss-apps-delete-$i'),
                    tooltip: tr('Delete'),
                    onPressed: busy ? null : () => remove(i),
                    icon: const Icon(Icons.delete_outline),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Adds or changes one app; the list saves everything.
class KssAppEditor extends StatefulWidget {
  const KssAppEditor({
    super.key,
    this.app,
    this.base,
    this.client,
    this.parent = '',
    this.section = false,
    this.sections = const [],
    this.parentTitle,
    this.managerEditing = false,
    this.saveApp,
  });
  final Map<String, dynamic>? app;

  /// The owner's KSS office, to choose managers for any app type.
  final ZosClient? client;
  final bool managerEditing;
  final Future<void> Function(Map<String, dynamic>)? saveApp;

  /// The app this one is inside, or empty for the home page.
  final String parent;
  final bool section;
  final List<Map<String, dynamic>> sections;
  final String? parentTitle;

  /// The built-in look of this app, when it is one of the KSS apps.
  final WorkspaceAppDefinition? base;
  @override
  State<KssAppEditor> createState() => _KssAppEditorState();
}

class _KssAppEditorState extends State<KssAppEditor> with LanguageRebuild {
  late final app = widget.app ?? {'mode': widget.section ? 'section' : 'items'};
  late String parent = widget.parent;
  late final names = _controllers(app['name']);
  late final texts = _controllers(app['description']);
  late final details = _controllers(app['details']);
  late final addresses = _controllers(app['address']);
  late final phone = TextEditingController(text: '${app['phone'] ?? ''}');
  late final whatsapp = TextEditingController(text: '${app['whatsapp'] ?? ''}');
  late final offerTexts = _controllers(app['offer_text']);
  late final offerEnds = TextEditingController(
    text: kssOfferDay(app['offer_ends']),
  );
  late LatLng? place = app['lat'] is num && app['lng'] is num
      ? LatLng((app['lat'] as num).toDouble(), (app['lng'] as num).toDouble())
      : null;
  late final link = TextEditingController(text: '${app['link'] ?? ''}');
  late String icon = '${app['icon'] ?? ''}';
  late String color = '${app['color'] ?? ''}';
  late String mode = '${app['mode'] ?? 'items'}';
  String? error;
  bool saving = false;
  bool uploadingArtwork = false;
  late String iconImage = '${app['icon_image'] ?? ''}',
      coverImage = '${app['cover_image'] ?? ''}';
  late int? illustration = (app['illustration'] as num?)?.toInt();
  late bool active = app['active'] != false,
      featured = app['featured'] == true,
      maintenance = app['maintenance'] == true;
  late String access = '${app['access'] ?? 'public'}',
      route = '${app['route'] ?? ''}',
      integration = '${app['integration'] ?? 'none'}';
  late final integrationReference = TextEditingController(
    text: '${app['integration_reference'] ?? ''}',
  );
  late final identity = TextEditingController(text: '${app['id'] ?? ''}');
  late List<String> languages = List<String>.from(
    app['languages'] as List? ?? ['en', 'ku', 'ckb', 'ar'],
  );

  void chooseIntegration(String value) {
    setState(() {
      integration = value;
      if (!builtIn) {
        if (value == 'catalog') mode = 'items';
        if (value == 'flights') mode = 'flights';
        if (const ['transport', 'airlink', 'fib'].contains(value)) {
          mode = 'internal';
          route = {
            'transport': 'taxi',
            'airlink': 'airlink',
            'fib': 'wallet',
          }[value]!;
        }
      }
      integrationReference.text = {
        'none': '',
        'catalog': '${app['id'] ?? ''}',
        'transport': 'zos',
        'flights': 'kss_flights',
        'airlink': 'airlink',
        'fib': 'shared_fib',
      }[value]!;
    });
  }

  Future<void> uploadArtwork(bool cover) async {
    if (widget.client == null || uploadingArtwork || saving) return;
    setState(() {
      uploadingArtwork = true;
      error = null;
    });
    try {
      final images = await uploadKssPictures(
        widget.client!,
        1,
        endpoint: '/zos/kss/apps/assets',
      );
      if (images.isNotEmpty && mounted) {
        setState(() {
          if (cover) {
            coverImage = images.first;
          } else {
            iconImage = images.first;
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => error = tr(
            'The image could not be uploaded. Use PNG, JPG or WebP up to 8 MB and try again.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => uploadingArtwork = false);
    }
  }

  /// Manager accounts, and the ones that run this app; null until loaded.
  List<Map<String, dynamic>>? managers;
  bool managersFailed = false;
  Set<String> chosen = {};

  @override
  void initState() {
    super.initState();
    if (widget.client != null && !widget.section && !widget.managerEditing) {
      loadManagers();
    }
  }

  Future<void> loadManagers() async {
    setState(() => managersFailed = false);
    try {
      final staff = await widget.client!.call('/zos/staff');
      final data = await widget.client!.call('/zos/kss/apps/managers');
      if (!mounted) return;
      setState(() {
        managers = [
          for (final row in staff['staff'] as List)
            if (row['role'] == 'manager') _map(row),
        ];
        chosen = {
          for (final e in _map(data['managers']).entries)
            if ((e.value as List).contains(app['id'])) e.key,
        };
      });
    } catch (_) {
      if (mounted) setState(() => managersFailed = true);
    }
  }

  bool get builtIn => mode == 'built-in';
  bool get managerCreating => widget.managerEditing && widget.app == null;

  @override
  void dispose() {
    for (final c in [
      ...names.values,
      ...texts.values,
      ...details.values,
      ...addresses.values,
      ...offerTexts.values,
      phone,
      whatsapp,
      offerEnds,
      link,
      identity,
      integrationReference,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> done() async {
    if (saving || uploadingArtwork) return;
    if (widget.base == null && names['en']!.text.trim().isEmpty) {
      setState(() => error = tr('Write the English name.'));
      return;
    }
    if (managerCreating && parent.isEmpty) {
      setState(() => error = tr('Choose a section for this app.'));
      return;
    }
    final target = link.text.trim();
    if (mode == 'link' &&
        !RegExp(
          r'^(https?://\S{3,300}|tel:\+?[0-9 ]{5,20})$',
        ).hasMatch(target)) {
      setState(
        () => error = tr('Write a website (https://…) or phone (tel:…) link.'),
      );
      return;
    }
    for (final number in [phone.text.trim(), whatsapp.text.trim()]) {
      if (number.isNotEmpty && !_phone.hasMatch(number)) {
        setState(
          () => error = tr('Write a phone number, for example +9647501234567.'),
        );
        return;
      }
    }
    String? ends;
    try {
      ends = kssOfferEnd(offerEnds.text);
    } on FormatException {
      setState(() => error = tr('Write the date like 2027-01-31.'));
      return;
    }
    if (ends != null && offerTexts['en']!.text.trim().isEmpty) {
      setState(() => error = tr('Write the offer text.'));
      return;
    }
    final result = <String, dynamic>{
      if (app['id'] != null || identity.text.trim().isNotEmpty)
        'id': app['id'] ?? identity.text.trim(),
      'name': _words(names),
      'description': _words(texts),
      'details': _words(details),
      'phone': phone.text.trim(),
      'whatsapp': whatsapp.text.trim(),
      'address': _words(addresses),
      'lat': place?.latitude,
      'lng': place?.longitude,
      'offer_text': _words(offerTexts),
      'offer_ends': ends,
      'icon': icon,
      'icon_image': iconImage,
      'cover_image': coverImage,
      'illustration': illustration,
      if (!widget.managerEditing) ...{
        'active': active,
        'featured': featured,
        'maintenance': maintenance,
        'access': access,
        'languages': languages,
        'route': route,
        'integration': integration,
        'integration_reference': integrationReference.text.trim(),
      },
      'color': color,
      'mode': mode,
      'link': const ['link', 'embedded'].contains(mode) ? target : '',
      'hidden': app['hidden'] == true,
      'parent': parent,
      if (app['source_app'] != null) 'source_app': app['source_app'],
      if (!widget.section && !widget.managerEditing && managers != null)
        'managers': chosen,
    };
    if (widget.saveApp != null) {
      setState(() {
        saving = true;
        error = null;
      });
      try {
        await widget.saveApp!(result);
      } catch (e) {
        if (mounted) setState(() => error = _problem(e));
        return;
      } finally {
        if (mounted) setState(() => saving = false);
      }
    }
    if (mounted) Navigator.pop(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final preview =
        kssColors[color] ?? widget.base?.colors ?? kssColors['grey']!;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.section
              ? tr(widget.app == null ? 'Add section' : 'Edit section')
              : widget.parentTitle == null
              ? tr(widget.app == null ? 'Add app' : 'Edit app')
              : '${tr(widget.app == null ? 'Add app' : 'Edit app')} · ${widget.parentTitle}',
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              key: const ValueKey('kss-app-done'),
              onPressed: saving || uploadingArtwork ? null : done,
              child: Text(tr('Save')),
            ),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      error!,
                      key: const ValueKey('kss-app-error'),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                Text(
                  tr(widget.section ? 'Section logo' : 'App logo'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                Wrap(
                  key: const ValueKey('kss-app-logo-controls'),
                  spacing: 12,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (iconImage.isNotEmpty)
                      KssLogoImage(
                        iconImage,
                        key: const ValueKey('kss-app-logo-preview'),
                        size: 88,
                        fallback:
                            kssIcons[icon] ??
                            widget.base?.icon ??
                            Icons.apps_rounded,
                      )
                    else
                      Container(
                        width: 88,
                        height: 88,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(colors: preview),
                          borderRadius: BorderRadius.circular(22),
                        ),
                        child: widget.base?.logoAsset != null && icon.isEmpty
                            ? Padding(
                                padding: const EdgeInsets.all(8),
                                child: Image.asset(
                                  widget.base!.logoAsset!,
                                  fit: BoxFit.contain,
                                ),
                              )
                            : Icon(
                                kssIcons[icon] ??
                                    widget.base?.icon ??
                                    Icons.apps_rounded,
                                size: 40,
                                color: kssNavy,
                              ),
                      ),
                    if (widget.client != null)
                      OutlinedButton.icon(
                        key: const ValueKey('kss-app-upload-logo'),
                        onPressed: saving || uploadingArtwork
                            ? null
                            : () => uploadArtwork(false),
                        icon: const Icon(Icons.add_photo_alternate_outlined),
                        label: Text(
                          tr(
                            iconImage.isEmpty ? 'Upload logo' : 'Replace logo',
                          ),
                        ),
                      ),
                    if (iconImage.isNotEmpty)
                      TextButton.icon(
                        key: const ValueKey('kss-app-remove-logo'),
                        onPressed: saving || uploadingArtwork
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
                if (uploadingArtwork) ...[
                  const SizedBox(height: 8),
                  const LinearProgressIndicator(
                    key: ValueKey('kss-app-artwork-uploading'),
                  ),
                ],
                const SizedBox(height: 20),
                if (widget.base != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      tr(
                        'Leave the name empty to keep: {name}',
                      ).replaceAll('{name}', tr(widget.base!.name)),
                    ),
                  ),
                _languageFields(
                  context,
                  names,
                  'Name',
                  required: widget.base == null ? 'required' : null,
                ),
                _languageFields(context, texts, 'Description'),
                ExpansionTile(
                  key: ValueKey('kss-app-settings-$mode'),
                  initiallyExpanded: mode == 'internal',
                  title: Text(tr('App settings')),
                  children: [
                    if (!widget.managerEditing) ...[
                      TextField(
                        controller: identity,
                        readOnly: app['id'] != null,
                        decoration: InputDecoration(
                          labelText: tr('Application ID'),
                          helperText: tr(
                            'Leave blank to generate a unique ID. Existing IDs are permanent.',
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(tr('Active')),
                        value: active,
                        onChanged: (v) => setState(() => active = v),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(tr('Featured')),
                        value: featured,
                        onChanged: (v) => setState(() => featured = v),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(tr('Maintenance mode')),
                        value: maintenance,
                        onChanged: (v) => setState(() => maintenance = v),
                      ),
                      DropdownButtonFormField<String>(
                        initialValue: access,
                        decoration: InputDecoration(
                          labelText: tr('Customer access'),
                        ),
                        items: [
                          DropdownMenuItem(
                            value: 'public',
                            child: Text(tr('Public')),
                          ),
                          DropdownMenuItem(
                            value: 'authenticated',
                            child: Text(tr('Signed-in customers')),
                          ),
                        ],
                        onChanged: (v) => setState(() => access = v!),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final e in offerLanguages.entries)
                            FilterChip(
                              label: Text(e.value),
                              selected: languages.contains(e.key),
                              onSelected: (v) => setState(() {
                                if (v) {
                                  languages.add(e.key);
                                } else if (languages.length > 1) {
                                  languages.remove(e.key);
                                }
                              }),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 18),
                    Text(
                      tr('App artwork'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        if (coverImage.isNotEmpty)
                          ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: KssImage(coverImage, width: 180, height: 90),
                          ),
                        if (widget.client != null)
                          OutlinedButton.icon(
                            onPressed: saving || uploadingArtwork
                                ? null
                                : () => uploadArtwork(true),
                            icon: const Icon(Icons.wallpaper),
                            label: Text(tr('Upload cover')),
                          ),
                        if (coverImage.isNotEmpty)
                          TextButton(
                            onPressed: saving || uploadingArtwork
                                ? null
                                : () => setState(() => coverImage = ''),
                            child: Text(tr('Remove cover')),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (var i = 0; i < 12; i++)
                          InkWell(
                            onTap: () => setState(
                              () => illustration = illustration == i ? null : i,
                            ),
                            child: Container(
                              padding: const EdgeInsets.all(3),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  width: 2,
                                  color: illustration == i
                                      ? kssBlue
                                      : Colors.transparent,
                                ),
                              ),
                              child: KssIllustration(i, size: 48),
                            ),
                          ),
                      ],
                    ),
                    if (mode == 'internal') ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: route.isEmpty ? null : route,
                        decoration: InputDecoration(
                          labelText: tr('Internal route'),
                        ),
                        items: [
                          for (final r in ['taxi', 'bus', 'airlink', 'wallet'])
                            DropdownMenuItem(
                              value: r,
                              child: Text(
                                tr(
                                  {
                                    'taxi': 'Taxi',
                                    'bus': 'Bus',
                                    'airlink': 'AirLink Company',
                                    'wallet': 'Wallet',
                                  }[r]!,
                                ),
                              ),
                            ),
                        ],
                        onChanged: (v) => setState(() => route = v!),
                      ),
                    ],
                    if (!widget.managerEditing && !widget.section) ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: integration,
                        decoration: InputDecoration(
                          labelText: tr('API integration'),
                        ),
                        items: [
                          for (final name in [
                            'none',
                            'catalog',
                            'transport',
                            'flights',
                            'airlink',
                            'fib',
                          ])
                            if (!builtIn ||
                                name == 'none' ||
                                (app['id'] == 'zos'
                                    ? name == 'transport'
                                    : name == 'airlink'))
                              DropdownMenuItem(
                                value: name,
                                child: Text(
                                  name == 'none'
                                      ? tr('None')
                                      : name.toUpperCase(),
                                ),
                              ),
                        ],
                        onChanged: (v) => chooseIntegration(v!),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: integrationReference,
                        readOnly: true,
                        decoration: InputDecoration(
                          labelText: tr('Server integration reference'),
                          helperText: tr(
                            'Use a server configuration ID. Credentials remain on the server.',
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                if (!widget.section &&
                    (!widget.managerEditing || managerCreating) &&
                    widget.sections.isNotEmpty) ...[
                  DropdownButtonFormField<String>(
                    key: const ValueKey('kss-app-section'),
                    initialValue: parent.isEmpty ? null : parent,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: tr('Section'),
                      border: const OutlineInputBorder(),
                    ),
                    items: [
                      for (final row in widget.sections)
                        DropdownMenuItem(
                          value: '${row['id']}',
                          child: Text(
                            _text(row['name']).isNotEmpty
                                ? _text(row['name'])
                                : tr(
                                    kssAppStarters[row['source_app']]?['name']?['en'] ??
                                        '${row['id']}',
                                  ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) =>
                        setState(() => parent = value ?? parent),
                  ),
                  const SizedBox(height: 16),
                ],
                if (!builtIn &&
                    !widget.section &&
                    (!widget.managerEditing || managerCreating)) ...[
                  DropdownButtonFormField<String>(
                    key: const ValueKey('kss-app-mode'),
                    initialValue: mode,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: tr('What customers see'),
                      border: const OutlineInputBorder(),
                    ),
                    items: [
                      DropdownMenuItem(
                        value: 'items',
                        child: Text(tr('Items: your products or services')),
                      ),
                      DropdownMenuItem(
                        value: 'flights',
                        child: Text(tr('Flight tickets: KSS booking + FIB')),
                      ),
                      DropdownMenuItem(
                        value: 'link',
                        child: Text(tr('Link: a website or phone number')),
                      ),
                      if (!widget.managerEditing)
                        DropdownMenuItem(
                          value: 'embedded',
                          child: Text(tr('Embedded HTTPS website')),
                        ),
                      if (!widget.managerEditing)
                        DropdownMenuItem(
                          value: 'internal',
                          child: Text(tr('Internal KSS service')),
                        ),
                      DropdownMenuItem(
                        value: 'soon',
                        child: Text(tr('Coming soon')),
                      ),
                    ],
                    onChanged: (value) =>
                        setState(() => mode = value ?? 'items'),
                  ),
                  const SizedBox(height: 20),
                ],
                if (!widget.section &&
                    !widget.managerEditing &&
                    widget.client != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    tr('Managers of this app'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(
                    tr(
                      'Managers can edit app details and manage available items, orders and messages.',
                    ),
                  ),
                  const SizedBox(height: 6),
                  if (managersFailed) ...[
                    Text(tr('The managers could not be loaded.')),
                    TextButton(
                      onPressed: loadManagers,
                      child: Text(tr('Try again')),
                    ),
                  ] else if (managers == null)
                    const LinearProgressIndicator()
                  else if (managers!.isEmpty)
                    Text(
                      tr('No manager accounts yet. Add one in Accounts first.'),
                      key: const ValueKey('kss-app-no-managers'),
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final m in managers!)
                          FilterChip(
                            key: ValueKey('kss-app-manager-${m['id']}'),
                            label: Text('${m['name']} (${m['username']})'),
                            selected: chosen.contains('${m['id']}'),
                            onSelected: (on) => setState(
                              () => on
                                  ? chosen.add('${m['id']}')
                                  : chosen.remove('${m['id']}'),
                            ),
                          ),
                      ],
                    ),
                ],
                if (mode == 'link' || mode == 'embedded') ...[
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('kss-app-link'),
                    controller: link,
                    decoration: InputDecoration(
                      labelText: tr('Link'),
                      hintText: 'https://… / tel:+964…',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ],
                if (mode == 'items') ...[
                  const SizedBox(height: 20),
                  _languageFields(
                    context,
                    details,
                    'App details',
                    lines: 4,
                    maxLength: 600000,
                  ),
                  TextField(
                    key: const ValueKey('kss-app-phone'),
                    controller: phone,
                    keyboardType: TextInputType.phone,
                    decoration: InputDecoration(
                      labelText: tr('Phone number'),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('kss-app-whatsapp'),
                    controller: whatsapp,
                    keyboardType: TextInputType.phone,
                    decoration: InputDecoration(
                      labelText: tr('WhatsApp number'),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    tr('Location'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  _LocationPicker(
                    place: place,
                    onChanged: (value) => setState(() => place = value),
                  ),
                  if (place != null)
                    TextButton.icon(
                      key: const ValueKey('kss-app-clear-place'),
                      onPressed: () => setState(() => place = null),
                      icon: const Icon(Icons.location_off_outlined),
                      label: Text(tr('Remove location')),
                    ),
                  const SizedBox(height: 12),
                  _languageFields(context, addresses, 'Address'),
                  _OfferBox(texts: offerTexts, ends: offerEnds),
                ],
                const SizedBox(height: 20),
                Text(
                  tr('Icon'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final entry in kssIcons.entries)
                      ChoiceChip(
                        key: ValueKey('kss-app-icon-${entry.key}'),
                        label: Icon(entry.value, size: 22),
                        selected: icon == entry.key,
                        onSelected: (_) => setState(
                          () => icon = icon == entry.key ? '' : entry.key,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 20),
                Text(
                  tr('Colour'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final entry in kssColors.entries)
                      InkWell(
                        key: ValueKey('kss-app-color-${entry.key}'),
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => setState(
                          () => color = color == entry.key ? '' : entry.key,
                        ),
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(colors: entry.value),
                            shape: BoxShape.circle,
                            border: Border.all(
                              width: color == entry.key ? 3 : 1,
                              color: color == entry.key
                                  ? Theme.of(context).colorScheme.primary
                                  : Colors.black12,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: preview),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Icon(
                        kssIcons[icon] ??
                            widget.base?.icon ??
                            Icons.apps_rounded,
                        size: 32,
                        color: const Color(0xff182239),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        names['en']!.text.trim().isEmpty
                            ? tr(widget.base?.name ?? 'New app')
                            : names['en']!.text.trim(),
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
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
}

/// KSS office → Apps → Items: the owner's items for one app.
class KssItemsAdmin extends StatefulWidget {
  const KssItemsAdmin({
    super.key,
    required this.client,
    required this.appId,
    required this.title,
    this.addOnOpen = false,
  });
  final ZosClient client;
  final String appId, title;
  final bool addOnOpen;
  @override
  State<KssItemsAdmin> createState() => _KssItemsAdminState();
}

class _KssItemsAdminState extends State<KssItemsAdmin> with LanguageRebuild {
  bool busy = true;
  String? error, saved;
  int version = 0;
  List<Map<String, dynamic>> items = [];
  final phone = TextEditingController(), whatsapp = TextEditingController();

  /// owner, app (all items) or items (only the items chosen for this account).
  String scope = '';
  bool openedAdd = false;

  bool get onlyChosen => scope == 'items';
  bool get canAdd => const ['owner', 'app', 'items'].contains(scope);

  String get path => '/zos/kss/apps/${widget.appId}/items/manage';

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    phone.dispose();
    whatsapp.dispose();
    super.dispose();
  }

  void apply(dynamic data) {
    scope = '${data['scope'] ?? 'owner'}';
    items = [for (final row in data['items'] as List) _map(row)];
    version = (data['version'] as num).toInt();
    phone.text = '${data['phone'] ?? ''}';
    whatsapp.text = '${data['whatsapp'] ?? ''}';
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final data = await widget.client.call(path);
      if (mounted) setState(() => apply(data));
    } catch (_) {
      if (mounted) setState(() => error = tr('The items could not be loaded.'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
    if (mounted && canAdd && widget.addOnOpen && !openedAdd && error == null) {
      openedAdd = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) edit();
      });
    }
  }

  Future<void> save([List<Map<String, dynamic>>? next]) async {
    setState(() {
      busy = true;
      error = null;
      saved = null;
    });
    try {
      final data = await widget.client.call(
        path,
        method: 'PUT',
        body: {
          'items': next ?? items,
          'phone': phone.text.trim(),
          'whatsapp': whatsapp.text.trim(),
          'version': version,
        },
      );
      if (!mounted) return;
      setState(() {
        apply(data);
        saved = tr('Saved. Customers see it on their next visit.');
      });
    } catch (e) {
      if (mounted) setState(() => error = _problem(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> edit([int? index]) async {
    final result = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        builder: (_) => KssItemEditor(
          client: widget.client,
          item: index == null ? null : items[index],
          saveItem: (item) => saveManagedItem(item, creating: index == null),
        ),
      ),
    );
    if (result == null || !mounted) return;
  }

  /// Save one manager change, keeping the editor open if it fails.
  Future<void> saveManagedItem(
    Map<String, dynamic> item, {
    required bool creating,
  }) async {
    final data = await widget.client.call(
      creating ? path : '$path/${item['id']}',
      method: creating ? 'POST' : 'PUT',
      body: {'item': item, 'version': version},
    );
    if (!mounted) return;
    setState(() {
      apply(data);
      error = null;
      saved = tr('Saved. Customers see it on their next visit.');
    });
  }

  Future<void> remove(int index) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Delete this item?')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Delete')),
          ),
        ],
      ),
    );
    if (yes == true && mounted) await save([...items]..removeAt(index));
  }

  void move(int index, int by) {
    final next = [...items];
    next.insert(index + by, next.removeAt(index));
    save(next);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('${widget.title} · ${tr('Items')}')),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (onlyChosen)
                Text(tr('Add new items and edit the items assigned to you.'))
              else
                Text(
                  tr(
                    'Edit business information in app settings. Items only need photos and price.',
                  ),
                ),
              if (canAdd) ...[
                const SizedBox(height: 16),
                FilledButton.icon(
                  key: const ValueKey('kss-items-add'),
                  onPressed: busy ? null : () => edit(),
                  icon: const Icon(Icons.add),
                  label: Text(tr('Add item')),
                ),
              ],
              if (busy) const LinearProgressIndicator(),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              if (saved != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(saved!),
                ),
              const SizedBox(height: 12),
              if (items.isEmpty && !busy && !onlyChosen)
                Text(tr('No items yet. Press Add item to make the first one.')),
              for (var i = 0; i < items.length; i++)
                Card(
                  key: ValueKey('kss-items-row-$i'),
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            SizedBox(
                              width: 56,
                              height: 56,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: ColoredBox(
                                  color: const Color(0xfff1f4f9),
                                  child: kssAdPicture(
                                    '${items[i]['image'] ?? ''}',
                                    fit: BoxFit.contain,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    kssItemPrice(items[i]) == null
                                        ? tr('price on request')
                                        : '${offerPrice(kssItemPrice(items[i]))} IQD',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleMedium,
                                  ),
                                  if (items[i]['available'] == false)
                                    Text(tr('Hidden')),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            TextButton.icon(
                              key: ValueKey('kss-items-edit-$i'),
                              onPressed: busy ? null : () => edit(i),
                              icon: const Icon(Icons.edit_outlined),
                              label: Text(tr('Edit item')),
                            ),
                            IconButton(
                              key: ValueKey('kss-items-visibility-$i'),
                              tooltip: tr(
                                items[i]['available'] == false
                                    ? 'Show to customers'
                                    : 'Hide',
                              ),
                              onPressed: busy
                                  ? null
                                  : () async {
                                      try {
                                        await saveManagedItem({
                                          'id': items[i]['id'],
                                          'available':
                                              items[i]['available'] == false,
                                        }, creating: false);
                                      } catch (e) {
                                        if (mounted) {
                                          setState(() => error = _problem(e));
                                        }
                                      }
                                    },
                              icon: Icon(
                                items[i]['available'] == false
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                            ),
                            if (!onlyChosen) ...[
                              IconButton(
                                tooltip: tr('Move up'),
                                onPressed: busy || i == 0
                                    ? null
                                    : () => move(i, -1),
                                icon: const Icon(Icons.arrow_upward),
                              ),
                              IconButton(
                                tooltip: tr('Move down'),
                                onPressed: busy || i == items.length - 1
                                    ? null
                                    : () => move(i, 1),
                                icon: const Icon(Icons.arrow_downward),
                              ),
                              IconButton(
                                key: ValueKey('kss-items-delete-$i'),
                                tooltip: tr('Delete'),
                                onPressed: busy ? null : () => remove(i),
                                icon: const Icon(Icons.delete_outline),
                              ),
                            ],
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
    ),
  );
}

/// Adds or changes an item's photos and price.
class KssItemEditor extends StatefulWidget {
  const KssItemEditor({
    super.key,
    required this.client,
    this.item,
    this.saveItem,
  });
  final ZosClient client;
  final Map<String, dynamic>? item;

  final Future<void> Function(Map<String, dynamic>)? saveItem;
  @override
  State<KssItemEditor> createState() => _KssItemEditorState();
}

class _KssItemEditorState extends State<KssItemEditor> with LanguageRebuild {
  late final item = widget.item ?? const <String, dynamic>{};
  late final price = TextEditingController(
    text: kssItemPrice(item) == null ? '' : '${kssItemPrice(item)}',
  );
  late final names = _controllers(item['name']),
      descriptions = _controllers(item['text']);
  late final category = TextEditingController(
        text: '${item['category'] ?? ''}',
      ),
      stock = TextEditingController(text: '${item['stock'] ?? ''}');
  late bool prescription = item['prescription_required'] == true;
  late final options = [
    for (final o in item['options'] as List? ?? []) _map(o),
  ];
  late final images = kssItemImages(item);
  bool busy = false;
  String? error;

  @override
  void dispose() {
    price.dispose();
    for (final c in [
      ...names.values,
      ...descriptions.values,
      category,
      stock,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> upload() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final added = await uploadKssPictures(
        widget.client,
        kssItemPhotos - images.length,
      );
      if (mounted) setState(() => images.addAll(added));
    } catch (_) {
      if (mounted) setState(() => error = tr('PNG, JPEG or WebP. Up to 8 MB.'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> done() async {
    if (busy) return;
    final raw = price.text.replaceAll(RegExp(r'[ ,]'), '');
    final value = raw.isEmpty ? null : int.tryParse(raw);
    if (raw.isNotEmpty && (value == null || value < 0 || value > 1000000000)) {
      setState(() => error = tr('Write the price in IQD, numbers only.'));
      return;
    }
    final result = <String, dynamic>{
      if (item['id'] != null) 'id': item['id'],
      // Keep a legacy timed price when only the photos were edited.
      if (widget.item == null || value != kssItemPrice(item))
        'price_iqd': value,
      'image': images.isEmpty ? '' : images.first,
      'images': images,
      if (jsonEncode(_words(names)) !=
          jsonEncode({
            for (final code in names.keys)
              code: '${_map(item['name'])[code] ?? ''}',
          }))
        'name': _words(names),
      if (jsonEncode(_words(descriptions)) !=
          jsonEncode({
            for (final code in descriptions.keys)
              code: '${_map(item['text'])[code] ?? ''}',
          }))
        'text': _words(descriptions),
      if (category.text.trim() != '${item['category'] ?? ''}')
        'category': category.text.trim(),
      if (stock.text.trim() != '${item['stock'] ?? ''}')
        'stock': stock.text.trim().isEmpty
            ? null
            : int.tryParse(stock.text.trim()),
      if (prescription != (item['prescription_required'] == true))
        'prescription_required': prescription,
      if (jsonEncode(options) != jsonEncode(item['options'] ?? []))
        'options': options,
    };
    if (widget.saveItem != null) {
      setState(() {
        busy = true;
        error = null;
      });
      try {
        await widget.saveItem!(result);
      } catch (e) {
        if (mounted) setState(() => error = _problem(e));
        return;
      } finally {
        if (mounted) setState(() => busy = false);
      }
    }
    if (mounted) Navigator.pop(context, result);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(tr(widget.item == null ? 'Add item' : 'Edit item')),
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 12),
          child: FilledButton(
            key: const ValueKey('kss-item-done'),
            onPressed: busy ? null : done,
            child: Text(tr('Save')),
          ),
        ),
      ],
    ),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (busy) const LinearProgressIndicator(),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    error!,
                    key: const ValueKey('kss-item-error'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              Text(
                '${tr('Photos')} (${images.length}/$kssItemPhotos)',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final (i, picture) in images.indexed)
                    _PhotoTile(
                      key: ValueKey('kss-item-photo-$i'),
                      picture: picture,
                      first: i == 0,
                      onRemove: busy
                          ? null
                          : () => setState(() => images.removeAt(i)),
                      onFirst: busy || i == 0
                          ? null
                          : () => setState(
                              () => images.insert(0, images.removeAt(i)),
                            ),
                    ),
                  if (images.length < kssItemPhotos)
                    SizedBox(
                      width: 120,
                      height: 120,
                      child: OutlinedButton(
                        key: const ValueKey('kss-item-add-photos'),
                        onPressed: busy ? null : upload,
                        style: OutlinedButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.add_photo_alternate_outlined),
                            const SizedBox(height: 6),
                            Text(tr('Add photos'), textAlign: TextAlign.center),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              ExpansionTile(
                title: Text(tr('Product details (optional)')),
                children: [
                  _languageFields(context, names, 'Product name'),
                  _languageFields(
                    context,
                    descriptions,
                    'Product description',
                    lines: 3,
                  ),
                  TextField(
                    controller: category,
                    decoration: InputDecoration(labelText: tr('Category')),
                  ),
                  TextField(
                    controller: stock,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: tr('Total inventory (blank for unlimited)'),
                    ),
                  ),
                  SwitchListTile(
                    title: Text(tr('Prescription required')),
                    value: prescription,
                    onChanged: (v) => setState(() => prescription = v),
                  ),
                  for (final option in options)
                    ListTile(
                      title: Text(_text(option['name'])),
                      subtitle: Text('${option['price_iqd']} IQD'),
                      trailing: IconButton(
                        onPressed: () => setState(() => options.remove(option)),
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ),
                  TextButton.icon(
                    icon: const Icon(Icons.add),
                    label: Text(tr('Add customization')),
                    onPressed: () async {
                      final name = TextEditingController(),
                          extra = TextEditingController(text: '0');
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (c) => AlertDialog(
                          title: Text(tr('Add customization')),
                          content: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              TextField(
                                controller: name,
                                decoration: InputDecoration(
                                  labelText: tr('Name'),
                                ),
                              ),
                              TextField(
                                controller: extra,
                                keyboardType: TextInputType.number,
                                decoration: InputDecoration(
                                  labelText: tr('Price in IQD'),
                                ),
                              ),
                            ],
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(c, false),
                              child: Text(tr('Back')),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.pop(c, true),
                              child: Text(tr('Add')),
                            ),
                          ],
                        ),
                      );
                      if (ok == true &&
                          name.text.trim().isNotEmpty &&
                          mounted) {
                        setState(
                          () => options.add({
                            'id':
                                'option-${DateTime.now().microsecondsSinceEpoch}',
                            'name': {
                              for (final code in ['en', 'ku', 'ckb', 'ar'])
                                code: name.text.trim(),
                            },
                            'price_iqd': int.tryParse(extra.text) ?? 0,
                          }),
                        );
                      }
                      name.dispose();
                      extra.dispose();
                    },
                  ),
                ],
              ),
              TextField(
                key: const ValueKey('kss-item-price'),
                controller: price,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: tr('Price in IQD (optional)'),
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _PhotoTile extends StatelessWidget {
  const _PhotoTile({
    super.key,
    required this.picture,
    required this.first,
    this.onRemove,
    this.onFirst,
  });
  final String picture;
  final bool first;
  final VoidCallback? onRemove, onFirst;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 120,
    height: 120,
    child: Stack(
      children: [
        Positioned.fill(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: ColoredBox(
              color: const Color(0xfff1f4f9),
              child: kssAdPicture(picture, fit: BoxFit.cover),
            ),
          ),
        ),
        PositionedDirectional(
          top: 4,
          end: 4,
          child: IconButton.filledTonal(
            tooltip: tr('Remove picture'),
            visualDensity: VisualDensity.compact,
            onPressed: onRemove,
            icon: const Icon(Icons.close, size: 18),
          ),
        ),
        PositionedDirectional(
          start: 6,
          bottom: 6,
          child: first
              ? Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text(tr('Main photo')),
                )
              : IconButton.filledTonal(
                  tooltip: tr('Make main photo'),
                  visualDensity: VisualDensity.compact,
                  onPressed: onFirst,
                  icon: const Icon(Icons.star_outline, size: 18),
                ),
        ),
      ],
    ),
  );
}

class _LocationPicker extends StatefulWidget {
  const _LocationPicker({required this.place, required this.onChanged});
  final LatLng? place;
  final ValueChanged<LatLng> onChanged;
  @override
  State<_LocationPicker> createState() => _LocationPickerState();
}

class _LocationPickerState extends State<_LocationPicker> {
  final map = MapController();

  @override
  Widget build(BuildContext context) {
    final place = widget.place;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        key: const ValueKey('kss-app-map'),
        height: 280,
        child: Stack(
          children: [
            FlutterMap(
              mapController: map,
              options: MapOptions(
                initialCenter: place ?? kssMapStart,
                initialZoom: place == null ? 13 : 16,
                minZoom: 4,
                maxZoom: 19,
                onTap: (_, point) => widget.onChanged(point),
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.airlink.isp_os.kss',
                  tileProvider: kssMapTiles,
                  maxNativeZoom: 19,
                ),
                if (place != null)
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: place,
                        width: 44,
                        height: 44,
                        alignment: Alignment.topCenter,
                        child: const Icon(
                          Icons.location_on,
                          size: 44,
                          color: Color(0xffe53935),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
            _osmCredit(context),
          ],
        ),
      ),
    );
  }
}

/// The item's photos; swipe or press the arrows to see the next one.
class _PhotoSlider extends StatefulWidget {
  const _PhotoSlider(this.pictures, {required this.id});
  final List<String> pictures;
  final String id;
  @override
  State<_PhotoSlider> createState() => _PhotoSliderState();
}

class _PhotoSliderState extends State<_PhotoSlider> {
  final pages = PageController();
  int shown = 0;

  @override
  void dispose() {
    pages.dispose();
    super.dispose();
  }

  void go(int by) => pages.animateToPage(
    (shown + by) % widget.pictures.length,
    duration: const Duration(milliseconds: 300),
    curve: Curves.easeOut,
  );

  @override
  Widget build(BuildContext context) {
    final many = widget.pictures.length > 1;
    return AspectRatio(
      aspectRatio: 4 / 3,
      child: ColoredBox(
        color: const Color(0xfff1f4f9),
        child: Stack(
          children: [
            PageView(
              key: ValueKey('kss-item-photos-${widget.id}'),
              controller: pages,
              onPageChanged: (page) => setState(() => shown = page),
              children: [
                for (final picture in widget.pictures)
                  kssAdPicture(picture, fit: BoxFit.contain),
              ],
            ),
            if (many) ...[
              for (final (side, by, icon) in [
                (AlignmentDirectional.centerStart, -1, Icons.chevron_left),
                (AlignmentDirectional.centerEnd, 1, Icons.chevron_right),
              ])
                Align(
                  alignment: side,
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: IconButton.filledTonal(
                      key: ValueKey('kss-item-photo-$by-${widget.id}'),
                      onPressed: () => go(by),
                      icon: Icon(icon),
                    ),
                  ),
                ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 8,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < widget.pictures.length; i++)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        width: i == shown ? 18 : 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: i == shown
                              ? const Color(0xff1f2937)
                              : const Color(0x551f2937),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _OfferBox extends StatelessWidget {
  const _OfferBox({required this.texts, required this.ends});
  final TextEditingController ends;
  final Map<String, TextEditingController> texts;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: const Color(0xfffff4e5),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0xffffc977)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.local_offer_rounded, color: Color(0xffe65100)),
            const SizedBox(width: 8),
            Text(
              tr('Offer (optional)'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ],
        ),
        const SizedBox(height: 4),
        const SizedBox(height: 12),
        _languageFields(context, texts, 'Offer text'),
        TextField(
          key: const ValueKey('kss-app-offer-ends'),
          controller: ends,
          keyboardType: TextInputType.datetime,
          decoration: InputDecoration(
            labelText: tr('Last day of the offer (optional)'),
            hintText: '2027-01-31',
            border: const OutlineInputBorder(),
            filled: true,
            fillColor: Colors.white,
          ),
        ),
      ],
    ),
  );
}

/// The app ids and names a manager can be given.
typedef KssAppChoice = ({String id, String title});

/// KSS office → Apps → Managers: the owner chooses which apps each manager
/// runs. Assignments work for every app type.
class KssManagersPanel extends StatefulWidget {
  const KssManagersPanel({
    super.key,
    required this.client,
    required this.apps,
    this.prepareApps,
  });
  final ZosClient client;
  final List<KssAppChoice> apps;
  final Future<bool> Function()? prepareApps;
  @override
  State<KssManagersPanel> createState() => _KssManagersPanelState();
}

class _KssManagersPanelState extends State<KssManagersPanel>
    with LanguageRebuild {
  List<Map<String, dynamic>>? managers;
  Map<String, List<String>> given = {};
  int version = 0;
  bool busy = false;
  String? error, saved;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final staff = await widget.client.call('/zos/staff');
      final data = await widget.client.call('/zos/kss/apps/managers');
      if (!mounted) return;
      setState(() {
        managers = [
          for (final row in staff['staff'] as List)
            if (row['role'] == 'manager') _map(row),
        ];
        given = {
          for (final entry in _map(data['managers']).entries)
            entry.key: [for (final id in entry.value as List) '$id'],
        };
        version = (data['version'] as num).toInt();
      });
    } catch (_) {
      if (mounted) {
        setState(() => error = tr('The managers could not be loaded.'));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> choose(Map<String, dynamic> manager) async {
    final id = '${manager['id']}';
    final picked = {...?given[id]};
    final result = await showDialog<Set<String>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: Text(
            tr('Apps for {name}').replaceAll('{name}', '${manager['name']}'),
          ),
          content: SizedBox(
            width: 420,
            child: widget.apps.isEmpty
                ? Text(tr('No apps yet.'))
                : ListView(
                    shrinkWrap: true,
                    children: [
                      for (final app in widget.apps)
                        CheckboxListTile(
                          key: ValueKey('kss-manager-app-${app.id}'),
                          value: picked.contains(app.id),
                          title: Text(app.title),
                          onChanged: (on) => setDialog(
                            () => on == true
                                ? picked.add(app.id)
                                : picked.remove(app.id),
                          ),
                        ),
                    ],
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('Cancel')),
            ),
            FilledButton(
              key: const ValueKey('kss-manager-apps-done'),
              onPressed: () => Navigator.pop(context, picked),
              child: Text(tr('Save')),
            ),
          ],
        ),
      ),
    );
    if (result == null || !mounted) return;
    final known = {for (final app in widget.apps) app.id};
    final next = {
      for (final entry in given.entries)
        entry.key: [
          for (final app in entry.value)
            if (known.contains(app)) app,
        ],
      id: [
        for (final app in widget.apps)
          if (result.contains(app.id)) app.id,
      ],
    }..removeWhere((_, apps) => apps.isEmpty);
    setState(() {
      busy = true;
      error = null;
      saved = null;
    });
    try {
      if (widget.prepareApps != null && !await widget.prepareApps!()) return;
      final data = await widget.client.call(
        '/zos/kss/apps/managers',
        method: 'PUT',
        body: {'managers': next, 'version': version},
      );
      if (!mounted) return;
      setState(() {
        given = {
          for (final entry in _map(data['managers']).entries)
            entry.key: [for (final app in entry.value as List) '$app'],
        };
        version = (data['version'] as num).toInt();
        saved = tr(
          'Saved. The manager sees these apps after signing in again.',
        );
      });
    } catch (e) {
      if (mounted) setState(() => error = _problem(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = managers;
    final names = {for (final app in widget.apps) app.id: app.title};
    return Card(
      key: const ValueKey('kss-managers'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.manage_accounts_outlined),
                const SizedBox(width: 8),
                Text(
                  tr('Managers'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              tr(
                'Assign any app to one or more managers. Add manager accounts in Accounts.',
              ),
            ),
            const SizedBox(height: 8),
            if (busy) const LinearProgressIndicator(),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (saved != null) Text(saved!),
            if (list != null && list.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  tr('No manager accounts yet. Add one in Accounts.'),
                ),
              ),
            if (list != null)
              for (final manager in list)
                Padding(
                  key: ValueKey('kss-manager-${manager['id']}'),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const CircleAvatar(child: Icon(Icons.person_outline)),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              '${manager['name']} · ${manager['username']}'
                              '${manager['status'] == 'stopped' ? ' · ${tr('Stopped')}' : ''}',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      LayoutBuilder(
                        builder: (context, constraints) => Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            if ((given['${manager['id']}'] ?? const []).isEmpty)
                              Text(tr('No apps'))
                            else
                              for (final app in given['${manager['id']}']!)
                                if (names[app] != null)
                                  ConstrainedBox(
                                    constraints: BoxConstraints(
                                      maxWidth: constraints.maxWidth,
                                    ),
                                    child: Chip(
                                      visualDensity: VisualDensity.compact,
                                      label: Text(
                                        names[app]!,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: OutlinedButton.icon(
                          key: ValueKey('kss-manager-choose-${manager['id']}'),
                          onPressed: busy ? null : () => choose(manager),
                          icon: const Icon(Icons.checklist_rounded),
                          label: Text(tr('Choose apps')),
                        ),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

/// KSS office → Apps: the whole app list for the owner, or only the apps a
/// manager was given, to edit app details and available items.
const kssBusinessFields = [
  'details',
  'phone',
  'whatsapp',
  'address',
  'lat',
  'lng',
  'offer_text',
  'offer_ends',
];

class KssAppsPage extends StatefulWidget {
  const KssAppsPage({super.key, required this.client, required this.defaults});
  final ZosClient client;
  final List<WorkspaceAppDefinition> defaults;
  @override
  State<KssAppsPage> createState() => _KssAppsPageState();
}

class _KssAppsPageState extends State<KssAppsPage> with LanguageRebuild {
  Map<String, dynamic>? mine;
  bool failed = false;
  String? editError, editing;
  Timer? panelRefresh;
  bool loading = false;

  @override
  void initState() {
    super.initState();
    load();
    panelRefresh = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mine?['owner'] == false &&
          editing == null &&
          ModalRoute.of(context)?.isCurrent != false) {
        load();
      }
    });
  }

  @override
  void dispose() {
    panelRefresh?.cancel();
    super.dispose();
  }

  Future<void> load() async {
    if (loading || !mounted) return;
    loading = true;
    setState(() => failed = false);
    try {
      final data = await widget.client.call('/zos/kss/apps/mine');
      if (mounted) {
        setState(() {
          mine = _map(data);
          editError = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          failed = mine == null;
          if (mine != null) editError = tr('The app list could not be loaded.');
        });
      }
    } finally {
      loading = false;
    }
  }

  String title(Map<String, dynamic> app) {
    final own = _text(app['name']);
    if (own.isNotEmpty) return own;
    final known = widget.defaults
        .where((d) => d.id == '${app['id']}')
        .firstOrNull;
    return known == null ? '${app['id']}' : tr(known.name);
  }

  Future<void> editApp(Map<String, dynamic> app) async {
    if (editing != null) return;
    final id = '${app['id']}';
    setState(() {
      editing = id;
      editError = null;
    });
    try {
      final current = await widget.client.call('/zos/kss/apps/$id/manage');
      if (!mounted) return;
      final result = await Navigator.of(context).push<Map<String, dynamic>>(
        MaterialPageRoute(
          builder: (_) => KssAppEditor(
            app: _map(current['app']),
            base: widget.defaults.where((a) => a.id == id).firstOrNull,
            managerEditing: true,
            saveApp: (details) async {
              await widget.client.call(
                '/zos/kss/apps/$id/manage',
                method: 'PUT',
                body: {
                  for (final key in [
                    'name',
                    'description',
                    ...kssBusinessFields,
                    'icon',
                    'icon_image',
                    'cover_image',
                    'illustration',
                    'color',
                    'link',
                  ])
                    key: details[key],
                  'version': current['version'],
                },
              );
            },
          ),
        ),
      );
      if (result != null && mounted) await load();
    } catch (e) {
      if (mounted) setState(() => editError = _problem(e));
    } finally {
      if (mounted) setState(() => editing = null);
    }
  }

  Future<void> addApp(List<Map<String, dynamic>> sections) async {
    if (editing != null || sections.isEmpty) return;
    setState(() {
      editing = 'new';
      editError = null;
    });
    try {
      final result = await Navigator.of(context).push<Map<String, dynamic>>(
        MaterialPageRoute(
          builder: (_) => KssAppEditor(
            managerEditing: true,
            sections: sections,
            saveApp: (details) async {
              await widget.client.call(
                '/zos/kss/apps',
                method: 'POST',
                body: {
                  for (final key in [
                    'name',
                    'description',
                    ...kssBusinessFields,
                    'icon',
                    'icon_image',
                    'cover_image',
                    'illustration',
                    'color',
                    'link',
                    'mode',
                    'parent',
                  ])
                    key: details[key],
                },
              );
            },
          ),
        ),
      );
      if (result != null && mounted) await load();
    } finally {
      if (mounted) setState(() => editing = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = mine;
    if (failed) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(tr('The app list could not be loaded.')),
            TextButton(onPressed: load, child: Text(tr('Try again'))),
          ],
        ),
      );
    }
    if (data == null) return const Center(child: CircularProgressIndicator());
    final apps = [for (final app in data['apps'] as List) _map(app)];
    final orders = PositionedDirectional(
      end: 24,
      bottom: 24,
      child: KssOrdersButton(
        client: widget.client,
        titles: {for (final app in apps) '${app['id']}': title(app)},
      ),
    );
    if (data['owner'] == true) {
      return Stack(
        children: [
          Positioned.fill(
            child: KssOwnerDashboard(
              client: widget.client,
              catalogBuilder: (_) => KssAppsAdmin(
                client: widget.client,
                defaults: widget.defaults,
              ),
            ),
          ),
          orders,
        ],
      );
    }
    return managerApps(apps);
  }

  Widget managerApps(List<Map<String, dynamic>> apps) {
    final canCreate = mine?['can_create'] == true;
    final sections = [
      for (final s in mine?['sections'] as List? ?? const []) _map(s),
    ];
    return KssManagerDashboard(
      client: widget.client,
      apps: apps,
      title: title,
      error: editError,
      busy: editing != null,
      onRefresh: load,
      toolbar: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          if (canCreate)
            FilledButton.icon(
              key: const ValueKey('kss-manager-add-app'),
              onPressed: editing == null && sections.isNotEmpty
                  ? () => addApp(sections)
                  : null,
              icon: const Icon(Icons.add),
              label: Text(tr('Add app')),
            ),
          if (mine?['can_withdraw'] == true)
            OutlinedButton.icon(
              key: const ValueKey('kss-manager-withdrawals'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    appBar: AppBar(title: Text(tr('Cash withdrawals'))),
                    body: KssCashWithdrawals(client: widget.client),
                  ),
                ),
              ),
              icon: const Icon(Icons.qr_code_scanner),
              label: Text(tr('Cash withdrawals')),
            ),
          IconButton(
            key: const ValueKey('kss-my-apps-refresh'),
            tooltip: tr('Refresh'),
            onPressed: editing == null ? load : null,
            icon: const Icon(Icons.refresh),
          ),
          OutlinedButton.icon(
            key: const ValueKey('kss-orders-office'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => KssOrdersOffice(
                  client: widget.client,
                  titles: {for (final app in apps) '${app['id']}': title(app)},
                ),
              ),
            ),
            icon: const Icon(Icons.receipt_long_outlined),
            label: Text(tr('All assigned orders')),
          ),
          if (canCreate && sections.isEmpty)
            Text(tr('Ask the owner to add a section first.')),
        ],
      ),
      actions: (app, module) => [
        if (module == 'shop')
          OutlinedButton.icon(
            key: ValueKey('kss-my-app-view-${app['id']}'),
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              showDragHandle: true,
              builder: (context) => SafeArea(
                child: SizedBox(
                  height: MediaQuery.sizeOf(context).height * .7,
                  child: ListView(
                    padding: const EdgeInsets.all(24),
                    children: [
                      KssLogoImage(
                        '${app['icon_image'] ?? ''}',
                        size: 72,
                        fallback: Icons.storefront_rounded,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        title(app),
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      for (final key in [
                        'description',
                        'details',
                        'address',
                        'offer_text',
                      ])
                        if (_text(app[key]).isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Text(_text(app[key])),
                          ),
                      for (final key in ['phone', 'whatsapp', 'link'])
                        if ('${app[key] ?? ''}'.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: SelectableText(
                              '${tr(key == 'phone'
                                  ? 'Phone'
                                  : key == 'whatsapp'
                                  ? 'WhatsApp'
                                  : 'Link')}: ${app[key]}',
                            ),
                          ),
                    ],
                  ),
                ),
              ),
            ),
            icon: const Icon(Icons.storefront_outlined),
            label: Text(tr('View shop')),
          ),
        if (module == 'shop' && app['scope'] == 'app')
          OutlinedButton.icon(
            key: ValueKey('kss-my-app-edit-${app['id']}'),
            onPressed: editing == null ? () => editApp(app) : null,
            icon: const Icon(Icons.edit_outlined),
            label: Text(tr('Edit app')),
          ),
        if (module == 'services' && app['scope'] == 'app')
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => Scaffold(
                  appBar: AppBar(title: Text(tr('Mini-app management'))),
                  body: KssServicesAdmin(
                    client: widget.client,
                    appId: '${app['id']}',
                  ),
                ),
              ),
            ),
            icon: const Icon(Icons.tune),
            label: Text(tr('Mini-app management')),
          ),
        if (module == 'flights' &&
            app['mode'] == 'flights' &&
            app['scope'] == 'app')
          FilledButton.icon(
            key: ValueKey('kss-my-flight-orders-${app['id']}'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => Scaffold(
                  appBar: AppBar(title: Text(tr('Flight orders'))),
                  body: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: KssFlightsAdmin(
                      client: widget.client,
                      managerMode: true,
                      appId: '${app['id']}',
                    ),
                  ),
                ),
              ),
            ),
            icon: const Icon(Icons.airplane_ticket_outlined),
            label: Text(tr('Flight orders')),
          ),
        if (module == 'items' && app['mode'] == 'items') ...[
          FilledButton.icon(
            key: ValueKey('kss-my-app-add-item-${app['id']}'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => KssItemsAdmin(
                  client: widget.client,
                  appId: '${app['id']}',
                  title: title(app),
                  addOnOpen: true,
                ),
              ),
            ),
            icon: const Icon(Icons.add),
            label: Text(tr('Add item')),
          ),
          OutlinedButton.icon(
            key: ValueKey('kss-my-app-items-${app['id']}'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => KssItemsAdmin(
                  client: widget.client,
                  appId: '${app['id']}',
                  title: title(app),
                ),
              ),
            ),
            icon: const Icon(Icons.inventory_2_outlined),
            label: Text(tr('Manage items')),
          ),
        ],
      ],
    );
  }
}
