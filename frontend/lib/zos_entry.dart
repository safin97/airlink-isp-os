import 'package:flutter/material.dart';
import 'badini_localizations.dart';
import 'package:zos/zos.dart';

import 'api.dart';
import 'airlink_promotions.dart';
import 'airlink_advertisements.dart';
import 'app_workspace.dart';
import 'app_language.dart';

/// KSS is the project that contains Transport and the other service apps.
/// It has its own addresses and sign-ins,
/// separate from AirLink OS:
/// - /KSS: the business app launcher,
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
    '/zos' || '/zos/office' || '/zos/airlink-company' => ZosPart.office,
    '/zos/customer' ||
    '/zos/customer/zos' ||
    '/zos/customer/airlink-company' => ZosPart.customer,
    '/zos/driver' => ZosPart.driver,
    '/zos/bus' => ZosPart.bus,
    _ => null,
  };
}

/// The KSS app for this address, or null to open AirLink OS.
Widget? zosAppFor(Uri uri) {
  final path = uri.path.toLowerCase().replaceFirst(RegExp(r'/+$'), '');
  final airlink = path.endsWith('/airlink-company');
  final part = zosPartFor(uri);
  if (part == null) return null;
  if (part == ZosPart.office) {
    final isOffice = uri.path
        .toLowerCase()
        .replaceFirst(RegExp(r'/+$'), '')
        .endsWith('/office');
    return AppWorkspace(
      initialAppId: airlink
          ? 'airlink-company'
          : isOffice
          ? 'zos'
          : null,
      appBuilders: {
        'airlink-company': (_) => const AirLinkPromotions(),
        'zos': (_) => const ZosWebApp(part: ZosPart.office, embedded: true),
      },
    );
  }
  if (part == ZosPart.customer) {
    return zosCustomerWorkspace(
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
AppWorkspace zosCustomerWorkspace({
  bool openZos = false,
  bool openAirLink = false,
  ZosStore? store,
}) => AppWorkspace(
  homePath: '/KSS/customer',
  headline: 'Your everyday services.',
  footer: 'More services are coming soon.',
  apps: customerWorkspaceApps,
  initialAppId: openAirLink
      ? 'airlink-company'
      : openZos
      ? 'zos'
      : null,
  appBuilders: {
    'airlink-company': (_) => const AirLinkPromotions(),
    'zos': (_) =>
        ZosWebApp(part: ZosPart.customer, store: store, embedded: true),
  },
);

class ZosWebApp extends StatefulWidget {
  const ZosWebApp({
    super.key,
    required this.part,
    this.linkKey,
    this.store,
    this.embedded = false,
  });
  final ZosPart part;
  final ZosStore? store;

  /// Workspace content shares the host navigator so its toolbar remains
  /// accessible. Standalone driver and bus entries keep their own app.
  final bool embedded;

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
      final content = switch (widget.part) {
        ZosPart.office => ZosOffice(
          client: client,
          language: zosLanguage,
          onLanguageChanged: pick,
          advertisementsBuilder: (_) => AirLinkAdvertisements(client: client),
        ),
        ZosPart.customer => ZosCustomerApp(
          client: client,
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
      if (widget.embedded) return content;
      return ValueListenableBuilder<Brightness>(
        valueListenable: zosAppearance,
        builder: (context, brightness, _) => MaterialApp(
          theme: zosTheme(brightness),
          title: '${tr('Transport')} · KSS',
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
