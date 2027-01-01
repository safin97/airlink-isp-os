import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zos/zos.dart';
import 'package:airlink_isp_os/api.dart';
import 'package:airlink_isp_os/client_portal.dart';
import 'package:airlink_isp_os/kss_internet.dart';
import 'package:airlink_isp_os/kss_session.dart';
import 'package:airlink_isp_os/app_workspace.dart';
import 'package:airlink_isp_os/client_slide_to_pay.dart';

void main() {
  for (final size in [
    const Size(320, 812),
    const Size(390, 844),
    const Size(1280, 900),
  ]) {
    for (final current in [true, false]) {
      testWidgets(
        'AirLink Company customer account recharges with FIB (current package: $current, size: $size)',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          var paid = false, payments = 0, quotes = 0;
          final shared = KssSession(
            client: ZosClient(
              storageKey: 'zos.customer',
              store: MemoryStore()..write('zos.customer', 'KSS-IDENTITY'),
              client: MockClient(
                (r) async => http.Response(
                  jsonEncode({'id': 'customer', 'preferences': {}}),
                  200,
                ),
              ),
            ),
          );
          final api = KssInternetApi(
            shared,
            client: MockClient((r) async {
              expect(r.headers['Authorization'], 'Bearer KSS-IDENTITY');
              Object data;
              switch (r.url.path) {
                case '/api/zos/kss/internet/account':
                  data = {
                    'username': 'subscriber',
                    'profile': 'AirLink Plus',
                    'profile_id': 98,
                    'balance': '0',
                    'currency': 'IQD',
                    'recharge_cost': '25000',
                    'expiration': DateTime.now()
                        .add(Duration(days: paid ? 10 : -1))
                        .toUtc()
                        .toIso8601String(),
                    'transaction_id': 'a' * 32,
                    'can_recharge': true,
                    // The FIB account the owner saved in AirLink OS → Payments.
                    'fib_configured': true,
                    'bank_payments_available': true,
                    'payments': [],
                  };
                case '/api/zos/kss/internet/packages':
                case '/api/zos/kss/internet/cards':
                  data = {
                    'items': [
                      {
                        'name': 'AirLink Pro',
                        'profile_id': 99,
                        'price_iqd': '25000',
                      },
                    ],
                  };
                case '/api/zos/kss/internet/fib-quote':
                  quotes++;
                  // The two Renew quotes are for the current package; a
                  // third comes only after choosing AirLink Pro.
                  expect(
                    r.url.queryParameters,
                    quotes <= 2 ? isEmpty : {'package_profile_id': '99'},
                  );
                  data = {
                    'items': [
                      {
                        'id': '42',
                        'series': 'PLUS',
                        'profile_id': 98,
                        'price_iqd': '25000',
                      },
                    ],
                  };
                case '/api/zos/kss/internet/payments':
                  if (r.method == 'GET') {
                    data = [];
                    break;
                  }
                  payments++;
                  final body = jsonDecode(r.body) as Map;
                  expect(body.containsKey('pin'), isFalse);
                  expect(body.containsKey('provider'), isFalse);
                  expect(body['transaction_id'], 'a' * 32);
                  expect(body['expected_amount'], '25000');
                  expect(body['radius_card_id'], 42);
                  expect(body['package_profile_id'], current ? isNull : 99);
                  data = {
                    'id': 'b' * 32,
                    'status': 'pending',
                    'amount': '25000',
                    'currency': 'IQD',
                    'profile': 'AirLink Plus',
                    'checkout': {'code': 'PAY-CODE'},
                  };
                default:
                  expect(
                    r.url.path,
                    '/api/zos/kss/internet/payments/${'b' * 32}',
                  );
                  paid = true;
                  data = {
                    'id': 'b' * 32,
                    'status': 'completed',
                    'amount': '25000',
                    'currency': 'IQD',
                    'profile': 'AirLink Plus',
                  };
              }
              return http.Response(jsonEncode(data), 200);
            }),
          );
          await tester.pumpWidget(
            AppWorkspace(
              homePath: '/KSS/customer',
              apps: customerWorkspaceApps,
              initialAppId: 'airlink-company',
              appBuilders: {
                'airlink-company': (_) => KssInternetTabs(
                  session: shared,
                  api: api,
                  offers: (_) => const Text('AirLink offers'),
                ),
              },
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('Subscription'));
          await tester.pumpAndSettle();
          expect(find.text('Recharge now'), findsNothing);
          expect(find.text('Recharge your service'), findsNothing);
          expect(find.text('Recharge my account'), findsNothing);
          expect(find.text('Renew with FIB Bank'), findsOneWidget);
          expect(find.text('Current package'), findsNothing);
          expect(
            find.byKey(const ValueKey('client-choose-package')),
            findsNothing,
          );
          final openRecharge = find.byKey(
            const ValueKey('client-open-recharge'),
          );
          await tester.ensureVisible(openRecharge);
          await tester.pumpAndSettle();
          await tester.tap(openRecharge);
          await tester.pumpAndSettle();
          // Renew shows what the customer pays for the current package; the
          // bank payment starts only from Continue to FIB Bank.
          expect(quotes, 1);
          expect(payments, 0);
          expect(find.text('Selected package'), findsOneWidget);
          expect(find.text('Customer payment: 25000 IQD'), findsOneWidget);
          expect(
            find.byKey(const ValueKey('client-fib-current')),
            findsNothing,
          );
          final pay = find.byKey(const ValueKey('client-fib-continue'));
          expect(tester.widget<FilledButton>(pay).onPressed, isNotNull);
          // FIB only: no PIN choice and no PIN box.
          expect(find.text('Recharge PIN'), findsNothing);
          expect(find.byType(ChoiceChip), findsNothing);
          expect(find.byType(TextField), findsNothing);
          // Back closes the panel without a bank request.
          final back = find.byKey(const ValueKey('client-recharge-back'));
          await tester.ensureVisible(back);
          await tester.tap(back);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('customer-payment-price')),
            findsNothing,
          );
          expect((quotes, payments), (1, 0));
          await tester.ensureVisible(openRecharge);
          await tester.tap(openRecharge);
          await tester.pumpAndSettle();
          expect(quotes, 2);
          if (!current) {
            final change = find.byKey(const ValueKey('client-change-package'));
            await tester.ensureVisible(change);
            await tester.pumpAndSettle();
            await tester.tap(change);
            await tester.pumpAndSettle();
            expect(find.text('Slide to choose this package'), findsOneWidget);
            // Slide another package from left to right to choose it.
            final choose = find.byType(ClientSlideToPay);
            await tester.ensureVisible(choose);
            await tester.pumpAndSettle();
            await tester.dragFrom(
              tester.getTopLeft(choose) + const Offset(26, 30),
              Offset(tester.getSize(choose).width - 26, 0),
            );
            await tester.pumpAndSettle();
            expect(quotes, 3);
            expect(payments, 0);
            expect(find.text('Selected package'), findsOneWidget);
            expect(find.text('AirLink Pro'), findsOneWidget);
          }
          // Then Continue to FIB Bank.
          await tester.ensureVisible(pay);
          await tester.pumpAndSettle();
          await tester.tap(pay);
          await tester.pumpAndSettle();
          expect(payments, 1);
          await tester.pump(const Duration(seconds: 5));
          await tester.pumpAndSettle();
          expect(
            find.text(
              'Payment verified. Your internet account has been recharged.',
            ),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
          expect(find.text('Recharge PIN'), findsNothing);
          await tester.pumpWidget(const SizedBox.shrink());
          api.client.close();
          shared.dispose();
        },
      );
    }
  }

  testWidgets(
    'An existing FIB payment is visible immediately after restoring the account',
    (tester) async {
      final pending = {
        'id': 'd' * 32,
        'status': 'pending',
        'amount': '25000',
        'currency': 'IQD',
        'expires_at': DateTime.now()
            .add(const Duration(minutes: 5))
            .toUtc()
            .toIso8601String(),
        'checkout': {'code': 'EXISTING-PAYMENT'},
      };
      final api = Api(
        client: MockClient((request) async {
          expect(request.method, 'GET');
          if (request.url.path == '/api/client/account') {
            return http.Response(
              jsonEncode({
                'username': 'subscriber',
                'profile': 'AirLink Plus',
                'expiration': DateTime.now()
                    .add(const Duration(days: 14))
                    .toUtc()
                    .toIso8601String(),
                'can_recharge': true,
                'fib_configured': true,
                'payments': [pending],
              }),
              200,
            );
          }
          expect(request.url.path, '/api/client/payments/${pending['id']}');
          return http.Response(jsonEncode(pending), 200);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(home: ClientPortal(api: api, embedded: true)),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('fib-payment-panel')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('client-open-recharge')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('client-fib-current')), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      api.client.close();
    },
  );
}
