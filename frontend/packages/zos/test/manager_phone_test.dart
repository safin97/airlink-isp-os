import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zos/zos.dart';
import 'package:zos/src/manager_phone.dart';
import 'helpers.dart';

Map<String, Object?> manager({bool pending = true, bool first = true}) => {
  'id': 'm1',
  'name': 'Dilan',
  'username': 'dilan',
  'role': 'manager',
  'permissions': [],
  'status': 'active',
  'phone': '+9647501234567',
  'phone_verification_required': true,
  'phone_verified': !pending,
  'needs_phone_verification': pending,
  'must_change_password': first,
  'kss_apps': true,
};

Future<void> tap(WidgetTester tester, String key) async {
  final finder = find.byKey(ValueKey(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> type(WidgetTester tester, String key, String value) async {
  final finder = find.byKey(ValueKey(key));
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      200,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.ensureVisible(finder);
  await tester.enterText(finder, value);
  await tester.pumpAndSettle();
}

void main() {
  for (final language in ZosLanguage.values) {
    for (final channel in ['sms', 'whatsapp']) {
      testWidgets(
        '$channel activation before password and panel in ${language.code}',
        (tester) async {
          screen(
            tester,
            Size(language == ZosLanguage.english ? 1280 : 320, 1000),
            addTearDown,
          );
          final store = MemoryStore()..write('zos.office', 'restricted-token');
          final server = FakeZos(
            (method, path, body, token) => switch ('$method $path') {
              'GET /zos/me' => (200, manager()),
              'GET /zos/manager/phone/status' => (
                200,
                {
                  'phone': '+9647501234567',
                  'required': true,
                  'channels': ['sms', 'whatsapp'],
                },
              ),
              'POST /zos/manager/phone/start' => (
                202,
                {
                  'challenge': 'challenge',
                  'phone': '+9647501234567',
                  'resend_seconds': 60,
                  'expires_seconds': 600,
                },
              ),
              'POST /zos/manager/phone/confirm'
                  when body!['code'] != '123456' =>
                (
                  400,
                  {'detail': 'Incorrect verification code. Please try again.'},
                ),
              'POST /zos/manager/phone/confirm' => (
                200,
                {'token': 'verified-token', 'staff': manager(pending: false)},
              ),
              'POST /zos/password' => (
                200,
                manager(pending: false, first: false),
              ),
              'GET /zos/cars' => (200, {'cars': []}),
              _ => null,
            },
          );
          await tester.pumpWidget(
            MaterialApp(
              home: ZosOffice(
                client: server.client(key: 'zos.office', store: store),
                language: language,
                managementOnly: true,
                appsBuilder: (_) => const Text('Manager dashboard'),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            tester
                .widget<ChoiceChip>(
                  find.byKey(const ValueKey('manager-channel-whatsapp')),
                )
                .selected,
            isTrue,
          );
          expect(find.text('Manager dashboard'), findsNothing);
          expect(
            find.byKey(const ValueKey('zos-field-new-password')),
            findsNothing,
          );
          expect(server.seen, isNot(contains('POST /zos/manager/phone/start')));
          expect(
            tester
                .widget<OutlinedButton>(
                  find.byKey(const ValueKey('manager-phone-send')),
                )
                .onPressed,
            isNull,
          );
          await tap(tester, 'manager-channel-$channel');
          await tap(tester, 'manager-phone-consent');
          await tap(tester, 'manager-phone-send');
          expect(server.bodies['POST /zos/manager/phone/start'], {
            'channel': channel,
            'language': language.code,
            'consent': true,
          });
          expect(
            tester
                .widget<OutlinedButton>(
                  find.byKey(const ValueKey('manager-phone-send')),
                )
                .onPressed,
            isNull,
          );
          await type(tester, 'manager-phone-code', '000000');
          await tap(tester, 'manager-phone-confirm');
          expect(find.text('Manager dashboard'), findsNothing);
          expect(store.read('zos.office'), 'restricted-token');
          await type(tester, 'manager-phone-code', '123456');
          await tap(tester, 'manager-phone-confirm');
          expect(store.read('zos.office'), 'verified-token');
          expect(
            find.byKey(const ValueKey('zos-field-new-password')),
            findsOneWidget,
          );
          expect(find.text('Manager dashboard'), findsNothing);
          await type(
            tester,
            'zos-field-current-password',
            'first-manager-pass',
          );
          await type(tester, 'zos-field-new-password', 'new-manager-pass');
          await type(tester, 'zos-field-again-password', 'new-manager-pass');
          await tap(tester, 'zos-new-password');
          expect(find.text('Manager dashboard'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        },
      );
    }
  }

  testWidgets(
    'expired code, cooldown, channel fallback and unavailable service',
    (tester) async {
      var clock = DateTime.utc(2027, 1, 2);
      var available = <String>[];
      var fail = true;
      var signedOut = false;
      final server = FakeZos(
        (method, path, body, token) => switch ('$method $path') {
          'GET /zos/manager/phone/status' => (
            200,
            {
              'required': true,
              'phone': '+9647501234567',
              'channels': available,
            },
          ),
          'POST /zos/manager/phone/start' when fail => (
            503,
            {
              'detail':
                  'Phone verification is unavailable. Please try again later.',
            },
          ),
          'POST /zos/manager/phone/start' => (
            202,
            {
              'challenge': 'fresh',
              'resend_seconds': 60,
              'expires_seconds': 600,
            },
          ),
          _ => null,
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ManagerPhoneActivation(
                client: server.client(),
                language: ZosLanguage.english,
                now: () => clock,
                onDone: (_) => fail = true,
                onSignOut: () async => signedOut = true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Phone verification is unavailable. Contact the owner.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('manager-phone-send')), findsNothing);
      available = ['sms', 'whatsapp'];
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      await tap(tester, 'manager-channel-sms');
      await tap(tester, 'manager-phone-consent');
      await tap(tester, 'manager-phone-send');
      expect(find.byKey(const ValueKey('manager-phone-code')), findsNothing);
      fail = false;
      await tap(tester, 'manager-channel-whatsapp');
      await tap(tester, 'manager-phone-consent');
      expect(
        tester
            .widget<OutlinedButton>(
              find.byKey(const ValueKey('manager-phone-send')),
            )
            .onPressed,
        isNull,
      );
      clock = clock.add(const Duration(seconds: 61));
      await tester.pump(const Duration(seconds: 1));
      await tap(tester, 'manager-phone-send');
      expect(
        server.bodies['POST /zos/manager/phone/start']!['channel'],
        'whatsapp',
      );
      clock = clock.add(const Duration(seconds: 601));
      await tester.pump(const Duration(seconds: 1));
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('manager-phone-confirm')),
            )
            .onPressed,
        isNull,
      );
      expect(
        find.text('This verification has expired. Request a new code.'),
        findsOneWidget,
      );
      await tap(tester, 'manager-phone-signout');
      expect(signedOut, isTrue);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final width in [320.0, 1280.0]) {
    testWidgets(
      'owner creates manager with phone activation and updates number at $width',
      (tester) async {
        screen(tester, Size(width, 1000), addTearDown);
        final accounts = <Map<String, Object?>>[];
        final server = FakeZos(
          (method, path, body, token) => switch ('$method $path') {
            'GET /zos/staff' => (
              200,
              {
                'staff': accounts,
                'buses': [],
                'manager_phone_channels': ['sms', 'whatsapp'],
              },
            ),
            'GET /zos/drivers' => (200, {'drivers': []}),
            'GET /zos/settings' => (200, {}),
            'POST /zos/staff' => () {
              accounts.add(manager());
              return (201, accounts.last);
            }(),
            'PUT /zos/staff/m1/phone' => () {
              accounts[0] = {...accounts[0], 'phone': body!['phone']};
              return (200, accounts[0]);
            }(),
            _ => null,
          },
        );
        await tester.pumpWidget(
          MaterialApp(
            home: ZosFrame(
              language: ZosLanguage.english,
              child: Scaffold(body: AccountsPage(call: server.client().call)),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await type(tester, 'zos-field-staff-name', 'Dilan');
        await type(tester, 'zos-field-staff-username', 'dilan');
        await type(tester, 'zos-field-staff-password', 'first-manager-pass');
        await tap(tester, 'zos-staff-make');
        expect(server.seen, isNot(contains('POST /zos/staff')));
        await type(tester, 'zos-field-manager-phone', '07501234567');
        await tap(tester, 'zos-staff-make');
        expect(server.bodies['POST /zos/staff'], {
          'name': 'Dilan',
          'username': 'dilan',
          'password': 'first-manager-pass',
          'role': 'manager',
          'phone': '07501234567',
          'require_phone_verification': true,
        });
        final edit = find.byKey(const ValueKey('zos-staff-phone-dilan'));
        if (edit.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            edit,
            -200,
            scrollable: find.byType(Scrollable).first,
          );
        }
        await tap(tester, 'zos-staff-phone-dilan');
        await type(tester, 'manager-update-phone', '+9647500000000');
        await tap(tester, 'manager-update-save');
        expect(server.bodies['PUT /zos/staff/m1/phone'], {
          'phone': '+9647500000000',
          'required': true,
        });
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
