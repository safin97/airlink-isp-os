import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:airlink_isp_os/api.dart';
import 'package:airlink_isp_os/sas4_export.dart';
import 'package:airlink_isp_os/sas4_clients.dart';
import 'package:airlink_isp_os/section_access.dart';

void main() {
  Future<void> mount(WidgetTester tester, Widget widget) async {
    tester.view.physicalSize = const Size(1400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
    await tester.pumpAndSettle();
  }

  http.Response json(Object data, [int status = 200]) => http.Response(
    jsonEncode(data),
    status,
    headers: {'content-type': 'application/json'},
  );

  testWidgets('all-users action appears on Users List but not Online Users', (
    tester,
  ) async {
    final api = Api(
      client: MockClient(
        (request) async => json(
          request.url.path == '/api/integrations/sas4'
              ? {'configured': true}
              : {'clients': [], 'total': 0, 'page': 1, 'last_page': 1},
        ),
      ),
    )..user = {'role': 'owner'};
    await mount(tester, Sas4Clients(api: api, showDashboard: false));
    expect(find.text('Export all users to Excel'), findsOneWidget);
    await tester.tap(find.text('Export all users to Excel'));
    await tester.pumpAndSettle();
    expect(find.byType(Sas4ExportDialog), findsOneWidget);
    expect(find.text('Include passwords for AirLink recovery'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await mount(
      tester,
      Sas4Clients(api: api, showDashboard: false, showOnline: true),
    );
    expect(find.text('Export all users to Excel'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('export is owner-only unless the role explicitly grants it', (
    tester,
  ) async {
    final api = Api(
      client: MockClient(
        (request) async => json(
          request.url.path == '/api/integrations/sas4'
              ? {'configured': true}
              : {'clients': [], 'total': 0, 'page': 1, 'last_page': 1},
        ),
      ),
    );
    final cases = <(Map<String, dynamic>, bool)>[
      ({'role': 'owner'}, true),
      ({'role': 'manager'}, false),
      (
        {
          'role': 'manager',
          'sections': ['isp_card'],
          'editable_sections': ['isp_card'],
        },
        false,
      ),
      (
        {
          'role': 'manager',
          'sections': ['isp_card', 'isp_user_export'],
          'editable_sections': [],
        },
        true,
      ),
      (
        {
          'role': 'manager',
          'sections': ['isp_user_export'],
        },
        false,
      ),
      ({'role': 'viewer'}, false),
    ];
    for (var i = 0; i < cases.length; i++) {
      final (account, allowed) = cases[i];
      api.user = account;
      await mount(
        tester,
        Sas4Clients(key: ValueKey(i), api: api, showDashboard: false),
      );
      expect(
        find.text('Export all users to Excel'),
        allowed ? findsOneWidget : findsNothing,
      );
      for (final request in [
        ('POST', ''),
        ('GET', '/job'),
        ('GET', '/job/file'),
        ('POST', '/job/cancel'),
      ]) {
        expect(
          canFeatureRequest(
            account,
            '/integrations/sas4/client-exports${request.$2}',
            request.$1,
            {},
          ),
          allowed,
        );
      }
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('explicit password export polls and downloads binary workbook', (
    tester,
  ) async {
    var complete = false;
    final bodies = <dynamic>[];
    Uint8List? saved;
    String? filename;
    final api = Api(
      client: MockClient((request) async {
        expect(request.url.query, isEmpty); // No current search/page limit.
        if (request.method == 'POST') {
          bodies.add(jsonDecode(request.body));
          return json({'id': 'job'}, 202);
        }
        if (request.url.path.endsWith('/file')) {
          return http.Response.bytes([80, 75, 3, 4], 200);
        }
        return json({
          'status': complete ? 'ready' : 'working',
          'processed': complete ? 503 : 20,
          'total': 503,
          'include_passwords': true,
          'filename': 'users.xlsx',
        });
      }),
    )..user = {'role': 'owner'};
    await mount(
      tester,
      Sas4ExportDialog(
        api: api,
        saveFile: (bytes, name) async {
          saved = bytes;
          filename = name;
        },
      ),
    );
    expect(
      tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
      isFalse,
    );
    await tester.tap(find.byType(CheckboxListTile));
    await tester.tap(find.text('Export all users'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(bodies, [
      {'include_passwords': true},
    ]);
    expect(find.textContaining('20 of 503'), findsOneWidget);
    complete = true;
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.textContaining('503 users ready'), findsOneWidget);
    await tester.tap(find.text('Download Excel'));
    await tester.pumpAndSettle();
    expect(saved, [80, 75, 3, 4]);
    expect(filename, 'users.xlsx');
    expect(find.textContaining('Download started'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'hidden passwords can retry as a report and do not create a broken recovery file',
    (tester) async {
      var posts = 0;
      final api = Api(
        client: MockClient((request) async {
          expect(request.url.path.endsWith('/file'), isFalse);
          if (request.method == 'POST') {
            posts++;
            expect(jsonDecode(request.body)['include_passwords'], posts == 1);
            return json({'id': 'job$posts'}, 202);
          }
          return json({
            'status': 'failed',
            'error': 'AirLink hid or omitted a user password.',
          });
        }),
      )..user = {'role': 'owner'};
      await mount(
        tester,
        Sas4ExportDialog(api: api, saveFile: (_, _) async {}),
      );
      await tester.tap(find.byType(CheckboxListTile));
      await tester.tap(find.text('Export all users'));
      await tester.pumpAndSettle();
      expect(
        find.text('AirLink hid or omitted a user password.'),
        findsOneWidget,
      );
      expect(find.text('Download Excel'), findsNothing);
      await tester.tap(find.byType(CheckboxListTile));
      await tester.tap(find.text('Export all users'));
      await tester.pumpAndSettle();
      expect(posts, 2);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('cancel stops an active export and polling', (tester) async {
    var cancelled = false;
    final api = Api(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/cancel')) {
          cancelled = true;
          return http.Response('', 204);
        }
        if (request.method == 'POST') return json({'id': 'job'}, 202);
        return json({'status': 'working', 'processed': 0, 'total': 10});
      }),
    )..user = {'role': 'owner'};
    await mount(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) =>
                Sas4ExportDialog(api: api, saveFile: (_, _) async {}),
          ),
          child: const Text('Open'),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Export all users'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Cancel export'));
    await tester.pumpAndSettle();
    expect(cancelled, isTrue);
    expect(find.byType(Sas4ExportDialog), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
