import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zos/zos.dart';
import 'package:airlink_isp_os/api.dart';
import 'package:airlink_isp_os/app_language.dart';
import 'package:airlink_isp_os/app_theme.dart';
import 'package:airlink_isp_os/app_workspace.dart';
import 'package:airlink_isp_os/client_portal.dart';
import 'package:airlink_isp_os/client_arabic.dart';
import 'package:airlink_isp_os/client_dashboard_style.dart';

void main() {
  test('Customer copy is available in Badini and Arabic', () {
    for (final language in [AppLanguage.badini, AppLanguage.arabic]) {
      setAppLanguage(language);
      for (final key in clientArabic.keys) {
        expect(tr(key), isNot(key), reason: '${language.code}: $key');
      }
    }
  });
  tearDown(() {
    setAppLanguage(AppLanguage.english);
    zosAppearance.value = Brightness.light;
  });
  for (final language in AppLanguage.values) {
    testWidgets(
      'AirLink customer packages, balance and KSS theme in ${language.code}',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        setAppLanguage(language);
        setAppTheme(ThemeMode.dark);
        zosAppearance.value = Brightness.light;
        var signedIn = false;
        var rechargeCount = 0;
        final api = Api(
          client: MockClient((r) async {
            expect(r.url.path, startsWith('/api/client/'));
            Object data;
            switch (r.url.path) {
              case '/api/client/account':
                if (!signedIn) {
                  return http.Response('{"detail":"Sign in"}', 401);
                }
                data = {
                  'username': 'subscriber',
                  'profile': 'AirLink Plus',
                  'profile_id': 98,
                  'balance': rechargeCount == 0 ? '12000' : '15000',
                  'currency': 'IQD',
                  'recharge_cost': '25000',
                  'expiration': '2027-12-01',
                  'transaction_id': 'a' * 32,
                  'can_recharge': true,
                  'fib_configured': false,
                  'bank_payments_available': false,
                  'payments': [],
                };
              case '/api/client/login-options':
                data = {'challenge_id': 'test'};
              case '/api/client/login':
                expect(jsonDecode(r.body)['phone'], '07500000000');
                expect(jsonDecode(r.body)['password'], 'test-password');
                signedIn = true;
                data = {'authenticated': true};
              case '/api/client/packages':
              case '/api/client/cards':
                data = {
                  'items': [
                    {
                      'name': 'AirLink Plus',
                      'profile_id': 98,
                      'price_iqd': '25000',
                    },
                  ],
                };
              case '/api/client/recharge':
                expect(jsonDecode(r.body), {
                  'transaction_id': 'a' * 32,
                  'expected_profile_id': 98,
                  'expected_expiration': '2027-12-01',
                  'pin': 'TEST-PIN',
                });
                rechargeCount++;
                data = {'recharged': true};
              default:
                throw StateError('Unexpected ${r.method} ${r.url.path}');
            }
            return http.Response(jsonEncode(data), 200);
          }),
        );
        await tester.pumpWidget(
          AppWorkspace(
            homePath: '/KSS/customer',
            apps: customerWorkspaceApps,
            initialAppId: 'airlink-company',
            appBuilders: {
              'airlink-company': (_) => ClientPortal(api: api, embedded: true),
            },
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('airlink-public-packages')));
        await tester.pumpAndSettle();
        expect(find.text('25,000 IQD'), findsOneWidget);
        expect(signedIn, isFalse);
        await tester.ensureVisible(find.text(tr('Customer login')));
        await tester.tap(find.text(tr('Customer login')));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).at(0), '07500000000');
        await tester.enterText(find.byType(TextField).at(1), 'test-password');
        await tester.ensureVisible(find.text(tr('Sign in')));
        await tester.pumpAndSettle();
        await tester.tap(find.text(tr('Sign in')));
        await tester.pumpAndSettle();
        expect(find.text('12000 IQD'), findsOneWidget);
        expect(
          Theme.of(tester.element(find.byType(ClientGlass).first)).brightness,
          Brightness.light,
        );
        // The AirLink Company account recharges only with FIB Bank.
        expect(find.byType(TextField), findsNothing);
        expect(find.text(tr('Recharge PIN')), findsNothing);
        final openRecharge = find.byKey(const ValueKey('client-open-recharge'));
        await tester.ensureVisible(openRecharge);
        await tester.tap(openRecharge);
        await tester.pumpAndSettle();
        expect(
          find.text(
            tr(
              'FIB Bank recharge is not available right now. Please contact AirLink.',
            ),
          ),
          findsOneWidget,
        );
        zosAppearance.value = Brightness.dark;
        await tester.pumpAndSettle();
        expect(
          Theme.of(tester.element(find.byType(ClientGlass).first)).brightness,
          Brightness.dark,
        );
        expect(appThemeMode.value, ThemeMode.dark);
        expect(rechargeCount, 0);
        await tester.tap(find.byType(NavigationDestination).at(1));
        await tester.pumpAndSettle();
        expect(find.text('25,000 IQD'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
