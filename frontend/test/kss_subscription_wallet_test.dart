import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:airlink_isp_os/api.dart';
import 'package:airlink_isp_os/app_language.dart';
import 'package:airlink_isp_os/client_portal.dart';
import 'package:airlink_isp_os/client_slide_to_pay.dart';

void main() {
  for (final language in AppLanguage.values) {
    for (final width in [320.0, 1280.0]) {
      testWidgets('subscription has only FIB choices ${language.code} $width', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        appLanguage.value = language;
        addTearDown(() => appLanguage.value = AppLanguage.english);
        final api = Api(
          client: MockClient((request) async {
            expect(request.method, 'GET');
            Object result;
            switch (request.url.path) {
              case '/api/client/account':
                result = {
                  'username': 'subscriber',
                  'profile': 'AirLink Basic',
                  'profile_id': 3,
                  'expiration': '2026-12-01T00:00:00Z',
                  'balance': '0',
                  'recharge_cost': '25000',
                  'currency': 'IQD',
                  'transaction_id': 'a' * 32,
                  'can_recharge': true,
                  'fib_configured': true,
                  // Even an older account response must not re-enable wallet UI.
                  'wallet_enabled': true, 'wallet_balance_iqd': 50000,
                  'wallet_max_transaction_iqd': 1000000, 'payments': [],
                };
              case '/api/client/fib-quote':
                result = {
                  'items': [
                    {
                      'id': '42',
                      'series': 'SERIES-1',
                      'price_iqd': '25000',
                      'profile_id': 99,
                    },
                  ],
                };
              case '/api/client/cards':
                result = {
                  'items': [
                    {
                      'name': 'AirLink Pro',
                      'profile_id': 99,
                      'price_iqd': '25000',
                    },
                  ],
                };
              default:
                throw StateError('Unexpected request: ${request.url.path}');
            }
            return http.Response(
              jsonEncode(result),
              200,
              headers: {'content-type': 'application/json'},
            );
          }),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Directionality(
              textDirection: language.rtl
                  ? TextDirection.rtl
                  : TextDirection.ltr,
              child: ClientPortal(api: api, embedded: true, kssLinked: true),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(tr('Renew with FIB Bank')), findsOneWidget);
        Future<void> tap(String key) async {
          final finder = find.byKey(ValueKey(key));
          await tester.ensureVisible(finder);
          await tester.pumpAndSettle();
          await tester.tap(finder);
          await tester.pumpAndSettle();
        }

        void noWallet() {
          for (final key in [
            'client-wallet-recharge',
            'client-wallet-confirm',
            'client-wallet-retry',
          ]) {
            expect(find.byKey(ValueKey(key)), findsNothing);
          }
          expect(find.text(tr('Recharge with KSS Wallet')), findsNothing);
          expect(
            find.text('${tr('KSS Wallet balance')}: 50000 IQD'),
            findsNothing,
          );
        }

        await tap('client-open-recharge');
        noWallet();
        // Renew shows the customer payment with FIB Bank only.
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const ValueKey('client-fib-continue')),
              )
              .onPressed,
          isNotNull,
        );
        await tap('client-change-package');
        final slide = find.byType(ClientSlideToPay);
        await tester.ensureVisible(slide);
        await tester.pumpAndSettle();
        await tester.dragFrom(
          tester.getTopLeft(slide) + const Offset(26, 30),
          Offset(tester.getSize(slide).width - 26, 0),
        );
        await tester.pumpAndSettle();
        noWallet();
        expect(
          find.byKey(const ValueKey('client-fib-continue')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        api.client.close();
      });
    }
  }
}
