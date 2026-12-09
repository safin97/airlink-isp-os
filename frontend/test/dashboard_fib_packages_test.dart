import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:airlink_isp_os/api.dart';
import 'package:airlink_isp_os/sas4_recharge.dart';
import 'package:airlink_isp_os/client_plan_card.dart';
import 'package:airlink_isp_os/client_slide_to_pay.dart';

void main() {
  for (final width in [390.0, 1440.0]) {
    for (final saved in [false, true]) {
      testWidgets(
        'dashboard selects portal package before FIB payment at $width (saved: $saved)',
        (tester) async {
          await tester.binding.setSurfaceSize(Size(width, 1100));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          final writes = <http.Request>[];
          final quotes = <String?>[];
          final api = Api(
            client: MockClient((r) async {
              Object data;
              final path = r.url.path;
              if (r.method == 'POST') {
                writes.add(r);
                expect(path, '/api/payments/users/7');
                final body = jsonDecode(r.body);
                expect(body['package_profile_id'], 98);
                expect(body['expected_profile_id'], 3);
                expect(body['expected_amount'], '25000');
                expect(body['card_source'], saved ? 'saved_pin' : 'radius_pin');
                expect(
                  body[saved ? 'card_id' : 'radius_card_id'],
                  saved ? 'saved-card-uuid' : 42,
                );
                data = {
                  'id': 'b' * 32,
                  'provider': 'fib',
                  'status': 'pending',
                  'environment': 'production',
                  'profile': 'AirLink Plus',
                  'amount': '25000',
                  'currency': 'IQD',
                  'auto_recharge': true,
                  'expires_at': DateTime.now()
                      .add(const Duration(minutes: 5))
                      .toIso8601String(),
                  'checkout': {
                    'code': 'PAY-CODE',
                    'app_links': {'personal': 'https://fib.iq/pay/test'},
                  },
                };
              } else if (path.endsWith('/methods')) {
                data = [
                  {
                    'provider': 'fib',
                    'configured': true,
                    'environment': 'production',
                  },
                ];
              } else if (path.endsWith('/packages')) {
                data = {
                  'items': [
                    {
                      'profile_id': 3,
                      'name': 'AirLink Basic',
                      'price_iqd': '20000',
                      'stock_status': 'check_required',
                    },
                    {
                      'profile_id': 98,
                      'name': 'AirLink Plus',
                      'price_iqd': '25000',
                      'stock_status': 'check_required',
                    },
                  ],
                };
              } else if (path.endsWith('/radius-card')) {
                final selected = r.url.queryParameters['package_profile_id'];
                quotes.add(selected);
                data = {
                  'items': [
                    {
                      'id': saved ? 'saved-card-uuid' : '42',
                      if (saved) 'card_source': 'saved_pin',
                      'series': 'ZAKHO',
                      'label': 'Zakho card',
                      'profile_id': selected == null ? 3 : 98,
                      'price_iqd': selected == null ? '20000' : '25000',
                    },
                  ],
                };
              } else if (path.endsWith('/payments/users/7')) {
                data = [];
              } else {
                data = {
                  'username': 'customer',
                  'profile': 'AirLink Basic',
                  'profile_id': 3,
                  'expiration': '2027-01-01',
                  'transaction_id': 'a' * 32,
                  'methods': {'card': true, 'credit': false},
                };
              }
              return http.Response(jsonEncode(data), 200);
            }),
          )..user = {'role': 'owner'};
          addTearDown(api.client.close);
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(body: Sas4Recharge(api: api, userId: 7)),
            ),
          );
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text('Choose package'));
          await tester.tap(find.text('Choose package'));
          await tester.pumpAndSettle();
          expect(find.byType(ClientPlanCard), findsNWidgets(2));
          await tester.tap(find.byKey(const ValueKey('recharge-back')));
          await tester.pumpAndSettle();
          expect(find.byType(ClientPlanCard), findsNothing);
          await tester.tap(find.text('Choose package'));
          await tester.pumpAndSettle();
          final plan = find.byWidgetPredicate(
            (w) => w is ClientPlanCard && w.plan['profile_id'] == 98,
          );
          await tester.ensureVisible(plan);
          final slider = find.descendant(
            of: plan,
            matching: find.byType(Slider),
          );
          await tester.ensureVisible(slider);
          expect(tester.widget<Slider>(slider).onChanged, isNotNull);
          expect(tester.widget<ClientPlanCard>(plan).onRecharge, isNotNull);
          final control = find.descendant(
            of: plan,
            matching: find.byType(ClientSlideToPay),
          );
          final rect = tester.getRect(control);
          await tester.dragFrom(
            Offset(rect.left + 26, rect.center.dy),
            Offset(rect.width + 40, 0),
          );
          await tester.pumpAndSettle();
          expect(find.byType(ClientPlanCard), findsNothing);
          expect(quotes.last, '98');
          expect(writes, isEmpty);
          expect(find.text('Selected package: AirLink Plus'), findsOneWidget);
          expect(find.text('Customer payment: 25000 IQD'), findsOneWidget);
          await tester.tap(find.byKey(const ValueKey('recharge-back')));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('recharge-method-fib')),
            findsOneWidget,
          );
          expect(writes, isEmpty);
          await tester.tap(find.byKey(const ValueKey('recharge-method-fib')));
          await tester.pumpAndSettle();
          expect(find.text('Selected package: AirLink Plus'), findsOneWidget);
          await tester.tap(find.text('Continue to FIB payment'));
          await tester.pumpAndSettle();
          expect(writes.length, 1);
          expect(find.text('Pay with FIB'), findsOneWidget);
          expect(find.text('Payment code: PAY-CODE'), findsNothing);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        },
      );
    }
  }
}
