import 'dart:async';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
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
import 'package:airlink_isp_os/kss_shortcut_editor.dart';
import 'kss_logos_test.dart' show LogoPicker;
import 'kss_home_visibility_test.dart' show catalog, settings;

const original = '/api/zos/airlink/assets/original';
const replacement = '/api/zos/airlink/assets/replacement';

Future<void> tapKey(WidgetTester tester, String key) async {
  final target = find.byKey(ValueKey(key));
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
  if (key == 'save-home-layout') {
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  }
}

void main() {
  late LogoPicker picker;
  setUp(() {
    final previous = FilePickerPlatform.instance;
    picker = LogoPicker();
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = previous);
    appLanguage.value = AppLanguage.english;
    addTearDown(() => appLanguage.value = AppLanguage.english);
  });

  for (final width in [320.0, 1280.0]) {
    testWidgets(
      'owner adds shortcut logo, publishes, replaces and removes at $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 950);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        if (width == 320) appLanguage.value = AppLanguage.arabic;
        var saved = {
          ...settings(),
          'shortcuts': <dynamic>[],
          'popular': <dynamic>[],
        };
        var uploads = 0, publishes = 0;
        final api = ZosClient(
          storageKey: 'owner',
          store: MemoryStore(),
          client: MockClient((req) async {
            if (req.url.path.endsWith('/assets')) {
              expect(req.url.path, '/api/zos/kss/superapp/assets');
              expect(
                req.headers['content-type'],
                startsWith('multipart/form-data;'),
              );
              uploads++;
              return http.Response(
                jsonEncode({'image': uploads == 1 ? original : replacement}),
                201,
              );
            }
            if (req.url.path.endsWith('/apps/manage')) {
              return http.Response(jsonEncode({'apps': catalog()}), 200);
            }
            if (req.method == 'PUT') {
              publishes++;
              saved = {...kssMap(jsonDecode(req.body)), 'version': publishes};
            }
            return http.Response(jsonEncode(saved), 200);
          }),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Directionality(
              textDirection: width == 320
                  ? TextDirection.rtl
                  : TextDirection.ltr,
              child: Scaffold(body: KssShellSettings(client: api)),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tapKey(tester, 'add-home-shortcut');
        await tapKey(tester, 'shortcut-upload-logo');
        expect(
          tester
              .widget<KssLogoImage>(
                find.byKey(const ValueKey('shortcut-logo-preview')),
              )
              .source,
          original,
        );
        final name = find.byKey(const ValueKey('shortcut-name-en'));
        await tester.ensureVisible(name);
        await tester.enterText(name, 'My shortcut');
        await tapKey(tester, 'shortcut-action');
        await tester.tap(find.text(tr('Wallet')).last);
        await tester.pumpAndSettle();
        await tapKey(tester, 'shortcut-save');
        expect(publishes, 0);
        await tapKey(tester, 'save-home-layout');
        expect(publishes, 1);
        var row = kssRows(saved['shortcuts']).single;
        expect(row['icon_image'], original);
        expect(row['action'], 'wallet');
        await tapKey(tester, 'edit-home-shortcut-${row['id']}');
        expect(
          tester
              .widget<KssLogoImage>(
                find.byKey(const ValueKey('shortcut-logo-preview')),
              )
              .source,
          original,
        );
        await tapKey(tester, 'shortcut-upload-logo');
        await tapKey(tester, 'shortcut-save');
        await tapKey(tester, 'save-home-layout');
        row = kssRows(saved['shortcuts']).single;
        expect(row['icon_image'], replacement);
        await tapKey(tester, 'edit-home-shortcut-${row['id']}');
        await tapKey(tester, 'shortcut-remove-logo');
        await tapKey(tester, 'shortcut-save');
        await tapKey(tester, 'save-home-layout');
        expect(kssRows(saved['shortcuts']).single['icon_image'], '');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        api.client.close();
      },
    );
  }

  testWidgets(
    'failed or canceled upload retains logo and save waits for upload',
    (tester) async {
      final response = Completer<http.Response>();
      var uploads = 0;
      final api = ZosClient(
        storageKey: 'owner',
        store: MemoryStore(),
        client: MockClient((req) {
          uploads++;
          return response.future;
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: KssShortcutEditor(
              client: api,
              apps: catalog(),
              shortcut: {
                'id': 'wallet',
                'action': 'wallet',
                'name': {'en': 'Wallet'},
                'icon_image': original,
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('shortcut-upload-logo')));
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('shortcut-save')))
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<TextButton>(find.byKey(const ValueKey('shortcut-cancel')))
            .onPressed,
        isNull,
      );
      response.complete(http.Response('{}', 500));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('shortcut-error')), findsOneWidget);
      expect(
        tester
            .widget<KssLogoImage>(
              find.byKey(const ValueKey('shortcut-logo-preview')),
            )
            .source,
        original,
      );
      picker.cancel = true;
      await tapKey(tester, 'shortcut-upload-logo');
      expect(uploads, 1);
      expect(
        tester
            .widget<KssLogoImage>(
              find.byKey(const ValueKey('shortcut-logo-preview')),
            )
            .source,
        original,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      api.client.close();
    },
  );

  testWidgets(
    'shortcut logos override app logos in Services and Popular Services',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final ready = KssCatalog.from(workspaceApps, [
        for (final row in catalog()) {...row, 'icon_image': original},
      ], home: '/KSS/customer');
      final session = KssSession(
        client: ZosClient(
          storageKey: 'customer',
          store: MemoryStore(),
          client: MockClient((_) async => http.Response('{}', 200)),
        ),
      );
      final shortcuts = [
        {
          'id': 'shop-logo',
          'action': 'app',
          'app_id': 'shop',
          'name': {'en': 'Shop logo'},
          'icon_image': replacement,
        },
        {
          'id': 'wallet-logo',
          'action': 'wallet',
          'app_id': '',
          'name': {'en': 'Wallet logo'},
          'icon_image': replacement,
        },
      ];
      final opened = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: kssTheme(Brightness.light),
          home: Scaffold(
            body: KssHome(
              apps: ready.apps,
              sections: ready.sections,
              appSections: ready.appSections,
              config: {
                ...settings(),
                'shortcuts': shortcuts,
                'popular': ['shop-logo', 'wallet-logo'],
              },
              session: session,
              onOpenApp: opened.add,
              onSection: (_) {},
              onService: opened.add,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final id in ['shop-logo', 'wallet-logo']) {
        final tile = find.byKey(ValueKey('kss-home-service-$id'));
        expect(
          tester
              .widget<KssLogoImage>(
                find.descendant(of: tile, matching: find.byType(KssLogoImage)),
              )
              .source,
          replacement,
        );
        await tester.ensureVisible(tile);
        await tester.tap(tile);
        await tester.pumpAndSettle();
      }
      expect(opened, ['shop', 'wallet']);
      await tester.ensureVisible(find.text('Popular Services'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<KssLogoImage>(find.byType(KssLogoImage))
            .where((w) => w.source == replacement)
            .length,
        4,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      session.dispose();
    },
  );
}
