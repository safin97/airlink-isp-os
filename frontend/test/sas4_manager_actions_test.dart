import 'dart:async';
import 'dart:convert';

import 'package:airlink_isp_os/api.dart';
import 'package:airlink_isp_os/sas4_design.dart';
import 'package:airlink_isp_os/sas4_managers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> actionForm(String action) => {
  'request_id': 'a' * 32,
  'username': 'branch',
  'summary': {'balance': '100'},
  'fields': switch (action) {
    'deposit' => [
      {'key': 'amount', 'label': 'Amount', 'kind': 'money', 'required': true},
      {'key': 'comment', 'label': 'Comment', 'kind': 'text', 'max_length': 500},
      {
        'key': 'is_loan',
        'label': 'Deposit as loan',
        'kind': 'bool',
        'value': false,
      },
    ],
    'delete' => [
      {
        'key': 'confirm_username',
        'label': 'Type the manager username to confirm',
        'kind': 'text',
        'required': true,
      },
    ],
    'edit' => [
      {
        'key': 'firstname',
        'label': 'First name',
        'kind': 'text',
        'value': 'Original',
        'required': true,
      },
      {
        'key': 'lastname',
        'label': 'Last name',
        'kind': 'text',
        'value': 'Keep',
        'required': true,
      },
    ],
    'create' => [
      {
        'key': 'username',
        'label': 'Username',
        'kind': 'text',
        'required': true,
      },
      {
        'key': 'password',
        'label': 'Password',
        'kind': 'password',
        'required': true,
      },
      {
        'key': 'confirm_password',
        'label': 'Confirm password',
        'kind': 'password',
        'required': true,
      },
    ],
    _ => [],
  },
};

class Harness {
  final writes = <http.Request>[];
  int lists = 0;
  int writeStatus = 200;
  Completer<http.Response>? pending;
  late Api api = Api(
    client: MockClient((request) async {
      if (request.method != 'GET') {
        writes.add(request);
        return pending?.future ??
            http.Response(
              writeStatus == 200
                  ? '{"ok":true}'
                  : '{"detail":"The change was not confirmed."}',
              writeStatus,
            );
      }
      if (request.url.path == '/api/integrations/sas4/managers') {
        lists++;
        return http.Response(
          jsonEncode({
            'managers': [
              {
                'id': 7,
                'username': 'branch',
                'enabled': true,
                'balance': '100',
              },
            ],
            'total': 1,
            'page': 1,
            'last_page': 1,
            'actions': {
              'create': true,
              'edit': true,
              'delete': true,
              'enable': true,
              'disable': true,
              'deposit': true,
            },
          }),
          200,
        );
      }
      final action = request.url.path.endsWith('/new')
          ? 'create'
          : request.url.path.split('/').last;
      return http.Response(jsonEncode(actionForm(action)), 200);
    }),
  )..user = {'role': 'owner', 'username': 'owner'};

  Widget app() => MaterialApp(
    home: Sas4Theme(
      child: Scaffold(
        body: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Sas4Managers(api: api),
          ),
        ),
      ),
    ),
  );
}

Future<void> openAction(WidgetTester tester, String label) async {
  final menu = find.byKey(const ValueKey('manager-actions-7'));
  await tester.ensureVisible(menu);
  await tester.tap(menu);
  await tester.pumpAndSettle();
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

void main() {
  for (final width in [390.0, 1440.0]) {
    testWidgets('confirmed deposit submits once and refreshes at $width', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(Size(width, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final h = Harness();
      await tester.pumpWidget(h.app());
      await tester.pumpAndSettle();
      await openAction(tester, 'Deposit');
      expect(h.writes, isEmpty);
      await tester.tap(find.text('Confirm Deposit'));
      await tester.pumpAndSettle();
      expect(h.writes, isEmpty);
      await tester.enterText(
        find.byKey(const ValueKey('manager-field-amount')),
        '12.50',
      );
      h.pending = Completer<http.Response>();
      await tester.tap(find.text('Confirm Deposit'));
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Confirm Deposit'),
            )
            .onPressed,
        isNull,
      );
      expect(h.writes, hasLength(1));
      expect(jsonDecode(h.writes.single.body), {
        'request_id': 'a' * 32,
        'confirmed': true,
        'values': {'amount': '12.50', 'comment': '', 'is_loan': false},
      });
      h.pending!.complete(http.Response('{"ok":true}', 200));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(h.lists, 2);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('uncertain action cannot be resubmitted', (tester) async {
    final h = Harness()..writeStatus = 502;
    await tester.pumpWidget(h.app());
    await tester.pumpAndSettle();
    await openAction(tester, 'Deposit');
    await tester.enterText(
      find.byKey(const ValueKey('manager-field-amount')),
      '5',
    );
    await tester.tap(find.text('Confirm Deposit'));
    await tester.pumpAndSettle();
    expect(h.writes, hasLength(1));
    expect(find.text('Confirm Deposit'), findsNothing);
    expect(find.textContaining('Close this form and refresh'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
  });

  testWidgets('delete requires matching username and uses DELETE', (
    tester,
  ) async {
    final h = Harness();
    await tester.pumpWidget(h.app());
    await tester.pumpAndSettle();
    await openAction(tester, 'Delete manager');
    await tester.enterText(
      find.byKey(const ValueKey('manager-field-confirm_username')),
      'wrong',
    );
    await tester.tap(find.text('Confirm Delete manager'));
    await tester.pumpAndSettle();
    expect(h.writes, isEmpty);
    await tester.enterText(
      find.byKey(const ValueKey('manager-field-confirm_username')),
      'branch',
    );
    await tester.tap(find.text('Confirm Delete manager'));
    await tester.pumpAndSettle();
    expect(h.writes.single.method, 'DELETE');
    expect(h.writes.single.url.path, '/api/integrations/sas4/managers/7');
  });

  testWidgets('editor submits only changes and cancel never writes', (
    tester,
  ) async {
    final h = Harness();
    await tester.pumpWidget(h.app());
    await tester.pumpAndSettle();
    await openAction(tester, 'Edit manager');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(h.writes, isEmpty);
    await openAction(tester, 'Edit manager');
    await tester.enterText(
      find.byKey(const ValueKey('manager-field-firstname')),
      'Updated',
    );
    await tester.tap(find.text('Confirm Edit manager'));
    await tester.pumpAndSettle();
    expect(jsonDecode(h.writes.single.body)['values'], {
      'firstname': 'Updated',
    });
  });

  testWidgets('create masks passwords and requires matching confirmation', (
    tester,
  ) async {
    final h = Harness();
    await tester.pumpWidget(h.app());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Add manager'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('manager-field-username')),
      'new.manager',
    );
    final password = find.byKey(const ValueKey('manager-field-password'));
    expect(tester.widget<TextFormField>(password).controller, isNotNull);
    expect(
      tester
          .widget<TextField>(
            find.descendant(of: password, matching: find.byType(TextField)),
          )
          .obscureText,
      isTrue,
    );
    await tester.enterText(password, 'ExamplePass!');
    await tester.enterText(
      find.byKey(const ValueKey('manager-field-confirm_password')),
      'different',
    );
    await tester.tap(find.text('Confirm Add manager'));
    await tester.pumpAndSettle();
    expect(find.text('Passwords do not match.'), findsOneWidget);
    expect(h.writes, isEmpty);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets('local read-only permissions hide writes despite remote grants', (
    tester,
  ) async {
    final h = Harness();
    h.api.user = {
      'role': 'manager',
      'sections': ['isp_card'],
      'editable_sections': [],
      'deletable_sections': [],
    };
    await tester.pumpWidget(h.app());
    await tester.pumpAndSettle();
    expect(find.byTooltip('Add manager'), findsNothing);
    expect(find.byKey(const ValueKey('manager-actions-7')), findsNothing);
  });
}
