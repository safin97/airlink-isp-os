import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'dart:ui' as ui;
import 'package:airlink_isp_os/app_language.dart';
import 'package:airlink_isp_os/kss_apps.dart';
import 'package:airlink_isp_os/kss_manager_panel.dart';
import 'package:airlink_isp_os/kss_orders.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:zos/zos.dart';
import 'kss_apps_test.dart' show reply, words;
import 'kss_orders_test.dart' show order;

Map<String, dynamic> shop(
  String id, {
  String scope = 'app',
  List<String>? modules,
}) => {
  'id': id,
  'name': words(id == 'shop' ? 'Zakho Market' : 'City Cafe'),
  'scope': scope,
  'mode': 'items',
  'description': words('Fresh essentials for your neighbourhood.'),
  'panel': {
    'modules': modules ?? kssManagerModules,
    'accent': 'blue',
    'title': words('Daily workspace'),
    'message': words('Welcome back. Let’s make today a great day.'),
  },
};

Widget host(Widget child) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: ThemeData(
    fontFamily: Platform.environment['KSS_PREVIEW_FONT'] == null
        ? null
        : 'Preview',
    useMaterial3: true,
    colorSchemeSeed: const Color(0xff225de8),
  ),
  builder: (context, child) => Directionality(
    textDirection: appLanguage.value.rtl
        ? TextDirection.rtl
        : TextDirection.ltr,
    child: child!,
  ),
  home: Scaffold(body: child),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final entry in {
      'Preview': 'KSS_PREVIEW_FONT',
      'MaterialIcons': 'KSS_PREVIEW_ICONS',
    }.entries) {
      final path = Platform.environment[entry.value];
      if (path != null) {
        final loader = FontLoader(entry.key);
        loader.addFont(File(path).readAsBytes().then(ByteData.sublistView));
        await loader.load();
      }
    }
  });
  for (final width in [320.0, 1280.0]) {
    for (final language in AppLanguage.values) {
      testWidgets(
        'manager switches shops and sees scoped tools at $width ${language.code}',
        (tester) async {
          tester.view.physicalSize = Size(width, 1000);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          appLanguage.value = language;
          addTearDown(() => appLanguage.value = AppLanguage.english);
          var modules = ['shop', 'items', 'orders'];
          final queried = <String>[];
          final api = ZosClient(
            storageKey: 'manager-test',
            store: MemoryStore(),
            client: MockClient((r) async {
              if (r.url.path.endsWith('/mine')) {
                return reply({
                  'owner': false,
                  'apps': [
                    shop('shop', modules: modules),
                    shop('cafe', scope: 'items'),
                  ],
                });
              }
              if (r.url.path.endsWith('/orders/manage')) {
                final appId = r.url.queryParameters['app_id']!;
                queried.add(appId);
                return reply({
                  'orders': [
                    {...order('new', []), 'id': '$appId-new', 'app_id': appId},
                    {
                      ...order('accepted', []),
                      'id': '$appId-active',
                      'app_id': appId,
                    },
                    {
                      ...order('new', []),
                      'id': 'unrelated',
                      'app_id': 'unrelated',
                    },
                  ],
                });
              }
              return reply({
                ...order('new', []),
                'app_id': 'shop',
                'id': 'shop-new',
              });
            }),
          );
          final boundary = GlobalKey();
          await tester.pumpWidget(
            host(
              RepaintBoundary(
                key: boundary,
                child: KssAppsPage(client: api, defaults: const []),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('kss-my-app-edit-shop')),
            findsOneWidget,
          );
          expect(find.byType(KssManagerPanelSettings), findsNothing);
          expect(
            find.byKey(const ValueKey('kss-order-unrelated')),
            findsNothing,
          );
          expect(queried, ['shop']);
          if (Platform.environment['KSS_CAPTURE'] == '1' &&
              language == AppLanguage.english) {
            await tester.runAsync(() async {
              final image =
                  await (boundary.currentContext!.findRenderObject()!
                          as RenderRepaintBoundary)
                      .toImage();
              final bytes = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              await File(
                '../.local/kss-manager-$width.png',
              ).writeAsBytes(bytes!.buffer.asUint8List());
              image.dispose();
            });
          }
          final active = find.byKey(const ValueKey('manager-orders-accepted'));
          await tester.ensureVisible(active);
          await tester.tap(active);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('kss-order-shop-active')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('kss-order-shop-new')),
            findsNothing,
          );
          await tester.ensureVisible(
            find.byKey(const ValueKey('manager-orders-new')),
          );
          await tester.tap(find.byKey(const ValueKey('manager-orders-new')));
          await tester.pumpAndSettle();
          await tester.ensureVisible(
            find.byKey(const ValueKey('kss-order-shop-new')),
          );
          await tester.tap(find.byKey(const ValueKey('kss-order-shop-new')));
          await tester.pumpAndSettle();
          expect(find.byType(KssOrderChat), findsOneWidget);
          await tester.pageBack();
          await tester.pumpAndSettle();
          final cafe = find.byKey(const ValueKey('manager-select-cafe'));
          await tester.ensureVisible(cafe);
          await tester.tap(cafe);
          await tester.pumpAndSettle();
          expect(queried.last, 'cafe');
          expect(
            find.byKey(const ValueKey('kss-my-app-edit-cafe')),
            findsNothing,
          );
          expect(
            find.byKey(const ValueKey('kss-my-app-add-item-cafe')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('kss-order-shop-new')),
            findsNothing,
          );
          expect(
            find.byKey(const ValueKey('kss-order-cafe-new')),
            findsOneWidget,
          );
          // Owner changes arrive automatically; switching back uses the new panel.
          modules = [];
          await tester.pump(const Duration(seconds: 31));
          await tester.pumpAndSettle();
          final first = find.byKey(const ValueKey('manager-select-shop'));
          await tester.ensureVisible(first);
          await tester.tap(first);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('kss-my-app-add-item-shop')),
            findsNothing,
          );
          expect(
            find.byKey(const ValueKey('manager-inbox-shop')),
            findsNothing,
          );
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        },
      );
    }
  }

  testWidgets('inbox preserves last orders on refresh failure and recovers', (
    tester,
  ) async {
    var failure = false;
    final api = ZosClient(
      storageKey: 'inbox-test',
      store: MemoryStore(),
      client: MockClient(
        (r) async => failure
            ? reply({'detail': 'Offline'}, 503)
            : reply({
                'orders': [
                  {...order('new', []), 'id': 'o1', 'app_id': 'shop'},
                ],
              }),
      ),
    );
    await tester.pumpWidget(host(KssManagerInbox(client: api, appId: 'shop')));
    await tester.pumpAndSettle();
    failure = true;
    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();
    expect(find.text('Could not refresh orders. Try again.'), findsOneWidget);
    expect(find.byKey(const ValueKey('kss-order-o1')), findsOneWidget);
    failure = false;
    await tester.tap(find.byTooltip('Refresh'));
    await tester.pumpAndSettle();
    expect(find.text('Could not refresh orders. Try again.'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  for (final width in [320.0, 1280.0]) {
    testWidgets(
      'owner adds removes reorders tools and saves one shop at $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        Map<String, dynamic>? sent;
        var conflict = true;
        final api = ZosClient(
          storageKey: 'owner-test',
          store: MemoryStore(),
          client: MockClient((r) async {
            expect(r.url.path, '/api/zos/kss/apps/shop/panel');
            if (r.method == 'PUT') {
              sent = jsonDecode(r.body);
              return conflict
                  ? reply({
                      'detail':
                          'The manager panel changed. Reload before saving.',
                    }, 409)
                  : reply({...sent!, 'version': 4});
            }
            return reply({
              'title': words('Welcome'),
              'message': words(''),
              'accent': 'blue',
              'modules': kssManagerModules,
              'version': 3,
            });
          }),
        );
        await tester.pumpWidget(
          host(KssManagerPanelEditor(client: api, app: shop('shop'))),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('panel-remove-services')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('panel-add-services')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('panel-remove-flights')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('panel-up-orders')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const ValueKey('panel-accent-teal')),
        );
        await tester.tap(find.byKey(const ValueKey('panel-accent-teal')));
        final title = find.byKey(const ValueKey('panel-title-en'));
        await tester.ensureVisible(title);
        await tester.enterText(title, 'Morning shift');
        await tester.tap(find.byKey(const ValueKey('manager-panel-save')));
        await tester.pumpAndSettle();
        expect(sent!['modules'], ['shop', 'orders', 'items', 'services']);
        expect(sent!['accent'], 'teal');
        expect(sent!['title']['en'], 'Morning shift');
        expect(sent!['version'], 3);
        // A conflicting save leaves the owner's draft intact.
        await tester.scrollUntilVisible(
          title,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          tester.widget<TextField>(title).controller!.text,
          'Morning shift',
        );
        conflict = false;
        await tester.tap(find.byKey(const ValueKey('manager-panel-save')));
        await tester.pumpAndSettle();
        expect(find.text('Manager panel saved.'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
