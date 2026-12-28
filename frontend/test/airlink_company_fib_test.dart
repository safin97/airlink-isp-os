import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:airlink_isp_os/api.dart';
import 'package:airlink_isp_os/app_workspace.dart';
import 'package:airlink_isp_os/client_portal.dart';
import 'package:airlink_isp_os/client_slide_to_pay.dart';

void main() {
  for (final current in [true, false]) {
    testWidgets(
      'AirLink Company customer account recharges with FIB (current package: $current)',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        var paid = false, payments = 0, quotes = 0;
        final api = Api(
          client: MockClient((r) async {
            Object data;
            switch (r.url.path) {
              case '/api/client/account':
                data = {
                  'username': 'subscriber',
                  'profile': 'AirLink Plus',
                  'profile_id': 98,
                  'balance': '0',
                  'currency': 'IQD',
                  'recharge_cost': '25000',
                  'expiration': paid ? '2027-01-01' : '2026-12-01',
                  'transaction_id': 'a' * 32,
                  'can_recharge': true,
                  // The FIB account the owner saved in AirLink OS → Payments.
                  'fib_configured': true,
                  'bank_payments_available': true,
                  'payments': [],
                };
              case '/api/client/packages':
              case '/api/client/cards':
                data = {
                  'items': [
                    {
                      'name': 'AirLink Pro',
                      'profile_id': 99,
                      'price_iqd': '25000',
                    },
                  ],
                };
              case '/api/client/fib-quote':
                quotes++;
                expect(
                  r.url.queryParameters,
                  current ? isEmpty : {'package_profile_id': '99'},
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
              case '/api/client/payments':
                if (r.method == 'GET') {
                  data = [];
                  break;
                }
                payments++;
                final body = jsonDecode(r.body) as Map;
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
                expect(r.url.path, '/api/client/payments/${'b' * 32}');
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
              'airlink-company': (_) => ClientPortal(api: api, embedded: true),
            },
          ),
        );
        await tester.pumpAndSettle();
        // FIB only: no PIN choice and no PIN box.
        expect(find.text('Recharge PIN'), findsNothing);
        expect(find.byType(ChoiceChip), findsNothing);
        expect(find.byType(TextField), findsNothing);
        expect(find.text('Current package'), findsOneWidget);
        if (current) {
          // One click renews the current package with FIB.
          await tester.ensureVisible(
            find.byKey(const ValueKey('client-fib-current')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('client-fib-current')));
          await tester.pumpAndSettle();
          expect(quotes, 1);
        } else {
          await tester.ensureVisible(
            find.byKey(const ValueKey('client-choose-package')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('client-choose-package')));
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
          expect(quotes, 1);
          expect(payments, 0);
          expect(find.text('Selected package'), findsOneWidget);
          expect(find.text('AirLink Pro'), findsOneWidget);
          // Then Continue to FIB Bank.
          final pay = find.byKey(const ValueKey('client-fib-continue'));
          await tester.ensureVisible(pay);
          await tester.pumpAndSettle();
          await tester.tap(pay);
          await tester.pumpAndSettle();
        }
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
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
