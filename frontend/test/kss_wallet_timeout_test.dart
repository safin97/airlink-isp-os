import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zos/zos.dart';
import 'package:airlink_isp_os/app_language.dart';
import 'package:airlink_isp_os/kss_design.dart';
import 'package:airlink_isp_os/kss_session.dart';
import 'package:airlink_isp_os/kss_wallet.dart';

void main() {
  final start = DateTime.utc(2027, 1, 1, 12);
  Map<String, dynamic> payment(DateTime server, {String status = 'pending'}) =>
      {
        'id': 'wallet-test',
        'amount_iqd': 10000,
        'status': status,
        'created_at': start.toIso8601String(),
        'expires_at': start.add(const Duration(minutes: 3)).toIso8601String(),
        'server_time': server.toIso8601String(),
        'checkout': {
          'code': 'TEST-CODE',
          'app_links': {
            'personal': 'https://p.fib.iq/test',
            'business': 'https://b.fib.iq/test',
            'corporate': 'https://c.fib.iq/test',
          },
        },
      };

  for (final language in AppLanguage.values) {
    for (final width in [320.0, 1280.0]) {
      testWidgets('wallet countdown and cancellation ${language.code} $width', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        appLanguage.value = language;
        addTearDown(() => appLanguage.value = AppLanguage.english);
        var time = start;
        var verifies = 0;
        final opened = <String>[];
        const launcher = MethodChannel('plugins.flutter.io/url_launcher');
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          launcher,
          (call) async {
            if (call.method == 'launch') {
              opened.add(call.arguments['url'] as String);
            }
            return true;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            launcher,
            null,
          ),
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: kssTheme(Brightness.light),
            home: Directionality(
              textDirection: language.rtl
                  ? TextDirection.rtl
                  : TextDirection.ltr,
              child: Scaffold(
                body: KssWalletFundingDialog(
                  funding: payment(time),
                  now: () => time,
                  onRefresh: () async => payment(time),
                  onVerify: () async {
                    verifies++;
                    return payment(time, status: 'cancelled');
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('${tr('Time left to pay')}: 03:00'), findsOneWidget);
        expect(find.text('TEST-CODE'), findsOneWidget);
        expect(find.text('${tr('Open')} personal'), findsNothing);
        expect(find.text('${tr('Open')} business'), findsNothing);
        expect(find.text('${tr('Open')} corporate'), findsNothing);
        expect(
          find.byKey(const ValueKey('wallet-open-fib-corporate')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('wallet-open-fib-business')),
          findsNothing,
        );
        expect(
          find.image(const AssetImage('assets/branding/fib-business-app.jpg')),
          findsNothing,
        );
        final button = find.byKey(const ValueKey('wallet-open-fib-personal'));
        expect(button, findsOneWidget);
        expect(
          find.image(const AssetImage('assets/branding/fib-personal-app.jpg')),
          findsOneWidget,
        );
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(opened, ['https://p.fib.iq/test']);
        time = time.add(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('${tr('Time left to pay')}: 02:59'), findsOneWidget);
        time = start.add(const Duration(minutes: 3));
        await tester.pump(const Duration(seconds: 179));
        await tester.pumpAndSettle();
        expect(verifies, 1);
        expect(find.text(tr('Cancelled')), findsOneWidget);
        expect(find.text('TEST-CODE'), findsNothing);
        expect(
          find.byKey(const ValueKey('wallet-open-fib-personal')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('wallet-open-fib-business')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('wallet-funding-countdown')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
    }
  }

  testWidgets(
    'reopened countdown uses server clock and preserves remaining time',
    (tester) async {
      var server = start.add(const Duration(minutes: 2));
      var phone = server.subtract(const Duration(hours: 12));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: KssWalletFundingDialog(
              funding: payment(server),
              now: () => phone,
              onRefresh: () async => payment(server),
              onVerify: () async => payment(server),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Time left to pay: 01:00'), findsOneWidget);
      phone = phone.add(const Duration(seconds: 15));
      server = server.add(const Duration(seconds: 15));
      await tester.pump(const Duration(seconds: 15));
      await tester.pumpAndSettle();
      expect(find.text('Time left to pay: 00:45'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'unconfirmed cancellation hides payment links and keeps checking',
    (tester) async {
      var time = start.add(const Duration(minutes: 3));
      var status = 'pending';
      var verifies = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: KssWalletFundingDialog(
              funding: payment(time),
              now: () => time,
              onRefresh: () async => payment(time, status: status),
              onVerify: () async {
                verifies++;
                throw Exception('bank offline');
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(verifies, 1);
      expect(find.text('Time left to pay: 00:00'), findsOneWidget);
      expect(find.text('Cancelled'), findsNothing);
      expect(find.text('TEST-CODE'), findsNothing);
      expect(
        find.byKey(const ValueKey('wallet-open-fib-personal')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('wallet-open-fib-business')),
        findsNothing,
      );
      expect(
        find.text('Could not check payment. Retrying automatically.'),
        findsOneWidget,
      );
      status = 'cancelled';
      time = time.add(const Duration(seconds: 10));
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(find.text('Cancelled'), findsOneWidget);
      expect(verifies, 1);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('bank-confirmed credit stops timer without cancellation', (
    tester,
  ) async {
    var time = start;
    var status = 'pending';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KssWalletFundingDialog(
            funding: payment(time),
            now: () => time,
            onRefresh: () async => payment(time, status: status),
            onVerify: () async =>
                throw StateError('Paid top-up must not be cancelled'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    status = 'credited';
    time = time.add(const Duration(seconds: 10));
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(find.text('credited'), findsOneWidget);
    expect(find.text('TEST-CODE'), findsNothing);
    expect(
      find.byKey(const ValueKey('wallet-funding-countdown')),
      findsNothing,
    );
    time = time.add(const Duration(minutes: 4));
    await tester.pump(const Duration(minutes: 4));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'wallet history opens live status without creating another charge',
    (tester) async {
      final calls = <String>[];
      final expired = payment(start.add(const Duration(minutes: 4)));
      final session = KssSession(
        client: ZosClient(
          storageKey: 'zos.customer',
          store: MemoryStore()..write('zos.customer', 'fixture'),
          client: MockClient((request) async {
            calls.add('${request.method} ${request.url.path}');
            Object response;
            if (request.url.path == '/api/zos/kss/wallet') {
              response = {
                'balance_iqd': 0,
                'config': {'enabled': true},
                'funding': [expired],
                'transactions': [],
              };
            } else if (request.method == 'POST' &&
                request.url.path.endsWith('/wallet-test/verify')) {
              response = {...expired, 'status': 'cancelled'};
            } else {
              throw StateError(
                'Unexpected request: ${request.method} ${request.url.path}',
              );
            }
            return http.Response(
              jsonEncode(response),
              200,
              headers: {'content-type': 'application/json'},
            );
          }),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: KssWalletPage(session: session, onScan: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('pending'));
      await tester.tap(find.text('pending'));
      await tester.pumpAndSettle();
      expect(find.text('Cancelled'), findsOneWidget);
      expect(calls.where((c) => c.endsWith('/verify')).length, 1);
      expect(
        calls.any((c) => c == 'POST /api/zos/kss/wallet/funding'),
        isFalse,
      );
      await tester.pumpWidget(const SizedBox());
      session.dispose();
    },
  );
  testWidgets('wallet history refreshes cancellation while dialog is closed', (
    tester,
  ) async {
    var status = 'pending';
    var reads = 0;
    final session = KssSession(
      client: ZosClient(
        storageKey: 'zos.customer',
        store: MemoryStore()..write('zos.customer', 'fixture'),
        client: MockClient((request) async {
          expect(request.method, 'GET');
          expect(request.url.path, '/api/zos/kss/wallet');
          reads++;
          return http.Response(
            jsonEncode({
              'balance_iqd': 0,
              'config': {'enabled': true},
              'funding': [payment(start, status: status)],
              'transactions': [],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KssWalletPage(session: session, onScan: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('pending'), findsOneWidget);
    status = 'cancelled';
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(find.text('cancelled'), findsOneWidget);
    expect(find.text('pending'), findsNothing);
    expect(reads, 2);
    await tester.pump(const Duration(seconds: 20));
    expect(reads, 2);
    await tester.pumpWidget(const SizedBox());
    session.dispose();
  });
}
