import 'dart:convert';
import 'package:airlink_isp_os/airlink_advertisements.dart';
import 'package:airlink_isp_os/api.dart';
import 'package:airlink_isp_os/app_language.dart';
import 'package:airlink_isp_os/kss_ads.dart';
import 'package:airlink_isp_os/zos_entry.dart';
import 'package:flutter/material.dart';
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

Map<String, dynamic> adRow(String id, String title, {String app = ''}) => {
  'id': id,
  'title': words(title, '$title KU'),
  'text': words('About $title'),
  'image': '',
  'app': app,
};

Widget host(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  tearDown(() => setAppLanguage(AppLanguage.english));

  testWidgets('the banner slides the ads and its button opens the app', (
    tester,
  ) async {
    final opened = <String>[];
    final feed = KssAdsFeed(
      preview: [
        KssAd(adRow('a', 'Fast internet', app: 'transport')),
        KssAd(adRow('b', 'New taxis')),
      ],
    );
    addTearDown(feed.dispose);
    await tester.pumpWidget(
      host(KssAdBanner(feed: feed, onOpenApp: opened.add)),
    );
    expect(find.text('Fast internet'), findsOneWidget);
    expect(find.text('About Fast internet'), findsOneWidget);
    await tester.tap(find.text('Open app'));
    expect(opened, ['zos']);
    // It turns to the next ad by itself.
    await tester.pump(const Duration(seconds: 8));
    await tester.pumpAndSettle();
    expect(find.text('New taxis'), findsOneWidget);
    expect(find.text('Open app'), findsNothing);
    // Badini text is used when the owner wrote it.
    setAppLanguage(AppLanguage.badini);
    await tester.pump();
    expect(find.text('New taxis KU'), findsOneWidget);
  });

  testWidgets('no ads means no banner space', (tester) async {
    final feed = KssAdsFeed(preview: const []);
    addTearDown(feed.dispose);
    await tester.pumpWidget(host(KssAdBanner(feed: feed, onOpenApp: (_) {})));
    expect(find.byKey(const ValueKey('kss-ad-banner')), findsNothing);
  });

  testWidgets('the feed reads the public list from the server', (tester) async {
    final paths = <String>[];
    final feed = KssAdsFeed(
      api: Api(
        client: MockClient((r) async {
          paths.add(r.url.path);
          return reply({
            'ads': [adRow('a', 'Fast internet')],
            'seconds_per_ad': 12,
          });
        }),
      ),
    );
    await tester.runAsync(() => feed.load());
    expect(paths.last, '/api/zos/kss/ads');
    expect(feed.ads.single.title, 'Fast internet');
    expect(feed.secondsPerAd, 12);
    feed.dispose(); // stops its one-minute refresh
  });

  testWidgets('the TV screen plays ads with no buttons', (tester) async {
    final feed = KssAdsFeed(
      preview: [
        KssAd(adRow('a', 'Fast internet', app: 'transport')),
        KssAd(adRow('b', 'New taxis')),
      ],
    );
    addTearDown(feed.dispose);
    await tester.pumpWidget(KssAdScreen(feed: feed));
    expect(find.text('Fast internet'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
    await tester.pump(const Duration(seconds: 8));
    await tester.pumpAndSettle();
    expect(find.text('New taxis'), findsOneWidget);
  });

  testWidgets('the TV screen shows KSS when there are no ads', (tester) async {
    final feed = KssAdsFeed(preview: const []);
    addTearDown(feed.dispose);
    await tester.pumpWidget(KssAdScreen(feed: feed));
    expect(find.byKey(const ValueKey('kss-screen-empty')), findsOneWidget);
  });

  test('/KSS?screen opens the TV screen; other addresses do not', () {
    expect(zosAppFor(Uri.parse('/KSS?screen')), isA<KssAdScreen>());
    expect(zosAppFor(Uri.parse('/kss?screen=1')), isA<KssAdScreen>());
    expect(zosAppFor(Uri.parse('/KSS')), isNot(isA<KssAdScreen>()));
    expect(
      zosAppFor(Uri.parse('/KSS/office?screen')),
      isNot(isA<KssAdScreen>()),
    );
  });

  testWidgets('the owner adds, orders and deletes ads in KSS office', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var server = <String, dynamic>{
      'ads': [],
      'seconds_per_ad': 8,
      'version': 0,
    };
    final puts = <Map<String, dynamic>>[];
    final client = ZosClient(
      storageKey: 'test',
      store: MemoryStore(),
      client: MockClient((r) async {
        expect(r.url.path, '/api/zos/kss/ads/manage');
        if (r.method == 'PUT') {
          final body = jsonDecode(r.body) as Map<String, dynamic>;
          puts.add(body);
          if (body['version'] != server['version']) return reply({}, 409);
          server = {
            'ads': [
              for (final (i, ad) in (body['ads'] as List).indexed)
                {...ad as Map, 'id': ad['id'] ?? 'id-$i-${puts.length}'},
            ],
            'seconds_per_ad': body['seconds_per_ad'],
            'version': (server['version'] as int) + 1,
          };
        }
        return reply(server);
      }),
    );
    await tester.pumpWidget(host(KssAdsAdmin(client: client)));
    await tester.pumpAndSettle();
    expect(find.textContaining('/KSS?screen'), findsOneWidget);

    Future<void> add(String title) async {
      await tester.tap(find.byKey(const ValueKey('kss-ads-add')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, title);
      await tester.tap(find.byKey(const ValueKey('kss-ad-done')));
      await tester.pumpAndSettle();
    }

    // The English title is required.
    await tester.tap(find.byKey(const ValueKey('kss-ads-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('kss-ad-done')));
    await tester.pump();
    expect(find.byKey(const ValueKey('kss-ad-error')), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(puts, isEmpty);

    await add('Fast internet');
    await add('New taxis');
    expect(puts.length, 2);
    expect(puts.last['ads'], hasLength(2));
    expect(puts.last['ads'][1]['title']['en'], 'New taxis');
    expect(puts.last['ads'][1]['enabled'], true);
    expect(find.text('Fast internet'), findsOneWidget);

    await tester.tap(find.byTooltip('Move up').last);
    await tester.pumpAndSettle();
    expect(
      [for (final ad in server['ads'] as List) ad['title']['en']],
      ['New taxis', 'Fast internet'],
    );

    await tester.tap(find.byKey(const ValueKey('kss-ads-delete-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(
      [for (final ad in server['ads'] as List) ad['title']['en']],
      ['Fast internet'],
    );
  });

  testWidgets('Home & TV ads is a tab of the office Advertisements page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final client = ZosClient(
      storageKey: 'test',
      store: MemoryStore(),
      client: MockClient((r) async {
        if (r.url.path == '/api/zos/kss/ads/manage') {
          return reply({'ads': [], 'seconds_per_ad': 8, 'version': 0});
        }
        if (r.url.path == '/api/zos/airlink/advertisements') {
          return reply({'offers': []});
        }
        return reply({}, 404);
      }),
    );
    await tester.pumpWidget(host(AirLinkAdvertisements(client: client)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('airlink-admin-tab-kss-ads')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('kss-ads-add')), findsOneWidget);
  });
}
