import 'dart:convert';
import 'package:airlink_isp_os/airlink_advertisements.dart';
import 'package:airlink_isp_os/airlink_offer.dart';
import 'package:airlink_isp_os/airlink_packages_admin.dart';
import 'package:airlink_isp_os/airlink_promo_words.dart';
import 'package:airlink_isp_os/airlink_promotions.dart';
import 'package:airlink_isp_os/api.dart';
import 'package:airlink_isp_os/app_language.dart';
import 'package:airlink_isp_os/client_portal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:url_launcher/link.dart';
import 'package:zos/zos.dart';

http.Response jsonResponse(String body, int status) => http.Response(
  body,
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, String> words(String value) => {
  'en': value,
  'ku': 'پاکێجا مالێ',
  'ckb': 'پاکێجی ماڵ',
  'ar': 'باقة المنزل',
};
Map<String, dynamic> fixture({String id = 'offer-1', int price = 65000}) => {
  'id': id,
  'title': words('Home Internet Starter Package'),
  'description': words('Everything you need to get connected.'),
  'price_iqd': price,
  'version': 1,
  'enabled': true,
  'published': true,
  'claims_verified': true,
  'verification_note': 'Owner confirmed',
  'starts_at': null,
  'expires_at': null,
  'items': [
    {
      'name': words('Ubiquiti LiteBeam M5'),
      'quantity': 1,
      'unit': 'item',
      'image': 'asset:litebeam-m5.png',
    },
    {
      'name': words('Tenda F3 Wi-Fi Router'),
      'quantity': 1,
      'unit': 'item',
      'image': 'asset:tenda-f3.png',
    },
    {'name': words('Ethernet cable'), 'quantity': 20, 'unit': 'm', 'image': ''},
    {
      'name': words('Internet subscription'),
      'quantity': 1,
      'unit': 'month',
      'image': '',
    },
  ],
};
Map<String, String> same(String value) => {
  'en': value,
  'ku': value,
  'ckb': value,
  'ar': value,
};
const blank = {'en': '', 'ku': '', 'ckb': '', 'ar': ''};
List<Map<String, dynamic>> packageFixtures() => [
  for (final (i, name, price, color) in [
    (0, 'Basic', 20000, 'blue'),
    (1, 'Plus', 25000, 'green'),
    (2, 'Pro', 32000, 'orange'),
    (3, 'Ultra', 40000, 'purple'),
    (4, 'Max', 50000, 'navy'),
  ])
    {
      'id': 'p$i',
      'name': same(name),
      'description': blank,
      'benefits': name == 'Plus'
          ? [
              {'en': 'Owner checked benefit', 'ku': '', 'ckb': '', 'ar': ''},
            ]
          : [],
      'price_iqd': price,
      'color': color,
      'icon': 'wifi',
      'featured': name == 'Pro',
      'badge': name == 'Pro'
          ? {'en': 'Featured', 'ku': 'تایبەت', 'ckb': 'تایبەت', 'ar': 'مميّزة'}
          : blank,
      'sort': i,
      'version': 1,
      'enabled': true,
    },
];
Map<String, dynamic> response(
  List<Map<String, dynamic>> offers, {
  List<Map<String, dynamic>>? packages,
}) => {
  'offers': offers,
  'packages': packages ?? packageFixtures(),
  'coverage': {
    'areas': [
      {
        'en': 'Zakho centre',
        'ku': 'ناڤەندا زاخو',
        'ckb': 'ناوەندی زاخۆ',
        'ar': 'مركز زاخو',
      },
    ],
    'note': blank,
  },
  'server_time': DateTime.now().toUtc().toIso8601String(),
  'contacts': {
    'phones': ['07501033002', '07501033004'],
    'telephone': ['+9647501033002', '+9647501033004'],
    'whatsapp': 'https://wa.me/9647501033002',
  },
};
Widget host(Widget child) => MaterialApp(
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: true),
    child: Directionality(
      textDirection: appLanguage.value.rtl
          ? TextDirection.rtl
          : TextDirection.ltr,
      child: child!,
    ),
  ),
  home: child,
);

void main() {
  tearDown(() => setAppLanguage(AppLanguage.english));
  test('Every promotional phrase has all three translations', () {
    for (final entry in airlinkPromoWords.entries) {
      expect(entry.value, hasLength(3), reason: entry.key);
      expect(
        entry.value.every((text) => text.trim().isNotEmpty),
        isTrue,
        reason: entry.key,
      );
    }
  });
  for (final language in AppLanguage.values) {
    for (final width in [320.0, 390.0, 768.0, 1280.0]) {
      testWidgets(
        'Public landing ${language.code} at $width, no authentication',
        (tester) async {
          tester.view.physicalSize = Size(width, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          setAppLanguage(language);
          var reads = 0;
          final api = Api(
            client: MockClient((r) async {
              expect(r.method, 'GET');
              expect(r.url.path, '/api/zos/airlink/offers');
              reads++;
              return jsonResponse(jsonEncode(response([fixture()])), 200);
            }),
          );
          await tester.pumpWidget(host(AirLinkPromotions(api: api)));
          await tester.pumpAndSettle();
          expect(reads, 1);
          expect(find.byType(TextField), findsNothing);
          expect(find.byType(ClientPortal), findsNothing);
          expect(
            find.text(tr('Fast & Reliable Internet for Home & Business')),
            findsOneWidget,
          );
          expect(find.textContaining('65,000'), findsWidgets);
          for (final text in [
            'High-Speed Internet',
            'Unlimited Plans',
            'Stable Network',
            '24/7 Technical Support',
          ]) {
            expect(find.text(tr(text)), findsOneWidget);
          }
          final offer = AirLinkOffer(fixture());
          for (final item in offer.items) {
            expect(find.text(offer.itemLabel(item)), findsWidgets);
          }
          final orderLinks = tester
              .widgetList<Link>(find.byType(Link))
              .where(
                (link) =>
                    link.uri?.queryParameters['text']?.startsWith(
                      tr('I would like to order'),
                    ) ==
                    true,
              );
          expect(orderLinks, isNotEmpty);
          for (final link in orderLinks) {
            expect(link.uri!.host, 'wa.me');
            expect(link.uri!.path, '/9647501033002');
            expect(link.uri!.queryParameters['text'], contains('65,000 IQD'));
          }
          // Five package cards: name, price and Subscribe Now. No speeds.
          for (final (name, price) in [
            ('Basic', '20,000'),
            ('Plus', '25,000'),
            ('Pro', '32,000'),
            ('Ultra', '40,000'),
            ('Max', '50,000'),
          ]) {
            expect(find.text(name), findsOneWidget);
            expect(find.textContaining(price), findsWidgets);
          }
          expect(find.textContaining('Mbps'), findsNothing);
          expect(find.text(tr('Unlimited')), findsNWidgets(5));
          expect(find.text(tr('Subscribe Now')), findsNWidgets(5));
          expect(
            find.byKey(const ValueKey('airlink-featured-p2')),
            findsOneWidget,
          );
          expect(find.text('Owner checked benefit'), findsOneWidget);
          final subscribe = tester
              .widgetList<Link>(find.byType(Link))
              .where(
                (link) =>
                    link.uri?.queryParameters['text']?.contains(
                      'Pro — 32,000',
                    ) ==
                    true,
              );
          expect(subscribe, hasLength(1));
          expect(subscribe.first.uri!.host, 'wa.me');
          expect(find.text(tr('Special offer')), findsWidgets);
          expect(
            find.text(offerText(response([])['coverage']['areas'][0])),
            findsOneWidget,
          );
          if (width >= 1000) {
            for (final label in [
              'Home',
              'Packages',
              'Offers',
              'Network Coverage',
              'Support',
            ]) {
              expect(
                find.byKey(ValueKey('airlink-nav-$label')),
                findsOneWidget,
              );
            }
          } else {
            expect(find.byKey(const ValueKey('airlink-menu')), findsOneWidget);
          }
          await tester.drag(
            find.byType(SingleChildScrollView).first,
            const Offset(0, -1800),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        },
      );
    }
  }
  testWidgets('The subscriber app shows the same package cards', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    setAppLanguage(AppLanguage.arabic);
    var rows = packageFixtures();
    final api = Api(
      client: MockClient((r) async {
        expect(r.url.path, '/api/zos/airlink/offers');
        return jsonResponse(jsonEncode(response([], packages: rows)), 200);
      }),
    );
    await tester.pumpWidget(
      host(
        Scaffold(
          body: SingleChildScrollView(child: AirLinkPackageList(api: api)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Basic'), findsOneWidget);
    expect(find.text(tr('Subscribe Now')), findsNWidgets(5));
    expect(find.text('مميّزة'), findsOneWidget);
    // An owner price change reaches the app by itself.
    rows = [
      {...packageFixtures()[0], 'price_iqd': 21000},
    ];
    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();
    expect(find.textContaining('21,000'), findsOneWidget);
    expect(find.text('Max'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('The AirLink OS owner adds a package from AirLink OS', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final rows = packageFixtures();
    Map<String, dynamic>? made;
    final api = Api(
      client: MockClient((r) async {
        expect(r.url.path, startsWith('/api/airlink-packages'));
        if (r.method == 'POST') {
          made = jsonDecode(r.body) as Map<String, dynamic>;
          rows.add({...made!, 'id': 'p9', 'version': 1});
          return jsonResponse(jsonEncode(rows.last), 201);
        }
        return jsonResponse(jsonEncode({'packages': rows}), 200);
      }),
    );
    await tester.pumpWidget(
      host(
        Scaffold(
          body: AirLinkPackagesAdmin(
            call: api.request,
            base: '/airlink-packages',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Basic'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('airlink-package-new')));
    await tester.pumpAndSettle();
    // Saving without a name is stopped on the phone.
    final save = find.byKey(const ValueKey('airlink-package-save'));
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pump();
    expect(
      find.byKey(const ValueKey('airlink-package-problem')),
      findsOneWidget,
    );
    final name = find.byKey(const ValueKey('airlink-package-name-en'));
    await tester.ensureVisible(name);
    await tester.pumpAndSettle();
    await tester.enterText(name, 'Business');
    await tester.enterText(
      find.byKey(const ValueKey('airlink-package-price')),
      '60,000',
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(made!['name']['en'], 'Business');
    expect(made!['price_iqd'], 60000);
    expect(made!['sort'], 5);
    expect(made!['enabled'], true);
    await tester.scrollUntilVisible(find.text('Business'), 300);
    expect(find.text('Business'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('The phone menu jumps to each section', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = Api(
      client: MockClient(
        (r) async => jsonResponse(jsonEncode(response([fixture()])), 200),
      ),
    );
    await tester.pumpWidget(host(AirLinkPromotions(api: api)));
    await tester.pumpAndSettle();
    for (final (label, target) in [
      ('Packages', 'Choose your package'),
      ('Network Coverage', 'Ask AirLink if your home is covered.'),
      ('Support', 'Your home. Your work. Your connection.'),
      ('Offers', 'Find your next connection.'),
      ('Home', 'Fast & Reliable Internet for Home & Business'),
    ]) {
      final menu = find.byKey(const ValueKey('airlink-menu'));
      await tester.ensureVisible(menu);
      await tester.pumpAndSettle();
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('airlink-menu-$label')));
      await tester.pumpAndSettle();
      final top = tester.getTopLeft(find.text(target)).dy;
      expect(top, inInclusiveRange(-1, 844), reason: label);
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('Owner changes a package price and lists a covered area', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final rows = packageFixtures();
    Map<String, dynamic>? saved, coverage;
    final client = ZosClient(
      storageKey: 'test',
      store: MemoryStore(),
      client: MockClient((r) async {
        final path = r.url.path;
        if (path == '/api/zos/airlink/advertisements') {
          return jsonResponse(
            jsonEncode({
              'offers': [fixture()],
            }),
            200,
          );
        }
        if (path == '/api/zos/airlink/packages') {
          return jsonResponse(jsonEncode({'packages': rows}), 200);
        }
        if (path == '/api/zos/airlink/packages/p2' && r.method == 'PUT') {
          saved = jsonDecode(r.body) as Map<String, dynamic>;
          rows[2] = {...rows[2], ...saved!, 'version': 2};
          return jsonResponse(jsonEncode(rows[2]), 200);
        }
        if (path == '/api/zos/airlink/coverage' && r.method == 'GET') {
          return jsonResponse(
            jsonEncode({'areas': [], 'note': blank, 'version': 0}),
            200,
          );
        }
        if (path == '/api/zos/airlink/coverage' && r.method == 'PUT') {
          coverage = jsonDecode(r.body) as Map<String, dynamic>;
          return jsonResponse(jsonEncode({...coverage!, 'version': 1}), 200);
        }
        return jsonResponse('{"detail":"Not Found"}', 404);
      }),
    );
    client.keep('owner-test');
    await tester.pumpWidget(
      host(Scaffold(body: AirLinkAdvertisements(client: client))),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('airlink-admin-tab-packages')));
    await tester.pumpAndSettle();
    expect(find.text('Max'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('airlink-package-edit-p2')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('airlink-package-price')),
      '33000',
    );
    await tester.tap(
      find.byKey(const ValueKey('airlink-package-color-purple')),
    );
    await tester.pump();
    final add = find.byKey(const ValueKey('airlink-package-benefit-add'));
    await tester.ensureVisible(add);
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('airlink-package-benefit-0-en')),
      'Checked benefit',
    );
    final save = find.byKey(const ValueKey('airlink-package-save'));
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(saved!['price_iqd'], 33000);
    expect(saved!['color'], 'purple');
    expect(saved!['version'], 1);
    expect(saved!['featured'], true);
    expect((saved!['benefits'] as List).single['en'], 'Checked benefit');
    expect(find.textContaining('33,000'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('airlink-admin-tab-coverage')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('airlink-area-add')));
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('airlink-area-0-en')),
      'Zakho centre',
    );
    await tester.tap(find.byKey(const ValueKey('airlink-coverage-save')));
    await tester.pumpAndSettle();
    expect((coverage!['areas'] as List).single['en'], 'Zakho centre');
    expect(coverage!['version'], 0);
    expect(find.text('Saved'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('Public polling updates price and removes withdrawn offers', (
    tester,
  ) async {
    var current = [fixture()];
    final api = Api(
      client: MockClient(
        (r) async => jsonResponse(jsonEncode(response(current)), 200),
      ),
    );
    await tester.pumpWidget(host(AirLinkPromotions(api: api)));
    await tester.pumpAndSettle();
    current = [fixture(price: 70000)];
    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();
    expect(find.textContaining('70,000'), findsWidgets);
    expect(find.textContaining('65,000'), findsNothing);
    current = [];
    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();
    expect(find.textContaining('70,000'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('Additional offer opens its own details without duplicate keys', (
    tester,
  ) async {
    final second = fixture(id: 'offer-2', price: 75000);
    second['title'] = words('Second package');
    final api = Api(
      client: MockClient(
        (r) async =>
            jsonResponse(jsonEncode(response([fixture(), second])), 200),
      ),
    );
    await tester.pumpWidget(host(AirLinkPromotions(api: api)));
    await tester.pumpAndSettle();
    final open = find.byTooltip('View offer').last;
    await tester.ensureVisible(open);
    await tester.pumpAndSettle();
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('Owner edits, verifies, saves and deletes an offer on mobile', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var current = fixture();
    var saves = 0, deletes = 0;
    final client = ZosClient(
      storageKey: 'test',
      store: MemoryStore(),
      client: MockClient((r) async {
        expect(r.headers['Authorization'], 'Bearer owner-test');
        if (r.method == 'PUT') {
          final body = jsonDecode(r.body) as Map<String, dynamic>;
          expect(body['price_iqd'], 66000);
          expect(body['claims_verified'], true);
          expect(body['version'], 1);
          current = {...current, ...body, 'version': 2};
          saves++;
          return jsonResponse(jsonEncode(current), 200);
        }
        if (r.method == 'DELETE') {
          expect(r.url.queryParameters['version'], '2');
          deletes++;
          return jsonResponse('', 204);
        }
        return jsonResponse(
          jsonEncode({
            'offers': deletes == 0 ? [current] : [],
          }),
          200,
        );
      }),
    );
    client.keep('owner-test');
    await tester.pumpWidget(
      host(Scaffold(body: AirLinkAdvertisements(client: client))),
    );
    await tester.pumpAndSettle();
    final edit = find.widgetWithText(TextButton, 'Edit offer');
    await tester.ensureVisible(edit);
    await tester.tap(edit);
    await tester.pumpAndSettle();
    final price = find.widgetWithText(TextFormField, 'Total price (IQD)');
    await tester.ensureVisible(price);
    await tester.enterText(price, '66000');
    await tester.pump();
    expect(
      tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
      false,
    );
    final verify = find.byType(CheckboxListTile);
    await tester.ensureVisible(verify);
    await tester.tap(verify);
    await tester.pump();
    final save = find.widgetWithText(FilledButton, 'Save offer');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(saves, 1);
    final remove = find.byTooltip('Delete offer');
    await tester.ensureVisible(remove);
    await tester.tap(remove);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete offer'));
    await tester.pumpAndSettle();
    expect(deletes, 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
