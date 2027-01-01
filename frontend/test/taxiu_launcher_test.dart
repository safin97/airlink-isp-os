import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zos/zos.dart';
import 'package:airlink_isp_os/api.dart';
import 'package:airlink_isp_os/app_workspace.dart';
import 'package:airlink_isp_os/kss_apps.dart';
import 'package:airlink_isp_os/zos_entry.dart';

void main() {
  testWidgets('Taxiu is inside Transport and shares the customer identity', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = MemoryStore();
    final api = Api(
      client: MockClient((request) async {
        final data = switch (request.url.path) {
          '/api/zos/kss/apps' => {
            'saved': true,
            'apps': [
              {'id': 'zos', 'mode': 'built-in'},
            ],
          },
          '/api/zos/kss/superapp/config' => {
            'shortcuts': [],
            'languages': ['en', 'ku', 'ckb', 'ar'],
          },
          '/api/zos/kss/services/config' => {'apps': {}},
          _ => {},
        };
        return http.Response(jsonEncode(data), 200);
      }),
    );
    final rideBuilders = kssRideBuilders(store: store);
    await tester.pumpWidget(
      KssWorkspace(
        defaults: customerWorkspaceApps,
        appBuilders: {'zos': (_) => const Text('Legacy Transport')},
        serviceBuilders: {
          'taxi': (context) {
            final actual = rideBuilders['taxi']!(context) as ZosWebApp;
            expect(actual.store, same(store));
            expect(actual.taxiu, isTrue);
            expect(actual.initialRide, CustomerRide.taxi);
            return const Text('Connected Taxiu ride');
          },
        },
        homePath: '/KSS/customer',
        initialSectionId: 'section-zos',
        store: store,
        api: api,
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('workspace-app-kss-taxi')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('workspace-app-kss-taxi')));
    await tester.pumpAndSettle();
    expect(find.text('Taxiu'), findsOneWidget);
    expect(find.text('Connected Taxiu ride'), findsOneWidget);
    expect(
      Theme.of(
        tester.element(find.text('Connected Taxiu ride')),
      ).extension<TaxiuStyle>(),
      isNotNull,
    );
    expect(find.byKey(const ValueKey('mini-app-navigation')), findsOneWidget);
    expect(find.byKey(const ValueKey('kss-tab-0')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('mini-home-kss-taxi')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('kss-tab-0')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
