import 'dart:convert';
import 'package:airlink_isp_os/app_language.dart';
import 'package:airlink_isp_os/app_workspace.dart';
import 'package:airlink_isp_os/language_storage_native.dart' as storage;
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zos/zos.dart';
import 'package:zos/src/driver_vehicle.dart';
import 'package:zos/src/frame.dart';
import 'package:zos/src/strings.dart';
import 'package:zos/src/vehicle_models_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    appLanguage.value = AppLanguage.english;
  });
  tearDown(() => appLanguage.value = AppLanguage.english);

  test(
    'Native apps restore the last choice after rapid language changes',
    () async {
      FlutterSecureStorage.setMockInitialValues({'airlink.language': 'ar'});
      await initializeAppLanguage();
      expect(appLanguage.value, AppLanguage.arabic);
      setAppLanguage(AppLanguage.badini);
      setAppLanguage(AppLanguage.english);
      setAppLanguage(AppLanguage.badini);
      await storage.initializeLanguageStorage();
      expect(
        await const FlutterSecureStorage().read(key: 'airlink.language'),
        'ku',
      );
      await initializeAppLanguage();
      expect(appLanguage.value, AppLanguage.badini);
    },
  );

  test(
    'Stored messages change language without changing inserted names or values',
    () {
      final message = zosText(
        ZosLanguage.arabic,
        'made',
      ).replaceAll('{name}', 'Safin').replaceAll('{phone}', '07501234567');
      final expected = zosText(
        ZosLanguage.badini,
        'made',
      ).replaceAll('{name}', 'Safin').replaceAll('{phone}', '07501234567');
      expect(zosUiText(ZosLanguage.badini, message), expected);
      expect(
        zosUiText(ZosLanguage.english, expected),
        'Account made. Safin signs in with 07501234567.',
      );
      expect(
        zosUiText(ZosLanguage.english, zosText(ZosLanguage.arabic, 'required')),
        'Fill in this field',
      );
      for (final source in ZosLanguage.values) {
        for (final target in ZosLanguage.values) {
          expect(
            zosUiText(
              target,
              zosText(source, 'busSaved').replaceAll('{number}', '24'),
            ),
            zosText(target, 'busSaved').replaceAll('{number}', '24'),
          );
        }
      }
    },
  );

  testWidgets(
    'Choosing a language updates open pages, errors and dialogs without losing drafts',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final semantics = tester.ensureSemantics();
      try {
        final name = TextEditingController();
        final required = TextEditingController();
        addTearDown(name.dispose);
        addTearDown(required.dispose);
        final form = GlobalKey<FormState>();
        var starts = 0, requests = 0;
        final model = {
          ...newVehicle(),
          'id': 'camry',
          'manufacturer': 'Toyota',
          'model': 'Camry',
          'trim': 'LE',
          'year': 2023,
        };
        final api = ZosClient(
          storageKey: 'locale',
          store: MemoryStore(),
          client: MockClient((_) async {
            requests++;
            return http.Response(
              jsonEncode({
                'models': [model],
              }),
              200,
            );
          }),
        );
        await tester.pumpWidget(
          AppWorkspace(
            appBuilders: {
              'zos': (_) {
                starts++;
                return ValueListenableBuilder<AppLanguage>(
                  valueListenable: appLanguage,
                  builder: (context, language, _) => ZosFrame(
                    language: ZosLanguage.fromCode(language.code),
                    child: Builder(
                      builder: (context) => SingleChildScrollView(
                        child: Form(
                          key: form,
                          child: Column(
                            children: [
                              ZosField(
                                fieldKey: 'switch-name',
                                label: context.zos('yourName'),
                                controller: name,
                              ),
                              ZosField(
                                fieldKey: 'switch-required',
                                label: context.zos('password'),
                                controller: required,
                              ),
                              const ZosNotice(
                                'Wrong username or password',
                                error: true,
                              ),
                              TextButton(
                                key: const ValueKey('validate-fixture'),
                                onPressed: () => form.currentState!.validate(),
                                child: Text(context.zos('signIn')),
                              ),
                              TextButton(
                                key: const ValueKey('open-vehicle-fixture'),
                                onPressed: () => showDialog<void>(
                                  context: context,
                                  builder: (_) => DriverVehicleDialog(
                                    client: api,
                                    me: const {'plate': '24 G 17950'},
                                  ),
                                ),
                                child: const ZosText('My vehicle'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            },
          ),
        );
        await tester.pumpAndSettle();
        Future<void> choose(AppLanguage language, {bool inApp = false}) async {
          if (inApp) {
            expect(find.byType(LanguageSelector), findsNothing);
            await tester.tap(find.byKey(const ValueKey('workspace-home')));
            await tester.pumpAndSettle();
          }
          await tester.tap(find.byKey(const ValueKey('language-selector')));
          await tester.pumpAndSettle();
          await tester.tap(
            find.widgetWithText(
              CheckedPopupMenuItem<AppLanguage>,
              language.label,
            ),
          );
          await tester.pumpAndSettle();
          expect(appLanguage.value, language);
          if (inApp) {
            await tester.tap(find.byKey(const ValueKey('workspace-app-zos')));
            await tester.pumpAndSettle();
            expect(find.byType(LanguageSelector), findsNothing);
          }
        }

        await choose(AppLanguage.arabic);
        expect(
          find.bySemanticsLabel('${tr('Transport')}, ${tr('Open app')}'),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('workspace-app-zos')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('zos-field-switch-name')),
          'Safin',
        );
        await tester.tap(find.byKey(const ValueKey('validate-fixture')));
        await tester.pumpAndSettle();
        expect(
          find.text(zosText(ZosLanguage.arabic, 'required')),
          findsOneWidget,
        );
        await choose(AppLanguage.badini, inApp: true);
        expect(
          find.text(zosText(ZosLanguage.badini, 'required')),
          findsOneWidget,
        );
        expect(
          find.text(
            zosUiText(ZosLanguage.badini, 'Wrong username or password'),
          ),
          findsOneWidget,
        );
        expect(name.text, 'Safin');
        expect(starts, 1);
        await tester.tap(find.byKey(const ValueKey('open-vehicle-fixture')));
        await tester.pumpAndSettle();
        expect(
          find.text(zosUiText(ZosLanguage.badini, 'Save my vehicle')),
          findsOneWidget,
        );
        expect(requests, 1);
        for (final language in [
          AppLanguage.arabic,
          AppLanguage.english,
          AppLanguage.badini,
        ]) {
          // A language change from another open page must also reach this dialog.
          setAppLanguage(language);
          await tester.pumpAndSettle();
          expect(
            find.text(
              zosUiText(ZosLanguage.fromCode(language.code), 'Save my vehicle'),
            ),
            findsOneWidget,
          );
          final dialog = tester.element(find.byType(DriverVehicleDialog));
          expect(ZosLocale.of(dialog).code, language.code);
          expect(
            Directionality.of(dialog),
            language.rtl ? TextDirection.rtl : TextDirection.ltr,
          );
          expect(find.text('24 G 17950'), findsWidgets);
          expect(requests, 1);
          expect(tester.takeException(), isNull);
        }
        Navigator.of(tester.element(find.byType(DriverVehicleDialog))).pop();
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('workspace-home')));
        await tester.pumpAndSettle();
        expect(find.text(tr('Pharmacy')), findsOneWidget);
        expect(
          find.bySemanticsLabel('${tr('Transport')}, ${tr('Open app')}'),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('workspace-app-zos')));
        await tester.pumpAndSettle();
        expect(name.text, 'Safin');
        expect(starts, 1);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets('Open order confirmation and saved error follow the language', (
    tester,
  ) async {
    setAppLanguage(AppLanguage.badini);
    var cancellations = 0;
    Future<dynamic> call(
      String path, {
      String method = 'GET',
      Object? body,
    }) async {
      if (method == 'POST') {
        cancellations++;
        throw ZosError('This order is already closed', 409);
      }
      if (path == '/zos/cars') return {'cars': []};
      return {
        'orders': [
          {
            'id': 24,
            'status': 'new',
            'customer_name': 'Safin',
            'customer_phone': '07501234567',
            'pickup': {'name': 'City centre', 'lat': 37.14, 'lng': 42.68},
            'destination': {'name': 'University', 'lat': 37.15, 'lng': 42.69},
            'km': 1.9,
            'price': 3000,
            'currency': 'IQD',
            'created_at': '2026-12-27T09:00:00Z',
          },
        ],
      };
    }

    await tester.pumpWidget(
      AppWorkspace(
        initialAppId: 'zos',
        appBuilders: {
          'zos': (_) => ValueListenableBuilder<AppLanguage>(
            valueListenable: appLanguage,
            builder: (_, language, _) => ZosFrame(
              language: ZosLanguage.fromCode(language.code),
              child: OrdersPage(call: call, interval: const Duration(days: 1)),
            ),
          ),
        },
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('zos-cancel-24')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        zosText(ZosLanguage.badini, 'cancelAsk').replaceAll('{n}', '24'),
      ),
      findsOneWidget,
    );
    setAppLanguage(AppLanguage.arabic);
    await tester.pumpAndSettle();
    expect(
      find.text(
        zosText(ZosLanguage.arabic, 'cancelAsk').replaceAll('{n}', '24'),
      ),
      findsOneWidget,
    );
    expect(find.text('City centre → University'), findsOneWidget);
    expect(cancellations, 0);
    await tester.tap(find.byKey(const ValueKey('zos-cancel-yes')));
    await tester.pumpAndSettle();
    expect(cancellations, 1);
    expect(find.byType(SnackBar), findsOneWidget);
    setAppLanguage(AppLanguage.english);
    await tester.pumpAndSettle();
    expect(
      find.text('Could not cancel the order: This order is already closed'),
      findsOneWidget,
    );
    expect(cancellations, 1);
    await tester.pumpWidget(const SizedBox());
  });
}
