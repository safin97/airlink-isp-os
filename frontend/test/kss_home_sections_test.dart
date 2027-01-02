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
import 'package:airlink_isp_os/kss_session.dart';

void main() {
  List<Map<String, dynamic>> catalogRows() => [
    for (final app in workspaceApps)
      {'id': 'section-${app.id}', 'mode': 'section', 'source_app': app.id},
    {'id': 'section-hidden', 'mode': 'section', 'hidden': true},
    {'id': 'section-disabled', 'mode': 'section', 'active': false},
  ];

  final config = {
    'default_banner': false,
    'shortcuts': [
      {
        'id': 'wallet',
        'name': {'en': 'Wallet'},
        'action': 'wallet',
      },
      {
        'id': 'apps',
        'name': {'en': 'More Apps'},
        'action': 'apps',
      },
      {
        'id': 'food',
        'name': {'en': 'Food'},
        'action': 'section',
        'app_id': 'section-restaurant',
      },
      {
        'id': 'duplicate-food',
        'name': {'en': 'Duplicate food'},
        'action': 'section',
        'app_id': 'section-restaurant',
      },
      {
        'id': 'hidden',
        'name': {'en': 'Hidden'},
        'action': 'section',
        'app_id': 'section-hidden',
      },
    ],
  };

  KssSession session(List<String> chosen) =>
      KssSession(
          client: ZosClient(
            storageKey: 'zos.customer',
            store: MemoryStore()..write('zos.customer', 'fixture-customer'),
            client: MockClient((request) async {
              expect(request.method, 'GET');
              return http.Response(
                jsonEncode({
                  'id': 'customer',
                  'preferences': {'shortcuts': chosen},
                  'config': {'enabled': false},
                }),
                200,
                headers: {'content-type': 'application/json'},
              );
            }),
          ),
        )
        ..user = {
          'id': 'customer',
          'preferences': {'shortcuts': chosen},
        };

  Future<void> pumpHome(
    WidgetTester tester,
    KssSession account,
    List<Map<String, dynamic>> rows,
    List<String?> opened,
  ) async {
    final catalog = KssCatalog.from(workspaceApps, rows, home: '/KSS/customer');
    await tester.pumpWidget(
      MaterialApp(
        theme: kssTheme(Brightness.light),
        home: Directionality(
          textDirection: appLanguage.value.rtl
              ? TextDirection.rtl
              : TextDirection.ltr,
          child: Scaffold(
            body: KssHome(
              apps: catalog.apps,
              sections: catalog.sections,
              appSections: const {},
              config: config,
              session: account,
              onOpenApp: (_) => fail('A section must open its app list.'),
              onSection: opened.add,
              onService: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Home services show the saved section logo and retain navigation',
    (tester) async {
      final rows = catalogRows();
      rows.first['icon_image'] = '/api/zos/airlink/assets/section-logo';
      final account = session([]);
      final opened = <String?>[];
      await pumpHome(tester, account, rows, opened);
      final tile = find.byKey(
        const ValueKey('kss-home-service-section-airlink-company'),
      );
      final logo = find.descendant(
        of: tile,
        matching: find.byType(KssLogoImage),
      );
      expect(
        tester.widget<KssLogoImage>(logo).source,
        rows.first['icon_image'],
      );
      await tester.ensureVisible(tile);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(opened, ['section-airlink-company']);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      account.dispose();
    },
  );

  for (final language in AppLanguage.values) {
    for (final width in [320.0, 1280.0]) {
      testWidgets(
        'all 14 sections open from Services at $width in ${language.code}',
        (tester) async {
          tester.view.physicalSize = Size(width, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          appLanguage.value = language;
          addTearDown(() => appLanguage.value = AppLanguage.english);
          final account = session(['wallet']);
          final opened = <String?>[];
          await pumpHome(tester, account, catalogRows(), opened);
          expect(account.preferences['shortcuts'], ['wallet']);
          expect(find.text(tr('Customize home')), findsNothing);
          for (final app in workspaceApps) {
            final id = app.id == 'restaurant' ? 'food' : 'section-${app.id}';
            final tile = find.byKey(ValueKey('kss-home-service-$id'));
            expect(tile, findsOneWidget);
            await tester.ensureVisible(tile);
            await tester.tap(tile);
            await tester.pumpAndSettle();
            expect(opened.last, 'section-${app.id}');
          }
          expect(opened.length, 14);
          expect(
            find.byKey(const ValueKey('kss-home-service-duplicate-food')),
            findsNothing,
          );
          expect(
            find.byKey(const ValueKey('kss-home-service-hidden')),
            findsNothing,
          );
          expect(
            find.byKey(const ValueKey('kss-home-service-section-disabled')),
            findsNothing,
          );
          expect(
            find.byKey(const ValueKey('kss-home-service-wallet')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('kss-home-service-apps')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
          account.dispose();
        },
      );
    }
  }

  testWidgets('Services follows catalog additions and removals', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final account = session([]);
    final opened = <String?>[];
    final rows = catalogRows();
    await pumpHome(tester, account, rows, opened);
    expect(find.byKey(const ValueKey('kss-home-service-apps')), findsOneWidget);
    rows.removeWhere((row) => row['id'] == 'section-restaurant');
    rows.add({
      'id': 'section-new',
      'mode': 'section',
      'name': {'en': 'New service'},
    });
    await pumpHome(tester, account, rows, opened);
    expect(find.byKey(const ValueKey('kss-home-service-food')), findsNothing);
    final tile = find.byKey(const ValueKey('kss-home-service-section-new'));
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    expect(opened, ['section-new']);
    expect(find.text('New service'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    account.dispose();
  });
}
