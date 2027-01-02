import 'dart:convert';
import 'package:airlink_isp_os/api.dart';
import 'package:airlink_isp_os/app_language.dart';
import 'package:airlink_isp_os/app_workspace.dart';
import 'package:airlink_isp_os/kss_apps.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zos/zos.dart';

http.Response reply(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, String> words(String en, [String ku = '']) => {
  'en': en,
  'ku': ku,
  'ckb': '',
  'ar': '',
};

class OfflineTiles extends TileProvider {
  @override
  ImageProvider getImage(
    TileCoordinates coordinates,
    TileLayer options,
  ) => MemoryImage(
    base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    ),
  );
}

Widget host(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  setUp(() => kssMapTiles = OfflineTiles());
  tearDown(() => setAppLanguage(AppLanguage.english));

  test('every KSS app has a name and description in all four languages', () {
    expect(kssAppStarters.keys.toSet(), {
      for (final app in workspaceApps) app.id,
    });
    for (final start in kssAppStarters.values) {
      for (final words in [start['name']!, start['description']!]) {
        expect(words.keys, ['en', 'ku', 'ckb', 'ar']);
        expect(words.values.every((text) => text.trim().isNotEmpty), isTrue);
      }
    }
  });

  test('Add all apps adds the missing ones and keeps what the owner wrote', () {
    final next = kssWithAllApps(
      [
        {'id': 'zos', 'mode': 'built-in', 'name': words('Taxi', 'تاکسی')},
        {'id': 'pharmacy', 'mode': 'soon'},
        {'id': 'app-1a2b3c4d', 'mode': 'items', 'name': words('Bakery')},
      ],
      [for (final app in workspaceApps) app.id],
    );
    expect(next, hasLength(workspaceApps.length + 1));
    expect(
      [for (final app in next.take(3)) app['id']],
      ['zos', 'pharmacy', 'app-1a2b3c4d'],
    );
    final taxi = next.first['name'] as Map;
    expect(taxi['en'], 'Taxi');
    expect(taxi['ku'], 'تاکسی');
    expect(taxi['ckb'], 'گواستنەوە');
    expect(next[1]['mode'], 'items');
    expect((next[1]['name'] as Map)['ar'], 'الصيدلية');
    expect(next[2]['name'], words('Bakery'));
    final company = next.firstWhere((app) => app['id'] == 'airlink-company');
    expect(company['mode'], 'built-in');
    expect(next.firstWhere((app) => app['id'] == 'hotels')['mode'], 'items');
  });

  test('older items with one picture still show it', () {
    expect(kssItemImages({'image': '/a'}), ['/a']);
    expect(
      kssItemImages({
        'image': '/a',
        'images': ['/b', '/c'],
      }),
      ['/b', '/c'],
    );
    expect(kssItemImages({}), isEmpty);
    expect(
      kssMapLink(37.1, 42.6),
      'https://www.openstreetmap.org/?mlat=37.1&mlon=42.6#map=17/37.1/42.6',
    );
  });

  test('the offer last day is saved as the end of that day', () {
    final end = kssOfferEnd('2027-01-31')!;
    expect(DateTime.parse(end).toLocal(), DateTime(2027, 2, 1));
    expect(kssOfferDay(end), '2027-01-31');
    expect(kssOfferEnd(''), isNull);
    expect(() => kssOfferEnd('2027-02-30'), throwsFormatException);
    expect(() => kssOfferEnd('31/01/2027'), throwsFormatException);
  });

  testWidgets(
    'items show only the current price while promotions belong to the app',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = Api(
        client: MockClient(
          (r) async => reply({
            'items': [
              {
                'id': 'cake',
                'name': words('Cake'),
                'price_iqd': 10000,
                'offer_price_iqd': 8000,
                'offer_text': words('Weekend offer'),
                'offer_ends': kssOfferEnd('2099-01-31'),
                'available': true,
              },
              {'id': 'bread', 'name': words('Bread'), 'price_iqd': 1000},
            ],
            'phone': '',
            'whatsapp': '',
          }),
        ),
      );
      const app = WorkspaceAppDefinition(
        id: 'app-1a2b3c4d',
        name: 'Bakery',
        description: '',
        path: '/KSS?app=app-1a2b3c4d',
        icon: Icons.store,
        colors: [Colors.orange, Colors.deepOrange],
      );
      await tester.pumpWidget(host(KssItemsPage(app: app, api: api)));
      await tester.pumpAndSettle();
      expect(find.text('Offer −20%'), findsNothing);
      expect(find.text('8,000 IQD'), findsOneWidget);
      expect(find.text('10,000 IQD'), findsNothing);
      expect(find.text('Cake'), findsOneWidget);
      expect(find.text('Weekend offer'), findsNothing);
      expect(find.byKey(const ValueKey('kss-item-add-cake')), findsOneWidget);
    },
  );

  testWidgets(
    'app contact and location appear once above photo and price items',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = Api(
        client: MockClient(
          (r) async => reply({
            'items': [
              {
                'id': 'cake',
                'name': words('Cake'),
                'images': ['/x/1', '/x/2', '/x/3'],
                'whatsapp': '+964 750 999 8888',
                'address': words('Zakho, main street'),
                'lat': 37.14,
                'lng': 42.68,
                'available': true,
              },
              {'id': 'bread', 'name': words('Bread'), 'available': true},
            ],
            'app': {
              'address': words('Zakho, main street'),
              'lat': 37.14,
              'lng': 42.68,
              'details': words('Business information'),
              'offer_text': words('Free delivery'),
              'offer_ends': kssOfferEnd('2099-01-31'),
            },
            'phone': '+9647508888888',
            'whatsapp': '+9647509998888',
          }),
        ),
      );
      const app = WorkspaceAppDefinition(
        id: 'app-1a2b3c4d',
        name: 'Bakery',
        description: '',
        path: '/KSS?app=app-1a2b3c4d',
        icon: Icons.store,
        colors: [Colors.orange, Colors.deepOrange],
      );
      await tester.pumpWidget(host(KssItemsPage(app: app, api: api)));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('kss-item-photos-cake')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('kss-item-photo-1-cake')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('kss-item-photo-1-cake')));
      await tester.pumpAndSettle();
      expect(find.text('Zakho, main street'), findsOneWidget);
      expect(find.text('Business information'), findsOneWidget);
      expect(find.text('Free delivery'), findsOneWidget);
      expect(find.text('Cake'), findsOneWidget);
      expect(find.byKey(const ValueKey('kss-app-phone')), findsOneWidget);
      expect(find.byKey(const ValueKey('kss-app-whatsapp')), findsOneWidget);
      expect(find.byKey(const ValueKey('kss-app-place')), findsOneWidget);
      // An item with no photos, number or place shows none of them.
      expect(find.byKey(const ValueKey('kss-item-photos-bread')), findsNothing);
      expect(
        find.byKey(const ValueKey('kss-item-whatsapp-bread')),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('kss-item-place-bread')), findsNothing);
    },
  );

  test('before the owner saves, the home page keeps the built-in list', () {
    final catalog = KssCatalog.from(workspaceApps, const [], home: '/KSS');
    expect(catalog.apps.map((a) => a.id), workspaceApps.map((a) => a.id));
    expect(catalog.sections, hasLength(workspaceApps.length));
    expect(catalog.builders(), isEmpty);
  });

  test('the saved list renames, hides, orders and adds apps', () {
    final catalog = KssCatalog.from(workspaceApps, [
      {'id': 'zos', 'mode': 'built-in', 'name': words('Taxi & Bus')},
      {'id': 'airlink-company', 'mode': 'built-in', 'hidden': true},
      {
        'id': 'app-1a2b3c4d',
        'mode': 'items',
        'name': words('Bakery', 'نانەواخانە'),
        'icon': 'restaurant',
        'color': 'orange',
      },
      {
        'id': 'app-5e6f7a8b',
        'mode': 'link',
        'name': words('Our website'),
        'link': 'https://example.com',
      },
    ], home: '/KSS');
    expect(
      [for (final app in catalog.apps) app.id],
      ['zos', 'app-1a2b3c4d', 'app-5e6f7a8b'],
    );
    final taxi = catalog.apps.first;
    expect(taxi.title, 'Taxi & Bus');
    expect(taxi.path, workspaceApps.firstWhere((a) => a.id == 'zos').path);
    expect(catalog.apps[1].path, '/KSS?app=app-1a2b3c4d');
    expect(catalog.apps[1].title, 'Bakery');
    setAppLanguage(AppLanguage.badini);
    expect(catalog.apps[1].title, 'نانەواخانە');
    expect(catalog.builders().keys, {'app-1a2b3c4d', 'app-5e6f7a8b'});
  });

  testWidgets(
    'the home page shows the owner list and opens an app by address',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = Api(
        client: MockClient((r) async {
          if (r.url.path == '/api/zos/kss/apps') {
            return reply({
              'saved': true,
              'apps': [
                {'id': 'zos', 'mode': 'built-in'},
                {
                  'id': 'app-1a2b3c4d',
                  'mode': 'items',
                  'name': words('Bakery'),
                  'description': words('Fresh bread'),
                },
              ],
            });
          }
          expect(r.url.path, '/api/zos/kss/apps/app-1a2b3c4d/items');
          return reply({
            'items': [
              {
                'id': 'i1',
                'name': words('Samoon'),
                'text': words('Ten pieces'),
                'price_iqd': 1000,
                'image': '',
                'available': true,
              },
            ],
            'phone': '+964 750 000 0000',
            'whatsapp': '+964 750 000 0000',
          });
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: KssWorkspace(
            defaults: workspaceApps,
            appBuilders: {'zos': (_) => const Text('Transport page')},
            homePath: '/KSS',
            initialAppId: 'app-1a2b3c4d',
            api: api,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('kss-item-i1')), findsOneWidget);
      expect(find.text('Ten pieces'), findsOneWidget);
      expect(find.textContaining('1,000'), findsOneWidget);
      expect(find.byKey(const ValueKey('kss-app-whatsapp')), findsOneWidget);
      expect(find.text('Call'), findsOneWidget);
    },
  );

  testWidgets('an items app with nothing in it says so', (tester) async {
    final api = Api(
      client: MockClient(
        (r) async => reply({'items': [], 'phone': '', 'whatsapp': ''}),
      ),
    );
    const app = WorkspaceAppDefinition(
      id: 'app-1a2b3c4d',
      name: 'Bakery',
      description: '',
      path: '/KSS?app=app-1a2b3c4d',
      icon: Icons.store,
      colors: [Colors.orange, Colors.deepOrange],
    );
    await tester.pumpWidget(host(KssItemsPage(app: app, api: api)));
    await tester.pumpAndSettle();
    expect(
      find.text('Nothing here yet. Please check again soon.'),
      findsOneWidget,
    );
    expect(find.text('Order on WhatsApp'), findsNothing);
  });

  testWidgets('the owner adds an app and its items', (tester) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var apps = <String, dynamic>{'apps': [], 'version': 0};
    var items = <String, dynamic>{
      'items': [],
      'phone': '',
      'whatsapp': '',
      'version': 0,
    };
    final puts = <String>[];
    final client = ZosClient(
      storageKey: 'test',
      store: MemoryStore(),
      client: MockClient((r) async {
        final body = r.method != 'GET'
            ? jsonDecode(r.body) as Map<String, dynamic>
            : null;
        if (r.url.path == '/api/zos/staff') return reply({'staff': []});
        if (r.url.path == '/api/zos/kss/apps/managers') {
          return reply({'managers': {}, 'version': 0});
        }
        if (r.url.path == '/api/zos/kss/apps/manage') {
          if (body != null) {
            puts.add('apps');
            if (body['version'] != apps['version']) return reply({}, 409);
            apps = {
              'apps': [
                for (final row in body['apps'] as List)
                  {...row as Map, 'id': row['id'] ?? 'app-00000001'},
              ],
              'version': (apps['version'] as int) + 1,
            };
          }
          return reply(apps);
        }
        expect(r.url.path, '/api/zos/kss/apps/app-00000001/items/manage');
        if (body != null) {
          puts.add('items');
          items = {
            ...body,
            'items': [
              if (body['item'] != null)
                {...body['item'] as Map, 'id': 'item-1'},
            ],
            'version': (items['version'] as int) + 1,
          };
        }
        return reply(items);
      }),
    );
    await tester.pumpWidget(
      host(KssAppsAdmin(client: client, defaults: workspaceApps)),
    );
    await tester.pumpAndSettle();
    // Before the first save the built-in apps are listed.
    expect(find.text('Built-in app'), findsNWidgets(2));

    await tester.tap(find.byKey(const ValueKey('kss-apps-add-inside-4')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('kss-app-done')));
    await tester.pump();
    expect(find.text('Write the English name.'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('kss-field-Name-en')),
      'Bakery',
    );
    await tester.tap(find.byKey(const ValueKey('kss-app-done')));
    await tester.pumpAndSettle();
    expect(puts, ['apps']);
    expect(find.byKey(const ValueKey('kss-items-add')), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    final saved = apps['apps'] as List;
    final made = saved.firstWhere((a) => a['id'] == 'app-00000001');
    expect(made['mode'], 'items');
    expect(made['name']['en'], 'Bakery');
    expect(saved.where((a) => a['mode'] == 'built-in'), hasLength(2));
    expect(find.text('Bakery'), findsOneWidget);
    expect(
      find.text('Saved. The home page shows it on the next visit.'),
      findsOneWidget,
    );

    // Its items.
    final row = saved.indexWhere((a) => a['id'] == 'app-00000001');
    await tester.ensureVisible(find.byKey(ValueKey('kss-apps-items-$row')));
    await tester.tap(find.byKey(ValueKey('kss-apps-items-$row')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('kss-items-whatsapp')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('kss-items-add')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('kss-item-add-photos')), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.byKey(const ValueKey('kss-field-Name-en')), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('kss-item-price')), 'ten');
    await tester.tap(find.byKey(const ValueKey('kss-item-done')));
    await tester.pump();
    expect(find.text('Write the price in IQD, numbers only.'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('kss-item-price')),
      '1,000',
    );
    await tester.tap(find.byKey(const ValueKey('kss-item-done')));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(puts, ['apps', 'items']);
    final item = (items['items'] as List).single;
    expect(item.containsKey('name'), isFalse);
    expect(item['price_iqd'], 1000);
    expect(item['images'], isEmpty);
    expect(find.text('1,000 IQD'), findsOneWidget);
  });

  testWidgets('the Add all apps button saves every app', (tester) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Map<String, dynamic>? sent;
    final client = ZosClient(
      storageKey: 'test',
      store: MemoryStore(),
      client: MockClient((r) async {
        if (r.method == 'PUT') {
          sent = jsonDecode(r.body) as Map<String, dynamic>;
          return reply({'apps': sent!['apps'], 'version': 1});
        }
        return reply({'apps': [], 'version': 0});
      }),
    );
    await tester.pumpWidget(
      host(KssAppsAdmin(client: client, defaults: workspaceApps)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('kss-apps-fill')));
    await tester.pumpAndSettle();
    final apps = sent!['apps'] as List;
    expect(apps, hasLength(workspaceApps.length * 2));
    expect(apps.every((app) => (app['name'] as Map)['ckb'] != ''), isTrue);
    expect(find.text('Hotel & Motel'), findsNWidgets(2));
  });

  testWidgets('the owner gives a manager apps', (tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Map<String, dynamic>? sent;
    final client = ZosClient(
      storageKey: 'test',
      store: MemoryStore(),
      client: MockClient((r) async {
        switch (r.url.path) {
          case '/api/zos/staff':
            return reply({
              'staff': [
                {
                  'id': 'o',
                  'name': 'Safin',
                  'username': 'safin',
                  'role': 'owner',
                },
                {
                  'id': 'm1',
                  'name': 'Ali',
                  'username': 'ali',
                  'role': 'manager',
                },
                {
                  'id': 'v1',
                  'name': 'Sara',
                  'username': 'sara',
                  'role': 'viewer',
                },
              ],
            });
          case '/api/zos/kss/apps/managers' when r.method == 'PUT':
            sent = jsonDecode(r.body) as Map<String, dynamic>;
            return reply({'managers': sent!['managers'], 'version': 2});
          case '/api/zos/kss/apps/managers':
            return reply({'managers': {}, 'version': 1});
          default:
            return reply({
              'apps': [
                {'id': 'zos', 'mode': 'built-in'},
                {'id': 'airlink-company', 'mode': 'built-in'},
                {'id': 'restaurant', 'mode': 'items'},
                {'id': 'pharmacy', 'mode': 'items', 'name': words('Drugs')},
                {'id': 'flights', 'mode': 'flights'},
                {'id': 'website', 'mode': 'link', 'name': words('Website')},
                {'id': 'future', 'mode': 'soon', 'name': words('Future')},
              ],
              'version': 4,
            });
        }
      }),
    );
    await tester.pumpWidget(
      host(KssAppsAdmin(client: client, defaults: workspaceApps)),
    );
    await tester.pumpAndSettle();
    // Only manager accounts are listed.
    expect(find.byKey(const ValueKey('kss-manager-m1')), findsOneWidget);
    expect(find.byKey(const ValueKey('kss-manager-v1')), findsNothing);
    expect(find.byKey(const ValueKey('kss-manager-o')), findsNothing);
    await tester.ensureVisible(
      find.byKey(const ValueKey('kss-manager-choose-m1')),
    );
    await tester.tap(find.byKey(const ValueKey('kss-manager-choose-m1')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('kss-manager-app-section-zos')),
      findsNothing,
    );
    for (final id in [
      'zos',
      'airlink-company',
      'pharmacy',
      'flights',
      'website',
      'future',
    ]) {
      await tester.tap(find.byKey(ValueKey('kss-manager-app-$id')));
    }
    await tester.tap(find.byKey(const ValueKey('kss-manager-apps-done')));
    await tester.pumpAndSettle();
    expect(sent, {
      'managers': {
        'm1': [
          'zos',
          'airlink-company',
          'pharmacy',
          'flights',
          'website',
          'future',
        ],
      },
      'version': 1,
    });
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('kss-manager-m1')),
        matching: find.text('Drugs › Drugs'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('first manager assignment saves the default app catalog', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final writes = <String>[];
    final client = ZosClient(
      storageKey: 'test',
      store: MemoryStore(),
      client: MockClient((r) async {
        if (r.url.path.endsWith('/staff')) {
          return reply({
            'staff': [
              {'id': 'm1', 'name': 'Ali', 'username': 'ali', 'role': 'manager'},
            ],
          });
        }
        if (r.method == 'PUT') {
          writes.add(r.url.path);
          final body = jsonDecode(r.body) as Map<String, dynamic>;
          return reply({...body, 'version': 1});
        }
        return reply(
          r.url.path.endsWith('/managers')
              ? {'managers': {}, 'version': 0}
              : {'apps': [], 'version': 0},
        );
      }),
    );
    await tester.pumpWidget(
      host(
        KssAppsAdmin(client: client, defaults: workspaceApps.take(2).toList()),
      ),
    );
    await tester.pumpAndSettle();
    final choose = find.byKey(const ValueKey('kss-manager-choose-m1'));
    await tester.ensureVisible(choose);
    await tester.tap(choose);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('kss-manager-app-zos')));
    await tester.tap(find.byKey(const ValueKey('kss-manager-apps-done')));
    await tester.pumpAndSettle();
    expect(writes, ['/api/zos/kss/apps/manage', '/api/zos/kss/apps/managers']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a failed manager lookup never clears existing assignments', (
    tester,
  ) async {
    Map<String, dynamic>? result;
    final client = ZosClient(
      storageKey: 'test',
      store: MemoryStore(),
      client: MockClient((r) async => reply({'detail': 'Unavailable'}, 403)),
    );
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await Navigator.of(context).push<Map<String, dynamic>>(
                MaterialPageRoute(
                  builder: (_) => KssAppEditor(
                    client: client,
                    app: {
                      'id': 'airlink-company',
                      'mode': 'built-in',
                      'name': words('AirLink'),
                    },
                  ),
                ),
              );
            },
            child: const Text('Open editor'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open editor'));
    await tester.pumpAndSettle();
    expect(find.text('The managers could not be loaded.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('kss-app-done')));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result!.containsKey('managers'), isFalse);
  });

  testWidgets('a manager sees only the apps the owner gave', (tester) async {
    final paths = <String>[];
    final client = ZosClient(
      storageKey: 'test',
      store: MemoryStore(),
      client: MockClient((r) async {
        paths.add(r.url.path);
        if (r.url.path == '/api/zos/kss/apps/mine') {
          return reply({
            'owner': false,
            'apps': [
              {'id': 'pharmacy', 'mode': 'items'},
            ],
          });
        }
        return reply({
          'items': [],
          'phone': '',
          'whatsapp': '',
          'version': 0,
          'scope': 'app',
        });
      }),
    );
    await tester.pumpWidget(
      host(KssAppsPage(client: client, defaults: workspaceApps)),
    );
    await tester.pumpAndSettle();
    expect(find.text('My apps'), findsOneWidget);
    expect(find.text('Pharmacy'), findsOneWidget);
    expect(find.byKey(const ValueKey('kss-apps-add')), findsNothing);
    await tester.tap(find.text('Manage items'));
    await tester.pumpAndSettle();
    expect(paths.last, '/api/zos/kss/apps/pharmacy/items/manage');
    expect(find.byKey(const ValueKey('kss-items-add')), findsOneWidget);
  });

  for (final kind in ['built-in', 'items', 'flights', 'link', 'soon']) {
    testWidgets('owner selects multiple managers in a $kind app editor', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1000, 2200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Map<String, dynamic>? result;
      final id = kind == 'built-in' ? 'airlink-company' : 'test-app';
      final client = ZosClient(
        storageKey: 'test',
        store: MemoryStore(),
        client: MockClient(
          (r) async => r.url.path.endsWith('/staff')
              ? reply({
                  'staff': [
                    {
                      'id': 'm1',
                      'name': 'Ali',
                      'username': 'ali',
                      'role': 'manager',
                    },
                    {
                      'id': 'm2',
                      'name': 'Sara',
                      'username': 'sara',
                      'role': 'manager',
                    },
                  ],
                })
              : reply({
                  'version': 1,
                  'managers': {
                    'm1': [id],
                  },
                }),
        ),
      );
      await tester.pumpWidget(
        host(
          Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await Navigator.of(context).push<Map<String, dynamic>>(
                  MaterialPageRoute(
                    builder: (_) => KssAppEditor(
                      client: client,
                      app: {
                        'id': id,
                        'mode': kind,
                        'name': words('Test app'),
                        'link': 'https://example.com',
                      },
                    ),
                  ),
                );
              },
              child: const Text('Open editor'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open editor'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilterChip>(
              find.byKey(const ValueKey('kss-app-manager-m1')),
            )
            .selected,
        isTrue,
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('kss-app-manager-m2')),
      );
      await tester.tap(find.byKey(const ValueKey('kss-app-manager-m2')));
      await tester.tap(find.byKey(const ValueKey('kss-app-done')));
      await tester.pumpAndSettle();
      expect(result!['managers'], {'m1', 'm2'});
      expect(result!['mode'], kind);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'a manager edits a link app on a phone without ownership controls',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Map<String, dynamic>? sent;
      var app = <String, dynamic>{
        'id': 'site',
        'mode': 'link',
        'name': words('Website'),
        'description': words('Company website'),
        'link': 'https://example.com',
        'scope': 'app',
      };
      final paths = <String>[];
      final client = ZosClient(
        storageKey: 'test',
        store: MemoryStore(),
        client: MockClient((r) async {
          paths.add(r.url.path);
          if (r.url.path.endsWith('/mine')) {
            return reply({
              'owner': false,
              'apps': [app],
            });
          }
          expect(r.url.path, '/api/zos/kss/apps/site/manage');
          if (r.method == 'PUT') {
            sent = jsonDecode(r.body);
            app = {...app, 'name': sent!['name'], 'link': sent!['link']};
          }
          return reply({'app': app, 'version': 7});
        }),
      );
      await tester.pumpWidget(
        host(KssAppsPage(client: client, defaults: workspaceApps)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Items'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('kss-my-app-edit-site')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('kss-app-mode')), findsNothing);
      expect(find.byKey(const ValueKey('kss-app-section')), findsNothing);
      expect(find.text('Managers of this app'), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('kss-field-Name-en')),
        'New website',
      );
      await tester.ensureVisible(find.byKey(const ValueKey('kss-app-link')));
      await tester.enterText(
        find.byKey(const ValueKey('kss-app-link')),
        'https://example.com/new',
      );
      await tester.tap(find.byKey(const ValueKey('kss-app-done')));
      await tester.pumpAndSettle();
      expect(sent!['version'], 7);
      expect(sent!['link'], 'https://example.com/new');
      expect(sent!.keys.toSet(), {
        ...kssBusinessFields,
        'name',
        'description',
        'icon',
        'icon_image',
        'cover_image',
        'illustration',
        'color',
        'link',
        'version',
      });
      expect(find.text('New website'), findsOneWidget);
      expect(
        paths.every((p) => !p.contains('/managers') && !p.contains('/staff')),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('app edit conflicts preserve the manager draft', (tester) async {
    await tester.pumpWidget(
      host(
        KssAppEditor(
          app: {'id': 'soon', 'mode': 'soon', 'name': words('Future')},
          managerEditing: true,
          saveApp: (_) async => throw ZosError('Changed', 409),
        ),
      ),
    );
    await tester.enterText(
      find.byKey(const ValueKey('kss-field-Name-en')),
      'Keep my changes',
    );
    await tester.tap(find.byKey(const ValueKey('kss-app-done')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('kss-field-Name-en')))
          .controller!
          .text,
      'Keep my changes',
    );
    expect(
      find.text('This list changed. Refresh and try again.'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('kss-app-done')), findsOneWidget);
  });

  for (final width in [390.0, 1280.0]) {
    testWidgets(
      'manager creates a first app in a section and edits it at $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final apps = <Map<String, dynamic>>[];
        final writes = <Map<String, dynamic>>[];
        final client = ZosClient(
          storageKey: 'test',
          store: MemoryStore(),
          client: MockClient((r) async {
            if (r.url.path.endsWith('/mine')) {
              return reply({
                'owner': false,
                'can_create': true,
                'apps': apps,
                'sections': [
                  {
                    'id': 'section-food',
                    'mode': 'section',
                    'name': words('Restaurants'),
                  },
                ],
              });
            }
            if (r.url.path == '/api/zos/kss/apps' && r.method == 'POST') {
              final body = jsonDecode(r.body) as Map<String, dynamic>;
              writes.add(body);
              apps.add({...body, 'id': 'app-created', 'scope': 'app'});
              return reply({'app': apps.single, 'version': 2}, 201);
            }
            expect(r.url.path, '/api/zos/kss/apps/app-created/manage');
            if (r.method == 'PUT') {
              final body = jsonDecode(r.body) as Map<String, dynamic>;
              apps[0] = {...apps.single, 'name': body['name']};
            }
            return reply({'app': apps.single, 'version': 2});
          }),
        );
        await tester.pumpWidget(
          host(KssAppsPage(client: client, defaults: workspaceApps)),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('kss-manager-add-app')));
        await tester.pumpAndSettle();
        expect(find.text('Managers of this app'), findsNothing);
        await tester.enterText(
          find.byKey(const ValueKey('kss-field-Name-en')),
          'My restaurant',
        );
        await tester.tap(find.byKey(const ValueKey('kss-app-done')));
        await tester.pumpAndSettle();
        expect(find.text('Choose a section for this app.'), findsOneWidget);
        expect(writes, isEmpty);
        final section = find.byKey(const ValueKey('kss-app-section'));
        await tester.ensureVisible(section);
        await tester.tap(section);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Restaurants').last);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('kss-app-mode')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('kss-app-done')));
        await tester.pumpAndSettle();
        expect(writes.single.keys.toSet(), {
          ...kssBusinessFields,
          'name',
          'description',
          'icon',
          'icon_image',
          'cover_image',
          'illustration',
          'color',
          'link',
          'mode',
          'parent',
        });
        expect(writes.single['parent'], 'section-food');
        expect(writes.single['mode'], 'items');
        expect(find.text('My restaurant'), findsOneWidget);
        expect(find.text('Manage items'), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey('kss-my-app-edit-app-created')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('kss-field-Name-en')),
          'Renamed restaurant',
        );
        await tester.tap(find.byKey(const ValueKey('kss-app-done')));
        await tester.pumpAndSettle();
        expect(find.text('Renamed restaurant'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('manager creation requires an existing section', (tester) async {
    final client = ZosClient(
      storageKey: 'test',
      store: MemoryStore(),
      client: MockClient(
        (r) async => reply({
          'owner': false,
          'can_create': true,
          'apps': [],
          'sections': [],
        }),
      ),
    );
    await tester.pumpWidget(
      host(KssAppsPage(client: client, defaults: workspaceApps)),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('kss-manager-add-app')),
          )
          .onPressed,
      isNull,
    );
    expect(find.text('Ask the owner to add a section first.'), findsOneWidget);
  });

  testWidgets('a manager with no apps is told so', (tester) async {
    final client = ZosClient(
      storageKey: 'test',
      store: MemoryStore(),
      client: MockClient((r) async => reply({'owner': false, 'apps': []})),
    );
    await tester.pumpWidget(
      host(KssAppsPage(client: client, defaults: workspaceApps)),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('kss-my-apps-empty')), findsOneWidget);
  });

  testWidgets('app settings hold details contacts location and timed offers', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Map<String, dynamic>? saved;
    await tester.pumpWidget(
      host(
        KssAppEditor(
          app: {
            'id': 'shop',
            'mode': 'items',
            'name': words('My shop'),
            'lat': 37.14,
            'lng': 42.68,
          },
          managerEditing: true,
          saveApp: (value) async {
            saved = value;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> fill(String key, String text) async {
      final field = find.byKey(ValueKey(key));
      await tester.ensureVisible(field);
      await tester.enterText(field, text);
    }

    await fill('kss-field-App details-en', 'Open every day');
    await fill('kss-app-phone', '+9647501111111');
    await fill('kss-app-whatsapp', 'invalid');
    await tester.tap(find.byKey(const ValueKey('kss-app-done')));
    await tester.pumpAndSettle();
    expect(saved, isNull);
    await fill('kss-app-whatsapp', '+9647502222222');
    await fill('kss-field-Address-en', 'Main street');
    await fill('kss-field-Offer text-en', 'Free delivery');
    await fill('kss-app-offer-ends', '2099-13-01');
    await tester.tap(find.byKey(const ValueKey('kss-app-done')));
    await tester.pumpAndSettle();
    expect(saved, isNull);
    await fill('kss-app-offer-ends', '2099-01-31');
    await tester.tap(find.byKey(const ValueKey('kss-app-done')));
    await tester.pumpAndSettle();
    expect(saved!['details'], words('Open every day'));
    expect(saved!['phone'], '+9647501111111');
    expect(saved!['whatsapp'], '+9647502222222');
    expect(saved!['address'], words('Main street'));
    expect(saved!['lat'], 37.14);
    expect(saved!['offer_text'], words('Free delivery'));
    expect(kssOfferDay(saved!['offer_ends']), '2099-01-31');
    expect(tester.takeException(), isNull);
  });

  testWidgets('owner item editor sends only photos and changed price', (
    tester,
  ) async {
    Map<String, dynamic>? sent;
    final client = ZosClient(
      storageKey: 'test',
      store: MemoryStore(),
      client: MockClient((r) async {
        if (r.method == 'PUT') sent = jsonDecode(r.body);
        return reply({
          'items': [
            {
              'id': 'tea',
              'name': words('Tea'),
              'text': words('Saved information'),
              'price_iqd': sent == null ? 1000 : 2000,
              'managers': ['m1'],
            },
          ],
          'version': sent == null ? 1 : 2,
          'scope': 'owner',
        });
      }),
    );
    await tester.pumpWidget(
      host(KssItemsAdmin(client: client, appId: 'shop', title: 'Shop')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('kss-items-edit-0')));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(find.byType(FilterChip), findsNothing);
    await tester.enterText(
      find.byKey(const ValueKey('kss-item-price')),
      '2000',
    );
    await tester.tap(find.byKey(const ValueKey('kss-item-done')));
    await tester.pumpAndSettle();
    expect(sent!['item'], {
      'id': 'tea',
      'price_iqd': 2000,
      'image': '',
      'images': [],
    });
    expect(find.text('2,000 IQD'), findsOneWidget);
  });

  testWidgets('a manager chosen for some items edits one item at a time', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final calls = <String>[];
    Map<String, dynamic>? sent;
    final client = ZosClient(
      storageKey: 'test',
      store: MemoryStore(),
      client: MockClient((r) async {
        calls.add('${r.method} ${r.url.path}');
        if (r.method == 'PUT') sent = jsonDecode(r.body);
        final tea = {
          'id': 'tea',
          'name': words('Tea'),
          'price_iqd': sent == null ? 1000 : 2000,
          'managers': ['m1'],
        };
        return reply({
          'items': [tea],
          'phone': '',
          'whatsapp': '',
          'version': sent == null ? 1 : 2,
          'scope': 'items',
        });
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: KssItemsAdmin(client: client, appId: 'shop', title: 'Shop'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('kss-items-add')), findsOneWidget);
    expect(find.byKey(const ValueKey('kss-items-whatsapp')), findsNothing);
    expect(find.byKey(const ValueKey('kss-items-delete-0')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('kss-items-edit-0')));
    await tester.pumpAndSettle();
    // A manager cannot choose who edits the item.
    expect(find.text('Managers who can edit this item'), findsNothing);
    await tester.enterText(
      find.byKey(const ValueKey('kss-item-price')),
      '2000',
    );
    await tester.tap(find.byKey(const ValueKey('kss-item-done')));
    await tester.pumpAndSettle();
    expect(calls, [
      'GET /api/zos/kss/apps/shop/items/manage',
      'PUT /api/zos/kss/apps/shop/items/manage/tea',
    ]);
    expect(sent!['version'], 1);
    expect(sent!['item'].containsKey('managers'), isFalse);
    expect(find.text('2,000 IQD'), findsOneWidget);
  });

  for (final scope in ['app', 'items']) {
    for (final width in [390.0, 1280.0]) {
      testWidgets('manager $scope scope adds and edits an item at $width', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        var version = 1;
        final items = <Map<String, dynamic>>[
          {'id': 'tea', 'name': words('Tea')},
        ];
        final writes = <String>[];
        final client = ZosClient(
          storageKey: 'test',
          store: MemoryStore(),
          client: MockClient((r) async {
            if (r.url.path.endsWith('/mine')) {
              return reply({
                'owner': false,
                'apps': [
                  {
                    'id': 'shop',
                    'mode': 'items',
                    'name': words('Shop'),
                    'scope': scope,
                  },
                ],
              });
            }
            if (r.method != 'GET') {
              writes.add('${r.method} ${r.url.path}');
              final body = jsonDecode(r.body) as Map<String, dynamic>;
              expect(body['version'], version);
              final item = Map<String, dynamic>.from(body['item']);
              if (r.method == 'POST') {
                items.add({
                  ...item,
                  'id': 'coffee',
                  'managers': scope == 'items' ? ['m1'] : [],
                });
              } else {
                items[1] = {...item, 'id': 'coffee'};
              }
              version++;
            }
            return reply({
              'items': items,
              'version': version,
              'scope': scope,
              'phone': '',
              'whatsapp': '',
            });
          }),
        );
        await tester.pumpWidget(
          host(KssAppsPage(client: client, defaults: workspaceApps)),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('kss-my-app-add-item-shop')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('kss-item-done')), findsOneWidget);
        expect(find.text('Managers who can edit this item'), findsNothing);
        expect(find.byKey(const ValueKey('kss-field-Name-en')), findsNothing);
        final price = find.byKey(const ValueKey('kss-item-price'));
        await tester.ensureVisible(price);
        await tester.enterText(price, '2000');
        await tester.tap(find.byKey(const ValueKey('kss-item-done')));
        await tester.pumpAndSettle();
        expect(find.text('2,000 IQD'), findsOneWidget);
        await tester.ensureVisible(
          find.byKey(const ValueKey('kss-items-edit-1')),
        );
        await tester.tap(find.byKey(const ValueKey('kss-items-edit-1')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('kss-field-Name-en')), findsNothing);
        await tester.ensureVisible(price);
        await tester.enterText(price, '3000');
        await tester.tap(find.byKey(const ValueKey('kss-item-done')));
        await tester.pumpAndSettle();
        expect(find.text('3,000 IQD'), findsOneWidget);
        expect(items[1]['price_iqd'], 3000);
        expect(items.first['name'], words('Tea'));
        expect(writes, [
          'POST /api/zos/kss/apps/shop/items/manage',
          'PUT /api/zos/kss/apps/shop/items/manage/coffee',
        ]);
        if (scope == 'items') {
          expect(
            find.byKey(const ValueKey('kss-items-delete-0')),
            findsNothing,
          );
          expect(find.byKey(const ValueKey('kss-items-phone')), findsNothing);
        }
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('a failed manager item save preserves the draft', (tester) async {
    final client = ZosClient(
      storageKey: 'test',
      store: MemoryStore(),
      client: MockClient(
        (r) async => r.method == 'POST'
            ? reply({'detail': 'Changed'}, 409)
            : reply({'scope': 'app', 'items': [], 'version': 1}),
      ),
    );
    await tester.pumpWidget(
      host(
        KssItemsAdmin(
          client: client,
          appId: 'shop',
          title: 'Shop',
          addOnOpen: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('kss-item-price')),
      '7000',
    );
    await tester.tap(find.byKey(const ValueKey('kss-item-done')));
    await tester.pumpAndSettle();
    expect(
      find.text('This list changed. Refresh and try again.'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('kss-item-price')))
          .controller!
          .text,
      '7000',
    );
    expect(find.byKey(const ValueKey('kss-item-done')), findsOneWidget);
  });

  testWidgets('a stale list tells the owner to refresh', (tester) async {
    final client = ZosClient(
      storageKey: 'test',
      store: MemoryStore(),
      client: MockClient(
        (r) async => r.method == 'PUT'
            ? reply({'detail': 'changed'}, 409)
            : reply({'apps': [], 'version': 3}),
      ),
    );
    await tester.pumpWidget(
      host(KssAppsAdmin(client: client, defaults: workspaceApps)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('kss-apps-add')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('kss-field-Name-en')),
      'Bakery',
    );
    await tester.tap(find.byKey(const ValueKey('kss-app-done')));
    await tester.pumpAndSettle();
    expect(
      find.text('This list changed. Refresh and try again.'),
      findsOneWidget,
    );
  });

  for (final width in [320.0, 390.0, 768.0, 1280.0]) {
    testWidgets('sections → apps → items and back at $width', (tester) async {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var itemReads = 0;
      final api = Api(
        client: MockClient((r) async {
          if (r.url.path == '/api/zos/kss/apps') {
            return reply({
              'saved': true,
              'apps': [
                {'id': 'airlink-company', 'mode': 'built-in'},
                {'id': 'zos', 'mode': 'built-in'},
                {'id': 'food', 'name': words('Restaurants'), 'mode': 'items'},
                {
                  'id': 'pizza',
                  'name': words('Pizza House'),
                  'mode': 'items',
                  'parent': 'food',
                },
              ],
            });
          }
          expect(r.url.path, '/api/zos/kss/apps/pizza/items');
          itemReads++;
          return reply({
            'items': [
              {'id': 'm', 'name': words('Margherita'), 'price_iqd': 7000},
            ],
            'phone': '',
            'whatsapp': '',
          });
        }),
      );
      await tester.pumpWidget(
        KssWorkspace(
          defaults: workspaceApps,
          homePath: '/KSS',
          api: api,
          appBuilders: {
            'zos': (_) => const Text('Transport page'),
            'airlink-company': (_) => const Text('AirLink page'),
          },
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('kss-tab-1')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Restaurants');
      await tester.pumpAndSettle();
      final section = find.widgetWithText(ListTile, 'Restaurants');
      expect(section, findsOneWidget);
      expect(find.byKey(const ValueKey('workspace-app-pizza')), findsNothing);
      expect(itemReads, 0);
      await tester.ensureVisible(section);
      await tester.pumpAndSettle();
      await tester.tap(section);
      await tester.pumpAndSettle();
      final pizza = find.byKey(const ValueKey('workspace-app-pizza'));
      expect(pizza, findsOneWidget);
      expect(find.byKey(const ValueKey('kss-basket-open')), findsNothing);
      expect(itemReads, 0);
      await tester.ensureVisible(pizza);
      await tester.tap(pizza);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('kss-item-m')), findsOneWidget);
      expect(find.text('7,000 IQD'), findsOneWidget);
      expect(itemReads, 1);
      expect(find.byKey(const ValueKey('kss-tab-1')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('mini-home-pizza')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('kss-tab-1')));
      await tester.pumpAndSettle();
      expect(section, findsOneWidget);
      await tester.ensureVisible(section);
      await tester.pumpAndSettle();
      await tester.tap(section);
      await tester.pumpAndSettle();
      await tester.ensureVisible(pizza);
      await tester.tap(pizza);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('kss-item-m')), findsOneWidget);
      expect(find.text('7,000 IQD'), findsOneWidget);
      expect(itemReads, 1);
      // Back returns to the section the app was opened from, not KSS Home.
      await tester.tap(find.byKey(const ValueKey('mini-back-pizza')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('kss-item-m')), findsNothing);
      expect(pizza, findsOneWidget);
      // The phone's Back does the same.
      await tester.ensureVisible(pizza);
      await tester.tap(pizza);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('kss-item-m')), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('kss-item-m')), findsNothing);
      expect(pizza, findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  test('hidden saved sections never fall back to the default apps', () {
    final catalog = KssCatalog.from(
      workspaceApps,
      [],
      home: '/KSS',
      fallbackToDefaults: false,
    );
    expect(catalog.apps, isEmpty);
    expect(catalog.sections, isEmpty);
  });

  testWidgets('owner creates a section without an item editor', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Map<String, dynamic>? sent;
    final client = ZosClient(
      storageKey: 'test',
      store: MemoryStore(),
      client: MockClient((r) async {
        if (r.url.path == '/api/zos/kss/apps/manage' && r.method == 'PUT') {
          sent = jsonDecode(r.body);
          return reply({
            'version': 1,
            'apps': [
              for (final row in sent!['apps'] as List)
                {...row as Map, 'id': row['id'] ?? 'section-new'},
            ],
          });
        }
        if (r.url.path == '/api/zos/staff') return reply({'staff': []});
        if (r.url.path == '/api/zos/kss/apps/managers') {
          return reply({'version': 0, 'managers': {}});
        }
        return reply({'apps': [], 'version': 0});
      }),
    );
    await tester.pumpWidget(
      host(KssAppsAdmin(client: client, defaults: workspaceApps)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('kss-apps-add')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('kss-app-mode')), findsNothing);
    await tester.enterText(
      find.byKey(const ValueKey('kss-field-Name-en')),
      'Education',
    );
    await tester.tap(find.byKey(const ValueKey('kss-app-done')));
    await tester.pumpAndSettle();
    final added = (sent!['apps'] as List).last;
    expect(added['mode'], 'section');
    expect(added['parent'], '');
    expect(find.byKey(const ValueKey('kss-items-add')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the owner adds an app inside an app and deletes both', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Map<String, dynamic>? managersSaved;
    var apps = <String, dynamic>{
      'apps': [
        {'id': 'airlink-company', 'mode': 'built-in'},
        {'id': 'zos', 'mode': 'built-in'},
        {'id': 'food', 'name': words('Restaurants'), 'mode': 'items'},
      ],
      'version': 1,
    };
    final client = ZosClient(
      storageKey: 'test',
      store: MemoryStore(),
      client: MockClient((r) async {
        if (r.url.path == '/api/zos/staff') {
          return reply({
            'staff': [
              {
                'id': 'm1',
                'name': 'Karwan',
                'username': 'karwan',
                'role': 'manager',
              },
              {'id': 'v1', 'name': 'Viewer', 'username': 'v', 'role': 'viewer'},
            ],
          });
        }
        if (r.url.path == '/api/zos/kss/apps/managers') {
          if (r.method == 'PUT') {
            managersSaved = jsonDecode(r.body) as Map<String, dynamic>;
          }
          return reply({'managers': {}, 'version': 0});
        }
        if (r.url.path.endsWith('/items/manage')) {
          return reply({
            'items': [],
            'phone': '',
            'whatsapp': '',
            'version': 0,
            'scope': 'owner',
          });
        }
        if (r.method == 'PUT') {
          final body = jsonDecode(r.body) as Map<String, dynamic>;
          apps = {
            'apps': [
              for (final row in body['apps'] as List)
                {...row as Map, 'id': row['id'] ?? 'app-pizza'},
            ],
            'version': (apps['version'] as int) + 1,
          };
        }
        return reply(apps);
      }),
    );
    await tester.pumpWidget(
      host(KssAppsAdmin(client: client, defaults: workspaceApps)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('kss-apps-add-inside-4')));
    await tester.pumpAndSettle();
    expect(find.text('Add app · Restaurants'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('kss-field-Name-en')),
      'Pizza House',
    );
    // Only manager accounts can be chosen.
    expect(find.byKey(const ValueKey('kss-app-manager-v1')), findsNothing);
    await tester.ensureVisible(
      find.byKey(const ValueKey('kss-app-manager-m1')),
    );
    await tester.tap(find.byKey(const ValueKey('kss-app-manager-m1')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('kss-app-done')));
    await tester.pumpAndSettle();
    expect(managersSaved, {
      'managers': {
        'm1': ['app-pizza'],
      },
      'version': 0,
    });
    // The new restaurant's Items page opens, to add its items.
    expect(find.byKey(const ValueKey('kss-items-add')), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    final saved = apps['apps'] as List;
    expect(saved.last['parent'], 'section-food');
    expect(saved.last['mode'], 'items');
    expect(find.text('Pizza House'), findsOneWidget);
    // An app inside cannot get apps inside it.
    expect(find.byKey(const ValueKey('kss-apps-add-inside-6')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('kss-apps-delete-4')));
    await tester.pumpAndSettle();
    expect(find.textContaining('with the 2 apps inside it'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(
      [
        for (final a in apps['apps'] as List)
          if (a['mode'] != 'section') a['id'],
      ],
      ['airlink-company', 'zos'],
    );
  });
}
