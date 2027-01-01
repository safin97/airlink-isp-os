import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zos/zos.dart';
import 'package:airlink_isp_os/kss_session.dart';
import 'package:airlink_isp_os/kss_mini_apps.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:airlink_isp_os/app_workspace.dart';
import 'package:airlink_isp_os/app_language.dart';
import 'package:airlink_isp_os/kss_mini_host.dart';
import 'package:airlink_isp_os/kss_mini_words.dart';

const apps = [
  WorkspaceAppDefinition(
    id: 'hotels',
    name: 'Hotels',
    description: '',
    path: '/KSS/customer?app=hotels',
    icon: Icons.hotel,
    colors: [Colors.purple, Colors.blue],
  ),
  WorkspaceAppDefinition(
    id: 'jobs',
    name: 'Jobs',
    description: '',
    path: '/KSS/customer?app=jobs',
    icon: Icons.work,
    colors: [Colors.purple, Colors.white],
  ),
];
Widget launcher() => AppWorkspace(
  premium: true,
  homePath: '/KSS/customer',
  apps: apps,
  navigationBuilder: (_) => const SizedBox(
    key: ValueKey('global-kss-navigation'),
    height: 60,
    child: Text('KSS navigation'),
  ),
  homeBuilder: (c, open, section, manage) => Column(
    children: [
      for (final app in apps)
        ElevatedButton(
          key: ValueKey('open-${app.id}'),
          onPressed: () => open(app.id),
          child: Text(app.name),
        ),
    ],
  ),
  appBuilders: {
    for (final app in apps)
      app.id: (context) => KssMiniTabs(
        pages: [
          (
            label: 'Discover',
            icon: Icons.search,
            builder: (c) => Center(
              child: ElevatedButton(
                key: ValueKey('details-${app.id}'),
                onPressed: () => Navigator.of(c).push(
                  MaterialPageRoute<void>(
                    builder: (_) => Scaffold(
                      appBar: AppBar(title: Text('${app.id} details')),
                      body: TextField(key: ValueKey('draft-${app.id}')),
                    ),
                  ),
                ),
                child: const Text('Details'),
              ),
            ),
          ),
          (
            label: 'Bookings',
            icon: Icons.book,
            builder: (_) => Text('${app.id} bookings'),
          ),
        ],
      ),
  },
);

void main() {
  tearDown(() => appLanguage.value = AppLanguage.english);
  for (final width in [320.0, 390.0, 768.0, 1280.0]) {
    testWidgets(
      'Full-screen mini-app navigation retains separate stacks at $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(launcher());
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('global-kss-navigation')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('open-hotels')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('global-kss-navigation')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('mini-app-navigation')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('details-hotels')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('draft-hotels')),
          'Two rooms for Friday',
        );
        await tester.tap(find.byKey(const ValueKey('mini-home-hotels')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('global-kss-navigation')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('open-jobs')));
        await tester.pumpAndSettle();
        expect(find.text('hotels details'), findsNothing);
        await tester.tap(find.byKey(const ValueKey('details-jobs')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('draft-jobs')),
          'My cover letter',
        );
        await tester.tap(find.byKey(const ValueKey('mini-home-jobs')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('open-hotels')));
        await tester.pumpAndSettle();
        expect(find.text('Two rooms for Friday'), findsOneWidget);
        expect(find.text('My cover letter'), findsNothing);
        // Back first leaves the app's own page, then returns to KSS Home,
        // where this app was opened from.
        await tester.tap(find.byKey(const ValueKey('mini-back-hotels')));
        await tester.pumpAndSettle();
        expect(find.text('Two rooms for Friday'), findsNothing);
        expect(find.byKey(const ValueKey('mini-app-hotels')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('mini-back-hotels')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('global-kss-navigation')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets('Mini-app account opens shared wallet and saved applications', (
    tester,
  ) async {
    final store = MemoryStore()..write('zos.customer', 'fixture');
    final session = KssSession(
      client: ZosClient(
        storageKey: 'zos.customer',
        store: store,
        client: MockClient(
          (r) async => http.Response(
            jsonEncode(
              r.url.path.endsWith('/apps')
                  ? {
                      'apps': [
                        {
                          'id': 'jobs',
                          'name': {'en': 'Saved jobs'},
                        },
                      ],
                    }
                  : {
                      'id': 'customer',
                      'name': 'Test customer',
                      'phone': '07700000000',
                      'preferences': {
                        'favorites': ['jobs'],
                      },
                      'bookings': 0,
                      'orders': 0,
                      'recent': [],
                    },
            ),
            200,
          ),
        ),
      ),
    );
    String? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KssMiniApplication(
            app: apps.first,
            kind: 'external',
            session: session,
            content: (_) => const Text('App home'),
            onOpenApp: (id) => opened = id,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Payment methods'));
    await tester.tap(find.text('Payment methods'));
    await tester.pump();
    expect(opened, 'kss-wallet');
    await tester.ensureVisible(find.text('Favorite applications'));
    await tester.tap(find.text('Favorite applications'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Saved jobs'));
    expect(opened, 'jobs');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    session.dispose();
  });

  test('Every mini-app phrase has all three translations', () {
    for (final entry in kssMiniWords.entries) {
      expect(entry.value.length, 3, reason: entry.key);
      expect(
        entry.value.every((v) => v.trim().isNotEmpty),
        isTrue,
        reason: entry.key,
      );
    }
    for (final language in [
      AppLanguage.badini,
      AppLanguage.sorani,
      AppLanguage.arabic,
    ]) {
      appLanguage.value = language;
      expect(tr('Back to KSS Home'), isNot('Back to KSS Home'));
    }
  });
  testWidgets('Internet app has Offers and Subscription but no Account tab', (
    tester,
  ) async {
    final session = KssSession(
      client: ZosClient(
        storageKey: 'zos.customer',
        store: MemoryStore(),
        client: MockClient((r) async => http.Response('{}', 200)),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KssMiniApplication(
            app: const WorkspaceAppDefinition(
              id: 'airlink-company',
              name: 'AirLink Company',
              description: '',
              path: '/KSS/customer?app=airlink-company',
              icon: Icons.wifi,
              colors: [Colors.blue, Colors.white],
            ),
            kind: 'internet',
            session: session,
            content: (_) => const Text('AirLink offers'),
            onOpenApp: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Offers'), findsOneWidget);
    expect(find.text('Subscription'), findsOneWidget);
    expect(find.text('Account'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    session.dispose();
  });
}
