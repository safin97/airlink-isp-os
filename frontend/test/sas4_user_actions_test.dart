import 'dart:async';
import 'dart:convert';
import 'package:airlink_isp_os/api.dart';
import 'package:airlink_isp_os/sas4_clients.dart';
import 'package:airlink_isp_os/sas4_design.dart';
import 'package:airlink_isp_os/sas4_user_actions.dart';
import 'package:airlink_isp_os/sas4_recharge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> form(String action) => {
  'request_id': 'a' * 32,
  'targets': [
    {'id': 7, 'username': 'subscriber'},
  ],
  'summary': {'Currency': 'IQD'},
  'confirmation': 'subscriber',
  'fields': switch (action) {
    'deposit' => [
      {'key': 'amount', 'label': 'Amount', 'kind': 'money', 'required': true},
      {'key': 'comment', 'label': 'Comment', 'kind': 'text', 'max_length': 500},
    ],
    'delete' => [
      {
        'key': 'confirmation',
        'label': 'Type subscriber to confirm deletion',
        'kind': 'text',
        'required': true,
      },
    ],
    'profile' => [
      {
        'key': 'profile_id',
        'label': 'New service profile',
        'kind': 'select',
        'required': true,
        'options': [
          {'value': 4, 'label': 'Fast'},
        ],
      },
      {
        'key': 'change_type',
        'label': 'When to change',
        'kind': 'select',
        'value': 'schedule',
        'required': true,
        'options': [
          {'value': 'immediate', 'label': 'Immediately'},
          {'value': 'schedule', 'label': 'At expiration'},
        ],
      },
    ],
    _ => [],
  },
};

class Harness {
  final writes = <http.Request>[];
  final gets = <Uri>[];
  Map<String, bool> actions = {
    for (final key in userActionLabels.keys) key: true,
  };
  Map<String, dynamic>? receipt;
  int status = 200;
  Completer<http.Response>? pending;
  Completer<http.Response>? pendingList;
  late final api = Api(
    client: MockClient((request) async {
      if (request.method != 'GET') {
        writes.add(request);
        return pending?.future ??
            http.Response(
              jsonEncode(
                receipt ??
                    (status == 200
                        ? {'ok': true}
                        : {'detail': 'Not confirmed'}),
              ),
              status,
            );
      }
      gets.add(request.url);
      if (request.url.path == '/api/integrations/sas4') {
        return http.Response('{"configured":true}', 200);
      }
      if (request.url.path == '/api/integrations/sas4/user-actions') {
        return http.Response(
          jsonEncode({
            'actions': actions,
            'bulk_actions': ['enable', 'delete', 'activate'],
          }),
          200,
        );
      }
      if (request.url.path == '/api/integrations/sas4/clients') {
        if (pendingList != null) return pendingList!.future;
        return http.Response(
          jsonEncode({
            'clients': [
              {
                'id': 7,
                'username': 'subscriber',
                'profile': 'Basic',
                'enabled': true,
                'status': 'Active',
              },
              {
                'id': 8,
                'username': 'second',
                'profile': 'Basic',
                'enabled': true,
                'status': 'Active',
              },
            ],
            'total': 2,
            'page': 1,
            'last_page': 1,
          }),
          200,
        );
      }
      return http.Response(
        jsonEncode(form(request.url.path.split('/').last)),
        200,
      );
    }),
  )..user = {'role': 'owner', 'username': 'owner'};

  Widget list() => MaterialApp(
    home: Sas4Theme(
      child: Scaffold(
        body: SingleChildScrollView(
          child: Sas4Clients(api: api, showDashboard: false),
        ),
      ),
    ),
  );
  Widget dialog(String action, {List<int> ids = const [7]}) => MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (_) =>
                Sas4UserActionDialog(api: api, action: action, userIds: ids),
          ),
          child: const Text('Open'),
        ),
      ),
    ),
  );
}

Future<void> openDialog(
  WidgetTester tester,
  Harness h,
  String action, {
  List<int> ids = const [7],
}) async {
  await tester.pumpWidget(h.dialog(action, ids: ids));
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Extend action opens extension controls instead of credit recharge',
    (tester) async {
      final api = Api(
        client: MockClient((request) async {
          if (request.url.path.endsWith('/recharge')) {
            return http.Response(
              jsonEncode({
                'username': 'subscriber',
                'profile': 'Basic',
                'profile_id': 3,
                'methods': {'credit': true, 'extend': true},
                'manager_cost': '10',
                'currency': 'IQD',
                'transaction_id': 'a' * 32,
                'extensions': [
                  {'id': 5, 'name': 'One day'},
                ],
                'extension': {'id': 5, 'cost': '2'},
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/packages')) {
            return http.Response('{"items":[],"can_change":false}', 200);
          }
          return http.Response('[]', 200);
        }),
      )..user = {'role': 'owner'};
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Sas4Recharge(api: api, userId: 7, initialMethod: 'extend'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Select extension'), findsWidgets);
      expect(find.text('Extension cost: 2 IQD'), findsOneWidget);
      expect(find.text('Recharge cost: 10 IQD'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final width in [390.0, 1440.0]) {
    testWidgets('List exposes allowed actions and selection at width $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final h = Harness();
      h.actions['deposit'] = false;
      await tester.pumpWidget(h.list());
      await tester.pumpAndSettle();
      expect(find.text('Add user'), findsOneWidget);
      await tester.tap(find.byTooltip('Subscriber actions').first);
      await tester.pumpAndSettle();
      expect(find.text('Change password'), findsOneWidget);
      expect(find.text('Deposit'), findsNothing);
      expect(find.text('Edit in new tab'), findsOneWidget);
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Checkbox).last);
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);
      await tester.ensureVisible(find.byTooltip('Actions for selected users'));
      await tester.tap(find.byTooltip('Actions for selected users'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enable user'));
      await tester.pumpAndSettle();
      expect(h.gets.last.queryParameters['ids'], '8');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(h.writes, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
  testWidgets(
    'Closing a form allows the next action during a background refresh',
    (tester) async {
      final h = Harness();
      await tester.pumpWidget(h.list());
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Subscriber actions').first);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Enable user'));
      await tester.tap(find.text('Enable user'));
      await tester.pumpAndSettle();
      h.pendingList = Completer<http.Response>();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Subscriber actions').first);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Change password'));
      await tester.tap(find.text('Change password'));
      await tester.pumpAndSettle();
      expect(find.text('Confirm Change password'), findsOneWidget);
      expect(h.writes, isEmpty);
      h.pendingList!.complete(
        http.Response('{"clients":[],"total":0,"page":1,"last_page":1}', 200),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('Financial validation and double-submit protection', (
    tester,
  ) async {
    final h = Harness();
    h.pending = Completer<http.Response>();
    await openDialog(tester, h, 'deposit');
    await tester.enterText(
      find.byKey(const ValueKey('user-action-field-amount')),
      '-5',
    );
    await tester.tap(find.text('Confirm Deposit'));
    await tester.pumpAndSettle();
    expect(h.writes, isEmpty);
    await tester.enterText(
      find.byKey(const ValueKey('user-action-field-amount')),
      '5.50',
    );
    await tester.tap(find.text('Confirm Deposit'));
    await tester.pump();
    await tester.tap(find.text('Confirm Deposit'));
    await tester.pump();
    expect(h.writes.length, 1);
    expect(jsonDecode(h.writes.single.body)['values']['amount'], '5.50');
    expect(jsonDecode(h.writes.single.body)['user_ids'], [7]);
    h.pending!.complete(http.Response('{"ok":true}', 200));
    await tester.pumpAndSettle();
    expect(find.byType(Sas4UserActionDialog), findsNothing);
  });
  testWidgets('Delete requires exact confirmation and DELETE method', (
    tester,
  ) async {
    final h = Harness();
    await openDialog(tester, h, 'delete');
    await tester.enterText(find.byType(TextFormField), 'another');
    await tester.tap(find.text('Confirm Delete user'));
    await tester.pumpAndSettle();
    expect(h.writes, isEmpty);
    await tester.enterText(find.byType(TextFormField), 'subscriber');
    await tester.tap(find.text('Confirm Delete user'));
    await tester.pumpAndSettle();
    expect(h.writes.single.method, 'DELETE');
  });
  testWidgets('Profile form sends typed integer and scheduled enum', (
    tester,
  ) async {
    final h = Harness();
    await openDialog(tester, h, 'profile');
    await tester.tap(
      find.byKey(const ValueKey('user-action-field-profile_id')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fast').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm Change profile'));
    await tester.pumpAndSettle();
    expect(jsonDecode(h.writes.single.body)['values'], {
      'profile_id': 4,
      'change_type': 'schedule',
    });
  });
  testWidgets('Uncertain request cannot be resubmitted', (tester) async {
    final h = Harness();
    h.status = 502;
    await openDialog(tester, h, 'enable');
    await tester.tap(find.text('Confirm Enable user'));
    await tester.pumpAndSettle();
    expect(h.writes.length, 1);
    expect(find.text('Confirm Enable user'), findsNothing);
    expect(find.textContaining('refresh the users'), findsOneWidget);
  });
  testWidgets('Bulk receipt distinguishes completed and unconfirmed users', (
    tester,
  ) async {
    final h = Harness();
    h.receipt = {
      'ok': false,
      'results': [
        {'username': 'subscriber', 'status': 'completed'},
        {'username': 'second', 'status': 'unconfirmed'},
      ],
    };
    await openDialog(tester, h, 'activate', ids: [7, 8]);
    await tester.tap(find.text('Confirm Activate'));
    await tester.pumpAndSettle();
    expect(find.text('Completed'), findsOneWidget);
    expect(find.text('Not confirmed — check history'), findsOneWidget);
    expect(find.text('Confirm Activate'), findsNothing);
    expect(jsonDecode(h.writes.single.body)['user_ids'], [7, 8]);
  });
}
