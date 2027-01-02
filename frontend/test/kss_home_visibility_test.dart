import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zos/zos.dart';
import 'package:airlink_isp_os/app_language.dart';
import 'package:airlink_isp_os/app_workspace.dart';
import 'package:airlink_isp_os/kss_apps.dart';
import 'package:airlink_isp_os/kss_design.dart';
import 'package:airlink_isp_os/kss_home.dart';
import 'package:airlink_isp_os/kss_owner.dart';
import 'package:airlink_isp_os/kss_session.dart';

List<Map<String, dynamic>> catalog() => [
  {
    'id': 'section-airlink',
    'mode': 'section',
    'name': {'en': 'Internet Companies'},
  },
  {
    'id': 'airlink-company',
    'mode': 'built-in',
    'parent': 'section-airlink',
    'name': {'en': 'AirLink Company'},
  },
  {
    'id': 'section-shops',
    'mode': 'section',
    'name': {'en': 'Shops'},
  },
  {
    'id': 'shop',
    'mode': 'items',
    'parent': 'section-shops',
    'name': {'en': 'My Shop'},
  },
  {
    'id': 'disabled',
    'mode': 'soon',
    'parent': 'section-shops',
    'name': {'en': 'Disabled'},
    'hidden': true,
  },
];
Map<String, dynamic> settings() => {
  'version': 0,
  'home_visibility': <String, dynamic>{},
  'default_banner': false,
  'languages': ['en', 'ku', 'ckb', 'ar'],
  'shortcuts': [
    {
      'id': 'internet',
      'action': 'app',
      'app_id': 'airlink-company',
      'name': {'en': 'Internet'},
      'illustration': 5,
    },
    {
      'id': 'shops',
      'action': 'section',
      'app_id': 'section-shops',
      'name': {'en': 'Shops'},
      'illustration': 6,
    },
  ],
  'popular': ['internet', 'shops'],
};

void main() {
  for (final width in [320.0, 1280.0]) {
    for (final language in AppLanguage.values) {
      testWidgets(
        'owner saves and reloads Home choices at $width in ${language.code}',
        (tester) async {
          tester.view.physicalSize = Size(width, 950);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          appLanguage.value = language;
          addTearDown(() => appLanguage.value = AppLanguage.english);
          var stored = settings(), saves = 0;
          final client = ZosClient(
            storageKey: 'owner',
            store: MemoryStore(),
            client: MockClient((request) async {
              Object data;
              if (request.url.path.endsWith('/apps/manage')) {
                data = {'apps': catalog(), 'version': 1};
              } else if (request.method == 'PUT') {
                final draft = kssMap(jsonDecode(request.body));
                expect(draft['version'], stored['version']);
                stored = {...draft, 'version': (draft['version'] as int) + 1};
                saves++;
                data = stored;
              } else {
                data = stored;
              }
              return http.Response(jsonEncode(data), 200);
            }),
          );
          Future<void> pump() async {
            await tester.pumpWidget(
              MaterialApp(
                theme: kssTheme(Brightness.light),
                home: Directionality(
                  textDirection: language.rtl
                      ? TextDirection.rtl
                      : TextDirection.ltr,
                  child: Scaffold(body: KssShellSettings(client: client)),
                ),
              ),
            );
            await tester.pumpAndSettle();
          }

          await pump();
          final section = find.byKey(
            const ValueKey('home-visibility-section-shops'),
          );
          final app = find.byKey(const ValueKey('home-visibility-shop'));
          final disabled = find.byKey(
            const ValueKey('home-visibility-disabled'),
          );
          expect(tester.widget<SwitchListTile>(section).value, isTrue);
          expect(tester.widget<SwitchListTile>(app).value, isFalse);
          expect(tester.widget<SwitchListTile>(disabled).onChanged, isNull);
          await tester.ensureVisible(section);
          await tester.tap(section);
          await tester.pumpAndSettle();
          await tester.ensureVisible(app);
          await tester.tap(app);
          await tester.pumpAndSettle();
          expect(saves, 0);
          final save = find.byKey(const ValueKey('save-home-layout'));
          await tester.ensureVisible(save);
          await tester.tap(save);
          await tester.pumpAndSettle();
          expect(saves, 1);
          expect(stored['home_visibility'], {
            'section-shops': false,
            'shop': true,
          });
          await tester.pumpWidget(const SizedBox());
          await pump();
          expect(tester.widget<SwitchListTile>(section).value, isFalse);
          expect(tester.widget<SwitchListTile>(app).value, isTrue);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
          client.client.close();
        },
      );
    }
  }

  testWidgets('failed save preserves Home choices for retry', (tester) async {
    var saved = settings(), attempts = 0;
    final client = ZosClient(
      storageKey: 'owner',
      store: MemoryStore(),
      client: MockClient((request) async {
        if (request.url.path.endsWith('/apps/manage')) {
          return http.Response(jsonEncode({'apps': catalog()}), 200);
        }
        if (request.method == 'PUT') {
          if (++attempts == 1) {
            return http.Response('{"detail":"Connection unavailable"}', 503);
          }
          saved = {...kssMap(jsonDecode(request.body)), 'version': 1};
        }
        return http.Response(jsonEncode(saved), 200);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: KssShellSettings(client: client)),
      ),
    );
    await tester.pumpAndSettle();
    final app = find.byKey(const ValueKey('home-visibility-shop'));
    await tester.ensureVisible(app);
    await tester.tap(app);
    await tester.pumpAndSettle();
    final save = find.byKey(const ValueKey('save-home-layout'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(app).value, isTrue);
    expect(saved['home_visibility'], isEmpty);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(saved['home_visibility'], {'shop': true});
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    client.client.close();
  });

  testWidgets(
    'Home hides chosen entries, adds app shortcuts and leaves All apps intact',
    (tester) async {
      tester.view.physicalSize = const Size(390, 950);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final ready = KssCatalog.from(
        workspaceApps,
        catalog(),
        home: '/KSS/customer',
      );
      final account = KssSession(
        client: ZosClient(
          storageKey: 'customer',
          store: MemoryStore(),
          client: MockClient((_) async => http.Response('{}', 200)),
        ),
      );
      account.user = {
        'preferences': {
          'shortcuts': ['internet', 'shops'],
        },
      };
      final opened = <String>[];
      final cfg = {
        ...settings(),
        'home_visibility': {
          'section-shops': false,
          'airlink-company': false,
          'shop': true,
        },
      };
      await tester.pumpWidget(
        MaterialApp(
          theme: kssTheme(Brightness.light),
          home: Scaffold(
            body: KssHome(
              apps: ready.apps,
              sections: ready.sections,
              appSections: ready.appSections,
              config: cfg,
              session: account,
              onOpenApp: opened.add,
              onSection: (_) {},
              onService: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('kss-home-service-shops')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('kss-home-service-section-shops')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('kss-home-service-internet')),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('kss-home-airlink')), findsNothing);
      expect(find.text('Popular Services'), findsNothing);
      expect(
        tester
            .widget<KssPromotionalCarousel>(find.byType(KssPromotionalCarousel))
            .hiddenApps,
        contains('airlink-company'),
      );
      final tile = find.byKey(const ValueKey('kss-home-service-home-app-shop'));
      expect(tile, findsOneWidget);
      await tester.ensureVisible(tile);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(opened, ['shop']);
      account.show(1);
      await tester.pumpAndSettle();
      expect(find.text('AirLink Company'), findsWidgets);
      expect(find.text('My Shop'), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      account.dispose();
    },
  );
}
