import 'package:airlink_isp_os/app_workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zos/zos.dart';

import '../packages/zos/test/helpers.dart';
import '../packages/zos/test/prices_page_test.dart' show EmptyFeed, FakeServer;

void main() {
  setUp(() => zosAppearance.useStore(MemoryStore()));
  tearDown(() => zosAppearance.useStore(MemoryStore()));

  testWidgets('Project mode reaches owner maps and preserves the price draft', (
    tester,
  ) async {
    screen(tester, const Size(1440, 1000), addTearDown);
    final server = FakeServer();
    var starts = 0;
    await tester.pumpWidget(
      AppWorkspace(
        appBuilders: {
          'zos': (_) {
            starts++;
            return ZosApp(
              feed: EmptyFeed(),
              call: server.call,
              tileProvider: OfflineTiles(),
            );
          },
        },
      ),
    );
    await tester.pumpAndSettle();
    final toggle = find.byKey(const ValueKey('zos-appearance-toggle'));
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('workspace-app-zos')));
    await tester.pumpAndSettle();
    expect(toggle, findsOneWidget);
    final map = find.byType(FlutterMap);
    final mapState = tester.state(map);
    expect(Theme.of(tester.element(map)).brightness, Brightness.dark);
    expect(
      tester.widget<TileLayer>(find.byType(TileLayer)).tileBuilder,
      isNotNull,
    );
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(tester.state(map), same(mapState));
    expect(
      tester.widget<TileLayer>(find.byType(TileLayer)).tileBuilder,
      isNull,
    );
    await tester.tap(find.byKey(const ValueKey('zos-page-prices')));
    await tester.pumpAndSettle();
      final field = find.byKey(const ValueKey('zos-price-start'));
    await tester.enterText(field, '2750');
    final reads = server.calls.length;
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(field)).brightness, Brightness.dark);
    expect(find.text('2750'), findsOneWidget);
    expect(server.calls.length, reads);
    await tester.tap(find.byKey(const ValueKey('workspace-home')));
    await tester.pumpAndSettle();
    expect(zosAppearance.value, Brightness.dark);
    await tester.tap(find.byKey(const ValueKey('workspace-app-zos')));
    await tester.pumpAndSettle();
    expect(find.text('2750'), findsOneWidget);
    expect(starts, 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
