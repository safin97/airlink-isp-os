import 'dart:convert';

import 'package:airlink_isp_os/app_language.dart';
import 'package:airlink_isp_os/app_workspace.dart';
import 'package:airlink_isp_os/workspace_words.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zos/zos.dart';
import 'package:zos/src/driver_vehicle.dart';
import 'package:zos/src/error_words.dart';
import 'package:zos/src/strings.dart';
import 'package:zos/src/ui_words.dart';
import 'package:zos/src/vehicle_models_page.dart';
import 'package:zos/src/vehicle_renderer_words.dart';

void main() {
  tearDown(() => setAppLanguage(AppLanguage.english));

  test('All ZOS translations retain their interpolation fields', () {
    final entries = <String, List<String>>{
      for (final entry in zosWords.entries) entry.value.first: entry.value,
      for (final entry in {
        ...workspaceWords,
        ...zosUiWords,
        ...zosErrorWords,
      }.entries)
        entry.key: [entry.key, ...entry.value],
    };
    Set<String> placeholders(String text) =>
        RegExp(r'\{[^}]+\}').allMatches(text).map((m) => m[0]!).toSet();
    for (final entry in entries.entries) {
      expect(entry.value, hasLength(3), reason: entry.key);
      for (final translation in entry.value.skip(1)) {
        expect(translation.trim(), isNotEmpty, reason: entry.key);
        expect(translation, isNot(entry.key), reason: entry.key);
        expect(
          placeholders(translation),
          placeholders(entry.key),
          reason: entry.key,
        );
      }
    }
  });

  test('Server errors and embedded map controls use both languages', () {
    for (final language in [ZosLanguage.badini, ZosLanguage.arabic]) {
      for (final text in zosErrorWords.keys) {
        expect(zosErrorText(language, text, 422), isNot(text), reason: text);
      }
      expect(
        zosErrorText(language, 'String should have at least 8 characters', 422),
        contains('8'),
      );
      expect(
        zosErrorText(language, 'Include the referenced file: body.bin', 422),
        contains('body.bin'),
      );
      expect(
        zosErrorText(language, 'Unrecognized server failure', 503),
        zosUiText(language, 'The request could not be completed. Try again.'),
      );
      final state = {
        'cars': [
          {
            'vehicle': {'color_name': 'White', 'color': '#F5F5F5'},
            'plate': '24 G 17950',
          },
        ],
      };
      final localized = vehicleRendererState(language, state);
      expect(localized['rtl'], isTrue);
      expect(localized['labels']['Reset view'], isNot('Reset view'));
      expect(
        localized['cars'][0]['vehicle']['color_name'],
        zosUiText(language, 'White'),
      );
      expect(localized['cars'][0]['plate'], '24 G 17950');
      expect((state['cars']![0]['vehicle'] as Map)['color_name'], 'White');
    }
  });

  for (final width in [320.0, 1440.0]) {
    testWidgets('Both launcher audiences translate all cards at $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final apps in [workspaceApps, customerWorkspaceApps]) {
        await tester.pumpWidget(
          AppWorkspace(
            apps: apps,
            appBuilders: {'zos': (_) => const SizedBox()},
          ),
        );
        for (final language in [AppLanguage.badini, AppLanguage.arabic]) {
          setAppLanguage(language);
          await tester.pumpAndSettle();
          for (final app in apps) {
            expect(find.text(tr(app.name)), findsOneWidget);
            expect(find.text(app.name), findsNothing);
          }
          expect(find.text(tr('Coming soon')), findsNWidgets(apps.length - 1));
          final element = tester.element(
            find.byKey(const ValueKey('workspace-app-flights')),
          );
          expect(
            MaterialLocalizations.of(element).copyButtonLabel,
            language == AppLanguage.badini ? 'کۆپی بکە' : 'نسخ',
          );
          expect(
            CupertinoLocalizations.of(element).copyButtonLabel,
            language == AppLanguage.badini ? 'کۆپی بکە' : 'نسخ',
          );
          expect(
            Directionality.of(
              tester.element(
                find.byKey(const ValueKey('workspace-app-flights')),
              ),
            ),
            TextDirection.rtl,
          );
          if (width < 600) {
            await tester.scrollUntilVisible(
              find.byKey(const ValueKey('workspace-app-flights')),
              300,
            );
          }
          expect(tester.takeException(), isNull);
        }
        await tester.pumpWidget(const SizedBox());
      }
    });
  }

  for (final language in [ZosLanguage.badini, ZosLanguage.arabic]) {
    for (final driver in [false, true]) {
      testWidgets(
        '${language.code} ${driver ? 'driver' : 'owner'} dialogs retain locale and data',
        (tester) async {
          tester.view.physicalSize = const Size(320, 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final model = {
            ...newVehicle(),
            'id': 'camry',
            'manufacturer': 'Toyota',
            'model': 'Camry',
            'year': 2023,
            'trim': 'LE',
            'version': 1,
          };
          Map<String, dynamic>? saved;
          final api = ZosClient(
            storageKey: 'locale-test',
            store: MemoryStore(),
            client: MockClient((request) async {
              if (request.method == 'PUT') {
                saved = Map<String, dynamic>.from(jsonDecode(request.body));
                return http.Response(
                  jsonEncode(
                    driver
                        ? {'plate': saved!['plate']}
                        : {...model, ...saved!, 'version': 2},
                  ),
                  200,
                );
              }
              return http.Response(
                jsonEncode({
                  'models': [model],
                }),
                200,
              );
            }),
          );
          await tester.pumpWidget(
            MaterialApp(
              home: ZosFrame(
                language: language,
                child: Builder(
                  builder: (context) => Scaffold(
                    body: TextButton(
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (_) => driver
                            ? DriverVehicleDialog(
                                client: api,
                                me: const {'plate': '24 G 17950'},
                              )
                            : VehicleEditor(
                                client: api,
                                model: model,
                                canEdit: true,
                              ),
                      ),
                      child: const Text('Open fixture'),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.text('Open fixture'));
          await tester.pumpAndSettle();
          final dialog = find.byType(
            driver ? DriverVehicleDialog : VehicleEditor,
          );
          expect(ZosLocale.of(tester.element(dialog)), language);
          expect(Directionality.of(tester.element(dialog)), TextDirection.rtl);
          final saveText = zosUiText(
            language,
            driver ? 'Save my vehicle' : 'Save model',
          );
          expect(find.text(saveText), findsOneWidget);
          expect(find.text('2D preview'), findsNothing);
          expect(tester.takeException(), isNull);
          if (driver) {
            final plate = find.widgetWithText(
              TextFormField,
              zosUiText(language, 'Your actual license plate'),
            );
            await tester.ensureVisible(plate);
            await tester.enterText(plate, '24 G 17950');
            await tester.pumpAndSettle();
            expect(
              tester.widget<TextFormField>(plate).controller!.text,
              '24 G 17950',
            );
          } else {
            final trim = find.widgetWithText(
              TextFormField,
              zosUiText(language, 'Trim level'),
            );
            await tester.ensureVisible(trim);
            await tester.enterText(trim, 'SE');
            await tester.pumpAndSettle();
            for (final tab in ['Assets', 'Placement', 'Details']) {
              final button = find.text(zosUiText(language, tab));
              await tester.ensureVisible(button);
              await tester.tap(button);
              await tester.pumpAndSettle();
              expect(tester.takeException(), isNull);
            }
          }
          await tester.tap(find.text(saveText));
          await tester.pumpAndSettle();
          expect(saved, isNotNull);
          if (driver) {
            expect(saved, {
              'model_id': 'camry',
              'color': '#F5F5F5',
              'plate': '24 G 17950',
            });
          } else {
            expect(saved!['trim'], 'SE');
            expect(saved!['fuel_type'], 'Hybrid');
            expect(saved!['region'], 'USA');
          }
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        },
      );
    }
  }
}
