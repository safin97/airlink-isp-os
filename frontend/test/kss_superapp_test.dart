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
import 'package:airlink_isp_os/kss_words.dart';
import 'package:airlink_isp_os/kss_owner.dart';

Map<String, String> words(String value) => {
  'en': value,
  'ku': value,
  'ckb': value,
  'ar': value,
};
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const app = WorkspaceAppDefinition(
    id: 'zos',
    name: 'Transport',
    description: 'Taxi & bus rides',
    path: '/KSS/customer/zos',
    icon: Icons.local_taxi,
    colors: [kssBlue, kssYellow],
    featured: true,
  );
  const section = WorkspaceAppDefinition(
    id: 'transport',
    name: 'Transport',
    description: '',
    path: '/KSS?section=transport',
    icon: Icons.local_taxi,
    colors: [kssBlue, kssYellow],
  );
  final config = {
    'shortcuts': [
      for (var i = 0; i < 12; i++)
        {
          'id': 'shortcut-$i',
          'name': words(
            [
              'Taxi',
              'Bus',
              'Delivery',
              'Airport',
              'Hotels',
              'Internet',
              'Market',
              'Pharmacy',
              'Food',
              'Jobs',
              'Wallet',
              'More Apps',
            ][i],
          ),
          'app_id': i < 10 ? 'zos' : '',
          'action': i == 10
              ? 'wallet'
              : i == 11
              ? 'apps'
              : 'app',
          'illustration': i,
        },
    ],
    'popular': ['shortcut-0', 'shortcut-1', 'shortcut-4'],
  };
  KssSession session(List<String> requests) {
    return KssSession(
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
              'phone': '07701230000',
              'preferences': {},
              'version': 0,
              'unread': 0,
              'recent': ['zos'],
              'bookings': 0,
              'orders': 0,
            };
          }
          if (request.url.path == '/api/zos/kss/wallet') {
            data = {
              'balance_iqd': 0,
              'config': {'enabled': false, 'provider_ready': false},
              'transactions': [],
              'funding': [],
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
  }

  for (final width in [320.0, 390.0, 768.0, 1280.0]) {
    for (final language in [AppLanguage.english, AppLanguage.arabic]) {
      testWidgets('responsive home $width ${language.code}', (tester) async {
        tester.view.physicalSize = Size(width, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        appLanguage.value = language;
        addTearDown(() => appLanguage.value = AppLanguage.english);
        final requests = <String>[];
        final account = session(requests);
        await tester.pumpWidget(
          MaterialApp(
            theme: kssTheme(Brightness.light),
            home: Directionality(
              textDirection: language.rtl
                  ? TextDirection.rtl
                  : TextDirection.ltr,
              child: Scaffold(
                body: KssHome(
                  apps: const [app],
                  sections: const [section],
                  appSections: const {'zos': 'transport'},
                  config: config,
                  session: account,
                  onOpenApp: (_) {},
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
        expect(find.byKey(const ValueKey('kss-tab-2')), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.byKey(const ValueKey('kss-tab-1')));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).first, 'Transport');
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('kss-tab-4')));
        await tester.pumpAndSettle();
        expect(find.text('Test customer'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('kss-tab-1')));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<TextField>(find.byType(TextField).first)
              .controller!
              .text,
          'Transport',
        );
        await tester.tap(find.byKey(const ValueKey('kss-tab-3')));
        await tester.pumpAndSettle();
        expect(find.text(tr('KSS Wallet is not enabled yet.')), findsOneWidget);
        expect(requests.where((r) => r.startsWith('POST ')), isEmpty);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        account.dispose();
      });
    }
  }
  testWidgets('home scales text without overflowing', (tester) async {
    tester.view.physicalSize = const Size(320, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    appLanguage.value = AppLanguage.english;
    final account = session([]);
    await tester.pumpWidget(
      MaterialApp(
        theme: kssTheme(Brightness.dark),
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: Scaffold(
              body: KssHome(
                apps: const [app],
                sections: const [section],
                appSections: const {'zos': 'transport'},
                config: config,
                session: account,
                onOpenApp: (_) {},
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
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, -600),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    account.dispose();
  });
  test('every super app interface key has Badini, Sorani and Arabic', () {
    for (final entry in kssSuperWords.entries) {
      expect(entry.value.length, 3, reason: entry.key);
      expect(
        entry.value.every((v) => v.trim().isNotEmpty),
        isTrue,
        reason: entry.key,
      );
    }
  });
  for (final width in [320.0, 390.0, 1280.0]) {
    testWidgets('owner dashboard has readable management cards at $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final client = ZosClient(
        storageKey: 'zos.office',
        store: MemoryStore(),
        client: MockClient(
          (r) async => http.Response(
            jsonEncode({
              'apps': 20,
              'sectors': 14,
              'customers': 120,
              'orders': 44,
            }),
            200,
          ),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: kssTheme(Brightness.light),
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.5)),
              child: Scaffold(
                body: KssOwnerDashboard(
                  client: client,
                  catalogBuilder: (_) => const Text('Managed catalog'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.drag(
        find.byType(SingleChildScrollView).first,
        const Offset(0, -450),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Applications & sectors'));
      await tester.tap(find.text('Applications & sectors'));
      await tester.pumpAndSettle();
      expect(find.text('Managed catalog'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }
  testWidgets('direct protected app waits for a customer session', (
    tester,
  ) async {
    final guest = KssSession(
      client: ZosClient(
        storageKey: 'zos.customer',
        store: MemoryStore(),
        client: MockClient((_) async => http.Response('{}', 401)),
      ),
    );
    var builds = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KssAccessGate(
            session: guest,
            builder: (_) {
              builds++;
              return const Text('Private content');
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(builds, 0);
    expect(find.text('Sign in to continue'), findsOneWidget);
    expect(find.text('Private content'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    guest.dispose();
  });
}
