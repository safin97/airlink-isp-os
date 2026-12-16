import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:airlink_isp_os/api.dart';
import 'package:airlink_isp_os/sas4_recharge.dart';

void main() {
  for (final outcome in [
    'cancel-change',
    'cancel-recharge',
    'confirm',
    'unknown-change',
    'stale-profile',
  ]) {
    testWidgets('Manager balance package selection: $outcome', (tester) async {
      tester.view.physicalSize = const Size(1200, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var profile = 3;
      final writes = <http.Request>[];
      final api = Api(
        client: MockClient((request) async {
          Object result = [];
          if (request.method == 'PUT') {
            writes.add(request);
            expect(jsonDecode(request.body), {
              'changes': {'profile_id': 4},
            });
            if (outcome == 'unknown-change') {
              throw http.ClientException('Package change was not confirmed');
            }
            if (outcome != 'stale-profile') profile = 4;
            result = {'saved': true};
          } else if (request.method == 'POST') {
            writes.add(request);
            result = {'recharged': true};
          } else if (request.url.path.endsWith('/recharge/packages')) {
            result = {
              'items': [
                {'profile_id': 3, 'name': 'Basic'},
                {'profile_id': 4, 'name': 'Plus'},
              ],
              'can_change': true,
            };
          } else if (request.url.path.endsWith('/recharge')) {
            result = {
              'username': 'customer',
              'profile_id': profile,
              'profile': profile == 3 ? 'Basic' : 'Plus',
              'expiration': '2026-12-31',
              'manager_cost': profile == 3 ? '2000' : '4500',
              'manager_balance': '50000',
              'currency': 'IQD',
              'methods': {'credit': true},
              'transaction_id': profile == 3
                  ? 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'
                  : 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
            };
          }
          return http.Response(
            jsonEncode(result),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      )..user = {'role': 'owner'};
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showDialog<bool>(
                  context: context,
                  builder: (_) => Sas4Recharge(api: api, userId: 7),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Plus').last);
      await tester.pumpAndSettle();
      expect(writes, isEmpty);
      await tester.tap(find.widgetWithText(FilledButton, 'Recharge card'));
      await tester.pumpAndSettle();
      expect(find.text('Change package?'), findsOneWidget);
      expect(writes, isEmpty);
      if (outcome == 'cancel-change') {
        await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
        await tester.pumpAndSettle();
        expect(writes, isEmpty);
      } else {
        await tester.tap(
          find.widgetWithText(FilledButton, 'Change package and review price'),
        );
        await tester.pumpAndSettle();
        expect(writes.where((r) => r.method == 'PUT').length, 1);
        expect(writes.where((r) => r.method == 'POST'), isEmpty);
        if (outcome == 'unknown-change' || outcome == 'stale-profile') {
          expect(
            find.widgetWithText(FilledButton, 'Confirm recharge'),
            findsNothing,
          );
          expect(
            tester
                .widget<FilledButton>(
                  find.widgetWithText(FilledButton, 'Recharge card'),
                )
                .onPressed,
            isNull,
          );
        } else {
          expect(find.text('Recharge cost: 4500 IQD').last, findsOneWidget);
          await tester.tap(
            outcome == 'confirm'
                ? find.widgetWithText(FilledButton, 'Confirm recharge')
                : find.widgetWithText(TextButton, 'Cancel'),
          );
          await tester.pumpAndSettle();
          final charges = writes.where((r) => r.method == 'POST').toList();
          expect(charges.length, outcome == 'confirm' ? 1 : 0);
          if (charges.isNotEmpty) {
            expect(jsonDecode(charges.single.body), {
              'method': 'credit',
              'expected_cost': '4500',
              'expected_profile_id': 4,
              'expected_expiration': '2026-12-31',
              'transaction_id': 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
            });
          }
        }
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
