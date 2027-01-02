import 'package:flutter/material.dart';
import 'badini_localizations.dart';
import 'package:zos/zos.dart';

import 'api.dart';
import 'airlink_promotions.dart';
import 'airlink_advertisements.dart';
import 'app_workspace.dart';
import 'app_language.dart';
import 'kss_ads.dart';
import 'kss_apps.dart';
import 'kss_splash.dart';

/// KSS is the project that contains Transport and the other service apps.
/// It has its own addresses and sign-ins,
/// separate from AirLink OS:
/// - /KSS: the business app launcher,
/// - /KSS/manage: KSS sections, apps, items and accounts,
/// - /KSS/office: the Transport office (owner, managers, view only),
/// - /KSS/customer: the customer app launcher,
/// - /KSS/customer/zos: the Transport customer phone page,
/// - /KSS/driver: the driver phone page,
/// - /KSS/bus?key=…: the bus driver's phone sends the bus GPS.
/// Any letter case works.
ZosPart? zosPartFor(Uri uri) {
  // KSS lives at /KSS; /KSS is its old address and still opens the same page.
  final path = uri.path
      .toLowerCase()
      .replaceFirst(RegExp(r'/+$'), '')
      .replaceFirst(RegExp(r'^/kss(?=/|$)'), '/zos');
  return switch (path) {
    '/zos' ||
    '/zos/manage' ||
    '/zos/office' ||
    '/zos/airlink-company' => ZosPart.office,
    '/zos/customer' ||
    '/zos/customer/zos' ||
    '/zos/customer/airlink-company' => ZosPart.customer,
    '/zos/driver' => ZosPart.driver,
    // The owner's admin panel: /admin or /KSS/admin.
    '/admin' || '/zos/admin' => ZosPart.admin,
    '/zos/bus' => ZosPart.bus,
    _ => null,
  };
}

/// [app] for this address, opening with the five-second KSS ad
/// (kss_splash.dart) on the KSS home and customer pages.
/// The KSS office (/KSS/manage, /KSS/office) and the TV screen skip it.
Widget? withKssOpeningAd(Uri uri, Widget? app) {
  if (app is! KssWorkspace) return app;
  final path = uri.path.toLowerCase().replaceFirst(RegExp(r'/+$'), '');
  if (path.endsWith('/manage') || path.endsWith('/office')) return app;
  final preview = kssSplashPreview(uri);
  if (preview == 0) return const KssSplashGallery();
  return KssSplashGate(design: preview ?? kssSplashDesign, child: app);
}

/// The KSS app for this address, or null to open AirLink OS.
Widget? zosAppFor(Uri uri) {
  final path = uri.path.toLowerCase().replaceFirst(RegExp(r'/+$'), '');
  final airlink = path.endsWith('/airlink-company');
  final part = zosPartFor(uri);
  if (part == null) return null;
  // /KSS?screen: the ads full screen, for a TV.
  if (uri.queryParameters.containsKey('screen') &&
      RegExp(r'^/(kss|zos)$').hasMatch(path)) {
    return const KssAdScreen();
  }
  if (part == ZosPart.office) {
    final isOffice = uri.path
        .toLowerCase()
        .replaceFirst(RegExp(r'/+$'), '')
        .endsWith('/office');
    return KssWorkspace(
      homePath: '/KSS',
      initialManagement: path.endsWith('/manage'),
      managementBuilder: (_) => const ZosWebApp(
        part: ZosPart.office,
        embedded: true,
        management: true,
      ),
      defaults: workspaceApps,
      serviceBuilders: kssRideBuilders(),
      initialSectionId: uri.queryParameters['section'],
      initialAppId: airlink
          ? 'airlink-company'
          : isOffice
          ? 'zos'
          : uri.queryParameters['app'],
      banner: kssAdBanner,
      appBuilders: {
        'airlink-company': (_) => const AirLinkPromotions(),
        'zos': (_) => const ZosWebApp(part: ZosPart.office, embedded: true),
      },
    );
  }
  if (part == ZosPart.customer) {
    return zosCustomerWorkspace(
      openApp: uri.queryParameters['app'],
      openSection: uri.queryParameters['section'],
      openAirLink: airlink,
      openZos: uri.path
          .toLowerCase()
          .replaceFirst(RegExp(r'/+$'), '')
          .endsWith('/customer/zos'),
    );
  }
  return ZosWebApp(part: part, linkKey: uri.queryParameters['key']);
}

/// Shared by the customer web address and the dedicated mobile entrypoint.
/// The customer's existing token store stays with the KSS customer app.
KssWorkspace zosCustomerWorkspace({
  bool openZos = false,
  bool openAirLink = false,
  String? openApp,
  String? openSection,
  ZosStore? store,
}) => KssWorkspace(
  homePath: '/KSS/customer',
  store: store,
  serviceBuilders: kssRideBuilders(store: store),
  headline: 'Your everyday services.',
  footer: 'More services are coming soon.',
  defaults: customerWorkspaceApps,
  banner: kssAdBanner,
  initialSectionId: openSection,
  initialAppId: openAirLink
      ? 'airlink-company'
      : openZos
      ? 'zos'
      : openApp,
  appBuilders: {
    'airlink-company': (_) => const AirLinkPromotions(),
    'zos': (_) =>
        ZosWebApp(part: ZosPart.customer, store: store, embedded: true),
  },
);

Map<String, WidgetBuilder> kssRideBuilders({ZosStore? store}) => {
  'taxi': (_) => ZosWebApp(
    part: ZosPart.customer,
    store: store,
    embedded: true,
    initialRide: CustomerRide.taxi,
    taxiu: true,
  ),
  'bus': (_) => ZosWebApp(
    part: ZosPart.customer,
    store: store,
    embedded: true,
    initialRide: CustomerRide.bus,
  ),
};

/// The sliding ads above the app tiles. Its button opens the chosen app.
Widget kssAdBanner(ValueChanged<String> openApp) =>
    KssAdBanner(onOpenApp: openApp);

class ZosWebApp extends StatefulWidget {
  const ZosWebApp({
    super.key,
    required this.part,
    this.linkKey,
    this.store,
    this.embedded = false,
    this.management = false,
    this.initialRide,
    this.taxiu = false,
  });
  final ZosPart part;
  final ZosStore? store;

  /// Workspace content shares the host navigator so its toolbar remains
  /// accessible. Standalone driver and bus entries keep their own app.
  final bool embedded;
  final bool management;
  final CustomerRide? initialRide;
  final bool taxiu;

  /// The bus GPS link key, for /KSS/bus only.
  final String? linkKey;

  @override
  State<ZosWebApp> createState() => _ZosWebAppState();
}

class _ZosWebAppState extends State<ZosWebApp> {
  // One sign-in per part, kept in the browser.
  late final client = ZosClient(
    storageKey: 'zos.${widget.part.name}',
    base: Api.base,
    store: widget.store,
  );

  // The language picked in KSS is kept with the AirLink OS one.
  void pick(ZosLanguage value) => setAppLanguage(
    AppLanguage.values.firstWhere(
      (item) => item.code == value.code,
      orElse: () => AppLanguage.english,
    ),
  );

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<AppLanguage>(
    valueListenable: appLanguage,
    builder: (context, language, _) {
      final zosLanguage = ZosLanguage.fromCode(language.code);
      final page = switch (widget.part) {
        ZosPart.office => ZosOffice(
          client: client,
          language: zosLanguage,
          onLanguageChanged: pick,
          managementOnly: widget.management,
          advertisementsBuilder: widget.management
              ? (_) => AirLinkAdvertisements(client: client)
              : null,
          appsBuilder: widget.management
              ? (_) => KssAppsPage(client: client, defaults: workspaceApps)
              : null,
        ),
        ZosPart.admin => ZosOffice(
          client: client,
          adminOnly: true,
          language: zosLanguage,
          onLanguageChanged: pick,
          advertisementsBuilder: (_) => AirLinkAdvertisements(client: client),
          appsBuilder: (_) =>
              KssAppsPage(client: client, defaults: workspaceApps),
        ),
        ZosPart.customer => ZosCustomerApp(
          client: client,
          taxiu: widget.taxiu,
          initialRide: widget.initialRide,
          autoLocate: widget.initialRide == CustomerRide.taxi,
          lockRide: widget.initialRide != null,
          language: zosLanguage,
          onLanguageChanged: pick,
        ),
        ZosPart.driver => ZosDriverApp(
          client: client,
          language: zosLanguage,
          onLanguageChanged: pick,
        ),
        ZosPart.bus => ZosBusApp(
          client: client,
          linkKey: widget.linkKey,
          language: zosLanguage,
          onLanguageChanged: pick,
        ),
      };
      final content = ZosMapsEndpoint(base: client.base, child: page);
      if (widget.embedded) return content;
      return ValueListenableBuilder<Brightness>(
        valueListenable: zosAppearance,
        builder: (context, brightness, _) => MaterialApp(
          theme: zosTheme(brightness),
          builder: (_, child) =>
              ZosMapsEndpoint(base: client.base, child: child!),
          title: widget.part == ZosPart.admin
              ? '${tr('Admin panel')} · KSS'
              : '${tr('Transport')} · KSS',
          debugShowCheckedModeBanner: false,
          // Arabic layout direction with dedicated Badini control translations.
          locale: Locale(language.rtl ? 'ar' : 'en'),
          supportedLocales: const [Locale('en'), Locale('ar')],
          localizationsDelegates: [
            ZosLanguageDelegate(zosLanguage),
            ...zosLocalizations(language == AppLanguage.badini),
          ],
          home: ZosLanguageControls(visible: false, child: content),
        ),
      );
    },
  );
}
