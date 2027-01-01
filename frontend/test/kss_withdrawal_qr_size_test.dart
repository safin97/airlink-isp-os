import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zos/zos.dart';
import 'package:airlink_isp_os/kss_design.dart';
import 'package:airlink_isp_os/kss_qr_view.dart';
import 'package:airlink_isp_os/kss_wallet_withdrawals.dart';

void main() {
  final start = DateTime.utc(2027, 1, 1);
  final row = {
    'id': 'fixture',
    'code': 'kss://withdraw/01020304-0506-4708-9000-111213141516',
    'amount_iqd': 10000,
    'currency': 'IQD',
    'status': 'pending',
    'created_at': start.toIso8601String(),
    'expires_at': start.add(const Duration(minutes: 5)).toIso8601String(),
    'server_time': start.toIso8601String(),
  };
  ZosClient api() => ZosClient(
    storageKey: 'fixture',
    store: MemoryStore()..write('fixture', 'test-only'),
    client: MockClient(
      (_) async => http.Response(
        jsonEncode(row),
        200,
        headers: {'content-type': 'application/json'},
      ),
    ),
  );

  /// The dialog's content width: screen minus insets, at most 560.
  double dialogWidth(Size size) => (size.width - 16).clamp(0, 560);

  void sizes(
    WidgetTester tester,
    Finder qr,
    Size size,
    Rect full,
    Rect inline,
  ) {
    expect(full.width, closeTo(full.height, .5));
    expect(inline.width, closeTo(inline.height, .5));
    // Full screen: 90% of the shorter side, inside the screen.
    expect(
      full.width,
      lessThanOrEqualTo(size.shortestSide * kssQrFullscreenShare + .5),
    );
    expect(full.width, greaterThan(size.width < 600 ? size.width * .8 : 400));
    expect(full.left, greaterThanOrEqualTo(0));
    expect(full.right, lessThanOrEqualTo(size.width + .5));
    // Dialog: 80% of its width, and Full screen is never smaller.
    expect(inline.width, closeTo(dialogWidth(size) * kssQrDialogShare, 1));
    expect(full.width, greaterThanOrEqualTo(inline.width - .5));
  }

  for (final size in const [
    Size(320, 640),
    Size(390, 844),
    Size(1280, 900),
    // A short desktop window: full screen must still beat the dialog.
    Size(1280, 650),
  ]) {
    testWidgets('withdrawal QR is large and Full screen is larger at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: kssTheme(Brightness.light),
          home: Scaffold(
            body: KssWithdrawalDialog(client: api(), withdrawal: row),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final qr = find.byKey(const ValueKey('wallet-withdrawal-qr'));
      final full = tester.getRect(qr);
      await tester.tap(find.byKey(const ValueKey('qr-exit-fullscreen')));
      await tester.pumpAndSettle();
      sizes(tester, qr, size, full, tester.getRect(qr));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('receive money QR uses the same sizes at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: kssTheme(Brightness.light),
          home: Scaffold(
            body: KssReceiveQrDialog(
              code: 'kss://pay/fixture',
              amount: 10000,
              expiresAt: DateTime.now().add(const Duration(minutes: 15)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final qr = find.byKey(const ValueKey('wallet-receive-qr'));
      final inline = tester.getRect(qr);
      await tester.tap(find.byKey(const ValueKey('wallet-receive-enlarge')));
      await tester.pumpAndSettle();
      sizes(tester, qr, size, tester.getRect(qr), inline);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('a full-screen QR without a share still fills the screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: KssQrFullscreen(
          title: 'FIB payment',
          amount: '10,000 IQD',
          qr: const ColoredBox(key: ValueKey('plain-qr'), color: Colors.black),
          footer: const SizedBox(),
          onClose: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byKey(const ValueKey('plain-qr'))).width,
      390 - 8,
    );
  });

  for (final (width, side) in [
    (320.0, 0.8 * 288),
    (390.0, 0.8 * 358),
    (1280.0, kssQrMostSide),
  ]) {
    testWidgets('every other QR is 80% of its space, at most 448 px ($width)', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  KssQrBox(
                    child: ColoredBox(
                      key: ValueKey('box-qr'),
                      color: Colors.black,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final qr = tester.getSize(find.byKey(const ValueKey('box-qr')));
      expect(qr.width, moreOrLessEquals(side, epsilon: 0.5));
      expect(qr.height, moreOrLessEquals(side, epsilon: 0.5));
    });
  }
}
