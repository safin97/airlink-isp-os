import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zos/zos.dart';
import 'package:airlink_isp_os/app_language.dart';
import 'package:airlink_isp_os/kss_owner.dart';
import 'package:airlink_isp_os/kss_whatsapp_settings.dart';

http.Response reply(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
Map<String, dynamic> settings() => {
  'account_sid': 'AC${'a' * 32}',
  'service_sid': 'VA${'b' * 32}',
  'token_saved': true,
  'checked': true,
  'whatsapp_checked': true,
  'enabled': true,
  'sms_enabled': true,
  'daily_limit': 100,
  'phone_daily_limit': 5,
  'version': 3,
};
Future<void> tap(WidgetTester tester, String key) async {
  final found = find.byKey(ValueKey(key));
  await tester.ensureVisible(found);
  await tester.pumpAndSettle();
  await tester.tap(found);
  await tester.pumpAndSettle();
}

void main() {
  for (final language in AppLanguage.values) {
    testWidgets(
      'owner opens Twilio and configures verification in ${language.code}',
      (tester) async {
        tester.view.physicalSize = Size(
          language == AppLanguage.english ? 1280 : 320,
          1000,
        );
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        appLanguage.value = language;
        addTearDown(() => appLanguage.value = AppLanguage.english);
        var saved = settings();
        final writes = <String>[];
        final client = ZosClient(
          storageKey: 'owner-test',
          store: MemoryStore(),
          client: MockClient((request) async {
            if (request.url.path.endsWith('/report')) {
              return reply({
                'apps': 1,
                'sectors': 1,
                'customers': 1,
                'orders': 0,
              });
            }
            expect(request.url.path, '/api/zos/kss/whatsapp/manage');
            if (request.method == 'PUT') {
              final body = jsonDecode(request.body) as Map<String, dynamic>;
              expect(body.containsKey('auth_token'), isFalse);
              expect(body['version'], 3);
              saved = {...saved, ...body, 'version': 4};
              writes.add(request.method);
            }
            return reply(saved);
          }),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Directionality(
              textDirection: language.rtl
                  ? TextDirection.rtl
                  : TextDirection.ltr,
              child: Scaffold(
                body: KssOwnerDashboard(
                  client: client,
                  catalogBuilder: (_) => const SizedBox(),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tap(tester, 'kss-owner-twilio');
        expect(find.byType(KssWhatsAppSettings), findsOneWidget);
        final token = tester.widget<TextFormField>(
          find.byKey(const ValueKey('twilio-auth-token')),
        );
        expect(
          tester
              .widget<TextField>(
                find.descendant(
                  of: find.byKey(const ValueKey('twilio-auth-token')),
                  matching: find.byType(TextField),
                ),
              )
              .obscureText,
          isTrue,
        );
        expect(token.controller!.text, isEmpty);
        final waStatus = tester.widget<Chip>(
          find.byKey(const ValueKey('twilio-status-whatsapp')),
        );
        expect(
          (waStatus.label as Text).data,
          whatsappText(ZosLanguage.fromCode(language.code), 'WhatsApp enabled'),
        );
        await tap(tester, 'twilio-enable-signup');
        final phoneLimit = find.byKey(
          const ValueKey('twilio-phone-daily-limit'),
        );
        await tester.ensureVisible(phoneLimit);
        await tester.enterText(phoneLimit, '101');
        await tap(tester, 'twilio-save');
        expect(writes, isEmpty);
        await tester.ensureVisible(phoneLimit);
        await tester.enterText(phoneLimit, '20');
        await tap(tester, 'twilio-save');
        expect(saved['phone_daily_limit'], 20);
        expect(saved['enabled'], isFalse);
        expect(saved['sms_enabled'], isTrue);
        expect(writes, ['PUT']);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        client.client.close();
      },
    );
  }

  testWidgets(
    'reload resolves a conflict only after owner discards the draft',
    (tester) async {
      var saved = settings();
      final bodies = <Map<String, dynamic>>[];
      var conflict = true;
      final client = ZosClient(
        storageKey: 'owner-conflict',
        store: MemoryStore(),
        client: MockClient((request) async {
          if (request.method == 'PUT') {
            bodies.add(Map<String, dynamic>.from(jsonDecode(request.body)));
            if (conflict) {
              return reply({
                'detail': 'Settings changed. Reload before saving.',
              }, 409);
            }
            saved = {...saved, ...bodies.last, 'version': 9};
          }
          return reply(saved);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: KssWhatsAppSettings(client: client)),
        ),
      );
      await tester.pumpAndSettle();
      final limit = find.byKey(const ValueKey('twilio-daily-limit'));
      await tester.ensureVisible(limit);
      await tester.enterText(limit, '300');
      await tap(tester, 'twilio-save');
      expect(tester.widget<TextFormField>(limit).controller!.text, '300');
      await tap(tester, 'twilio-reload');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextFormField>(limit).controller!.text, '300');
      saved = {
        ...saved,
        'version': 8,
        'daily_limit': 250,
        'phone_daily_limit': 30,
      };
      await tap(tester, 'twilio-reload');
      await tap(tester, 'twilio-discard-changes');
      expect(tester.widget<TextFormField>(limit).controller!.text, '250');
      expect(
        find.text('Settings changed. Reload before saving.'),
        findsNothing,
      );
      conflict = false;
      await tap(tester, 'twilio-save');
      expect(bodies.last['version'], 8);
      expect(bodies.last['phone_daily_limit'], 30);
      expect(bodies.last.containsKey('auth_token'), isFalse);
      await tester.pumpWidget(const SizedBox());
      client.client.close();
    },
  );

  testWidgets(
    'connection check explains missing WhatsApp setup and sends no message',
    (tester) async {
      var saved = {...settings(), 'enabled': false, 'whatsapp_checked': false};
      final requests = <String>[];
      final client = ZosClient(
        storageKey: 'owner-check',
        store: MemoryStore(),
        client: MockClient((request) async {
          requests.add('${request.method} ${request.url.path}');
          if (request.method == 'POST') {
            expect(request.url.path, '/api/zos/kss/whatsapp/check');
            saved = {...saved, 'version': 4};
          }
          return reply(saved);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: KssWhatsAppSettings(client: client)),
        ),
      );
      await tester.pumpAndSettle();
      await tap(tester, 'twilio-check');
      expect(
        find.text(
          'Twilio is connected. Complete the WhatsApp sender setup to enable WhatsApp.',
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widget<SwitchListTile>(
              find.byKey(const ValueKey('twilio-enable-signup')),
            )
            .onChanged,
        isNull,
      );
      expect(
        tester
            .widget<SwitchListTile>(
              find.byKey(const ValueKey('twilio-enable-sms')),
            )
            .value,
        isTrue,
      );
      expect(requests, [
        'GET /api/zos/kss/whatsapp/manage',
        'POST /api/zos/kss/whatsapp/check',
      ]);
      await tester.pumpWidget(const SizedBox());
      client.client.close();
    },
  );

  testWidgets('retry clears a failed initial load', (tester) async {
    var calls = 0;
    final client = ZosClient(
      storageKey: 'owner-retry',
      store: MemoryStore(),
      client: MockClient(
        (request) async => ++calls == 1
            ? reply({'detail': 'Connection unavailable'}, 503)
            : reply(settings()),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: KssWhatsAppSettings(client: client)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Connection unavailable'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Connection unavailable'), findsNothing);
    expect(find.byKey(const ValueKey('twilio-account-sid')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    client.client.close();
  });
}
