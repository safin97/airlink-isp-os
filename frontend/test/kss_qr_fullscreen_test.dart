import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zos/zos.dart';
import 'package:airlink_isp_os/app_language.dart';
import 'package:airlink_isp_os/kss_qr_view.dart';
import 'package:airlink_isp_os/kss_wallet.dart';
import 'package:airlink_isp_os/kss_wallet_withdrawals.dart';

void main() {
  final start = DateTime.utc(2027, 1, 1);
  const code = 'kss://withdraw/01020304-0506-4708-9000-111213141516';
  Future<void> mount(
    WidgetTester tester,
    Widget body,
    double width,
    AppLanguage language,
  ) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    appLanguage.value = language;
    addTearDown(() => appLanguage.value = AppLanguage.english);
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: language.rtl ? TextDirection.rtl : TextDirection.ltr,
          child: Scaffold(body: body),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> enlarge(WidgetTester tester, String key) async {
    final button = find.byKey(ValueKey(key));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.byType(KssQrFullscreen), findsOneWidget);
  }

  for (final width in [320.0, 1280.0]) {
    for (final language in AppLanguage.values) {
      testWidgets('receive QR size and live expiry $width ${language.code}', (
        tester,
      ) async {
        var time = start;
        await mount(
          tester,
          KssReceiveQrDialog(
            code: 'kss://pay/fixture',
            amount: 10000,
            expiresAt: start.add(const Duration(minutes: 15)),
            now: () => time,
          ),
          width,
          language,
        );
        final qr = find.byKey(const ValueKey('wallet-receive-qr'));
        final inlineSize = tester.getSize(qr).width;
        // 80% of the dialog width: large, with Full screen larger still.
        expect(inlineSize, greaterThan(width == 320 ? 230 : 400));
        await enlarge(tester, 'wallet-receive-enlarge');
        expect(tester.getSize(qr).width, greaterThan(inlineSize));
        expect(
          tester.getSize(qr).width,
          lessThanOrEqualTo(width * kssQrFullscreenShare),
        );
        await tester.tap(find.byKey(const ValueKey('qr-exit-fullscreen')));
        await tester.pumpAndSettle();
        expect(tester.getSize(qr).width, inlineSize);
        await enlarge(tester, 'wallet-receive-enlarge');
        time = start.add(const Duration(minutes: 15));
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(qr, findsNothing);
        expect(find.text(tr('QR code expired')), findsWidgets);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
    }
  }
  for (final state in ['expired', 'completed', 'cancelled']) {
    testWidgets('full-screen withdrawal refreshes $state without payment', (
      tester,
    ) async {
      var status = 'pending';
      final calls = <String>[];
      Map<String, dynamic> row() => {
        'id': 'fixture',
        'code': status == 'pending' ? code : null,
        'amount_iqd': 10000,
        'status': status,
        'server_time': start.toIso8601String(),
        'expires_at': start.add(const Duration(minutes: 5)).toIso8601String(),
      };
      final api = ZosClient(
        storageKey: 'test',
        store: MemoryStore()..write('test', 'fixture'),
        client: MockClient((request) async {
          calls.add('${request.method} ${request.url.path}');
          if (request.method == 'POST') status = 'cancelled';
          return http.Response(
            jsonEncode(row()),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      await mount(
        tester,
        KssWithdrawalDialog(client: api, withdrawal: row()),
        320,
        AppLanguage.arabic,
      );
      final qr = find.byKey(const ValueKey('wallet-withdrawal-qr'));
      expect(find.byType(KssQrFullscreen), findsOneWidget);
      final initialSize = tester.getSize(qr).width;
      // 90% of a 320 px screen's shorter side, with a small margin.
      expect(initialSize, greaterThanOrEqualTo(270));
      expect(initialSize, lessThanOrEqualTo(320 * kssQrFullscreenShare));
      await tester.tap(find.byKey(const ValueKey('qr-exit-fullscreen')));
      await tester.pumpAndSettle();
      final inlineSize = tester.getSize(qr).width;
      expect(inlineSize, lessThan(initialSize));
      await enlarge(tester, 'wallet-withdrawal-enlarge');
      expect(tester.getSize(qr).width, greaterThan(inlineSize));
      if (state == 'cancelled') {
        await tester.tap(
          find.byKey(const ValueKey('wallet-withdrawal-cancel')),
        );
        await tester.pumpAndSettle();
        expect(calls, ['POST /api/zos/kss/wallet/withdrawals/fixture/cancel']);
      } else {
        status = state;
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        expect(calls, ['GET /api/zos/kss/wallet/withdrawals/fixture']);
      }
      expect(qr, findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
  testWidgets('FIB fullscreen keeps expiry and cancellation checks active', (
    tester,
  ) async {
    var time = start;
    var verifies = 0;
    const png =
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aD1sAAAAASUVORK5CYII=';
    Map<String, dynamic> row([String status = 'pending']) => {
      'id': 'fixture',
      'amount_iqd': 10000,
      'status': status,
      'created_at': start.toIso8601String(),
      'expires_at': start.add(const Duration(minutes: 3)).toIso8601String(),
      'server_time': time.toIso8601String(),
      'checkout': {'qr_data': png},
    };
    await mount(
      tester,
      KssWalletFundingDialog(
        funding: row(),
        now: () => time,
        onRefresh: () async => row(),
        onVerify: () async {
          verifies++;
          return row('cancelled');
        },
      ),
      1280,
      AppLanguage.english,
    );
    final qr = find.byKey(const ValueKey('wallet-funding-qr'));
    final inlineSize = tester.getSize(qr).width;
    expect(inlineSize, moreOrLessEquals(kssQrMostSide, epsilon: 0.5));
    await enlarge(tester, 'wallet-funding-enlarge');
    expect(tester.getSize(qr).width, greaterThan(inlineSize));
    expect(verifies, 0);
    time = start.add(const Duration(minutes: 3));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(qr, findsNothing);
    expect(verifies, 1);
    expect(find.text('Cancelled'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
