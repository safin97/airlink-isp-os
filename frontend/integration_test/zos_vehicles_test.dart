import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:zos/zos.dart';
import 'package:zos/src/vehicle_models_page.dart';
import 'package:zos/src/vehicle_surface.dart';
import 'package:zos/src/driver_vehicle.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const base = String.fromEnvironment('API_BASE');
  final model = {
    ...newVehicle(),
    'id': 'camry',
    'manufacturer': 'Toyota',
    'model': 'Camry',
    'year': 2023,
    'trim': 'LE',
    'version': 1,
  };
  testWidgets('native WebView renders the 360 viewer and tilted map', (
    tester,
  ) async {
    for (final mode in ['preview', 'map']) {
      final appearance = {
        'model': model,
        'color': '#B32D39',
        'plate': '24 G 17950',
      };
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VehicleSurface(
              key: ValueKey(mode),
              base: base,
              mode: mode,
              state: mode == 'preview'
                  ? {'vehicle': appearance}
                  : {
                      'cars': [
                        {
                          'id': 'test',
                          'lat': 37.1436,
                          'lng': 42.682,
                          'heading': 20,
                          'plate': '24 G 17950',
                          'vehicle': appearance,
                        },
                      ],
                    },
              fallback: const Text('Renderer fallback'),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 2));
      expect(find.byType(WebViewWidget), findsOneWidget);
      final controller = tester
          .widget<WebViewWidget>(find.byType(WebViewWidget))
          .platform
          .params
          .controller;
      Object? result;
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        await tester.pump();
        result = await controller.runJavaScriptReturningResult(
          mode == 'preview'
              ? "document.querySelector('#badge')?.textContent || ''"
              : "document.querySelector('.vehicle b')?.textContent || ''",
        );
        if ('$result'.contains(mode == 'preview' ? 'Generic' : '24 G 17950')) {
          break;
        }
      }
      expect('$result', contains(mode == 'preview' ? 'Generic' : '24 G 17950'));
      expect(tester.takeException(), isNull);
    }
  });
  testWidgets('native driver selector submits the actual plate', (
    tester,
  ) async {
    Map? selection;
    final api = ZosClient(
      base: base,
      storageKey: 'test',
      store: MemoryStore(),
      client: MockClient((r) async {
        if (r.method == 'PUT') {
          selection = jsonDecode(r.body);
          return http.Response(jsonEncode({'plate': selection!['plate']}), 200);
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
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) =>
                    DriverVehicleDialog(client: api, me: const {'plate': ''}),
              ),
              child: const Text('Choose vehicle'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Choose vehicle'));
    await tester.pumpAndSettle();
    final input = find.widgetWithText(
      TextFormField,
      'Your actual license plate',
    );
    await tester.ensureVisible(input);
    await tester.enterText(input, '24 G 17950');
    await tester.pump();
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save my vehicle'));
    await tester.pumpAndSettle();
    expect(selection, {
      'model_id': 'camry',
      'color': '#F5F5F5',
      'plate': '24 G 17950',
    });
  });
}
