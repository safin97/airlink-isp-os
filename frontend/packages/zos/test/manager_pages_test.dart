import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zos/zos.dart';

import 'helpers.dart';

class EmptyFeed implements ZosLiveFeed {
  @override
  Stream<ZosFeedUpdate> cars() => const Stream.empty();
}

ZosStaffAccount manager({
  Set<String> permissions = const {},
  bool apps = false,
}) => ZosStaffAccount(
  id: 'm1',
  username: 'ali',
  name: 'Ali',
  role: 'manager',
  permissions: permissions,
  kssApps: apps,
);

Future<void> open(WidgetTester tester, ZosStaffAccount account) =>
    tester.pumpWidget(
      MaterialApp(
        home: ZosApp(
          feed: EmptyFeed(),
          account: account,
          tileProvider: OfflineTiles(),
          advertisementsBuilder: (_) => const Text('Ads page'),
          appsBuilder: (_) => const Text('Apps page'),
        ),
      ),
    );

void main() {
  for (final role in ['owner', 'manager', 'viewer']) {
    testWidgets('KSS management shows only global pages for $role', (
      tester,
    ) async {
      final account = ZosStaffAccount(
        id: 'a1',
        username: 'test',
        name: 'Test',
        role: role,
        permissions: const {
          'map',
          'orders',
          'drivers',
          'prices',
          'buses',
          'vehicle_models',
        },
        kssApps: role != 'viewer',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: ZosApp(
            feed: EmptyFeed(),
            account: account,
            managementOnly: true,
            advertisementsBuilder: (_) => const Text('Global advertisements'),
            appsBuilder: (_) => const Text('Global sections'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final page in [
        ZosPage.liveMap,
        ZosPage.orders,
        ZosPage.drivers,
        ZosPage.prices,
        ZosPage.buses,
        ZosPage.vehicles,
      ]) {
        expect(find.byKey(ValueKey('zos-page-${page.name}')), findsNothing);
      }
      expect(
        find.byKey(const ValueKey('zos-page-accounts')),
        role == 'owner' ? findsOneWidget : findsNothing,
      );
      expect(
        find.byKey(const ValueKey('zos-page-advertisements')),
        role == 'owner' ? findsOneWidget : findsNothing,
      );
      expect(
        find.text('Global sections'),
        role != 'viewer' ? findsOneWidget : findsNothing,
      );
    });
  }

  testWidgets('management reuses office sign-in before showing apps', (
    tester,
  ) async {
    final store = MemoryStore()..write('zos.office', 'existing-manager');
    final server = FakeZos(
      (method, path, body, token) => switch ('$method $path') {
        'GET /zos/me' when token == 'existing-manager' => (
          200,
          {
            'id': 'm1',
            'username': 'ali',
            'name': 'Ali',
            'role': 'manager',
            'permissions': [],
            'kss_apps': true,
          },
        ),
        _ => null,
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: ZosOffice(
          client: server.client(key: 'zos.office', store: store),
          managementOnly: true,
          appsBuilder: (_) => const Text('Signed-in KSS manager'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Signed-in KSS manager'), findsOneWidget);
    expect(find.byKey(const ValueKey('zos-page-liveMap')), findsNothing);
    expect(store.read('zos.office'), 'existing-manager');
  });

  testWidgets('a manager with nothing chosen sees no pages', (tester) async {
    await open(tester, manager());
    await tester.pump();
    for (final page in ZosPage.values) {
      expect(find.byKey(ValueKey('zos-page-${page.name}')), findsNothing);
    }
  });

  testWidgets('a manager sees only the pages the owner chose', (tester) async {
    await open(tester, manager(permissions: {'orders'}, apps: true));
    await tester.pump();
    final shown = [
      for (final page in ZosPage.values)
        if (find.byKey(ValueKey('zos-page-${page.name}')).evaluate().isNotEmpty)
          page,
    ];
    expect(shown, [ZosPage.orders, ZosPage.apps]);
  });
}
