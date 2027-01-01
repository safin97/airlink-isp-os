import 'dart:async';
import 'dart:convert';
import 'package:airlink_isp_os/api.dart';
import 'package:airlink_isp_os/app_language.dart';
import 'package:airlink_isp_os/client_portal.dart';
import 'package:airlink_isp_os/kss_internet.dart';
import 'package:airlink_isp_os/kss_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zos/zos.dart';

KssSession session({bool signedIn = true}) => KssSession(
  client: ZosClient(
    storageKey: 'zos.customer',
    store: MemoryStore()
      ..write('zos.customer', signedIn ? 'KSS-IDENTITY' : null),
    client: MockClient(
      (r) async =>
          http.Response(jsonEncode({'id': 'customer', 'preferences': {}}), 200),
    ),
  ),
);

void main() {
  test(
    'Internet requests carry only KSS proof, never refresh staff auth',
    () async {
      final shared = session();
      final seen = <http.Request>[];
      final api = KssInternetApi(
        shared,
        client: MockClient((r) async {
          seen.add(r);
          return http.Response(
            jsonEncode({'detail': 'ISP token expired'}),
            401,
          );
        }),
      );
      await expectLater(
        api.request('/client/account'),
        throwsA(isA<ApiException>()),
      );
      expect(seen.single.url.path, '/api/zos/kss/internet/account');
      expect(seen.single.headers['Authorization'], 'Bearer KSS-IDENTITY');
      expect(seen.single.headers['X-AirLink-Request'], '1');
      expect(seen.single.headers.containsKey('Cookie'), isFalse);
      expect(shared.client.signedIn, isTrue);
      expect(() => api.request('/auth/login'), throwsA(isA<ApiException>()));
      shared.client.forget();
      expect(
        () => api.request('/client/account'),
        throwsA(isA<ApiException>()),
      );
      api.client.close();
      shared.dispose();
    },
  );

  testWidgets('Guest Internet subscription uses shared KSS sign-in', (
    tester,
  ) async {
    final shared = session(signedIn: false);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: KssInternetPage(session: shared)),
      ),
    );
    expect(find.text('Sign in to continue'), findsOneWidget);
    expect(find.byType(ClientPortal), findsNothing);
    await tester.pumpWidget(const SizedBox());
    shared.dispose();
  });

  testWidgets(
    'Phone linking submits immediately and reports a failed verification',
    (tester) async {
      tester.view.physicalSize = const Size(420, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final shared = session();
      final posted = <Map<String, dynamic>>[];
      final api = KssInternetApi(
        shared,
        client: MockClient((r) async {
          if (r.url.path.endsWith('/login-options')) {
            return http.Response(
              jsonEncode({
                'challenge_id': 'challenge',
                'phone_only': true,
                'shared_phone_password': true,
                'prefill_phone_password': true,
              }),
              200,
            );
          }
          if (r.url.path.endsWith('/login')) {
            posted.add(jsonDecode(r.body));
            return http.Response('{"detail":"Test verification failed"}', 401);
          }
          return http.Response('{"detail":"Verify your account"}', 401);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: ClientPortal(api: api, embedded: true, kssLinked: true),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Use username instead'), findsNothing);
      expect(find.text('Phone number'), findsOneWidget);
      expect(find.text('Password'), findsNothing);
      expect(
        find.byKey(const ValueKey('airlink-public-packages')),
        findsNothing,
      );
      expect(find.text('Internet packages & prices'), findsNothing);
      final fields = find.byType(TextField);
      expect(fields, findsOneWidget);
      await tester.enterText(fields.at(0), '0750 000 0000');
      final submit = find.widgetWithText(
        FilledButton,
        'Connect Internet account',
      );
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Test verification failed'), findsOneWidget);
      expect(posted.single['phone'], '0750 000 0000');
      expect(posted.single.containsKey('username'), isFalse);
      expect(posted.single['password'], '123');
      await tester.pumpWidget(const SizedBox());
      api.client.close();
      shared.dispose();
    },
  );

  testWidgets('Single taps connect and disconnect while KSS stays signed in', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final shared = session();
    var linked = false, loginCount = 0, logoutCount = 0;
    final loginResponse = Completer<http.Response>();
    final logoutResponse = Completer<http.Response>();
    final api = KssInternetApi(
      shared,
      client: MockClient((r) async {
        if (r.url.path.endsWith('/login-options')) {
          return http.Response(
            jsonEncode({
              'challenge_id': 'challenge',
              'phone_only': true,
              'shared_phone_password': true,
              'prefill_phone_password': true,
            }),
            200,
          );
        }
        if (r.url.path.endsWith('/account')) {
          return linked
              ? http.Response(
                  jsonEncode({
                    'username': 'subscriber',
                    'profile': 'AirLink Plus',
                    'expiration': DateTime.now()
                        .add(const Duration(days: 10))
                        .toUtc()
                        .toIso8601String(),
                    'can_recharge': true,
                    'fib_configured': true,
                    'payments': [],
                  }),
                  200,
                )
              : http.Response('{"detail":"Verify your account"}', 401);
        }
        if (r.url.path.endsWith('/login')) {
          expect(r.method, 'POST');
          loginCount++;
          final response = await loginResponse.future;
          linked = true;
          return response;
        }
        if (r.url.path.endsWith('/logout')) {
          expect(r.method, 'POST');
          logoutCount++;
          final response = await logoutResponse.future;
          linked = false;
          return response;
        }
        expect(r.url.path, '/api/zos/kss/internet/cards');
        return http.Response('{"items":[]}', 200);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: KssInternetTabs(
          session: shared,
          api: api,
          offers: (_) => const Text('AirLink offers'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Subscription'));
    await tester.pumpAndSettle();
    expect(find.text('Internet packages & prices'), findsNothing);
    await tester.enterText(find.byType(TextField), '07500000000');
    final connect = find.widgetWithText(
      FilledButton,
      'Connect Internet account',
    );
    await tester.ensureVisible(connect);
    await tester.tap(connect);
    await tester.pump();
    expect(loginCount, 1);
    expect(find.byType(AlertDialog), findsNothing);
    final busyConnect = find.widgetWithText(FilledButton, 'Connecting…');
    expect(tester.widget<FilledButton>(busyConnect).onPressed, isNull);
    await tester.tap(busyConnect);
    expect(loginCount, 1);
    loginResponse.complete(http.Response('{"authenticated":true}', 200));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Packages'),
      ),
      findsOneWidget,
    );
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Packages'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    // The door asks first; one confirmation sends one disconnect.
    final logout = find.byKey(const ValueKey('soft-disconnect'));
    await tester.tap(logout);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(logoutCount, 0);
    await tester.tap(find.byKey(const ValueKey('soft-disconnect-confirm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(logoutCount, 1);
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.widget<InkWell>(logout).onTap, isNull);
    await tester.tap(logout, warnIfMissed: false);
    await tester.pump();
    expect(find.byType(AlertDialog), findsNothing);
    expect(logoutCount, 1);
    logoutResponse.complete(http.Response('{"ok":true}', 200));
    await tester.pumpAndSettle();
    expect(find.text('Phone number'), findsOneWidget);
    expect(find.text('Internet packages & prices'), findsNothing);
    expect(find.byKey(const ValueKey('airlink-public-packages')), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    expect(shared.client.signedIn, isTrue);
    expect(shared.user, isNotNull);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    api.client.close();
    shared.dispose();
  });

  for (final language in AppLanguage.values) {
    testWidgets('Unavailable FIB has no PIN fallback (${language.code})', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final previousLanguage = appLanguage.value;
      appLanguage.value = language;
      addTearDown(() => appLanguage.value = previousLanguage);
      final shared = session();
      final api = KssInternetApi(
        shared,
        client: MockClient((r) async {
          expect(r.method, 'GET');
          if (r.url.path.endsWith('/account')) {
            return http.Response(
              jsonEncode({
                'username': 'subscriber',
                'profile': 'AirLink Plus',
                'profile_id': 98,
                'expiration': DateTime.now()
                    .subtract(const Duration(days: 1))
                    .toUtc()
                    .toIso8601String(),
                'can_recharge': true,
                'fib_configured': false,
                'bank_payments_available': false,
                'payments': [],
              }),
              200,
            );
          }
          expect(r.url.path, '/api/zos/kss/internet/cards');
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'name': 'AirLink Plus',
                  'profile_id': 98,
                  'price_iqd': '25000',
                },
              ],
            }),
            200,
          );
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: language.rtl ? TextDirection.rtl : TextDirection.ltr,
            child: KssInternetPage(session: shared, api: api),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final label = tr('Renew with FIB Bank');
      if (language != AppLanguage.english) {
        expect(label, isNot('Renew with FIB Bank'));
      }
      expect(find.text(label), findsOneWidget);
      expect(find.text(tr('Recharge my account')), findsNothing);
      expect(find.text(tr('Recharge now')), findsNothing);
      expect(find.text(tr('Recharge your service')), findsNothing);
      expect(find.text(tr('Recharge PIN')), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(find.byType(ChoiceChip), findsNothing);
      final openRecharge = find.byKey(const ValueKey('client-open-recharge'));
      expect(find.byKey(const ValueKey('client-fib-current')), findsNothing);
      await tester.ensureVisible(openRecharge);
      await tester.tap(openRecharge);
      await tester.pumpAndSettle();
      final continueButton = find.byKey(const ValueKey('client-fib-current'));
      await tester.ensureVisible(continueButton);
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(continueButton).onPressed, isNull);
      const unavailable =
          'FIB Bank recharge is not available right now. Please contact AirLink.';
      expect(find.text(tr(unavailable)), findsOneWidget);
      await tester.tap(find.text(tr('Packages')));
      await tester.pumpAndSettle();
      expect(find.text(tr(unavailable)), findsOneWidget);
      expect(
        find.text(tr('Use a recharge PIN from Home to renew your service.')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      api.client.close();
      shared.dispose();
    });
  }

  for (final linked in [false, true]) {
    testWidgets('Internet app shows one navigation bar (linked: $linked)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final shared = session();
      final api = KssInternetApi(
        shared,
        client: MockClient((r) async {
          if (r.url.path.endsWith('/account')) {
            return linked
                ? http.Response(
                    jsonEncode({
                      'username': 'subscriber',
                      'profile': 'AirLink Plus',
                      'expiration': DateTime.now()
                          .add(const Duration(days: 10))
                          .toUtc()
                          .toIso8601String(),
                      'payments': [],
                      'can_recharge': true,
                    }),
                    200,
                  )
                : http.Response('{"detail":"Verify your account"}', 401);
          }
          if (r.url.path.endsWith('/login-options')) {
            return http.Response(
              jsonEncode({
                'challenge_id': 'challenge',
                'phone_only': true,
                'shared_phone_password': true,
                'prefill_phone_password': true,
              }),
              200,
            );
          }
          return http.Response(jsonEncode({'items': []}), 200);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: KssInternetTabs(
            session: shared,
            offers: (_) => const Text('AirLink offers'),
            api: api,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('AirLink offers'), findsOneWidget);
      await tester.tap(find.text('Subscription'));
      await tester.pumpAndSettle();
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.text('Account'), findsNothing);
      String label(int i) =>
          (tester
                  .widgetList<NavigationDestination>(
                    find.byType(NavigationDestination),
                  )
                  .elementAt(i))
              .label;
      int selected() => tester
          .widget<NavigationBar>(find.byType(NavigationBar))
          .selectedIndex;
      if (!linked) {
        expect([label(0), label(1)], ['Offers', 'Subscription']);
        expect(find.byType(NavigationDestination), findsNWidgets(2));
        expect(find.text('Phone number'), findsOneWidget);
        expect(selected(), 1);
      } else {
        expect(find.byType(NavigationDestination), findsNWidgets(4));
        expect(
          [label(0), label(1), label(2), label(3)],
          ['Offers', 'Home', 'Packages', 'Support'],
        );
        expect(selected(), 1);
        await tester.tap(
          find.descendant(
            of: find.byType(NavigationBar),
            matching: find.text('Packages'),
          ),
        );
        await tester.pumpAndSettle();
        expect(selected(), 2);
        await tester.tap(find.text('Offers'));
        await tester.pumpAndSettle();
        expect(selected(), 0);
        expect(find.text('AirLink offers'), findsOneWidget);
        await tester.tap(find.text('Support'));
        await tester.pumpAndSettle();
        expect(selected(), 3);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      api.client.close();
      shared.dispose();
    });
  }
}
