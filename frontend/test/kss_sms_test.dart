import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zos/zos.dart';
import 'package:airlink_isp_os/kss_flights.dart';

Future<void> tapKey(WidgetTester tester, String key) async {
  final target = find.byKey(ValueKey(key));
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  for (final language in [ZosLanguage.english, ZosLanguage.arabic]) {
    testWidgets(
      'switch from SMS code to WhatsApp without losing signup details ${language.code}',
      (tester) async {
        tester.view.physicalSize = Size(
          language == ZosLanguage.english ? 1280 : 320,
          1000,
        );
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final sent = <Map<String, dynamic>>[];
        Map<String, dynamic>? checked;
        final client = ZosClient(
          storageKey: 'switch',
          store: MemoryStore(),
          client: MockClient((request) async {
            final body = Map<String, dynamic>.from(jsonDecode(request.body));
            if (request.url.path.endsWith('/start')) {
              sent.add(body);
              return http.Response(
                jsonEncode({
                  'challenge': '${body['channel']}-challenge',
                  'phone': '+9647501234567',
                  'channel': body['channel'],
                  'resend_seconds': 60,
                }),
                202,
              );
            }
            checked = body;
            return http.Response(
              '{"token":"new-session","customer":{"id":"new-customer"}}',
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
                    smsEnabled: true,
                    whatsappEnabled: true,
                    onDone: (_) {},
                    onBack: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final selector = find.byKey(const ValueKey('phone-signup-channel'));
        expect(tester.widget<SegmentedButton<String>>(selector).selected, {
          'whatsapp',
        });
        expect(
          tester.widget<SegmentedButton<String>>(selector).segments.first.value,
          'whatsapp',
        );
        for (final entry in {
          'name': 'New customer',
          'phone': '07501234567',
          'password': 'customer-password',
        }.entries) {
          await tester.enterText(
            find.byKey(ValueKey('whatsapp-${entry.key}')),
            entry.value,
          );
        }
        await tester.ensureVisible(find.text('SMS'));
        await tester.tap(find.text('SMS'));
        await tester.pumpAndSettle();
        await tapKey(tester, 'whatsapp-consent');
        await tapKey(tester, 'whatsapp-submit');
        await tester.enterText(
          find.byKey(const ValueKey('whatsapp-code')),
          '111111',
        );
        // WhatsApp remains visible on the code screen and never sends on selection.
        await tester.ensureVisible(
          find.text(whatsappText(language, 'WhatsApp')),
        );
        await tester.tap(find.text(whatsappText(language, 'WhatsApp')));
        await tester.pumpAndSettle();
        expect(sent.length, 1);
        expect(find.byKey(const ValueKey('whatsapp-code')), findsNothing);
        expect(
          tester
              .widget<TextFormField>(
                find.byKey(const ValueKey('whatsapp-phone')),
              )
              .controller!
              .text,
          '07501234567',
        );
        expect(
          tester
              .widget<CheckboxListTile>(
                find.byKey(const ValueKey('whatsapp-consent')),
              )
              .value,
          isFalse,
        );
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const ValueKey('whatsapp-submit')),
              )
              .onPressed,
          isNull,
        );
        await tapKey(tester, 'whatsapp-consent');
        await tester.pump(const Duration(seconds: 61));
        await tapKey(tester, 'whatsapp-submit');
        expect(sent.map((body) => body['channel']), ['sms', 'whatsapp']);
        expect(sent.last['name'], 'New customer');
        expect(sent.last['password'], 'customer-password');
        expect(
          tester
              .widget<TextFormField>(
                find.byKey(const ValueKey('whatsapp-code')),
              )
              .controller!
              .text,
          '',
        );
        await tester.enterText(
          find.byKey(const ValueKey('whatsapp-code')),
          '222222',
        );
        await tapKey(tester, 'whatsapp-submit');
        expect(checked, {'challenge': 'whatsapp-challenge', 'code': '222222'});
        expect(client.signedIn, isTrue);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        client.client.close();
      },
    );
  }
  for (final language in ZosLanguage.values) {
    testWidgets(
      'Transport offers WhatsApp alongside Gmail and SMS in ${language.code}',
      (tester) async {
        tester.view.physicalSize = const Size(320, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final client = ZosClient(
          storageKey: 'transport-methods',
          store: MemoryStore(),
          client: MockClient((request) async {
            expect(request.url.path, '/api/zos/customer/config');
            return http.Response(
              '{"whatsapp_signup":true,"sms_signup":true,"email_signup":true}',
              200,
            );
          }),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: ZosCustomerApp(client: client, language: language),
          ),
        );
        await tester.pumpAndSettle();
        await tapKey(tester, 'zos-customer-choose-taxi');
        await tapKey(tester, 'zos-customer-switch');
        expect(find.text('WhatsApp / SMS'), findsOneWidget);
        await tapKey(tester, 'zos-signup-phone');
        final selector = tester.widget<SegmentedButton<String>>(
          find.byKey(const ValueKey('phone-signup-channel')),
        );
        expect(selector.selected, {'whatsapp'});
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        client.client.close();
      },
    );
  }
  for (final width in [320.0, 1280.0]) {
    for (final language in ZosLanguage.values) {
      testWidgets(
        'SMS choice, consent, resend and verify $width ${language.code}',
        (tester) async {
          tester.view.physicalSize = Size(width, 950);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final channels = <String>[];
          var done = 0;
          final client = ZosClient(
            storageKey: 'sms',
            store: MemoryStore(),
            client: MockClient((req) async {
              final body = jsonDecode(req.body) as Map;
              if (req.url.path == '/api/zos/customer/phone/start') {
                channels.add(body['channel'] as String);
                expect(body['consent'], true);
                expect(body['language'], language.code);
                return http.Response(
                  jsonEncode({
                    'challenge': 'c' * 43,
                    'phone': '+9647501234567',
                    'channel': body['channel'],
                    'resend_seconds': 60,
                  }),
                  202,
                );
              }
              expect(req.url.path, '/api/zos/customer/phone/confirm');
              expect(body.keys.toSet(), {'challenge', 'code'});
              return http.Response(
                '{"token":"sms-session","customer":{"id":"sms-customer"}}',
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
                      smsEnabled: true,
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
            'SMS customer',
          );
          await tester.enterText(
            find.byKey(const ValueKey('whatsapp-phone')),
            '07501234567',
          );
          await tester.enterText(
            find.byKey(const ValueKey('whatsapp-password')),
            'customer-password',
          );
          await tapKey(tester, 'whatsapp-consent');
          await tester.ensureVisible(find.text('SMS'));
          await tester.tap(find.text('SMS'));
          await tester.pumpAndSettle();
          expect(
            tester
                .widget<CheckboxListTile>(
                  find.byKey(const ValueKey('whatsapp-consent')),
                )
                .value,
            false,
          );
          await tapKey(tester, 'whatsapp-submit');
          expect(channels, isEmpty);
          await tapKey(tester, 'whatsapp-consent');
          await tapKey(tester, 'whatsapp-submit');
          expect(channels, ['sms']);
          expect(client.signedIn, false);
          expect(
            find.text(whatsappText(language, 'Check your messages')),
            findsOneWidget,
          );
          expect(
            tester
                .widget<TextButton>(
                  find.byKey(const ValueKey('whatsapp-resend')),
                )
                .onPressed,
            isNull,
          );
          // Returning to the form cannot bypass the original resend cooldown.
          await tapKey(tester, 'whatsapp-change-number');
          expect(
            tester
                .widget<FilledButton>(
                  find.byKey(const ValueKey('whatsapp-submit')),
                )
                .onPressed,
            isNull,
          );
          await tester.pump(const Duration(seconds: 61));
          await tapKey(tester, 'whatsapp-submit');
          expect(channels, ['sms', 'sms']);
          await tester.pump(const Duration(seconds: 61));
          await tapKey(tester, 'whatsapp-resend');
          expect(channels, ['sms', 'sms', 'sms']);
          await tester.enterText(
            find.byKey(const ValueKey('whatsapp-code')),
            '123456',
          );
          await tapKey(tester, 'whatsapp-submit');
          expect(done, 1);
          expect(client.signedIn, true);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
          client.client.close();
        },
      );
    }
  }
  for (final transport in [false, true]) {
    testWidgets(
      'SMS-only signup is available in ${transport ? 'Transport' : 'KSS'}',
      (tester) async {
        final client = ZosClient(
          storageKey: 'sms-only',
          store: MemoryStore(),
          client: MockClient((req) async {
            expect(req.url.path, '/api/zos/customer/config');
            return http.Response(
              '{"whatsapp_signup":false,"sms_signup":true,"email_signup":false}',
              200,
            );
          }),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: transport
                ? ZosCustomerApp(client: client)
                : Scaffold(
                    body: SingleChildScrollView(
                      child: KssSignIn(client: client, onDone: () {}),
                    ),
                  ),
          ),
        );
        await tester.pumpAndSettle();
        if (transport) {
          await tapKey(tester, 'zos-customer-choose-taxi');
          await tapKey(tester, 'zos-customer-switch');
        } else {
          await tester.tap(find.text('Make a new account'));
          await tester.pumpAndSettle();
        }
        expect(find.text('Sign up with SMS'), findsOneWidget);
        expect(find.text('Send SMS code'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('phone-signup-channel')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        client.client.close();
      },
    );
  }
}
