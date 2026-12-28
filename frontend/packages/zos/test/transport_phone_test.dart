import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zos/zos.dart';

import 'helpers.dart';

class _Feed implements ZosLiveFeed {
  @override
  Stream<ZosFeedUpdate> cars() => Stream.value(const ZosFeedUpdate([]));
}

Widget embedded(Widget child) => MaterialApp(
  home: Scaffold(
    body: Column(
      children: [
        const SizedBox(height: 56),
        Expanded(child: child),
      ],
    ),
  ),
);

void main() {
  setUp(() => zosAppearance.useStore(MemoryStore()));
  tearDown(() => zosAppearance.useStore(MemoryStore()));
  for (final size in [
    const Size(320, 568),
    const Size(390, 844),
    const Size(844, 390),
  ]) {
    for (final language in ZosLanguage.values) {
      testWidgets('Customer taxi sheet and bus map at $size ${language.code}', (
        tester,
      ) async {
        screen(tester, size, addTearDown);
        final server = FakeZos(
          (method, path, body, token) => switch (path) {
            '/zos/customer/config' => (200, {'google_client_id': null}),
            '/zos/customer/me' => (
              200,
              {'id': 'c1', 'name': 'Customer', 'phone': '07501234567'},
            ),
            '/zos/customer/order' => (200, {'order': null, 'to_rate': null}),
            '/zos/customer/cars' => (200, {'cars': []}),
            '/zos/customer/bus-lines' => (200, {'lines': [], 'live': []}),
            _ => null,
          },
        );
        final store = MemoryStore()..write('zos.customer', 'test-session');
        await tester.pumpWidget(
          embedded(
            ZosCustomerApp(
              client: server.client(key: 'zos.customer', store: store),
              language: language,
              tileProvider: OfflineTiles(),
              interval: const Duration(hours: 1),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const ValueKey('zos-customer-choose-taxi')),
        );
        await tester.tap(
          find.byKey(const ValueKey('zos-customer-choose-taxi')),
        );
        await tester.pumpAndSettle();
        final map = find.byType(FlutterMap);
        final state = tester.state(map);
        final initialHeight = tester.getSize(map).height;
        await tester.tap(find.byKey(const ValueKey('zos-appearance-toggle')));
        await tester.pumpAndSettle();
        expect(Theme.of(tester.element(map)).brightness, Brightness.dark);
        expect(
          tester.widget<TileLayer>(find.byType(TileLayer)).tileBuilder,
          isNotNull,
        );
        expect(tester.state(map), same(state));
        expect(tester.getSize(map).height, initialHeight);
        final handle = find.byKey(const ValueKey('zos-trip-sheet-handle'));
        final layoutHeight = tester
            .getSize(find.byKey(const ValueKey('zos-taxi-map-layout')))
            .height;
        expect(initialHeight, greaterThan(layoutHeight * .65));
        await tester.drag(handle, const Offset(0, 400));
        await tester.pumpAndSettle();
        expect(tester.getSize(map).height, greaterThan(initialHeight));
        await tester.drag(handle, const Offset(0, -600));
        await tester.pumpAndSettle();
        expect(tester.getSize(map).height, lessThan(initialHeight));
        expect(tester.state(map), same(state));
        await tester.tap(handle);
        await tester.pumpAndSettle();
        expect(tester.getSize(map).height, greaterThan(initialHeight));
        expect(tester.getSize(map).height, greaterThan(150));
        expect(
          tester.getSize(map).width,
          greaterThanOrEqualTo(size.width < 700 ? size.width : 400),
        );
        if (size.width < 700) {
          await tester.tapAt(tester.getCenter(map));
          await tester.pump(const Duration(milliseconds: 600));
          await tester.pumpAndSettle();
          await tester.tap(handle);
          await tester.pumpAndSettle();
          final field = find.byKey(const ValueKey('zos-place-A'));
          await tester.ensureVisible(field);
          await tester.enterText(field, 'My pickup point');
          tester.view.viewInsets = const FakeViewPadding(bottom: 260);
          await tester.pumpAndSettle();
          await tester.ensureVisible(field);
          await tester.pumpAndSettle();
          expect(
            tester.getRect(field).bottom,
            lessThanOrEqualTo(size.height - 260),
          );
          expect(tester.takeException(), isNull);
          tester.view.resetViewInsets();
          await tester.pumpAndSettle();
        }
        await tester.tap(
          find.byKey(const ValueKey('zos-customer-ride-options')),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const ValueKey('zos-customer-choose-bus')),
        );
        await tester.tap(find.byKey(const ValueKey('zos-customer-choose-bus')));
        await tester.pumpAndSettle();
        expect(
          tester.getSize(find.byType(FlutterMap)).height,
          greaterThan(150),
        );
        expect(
          Theme.of(tester.element(find.byType(FlutterMap))).brightness,
          Brightness.dark,
        );
        expect(
          tester.widget<TileLayer>(find.byType(TileLayer)).tileBuilder,
          isNotNull,
        );
        await tester.tap(find.byKey(const ValueKey('zos-appearance-toggle')));
        await tester.pumpAndSettle();
        expect(
          Theme.of(tester.element(find.byType(FlutterMap))).brightness,
          Brightness.light,
        );
        expect(
          tester.widget<TileLayer>(find.byType(TileLayer)).tileBuilder,
          isNull,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
    }
  }

  testWidgets(
    'Phone office menu preserves permissions and gives the map full width',
    (tester) async {
      screen(tester, const Size(320, 568), addTearDown);
      final account = ZosStaffAccount.fromJson({
        'id': 's1',
        'name': 'Viewer',
        'username': 'viewer',
        'role': 'viewer',
        'permissions': ['map', 'prices'],
        'status': 'active',
        'must_change_password': false,
      })!;
      await tester.pumpWidget(
        embedded(
          ZosApp(
            feed: _Feed(),
            account: account,
            tileProvider: OfflineTiles(),
            call: (path, {method = 'GET', body}) async => {
              'start_price': 1000,
              'per_km': 500,
              'minimum': 3000,
              'currency': 'IQD',
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(FlutterMap)).width, 320);
      await tester.tap(find.byKey(const ValueKey('zos-mobile-menu')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('zos-page-accounts')), findsNothing);
      expect(find.byKey(const ValueKey('zos-page-drivers')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('zos-page-prices')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('zos-prices-taxi-tab')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
