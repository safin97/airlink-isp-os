import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:airlink_isp_os/api.dart';
import 'package:airlink_isp_os/client_portal.dart';

void main() {
  testWidgets('expired window cancels automatically without a customer click', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(440, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final paymentId = 'a' * 32;
    var cancellations = 0;
    final payment = {
      'id': paymentId,
      'status': 'pending',
      'amount': '25000',
      'currency': 'IQD',
      'expires_at': DateTime.now()
          .subtract(const Duration(seconds: 1))
          .toUtc()
          .toIso8601String(),
    };
    final api = Api(
      client: MockClient((request) async {
        if (request.url.path == '/api/client/account') {
          return http.Response(
            jsonEncode({
              'username': 'subscriber',
              'profile': 'AirLink Plus',
              'profile_id': 98,
              'expiration': '2099-12-01',
              'recharge_cost': '25000',
              'currency': 'IQD',
              'can_recharge': true,
              'fib_configured': true,
              'payments': [payment],
            }),
            200,
          );
        }
        expect(request.url.path, '/api/client/payments/$paymentId/retry');
        expect(request.method, 'POST');
        cancellations++;
        return http.Response(
          jsonEncode({
            'payment': {...payment, 'status': 'expired'},
            'can_retry': true,
          }),
          200,
        );
      }),
    );
    await tester.pumpWidget(MaterialApp(home: ClientPortal(api: api)));
    await tester.pumpAndSettle();
    expect(cancellations, 0);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(cancellations, 1);
    expect(
      find.text('This payment expired. You can start a new payment.'),
      findsOneWidget,
    );
    expect(find.text('Recharge again'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
    expect(cancellations, 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final outcome in [
    'expired',
    'pending',
    'paid_review',
    'completed',
    'timeout',
  ]) {
    testWidgets('elapsed FIB checkout retries safely after $outcome', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(440, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var status = 'pending',
          accountReads = 0,
          retryChecks = 0,
          quotes = 0,
          creates = 0;
      final oldId = 'a' * 32;
      final newId = 'b' * 32;
      final expiredAt = DateTime.now()
          .subtract(const Duration(minutes: 1))
          .toUtc()
          .toIso8601String();
      Map<String, dynamic> oldPayment() => {
        'id': oldId,
        'status': status,
        'amount': '25000',
        'currency': 'IQD',
        'expires_at': expiredAt,
        'checkout': {'code': 'OLD-CODE'},
      };
      final api = Api(
        client: MockClient((request) async {
          Object result;
          switch (request.url.path) {
            case '/api/client/account':
              accountReads++;
              result = {
                'username': 'subscriber',
                'profile': 'AirLink Plus',
                'profile_id': 98,
                'expiration': '2099-12-01',
                'recharge_cost': '25000',
                'currency': 'IQD',
                'transaction_id': accountReads == 1 ? oldId : newId,
                'can_recharge': true,
                'fib_configured': true,
                'payments': [oldPayment()],
              };
            case '/api/client/payments':
              expect(request.method, 'POST');
              creates++;
              final body = jsonDecode(request.body);
              expect(body['transaction_id'], newId);
              expect(body['radius_card_id'], 42);
              expect(body['expected_amount'], '25000');
              result = {
                'id': newId,
                'status': 'pending',
                'amount': '25000',
                'currency': 'IQD',
                'expires_at': DateTime.now()
                    .add(const Duration(minutes: 5))
                    .toUtc()
                    .toIso8601String(),
                'checkout': {'code': 'NEW-CODE'},
              };
            case '/api/client/fib-quote':
              expect(status, 'expired');
              quotes++;
              result = {
                'items': [
                  {'id': '42', 'series': 'SERIES', 'price_iqd': '25000'},
                ],
              };
            default:
              if (request.url.path == '/api/client/payments/$oldId/retry') {
                expect(request.method, 'POST');
                retryChecks++;
                if (outcome == 'timeout') {
                  return http.Response(
                    '{"detail":"Bank confirmation unavailable"}',
                    503,
                  );
                }
                status = outcome;
                result = {
                  'payment': oldPayment(),
                  'can_retry': status == 'expired',
                };
              } else {
                expect(request.url.path, '/api/client/payments/$oldId');
                result = oldPayment();
              }
          }
          return http.Response(jsonEncode(result), 200);
        }),
      );
      await tester.pumpWidget(MaterialApp(home: ClientPortal(api: api)));
      await tester.pumpAndSettle();
      expect(
        find.text('Payment window ended. Cancelling payment…'),
        findsOneWidget,
      );
      expect(find.text('Payment code: OLD-CODE'), findsNothing);
      await tester.ensureVisible(find.text('Recharge again'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Recharge again'));
      await tester.pumpAndSettle();
      expect(retryChecks, 1);
      expect(creates, 0);
      if (outcome == 'expired') {
        expect(quotes, 1);
        expect(accountReads, 2);
        expect(find.text('Selected package'), findsOneWidget);
        expect(find.text('Choose package'), findsOneWidget);
        await tester.ensureVisible(find.text('Continue to FIB payment'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Continue to FIB payment'));
        await tester.pumpAndSettle();
        expect(creates, 1);
        expect(find.text('Payment code: NEW-CODE'), findsNothing);
      } else {
        expect(quotes, 0);
        expect(find.text('Continue to FIB payment'), findsNothing);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
