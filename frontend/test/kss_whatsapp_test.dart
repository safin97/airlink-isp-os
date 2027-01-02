import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zos/zos.dart';
import 'package:airlink_isp_os/app_language.dart';
import 'package:airlink_isp_os/kss_flights.dart';
import 'package:airlink_isp_os/kss_whatsapp_settings.dart';

void main() {
  testWidgets('Transport phone signup opens the shared WhatsApp flow', (
    tester,
  ) async {
    final client = ZosClient(
      storageKey: 'transport',
      store: MemoryStore(),
      client: MockClient((request) async {
        expect(request.url.path, '/api/zos/customer/config');
        return http.Response(
          '{"whatsapp_signup":true,"email_signup":false}',
          200,
        );
      }),
    );
    await tester.pumpWidget(MaterialApp(home: ZosCustomerApp(client: client)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('zos-customer-choose-taxi')));
    await tester.pumpAndSettle();
    final create = find.byKey(const ValueKey('zos-customer-switch'));
    await tester.ensureVisible(create);
    await tester.tap(create);
    await tester.pumpAndSettle();
    expect(find.byType(WhatsAppSignup), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    client.client.close();
  });
  Future<void> tap(WidgetTester tester, String key) async {
    final target = find.byKey(ValueKey(key));
    await tester.pumpAndSettle();
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  for (final width in [320.0, 1280.0]) {
    for (final language in ZosLanguage.values) {
      testWidgets(
        'WhatsApp consent code retry and account creation $width ${language.code}',
        (tester) async {
          tester.view.physicalSize = Size(width, 950);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          var sends = 0, checks = 0, done = 0;
          final store = MemoryStore();
          final client = ZosClient(
            storageKey: 'customer',
            store: store,
            client: MockClient((req) async {
              final body = jsonDecode(req.body) as Map;
              if (req.url.path.endsWith('/start')) {
                sends++;
                expect(body['consent'], true);
                expect(body['language'], language.code);
                return http.Response(
                  jsonEncode({
                    'challenge': 'a' * 43,
                    'phone': '+9647501234567',
                    'resend_seconds': 60,
                  }),
                  202,
                );
              }
              expect(req.url.path, '/api/zos/customer/phone/confirm');
              checks++;
              expect(body.keys.toSet(), {'challenge', 'code'});
              if (checks == 1) {
                return http.Response(
                  '{"detail":"Incorrect WhatsApp code. Please try again."}',
                  400,
                );
              }
              return http.Response(
                '{"token":"verified-session","customer":{"id":"customer","phone":"+9647501234567"}}',
                201,
              );
            }),
          );
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: WhatsAppSignup(
                      client: client,
                      language: language,
                      onDone: (_) => done++,
                      onBack: () {},
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.enterText(
            find.byKey(const ValueKey('whatsapp-name')),
            'Test customer',
          );
          await tester.enterText(
            find.byKey(const ValueKey('whatsapp-phone')),
            '07501234567',
          );
          await tester.enterText(
            find.byKey(const ValueKey('whatsapp-password')),
            'customer-password',
          );
          await tap(tester, 'whatsapp-submit');
          expect(sends, 0);
          await tap(tester, 'whatsapp-consent');
          await tap(tester, 'whatsapp-submit');
          expect(sends, 1);
          expect(client.signedIn, false);
          expect(
            tester
                .widget<TextButton>(
                  find.byKey(const ValueKey('whatsapp-resend')),
                )
                .onPressed,
            isNull,
          );
          await tester.enterText(
            find.byKey(const ValueKey('whatsapp-code')),
            '000000',
          );
          await tap(tester, 'whatsapp-submit');
          expect(done, 0);
          expect(client.signedIn, false);
          await tester.enterText(
            find.byKey(const ValueKey('whatsapp-code')),
            '123456',
          );
          await tap(tester, 'whatsapp-submit');
          expect(done, 1);
          expect(store.read('customer'), 'verified-session');
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
          client.client.close();
        },
      );
    }
  }
  testWidgets('KSS signup uses WhatsApp when enabled and preserves login', (
    tester,
  ) async {
    final requests = <String>[];
    final client = ZosClient(
      storageKey: 'customer',
      store: MemoryStore(),
      client: MockClient((req) async {
        requests.add(req.url.path);
        return http.Response('{"whatsapp_signup":true}', 200);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: KssSignIn(client: client, onDone: () {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Make a new account'));
    await tester.pumpAndSettle();
    expect(find.byType(WhatsAppSignup), findsOneWidget);
    expect(requests, ['/api/zos/customer/config']);
    await tester.ensureVisible(find.text('Back to sign in'));
    await tester.tap(find.text('Back to sign in'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('kss-flights-password')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    client.client.close();
  });
  for (final language in AppLanguage.values) {
    testWidgets('owner saves checks then enables signup in ${language.code}', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 950);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      appLanguage.value = language;
      addTearDown(() => appLanguage.value = AppLanguage.english);
      final calls = <String>[];
      Map<String, dynamic> saved = {
        'version': 0,
        'account_sid': '',
        'service_sid': '',
        'token_saved': false,
        'checked': false,
        'enabled': false,
        'daily_limit': 100,
      };
      final client = ZosClient(
        storageKey: 'owner',
        store: MemoryStore(),
        client: MockClient((req) async {
          calls.add('${req.method} ${req.url.path}');
          if (req.method == 'PUT') {
            final body = Map<String, dynamic>.from(jsonDecode(req.body) as Map);
            if (saved['token_saved'] == false) {
              expect(body['auth_token'], 'fixture-token');
            } else {
              expect(body.containsKey('auth_token'), false);
            }
            body.remove('auth_token');
            saved = {
              ...saved,
              ...body,
              'token_saved': true,
              'version': (saved['version'] as int) + 1,
            };
          }
          if (req.method == 'POST') {
            saved = {
              ...saved,
              'checked': true,
              'version': (saved['version'] as int) + 1,
            };
          }
          return http.Response(jsonEncode(saved), 200);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: language.rtl ? TextDirection.rtl : TextDirection.ltr,
            child: Scaffold(body: KssWhatsAppSettings(client: client)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<SwitchListTile>(
              find.byKey(const ValueKey('twilio-enable-signup')),
            )
            .onChanged,
        isNull,
      );
      for (final entry in {
        'twilio-account-sid': 'AC${'a' * 32}',
        'twilio-auth-token': 'fixture-token',
        'twilio-verify-service': 'VA${'b' * 32}',
      }.entries) {
        final field = find.byKey(ValueKey(entry.key));
        await tester.ensureVisible(field);
        await tester.enterText(field, entry.value);
      }
      await tap(tester, 'twilio-save');
      expect(saved['enabled'], false);
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const ValueKey('twilio-auth-token')),
            )
            .controller!
            .text,
        isEmpty,
      );
      await tap(tester, 'twilio-check');
      await tap(tester, 'twilio-enable-signup');
      await tap(tester, 'twilio-enable-sms');
      await tap(tester, 'twilio-save');
      expect(saved['enabled'], true);
      expect(saved['sms_enabled'], true);
      expect(calls.any((s) => s.contains('/customer/whatsapp')), false);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      client.client.close();
    });
  }
}
