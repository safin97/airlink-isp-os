import 'dart:convert';
import 'account_type_fixtures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:airlink_isp_os/api.dart';
import 'package:airlink_isp_os/main.dart';

Finder field(String label) => find.widgetWithText(TextFormField, label);

void main() {
  for (final editing in [false, true]) {
    testWidgets(
      '${editing ? 'edit' : 'add'} manager saves its AirLink connection with the account',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 1200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final writes = <http.Request>[];
        final api = Api(
          client: MockClient((request) async {
            if (request.method != 'GET') {
              writes.add(request);
              return http.Response('{}', editing ? 200 : 201);
            }
            final Object body = switch (request.url.path) {
              '/api/dashboard' => <String, dynamic>{},
              '/api/access-roles' => builtInAccountTypes,
              '/api/users' => [
                if (editing)
                  {
                    'id': 'm',
                    'username': 'staff',
                    'role': 'manager',
                    'active': true,
                    'airlink_connection': {
                      'username': 'old-remote',
                      'configured': true,
                      'has_password': true,
                    },
                  },
              ],
              _ => [],
            };
            return http.Response(jsonEncode(body), 200);
          }),
        )..user = {'id': 'owner', 'role': 'owner', 'username': 'owner'};
        await tester.pumpWidget(
          MaterialApp(
            home: Operations(api: api, logout: () async {}),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ListTile, 'Managers'));
        await tester.pumpAndSettle();
        await tester.tap(
          editing
              ? find.byTooltip('Edit username, password or role')
              : find.text('Add account'),
        );
        await tester.pumpAndSettle();
        expect(find.text('AirLink connection'), findsWidgets);
        expect(
          tester
              .widget<TextField>(
                find.descendant(
                  of: field('AirLink manager password'),
                  matching: find.byType(TextField),
                ),
              )
              .obscureText,
          isTrue,
        );
        if (!editing) {
          await tester.enterText(field('Username'), 'staff');
          await tester.enterText(
            field('Password (at least 14 characters)'),
            'Dashboard-password-123!',
          );
        } else {
          expect(
            tester
                .widget<TextFormField>(field('AirLink manager username'))
                .controller!
                .text,
            'old-remote',
          );
          expect(
            tester
                .widget<TextFormField>(field('AirLink manager password'))
                .controller!
                .text,
            isEmpty,
          );
        }
        await tester.ensureVisible(field('AirLink manager username'));
        await tester.enterText(field('AirLink manager username'), 'new-remote');
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        expect(writes, isEmpty);
        expect(find.text('Enter the AirLink password'), findsOneWidget);
        await tester.ensureVisible(field('AirLink manager password'));
        await tester.enterText(
          field('AirLink manager password'),
          'Remote-only-secret!',
        );
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        expect(writes, hasLength(1));
        expect(writes.single.url.path, editing ? '/api/users/m' : '/api/users');
        expect(jsonDecode(writes.single.body)['airlink_connection'], {
          'username': 'new-remote',
          'password': 'Remote-only-secret!',
        });
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  for (final configured in [false, true]) {
    testWidgets(
      'Untouched AirLink settings are omitted: configured=$configured',
      (tester) async {
        Map<String, dynamic>? saved;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ResourceDialog(
                title: 'Manager',
                fields: [
                  FieldSpec(
                    'role',
                    'Role',
                    initial: 'manager',
                    options: const [
                      Option('manager', 'Manager'),
                      Option('viewer', 'Viewer'),
                    ],
                  ),
                  FieldSpec(
                    'airlink_connection',
                    'AirLink connection',
                    kind: 'airlink_connection',
                  ),
                ],
                initial: {
                  if (configured)
                    'airlink_connection': {
                      'username': 'saved',
                      'configured': true,
                    },
                },
                save: (data) async {
                  saved = data;
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        expect(saved!.containsKey('airlink_connection'), isFalse);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'Changing to a non-manager hides and omits entered connection settings',
    (tester) async {
      Map<String, dynamic>? saved;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ResourceDialog(
              title: 'Manager',
              fields: [
                FieldSpec(
                  'role',
                  'Role',
                  initial: 'manager',
                  options: const [
                    Option('manager', 'Manager'),
                    Option('viewer', 'Viewer'),
                  ],
                ),
                FieldSpec(
                  'airlink_connection',
                  'AirLink connection',
                  kind: 'airlink_connection',
                ),
              ],
              initial: const {},
              save: (data) async {
                saved = data;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(field('AirLink manager username'), 'unfinished');
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Viewer').last);
      await tester.pumpAndSettle();
      expect(field('AirLink manager username'), findsNothing);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(saved, {'role': 'viewer'});
      await tester.pumpWidget(const SizedBox());
    },
  );
}
