import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zos/zos.dart';
import 'package:airlink_isp_os/app_language.dart';
import 'package:airlink_isp_os/kss_design.dart';
import 'package:airlink_isp_os/kss_session.dart';
import 'package:airlink_isp_os/kss_wallet.dart';
import 'package:airlink_isp_os/kss_wallet_withdrawals.dart';
import 'package:airlink_isp_os/kss_qr_view.dart';

void main() {
  const id = '01020304-0506-4708-9000-111213141516';
  const code = 'kss://withdraw/$id';
  final start = DateTime.utc(2027, 1, 1);
  Map<String, dynamic> withdrawal([String status = 'pending']) => {
    'id': id,
    'code': status == 'pending' ? code : null,
    'amount_iqd': 10000,
    'currency': 'IQD',
    'status': status,
    'created_at': start.toIso8601String(),
    'expires_at': start.add(const Duration(minutes: 5)).toIso8601String(),
    'server_time': start.toIso8601String(),
    'customer_name': 'Test customer',
    'phone_ending': '0000',
    if (status == 'completed') 'transaction_id': 'fixture-receipt',
  };
  ZosClient client(Future<http.Response> Function(http.Request) handler) =>
      ZosClient(
        storageKey: 'fixture',
        store: MemoryStore()..write('fixture', 'test-only'),
        client: MockClient(handler),
      );
  http.Response response(Object body, [int status = 200]) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json'},
  );
  Future<void> screen(
    WidgetTester tester,
    Widget body,
    AppLanguage language,
    double width,
  ) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    appLanguage.value = language;
    addTearDown(() => appLanguage.value = AppLanguage.english);
    await tester.pumpWidget(
      MaterialApp(
        theme: kssTheme(Brightness.light),
        home: Directionality(
          textDirection: language.rtl ? TextDirection.rtl : TextDirection.ltr,
          child: Scaffold(body: body),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final language in AppLanguage.values) {
    for (final width in [320.0, 1280.0]) {
      testWidgets('customer QR and cancellation ${language.code} $width', (
        tester,
      ) async {
        final calls = <String>[];
        final api = client((request) async {
          calls.add('${request.method} ${request.url.path}');
          return response(
            withdrawal(
              request.url.path.endsWith('/cancel') ? 'cancelled' : 'pending',
            ),
          );
        });
        await screen(
          tester,
          KssWithdrawalDialog(client: api, withdrawal: withdrawal()),
          language,
          width,
        );
        expect(
          find.byKey(const ValueKey('wallet-withdrawal-qr')),
          findsOneWidget,
        );
        expect(find.text('${tr('QR expires in')}: 5:00'), findsOneWidget);
        expect(calls, isEmpty);
        final cancel = find.byKey(const ValueKey('wallet-withdrawal-cancel'));
        await tester.ensureVisible(cancel);
        await tester.tap(cancel);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('wallet-withdrawal-qr')),
          findsNothing,
        );
        expect(find.text(tr('Withdrawal cancelled')), findsOneWidget);
        expect(calls, ['POST /api$withdrawalPath/$id/cancel']);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
    }
  }
  for (final state in ['expired', 'completed']) {
    testWidgets('$state withdrawal never exposes a QR', (tester) async {
      final api = client((_) async => response(withdrawal(state)));
      await screen(
        tester,
        KssWithdrawalDialog(client: api, withdrawal: withdrawal(state)),
        AppLanguage.english,
        320,
      );
      expect(find.byKey(const ValueKey('wallet-withdrawal-qr')), findsNothing);
      expect(
        find.text(
          state == 'expired' ? 'Withdrawal QR expired' : 'Withdrawal completed',
        ),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    });
  }
  testWidgets('server expiry removes an open QR without any charge', (
    tester,
  ) async {
    var gets = 0;
    final api = client((request) async {
      expect(request.method, 'GET');
      gets++;
      return response(withdrawal('expired'));
    });
    await screen(
      tester,
      KssWithdrawalDialog(client: api, withdrawal: withdrawal()),
      AppLanguage.english,
      320,
    );
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(gets, 1);
    expect(find.byKey(const ValueKey('wallet-withdrawal-qr')), findsNothing);
    expect(find.text('Withdrawal QR expired'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  for (final language in [AppLanguage.english, AppLanguage.arabic]) {
    testWidgets(
      'cashier must confirm and cannot repeat payout ${language.code}',
      (tester) async {
        var completed = false;
        var posts = 0;
        final api = client((request) async {
          if (request.url.path.endsWith('/complete')) {
            expect(jsonDecode(request.body), {
              'code': code,
              'amount_iqd': 10000,
              'confirmed': true,
            });
            posts++;
            completed = true;
            return response({
              ...withdrawal('completed'),
              'already_completed': false,
            });
          }
          expect(request.url.path, '/api$withdrawalPath/resolve');
          return response(withdrawal(completed ? 'completed' : 'pending'));
        });
        await screen(tester, KssCashWithdrawals(client: api), language, 320);
        await tester.enterText(find.byType(TextField), code);
        await tester.tap(find.byKey(const ValueKey('withdrawal-resolve')));
        await tester.pumpAndSettle();
        expect(posts, 0);
        final confirm = find.byKey(const ValueKey('withdrawal-complete'));
        await tester.ensureVisible(confirm);
        await tester.tap(confirm);
        await tester.pumpAndSettle();
        await tester.tap(find.text(tr('Cancel')));
        await tester.pumpAndSettle();
        expect(posts, 0);
        await tester.tap(confirm);
        await tester.pumpAndSettle();
        await tester.tap(find.text(tr('Confirm')));
        await tester.pumpAndSettle();
        expect(posts, 1);
        expect(
          find.text(tr('Withdrawal recorded. Hand over cash once.')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('withdrawal-complete')), findsNothing);
        final resolve = find.byKey(const ValueKey('withdrawal-resolve'));
        await tester.ensureVisible(resolve);
        await tester.tap(resolve);
        await tester.pumpAndSettle();
        expect(
          find.text(tr('Already completed. Do not pay again.')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('withdrawal-complete')), findsNothing);
        expect(posts, 1);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets('lost confirmation response retries the same withdrawal', (
    tester,
  ) async {
    final attempts = <String>[];
    final api = client((request) async {
      if (request.url.path.endsWith('/complete')) {
        attempts.add(request.body);
        return attempts.length == 1
            ? response({'detail': 'Offline'}, 504)
            : response({...withdrawal('completed'), 'already_completed': true});
      }
      return response(withdrawal());
    });
    await screen(
      tester,
      KssCashWithdrawals(client: api),
      AppLanguage.english,
      1280,
    );
    await tester.enterText(find.byType(TextField), code);
    await tester.tap(find.byKey(const ValueKey('withdrawal-resolve')));
    await tester.pumpAndSettle();
    for (var i = 0; i < 2; i++) {
      final confirm = find.byKey(const ValueKey('withdrawal-complete'));
      await tester.ensureVisible(confirm);
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
    }
    expect(attempts.length, 2);
    expect(attempts[0], attempts[1]);
    expect(find.text('Already completed. Do not pay again.'), findsOneWidget);
    expect(
      find.text('Withdrawal recorded. Hand over cash once.'),
      findsNothing,
    );
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'wallet creates a withdrawal and reopens it without another request',
    (tester) async {
      var creates = 0;
      final api = client((request) async {
        if (request.url.path == '/api$withdrawalPath' &&
            request.method == 'POST') {
          creates++;
          return response(withdrawal());
        }
        if (request.url.path == '/api$withdrawalPath/$id') {
          return response(withdrawal());
        }
        if (request.url.path.endsWith('/superapp/me')) {
          return response({
            'id': 'fixture',
            'name': 'Customer',
            'preferences': {},
          });
        }
        return response({
          'balance_iqd': 20000,
          'transactions': [],
          'funding': [],
          'withdrawals': creates == 0 ? [] : [withdrawal()],
          'config': {'enabled': true, 'withdrawals': true},
        });
      });
      final session = KssSession(client: api);
      await screen(
        tester,
        KssWalletPage(session: session, onScan: () {}),
        AppLanguage.english,
        390,
      );
      final action = find.text('Withdraw cash');
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '10000');
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(creates, 1);
      expect(find.byType(KssQrFullscreen), findsOneWidget);
      expect(
        find.byKey(const ValueKey('wallet-withdrawal-qr')),
        findsOneWidget,
      );
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      final pending = find.text('pending');
      await tester.ensureVisible(pending);
      await tester.tap(pending);
      await tester.pumpAndSettle();
      expect(creates, 1);
      expect(find.byType(KssQrFullscreen), findsOneWidget);
      expect(
        find.byKey(const ValueKey('wallet-withdrawal-qr')),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
      session.dispose();
    },
  );
}
