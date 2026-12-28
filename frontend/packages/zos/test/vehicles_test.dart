import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zos/zos.dart';
import 'package:zos/src/vehicle_models_page.dart';
import 'package:zos/src/driver_vehicle.dart';

void main() {
  final model = {
    ...newVehicle(),
    'id': 'camry',
    'manufacturer': 'Toyota',
    'model': 'Camry',
    'year': 2023,
    'trim': 'LE',
    'version': 1,
  };
  ZosClient client(Future<http.Response> Function(http.Request) handler) =>
      ZosClient(
        storageKey: 'vehicle.test',
        store: MemoryStore(),
        client: MockClient(handler),
      );
  testWidgets('owner searches and saves the edited catalog version', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1300, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Map? saved;
    final api = client((request) async {
      if (request.method == 'PUT') {
        saved = jsonDecode(request.body);
        return http.Response(
          jsonEncode({...model, ...saved!, 'version': 2}),
          200,
        );
      }
      return http.Response(
        jsonEncode({
          'models': [model],
        }),
        200,
      );
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: VehicleModelsPage(client: api, canEdit: true)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Toyota Camry'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'no match');
    await tester.pump();
    expect(find.text('No vehicle models match your filters.'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '');
    await tester.pump();
    await tester.tap(find.text('Toyota Camry'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Trim level'),
      'SE',
    );
    await tester.tap(find.text('Save model'));
    await tester.pumpAndSettle();
    expect(saved?['trim'], 'SE');
    expect(saved?['version'], 1);
    expect(saved?.containsKey('assets'), false);
    expect(tester.takeException(), isNull);
  });
  testWidgets('driver saves actual plate and owner color on a phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Map? saved;
    final api = client((request) async {
      if (request.method == 'PUT') {
        saved = jsonDecode(request.body);
        return http.Response(
          jsonEncode({'car': 'Toyota Camry', 'plate': saved!['plate']}),
          200,
        );
      }
      return http.Response(
        jsonEncode({
          'models': [model],
        }),
        200,
      );
    });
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
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final input = find.widgetWithText(
      TextFormField,
      'Your actual license plate',
    );
    await tester.ensureVisible(input);
    await tester.enterText(input, '24 G 17950');
    await tester.pump();
    await tester.tap(find.text('Save my vehicle'));
    await tester.pumpAndSettle();
    expect(saved, {
      'model_id': 'camry',
      'color': '#F5F5F5',
      'plate': '24 G 17950',
    });
    expect(tester.takeException(), isNull);
  });
  testWidgets('vehicle editor fits a narrow screen', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = client((_) async => http.Response('{}', 200));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VehicleEditor(client: api, model: model, canEdit: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
