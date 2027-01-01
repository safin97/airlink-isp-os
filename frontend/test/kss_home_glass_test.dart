import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zos/zos.dart';
import 'package:airlink_isp_os/app_language.dart';
import 'package:airlink_isp_os/app_workspace.dart';
import 'package:airlink_isp_os/kss_design.dart';
import 'package:airlink_isp_os/kss_home.dart';
import 'package:airlink_isp_os/kss_session.dart';

Map<String, String> words(String value) => {
  'en': value,
  'ku': value,
  'ckb': value,
  'ar': value,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const apps = [
    WorkspaceAppDefinition(
      id: 'zos',
      name: 'Transport',
      description: '',
      path: '/KSS/customer/zos',
      icon: Icons.local_taxi,
      colors: [kssBlue, kssYellow],
    ),
    WorkspaceAppDefinition(
      id: 'airlink-company',
      name: 'AirLink',
      description: '',
      path: '/KSS/customer/airlink',
      icon: Icons.wifi,
      colors: [kssBlue, kssYellow],
    ),
  ];
  final config = {
    'shortcuts': [
      {
        'id': 'internet',
        'name': words('Internet'),
        'app_id': 'airlink-company',
        'action': 'app',
      },
      {
        'id': 'wallet',
        'name': words('Wallet'),
        'app_id': '',
        'action': 'wallet',
      },
    ],
    'popular': [],
  };

  KssSession session(Map<String, dynamic> preferences, List<String> requests) =>
      KssSession(
        client: ZosClient(
          storageKey: 'zos.customer',
          store: (MemoryStore()..write('zos.customer', 'fixture-customer')),
          client: MockClient((request) async {
            requests.add('${request.method} ${request.url.path}');
            Object data = {};
            if (request.url.path == '/api/zos/kss/superapp/me') {
              data = {
                'id': 'fixture',
                'name': 'Test customer',
                'preferences': preferences,
                'version': 0,
                'unread': 0,
              };
            }
            if (request.url.path == '/api/zos/kss/superapp/preferences') {
              final body = kssMap(jsonDecode(request.body));
              preferences
                ..clear()
                ..addAll(body..remove('version'));
              data = {
                'id': 'fixture',
                'preferences': preferences,
                'version': 1,
              };
            }
            if (request.url.path == '/api/zos/kss/wallet') {
              data = {
                'balance_iqd': 1250000,
                'config': {'enabled': true},
              };
            }
            return http.Response(
              jsonEncode(data),
              200,
              headers: {'content-type': 'application/json'},
            );
          }),
        ),
      );

  Future<List<String>> pump(
    WidgetTester tester,
    KssSession account, {
    TextDirection direction = TextDirection.ltr,
    Brightness brightness = Brightness.light,
  }) async {
    final opened = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: kssTheme(brightness),
        home: Directionality(
          textDirection: direction,
          child: Scaffold(
            body: KssHome(
              apps: apps,
              sections: const [],
              appSections: const {},
              config: config,
              session: account,
              onOpenApp: opened.add,
              onSection: (_) {},
              onService: (_) {},
            ),
            bottomNavigationBar: KssBottomNavigation(
              session: account,
              onHome: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return opened;
  }

  String balance(WidgetTester tester) => tester
      .widget<Text>(find.byKey(const ValueKey('kss-home-balance')))
      .textSpan!
      .toPlainText();

  for (final (brightness, glass) in [
    (Brightness.light, KssGlass.day),
    (Brightness.dark, KssGlass.night),
  ]) {
    testWidgets('home and its bar follow the $brightness appearance', (
      tester,
    ) async {
      final account = session({}, []);
      await pump(tester, account, brightness: brightness);
      expect(
        find.byWidgetPredicate(
          (w) => w is ColoredBox && w.color == glass.background,
        ),
        findsWidgets,
      );
      final bar = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byType(KssBottomNavigation),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      expect((bar.decoration as BoxDecoration).color, glass.bar);
      final welcome = tester.widget<Text>(find.text('Welcome back to'));
      expect(welcome.style?.color, glass.muted);
      final home = tester.widget<Text>(find.text(tr('Home')).last);
      expect(home.style?.color, glass.active);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      account.dispose();
    });
  }

  for (final direction in TextDirection.values) {
    testWidgets(
      'language, appearance and help sit at the top end ($direction)',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final account = session({}, []);
        await pump(tester, account, direction: direction);
        final tools = tester.getRect(
          find.byKey(const ValueKey('kss-home-tools')),
        );
        final welcome = tester.getRect(find.text('Welcome back to'));
        expect(tools.bottom, lessThanOrEqualTo(welcome.top));
        if (direction == TextDirection.ltr) {
          expect(tools.right, greaterThan(390 - 40));
        } else {
          expect(tools.left, lessThan(40));
        }
        for (final key in [
          'workspace-language-selector',
          'kss-home-appearance',
          'zos-help-center',
        ]) {
          final control = find.byKey(ValueKey(key));
          expect(control, findsOneWidget);
          expect(
            find.descendant(
              of: find.byKey(const ValueKey('kss-home-tools')),
              matching: control,
            ),
            findsOneWidget,
          );
        }
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('zos-help-center')),
            matching: find.byIcon(Icons.headphones_rounded),
          ),
          findsOneWidget,
        );
        expect(find.byIcon(Icons.mic_rounded), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        account.dispose();
      },
    );
  }

  for (final (brightness, icon, next) in [
    (Brightness.light, Icons.dark_mode_outlined, 'night'),
    (Brightness.dark, Icons.light_mode_outlined, 'day'),
  ]) {
    testWidgets('one tap switches $brightness to $next', (tester) async {
      final before = zosAppearance.mode;
      addTearDown(() => zosAppearance.setMode(before));
      final account = session({}, []);
      await pump(tester, account, brightness: brightness);
      final toggle = find.byKey(const ValueKey('kss-home-appearance'));
      expect(
        find.descendant(of: toggle, matching: find.byIcon(icon)),
        findsOneWidget,
      );
      await tester.tap(toggle);
      await tester.pump();
      expect(zosAppearance.mode, next);
      expect(find.byType(PopupMenuItem<String>), findsNothing);
      await tester.pumpWidget(const SizedBox());
      account.dispose();
    });
  }

  testWidgets('wallet card shows the balance and hides it on request', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final requests = <String>[];
    final account = session({}, requests);
    await pump(tester, account);
    expect(balance(tester), '1,250,000 IQD');
    expect(requests, contains('GET /api/zos/kss/wallet'));

    await tester.tap(find.byKey(const ValueKey('kss-home-balance-toggle')));
    await tester.pumpAndSettle();
    expect(account.preferences['hide_balance'], isTrue);
    expect(balance(tester), '•••••• IQD');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    account.dispose();
  });

  testWidgets('wallet actions and the AirLink card open the right places', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final account = session({}, []);
    final opened = await pump(tester, account);

    await tester.tap(find.bySemanticsLabel('Scan & pay'));
    await tester.pump();
    expect(account.tab, 2);
    account.show(0);
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsLabel('Top up'));
    await tester.pump();
    expect(account.tab, 3);
    account.show(0);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const ValueKey('kss-home-airlink')));
    await tester.tap(find.text('Pay'));
    await tester.pumpAndSettle();
    expect(opened, ['airlink-company']);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    account.dispose();
  });

  testWidgets('Taxiu never appears in the home shortcuts', (tester) async {
    final account = session({}, []);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KssHome(
            apps: apps,
            sections: const [],
            appSections: const {},
            config: {
              'shortcuts': [
                {
                  'id': 'taxi',
                  'name': words('Taxiu'),
                  'app_id': 'zos',
                  'action': 'taxi',
                },
                ...config['shortcuts'] as List,
              ],
              'popular': ['taxi'],
            },
            session: account,
            onOpenApp: (_) {},
            onSection: (_) {},
            onService: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Taxiu'), findsNothing);
    expect(find.text('Internet'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    account.dispose();
  });

  testWidgets('a section shortcut opens its section, not an app', (
    tester,
  ) async {
    final account = session({}, []);
    final sections = <String?>[], opened = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KssHome(
            apps: apps,
            sections: const [
              WorkspaceAppDefinition(
                id: 'section-internet',
                name: 'Internet',
                description: '',
                path: '/KSS?section=section-internet',
                icon: Icons.wifi,
                colors: [kssBlue, kssYellow],
              ),
            ],
            appSections: const {'airlink-company': 'section-internet'},
            config: {
              'shortcuts': [
                {
                  'id': 'internet',
                  'name': words('Internet'),
                  'app_id': 'section-internet',
                  'action': 'section',
                },
              ],
              'popular': [],
            },
            session: account,
            onOpenApp: opened.add,
            onSection: sections.add,
            onService: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Internet'));
    await tester.pumpAndSettle();
    expect(sections, ['section-internet']);
    expect(opened, isEmpty);
    await tester.pumpWidget(const SizedBox());
    account.dispose();
  });

  testWidgets('AirLink card is hidden when the AirLink app is not published', (
    tester,
  ) async {
    final account = session({}, []);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KssHome(
            apps: [apps.first],
            sections: const [],
            appSections: const {},
            config: config,
            session: account,
            onOpenApp: (_) {},
            onSection: (_) {},
            onService: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('kss-home-airlink')), findsNothing);
    await tester.pumpWidget(const SizedBox());
    account.dispose();
  });

  testWidgets('home lays out right to left in Arabic without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    appLanguage.value = AppLanguage.arabic;
    addTearDown(() => appLanguage.value = AppLanguage.english);
    final account = session({}, []);
    await pump(tester, account, direction: TextDirection.rtl);
    expect(find.text('شركة AirLink'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    account.dispose();
  });
}
