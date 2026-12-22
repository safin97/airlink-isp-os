import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:airlink_isp_os/api.dart';
import 'package:airlink_isp_os/main.dart';
import 'package:airlink_isp_os/sas4_dashboard_tiles.dart';
import 'package:airlink_isp_os/sas4_design.dart';
import 'package:airlink_isp_os/sas4_clients.dart';
import 'package:airlink_isp_os/sas4_user_details.dart';
import 'package:airlink_isp_os/sas4_reports.dart';
import 'package:airlink_isp_os/card_system.dart';

Api fixture() => Api(
  client: MockClient((request) async {
    expect(request.method, 'GET');
    final path = request.url.path;
    Object result;
    if (path == '/api/auth/me') {
      result = {
        'role': 'manager',
        'username': 'Branch manager',
        'sections': ['isp_card', 'card_system'],
      };
    } else if (path.endsWith('/users/1')) {
      result = {
        'id': 1,
        'username': 'alihassan01',
        'can_recharge': true,
        'status': 'active • online',
        'fields': [
          for (final item in [
            ['username', 'Username', 'alihassan01'],
            ['firstname', 'First name', 'Ali'],
            ['lastname', 'Last name', 'Hassan'],
            ['phone', 'Phone number', '+964 7XX XXX XXXX'],
            ['email', 'Email', 'subscriber@example.com'],
            ['address', 'Address', 'Duhok'],
            ['expiration', 'Card expiry date', '2026-12-15 12:00:00'],
          ])
            {
              'key': item[0],
              'label': item[1],
              'value': item[2],
              'kind': 'text',
              'editable': true,
            },
          {
            'key': 'new_password',
            'label': 'New password',
            'value': null,
            'kind': 'password',
            'editable': true,
          },
          {
            'key': 'profile_id',
            'label': 'Service profile',
            'value': 3,
            'kind': 'select',
            'editable': false,
            'options': [
              {'value': 3, 'label': 'Home 30 Mbps'},
            ],
          },
          {
            'key': 'enabled',
            'label': 'Enabled',
            'value': true,
            'kind': 'switch',
            'editable': true,
          },
        ],
      };
    } else if (path == '/api/integrations/sas4') {
      result = {'configured': true};
    } else if (path.endsWith('/dashboard')) {
      result = {
        'total_users': 1248,
        'active_users': 1096,
        'online_users': 842,
        'expired_users': 152,
        'about_to_expire': 32,
        'balance': '2450000 IQD',
        'reward_points': 240,
        'collection_status': 'available',
      };
    } else if (path.endsWith('/clients') || path.endsWith('/online')) {
      result = {
        'page': 1,
        'last_page': 3,
        'total': 48,
        'collection_status': 'available',
        'clients': [
          for (var i = 0; i < 6; i++)
            {
              'id': i + 1,
              'username': 'subscriber-${i + 1}',
              'name': 'Demo subscriber ${i + 1}',
              'status': i == 2
                  ? 'expired • online'
                  : i == 3
                  ? 'expired'
                  : i == 4
                  ? 'disabled'
                  : i.isEven
                  ? 'active • online'
                  : 'active',
              'online': i.isEven,
              'profile': 'Home 30 Mbps',
              'manager': 'Branch manager',
              'expiration': '2027-03-01 12:00:00',
              'ip_address': '192.0.2.${i + 1}',
              'vendor_label': 'MikroTik',
              'telemetry_status': 'unavailable',
            },
        ],
      };
    } else if (path.endsWith('/reports')) {
      result = [
        {'id': 'activation-statistics', 'name': 'Activation statistics'},
        {'id': 'system-cards', 'name': 'System Cards'},
      ];
    } else if (path.endsWith('/managers')) {
      result = [
        {'id': 7, 'username': 'Branch manager'},
      ];
    } else if (path.contains('/reports/')) {
      result = {
        'page': 1,
        'last_page': 1,
        'total': 3,
        'columns': [
          {'key': 'period', 'label': 'Date'},
          {'key': 'profile', 'label': 'Service profile'},
          {'key': 'activations', 'label': 'Activations'},
          {'key': 'value', 'label': 'Value'},
        ],
        'rows': [
          for (var i = 1; i <= 3; i++)
            {
              'period': '2026-12-0$i',
              'profile': 'Home 30 Mbps',
              'activations': 12 + i,
              'value': '${(12 + i) * 15000} IQD',
            },
        ],
      };
    } else if (path.endsWith('/radius')) {
      result = {
        'page': 1,
        'last_page': 1,
        'total': 2,
        'actions': {'cards': true, 'suspend': true},
        'columns': [
          {'key': 'series', 'label': 'Series'},
          {'key': 'type', 'label': 'Type'},
          {'key': 'value', 'label': 'Value'},
          {'key': 'quantity', 'label': 'Quantity'},
          {'key': 'used', 'label': 'Used'},
          {'key': 'owner', 'label': 'Owner'},
        ],
        'rows': [
          for (var i = 1; i <= 2; i++)
            {
              'series': 'HOME-DEC-0$i',
              'type': 0,
              'value': 15000 * i,
              'quantity': 100,
              'used': 15 * i,
              'owner': 'Branch manager',
            },
        ],
      };
    } else if (path.endsWith('/profiles')) {
      result = [
        {'id': 3, 'name': 'Home 30 Mbps'},
      ];
    } else if (path == '/api/card-system') {
      result = {
        'items': [
          {
            'id': 'card-1',
            'label': 'Home recharge',
            'state': 'available',
            'profile_id': 3,
            'price_iqd': '15000',
          },
        ],
        'total': 1,
      };
    } else {
      throw StateError('Unexpected request: $path');
    }
    return http.Response(
      jsonEncode(result),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }),
)..user = {'role': 'owner', 'username': 'AirLink admin'};

void main() {
  setUpAll(() async {
    const font = String.fromEnvironment('SAS4_FONT');
    if (const bool.fromEnvironment('SAS4_CAPTURE') && font.isNotEmpty) {
      final bytes = await File(font).readAsBytes();
      await (FontLoader(
        'sans-serif',
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
      for (final family in ['Roboto', 'monospace']) {
        await (FontLoader(
          family,
        )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
      }
      await (FontLoader(
        'MaterialIcons',
      )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    }
  });
  for (final width in [360.0, 1440.0]) {
    for (final direction in TextDirection.values) {
      testWidgets('AirLink shell navigation $width $direction', (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 1100));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final api = fixture()
          ..user = {
            'role': 'manager',
            'username': 'Branch manager',
            'sections': ['isp_card', 'card_system'],
          };
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) =>
                Directionality(textDirection: direction, child: child!),
            home: RepaintBoundary(
              key: const ValueKey('shell-capture'),
              child: Operations(api: api, logout: () async {}),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(Sas4Tabs), findsNothing);
        expect(find.byType(Sas4DashboardTile), findsNWidgets(7));
        expect(tester.takeException(), isNull);
        if (const bool.fromEnvironment('SAS4_CAPTURE') &&
            direction == TextDirection.ltr) {
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(const ValueKey('shell-capture')),
          );
          await tester.runAsync(() async {
            final image = await boundary.toImage(pixelRatio: 1);
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            final dir = Directory('../test-results/isp-card-redesign')
              ..createSync(recursive: true);
            File(
              '${dir.path}/shell-${width.toInt()}.png',
            ).writeAsBytesSync(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }
        Future<void> openIspSection(String label) async {
          if (width < 1050) {
            await tester.tap(find.byIcon(Icons.menu));
            await tester.pumpAndSettle();
          }
          final item = find.widgetWithText(ListTile, label);
          await tester.ensureVisible(item);
          await tester.tap(item);
          await tester.pumpAndSettle();
        }

        for (final destination in [
          ('Users', 'Users list'),
          ('Online users', 'Online users'),
          ('Reports', 'Reports'),
        ]) {
          await openIspSection(destination.$1);
          expect(
            find.descendant(
              of: find.byType(Sas4Page),
              matching: find.text(destination.$2),
            ),
            findsOneWidget,
          );
          expect(find.byType(Sas4Tabs), findsNothing);
          await openIspSection('Dashboard');
          expect(find.byType(Sas4DashboardTile), findsNWidgets(7));
        }
        if (width < 1050) {
          await tester.tap(find.byIcon(Icons.menu));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.widgetWithText(ListTile, 'Users'));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(Sas4Page),
            matching: find.text('Users list'),
          ),
          findsOneWidget,
        );
        await openIspSection('Online users');
        expect(
          find.descendant(
            of: find.byType(Sas4Page),
            matching: find.text('Online users'),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        if (width < 1050) {
          await tester.tap(find.byIcon(Icons.menu));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.widgetWithText(ListTile, 'Card System'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Saved FIB PINs'));
        await tester.pumpAndSettle();
        expect(find.byType(SavedCardInventory), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        api.client.close();
      });
    }
  }
  for (final width in [360.0, 1440.0]) {
    for (final screen in [
      'dashboard',
      'users',
      'online',
      'cards',
      'reports',
      'saved',
      'details',
    ]) {
      testWidgets('AirLink $screen fits at $width without changing data', (
        tester,
      ) async {
        await tester.binding.setSurfaceSize(Size(width, 1100));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final api = fixture();
        final child = switch (screen) {
          'dashboard' => Sas4Clients(api: api),
          'users' => Sas4Clients(api: api, showDashboard: false),
          'online' => Sas4Clients(
            api: api,
            showDashboard: false,
            showOnline: true,
          ),
          'cards' => CardSystem(api: api),
          'reports' => Sas4Reports(api: api),
          'details' => Sas4UserDetails(api: api, userId: 1),
          _ => SavedCardInventory(api: api),
        };
        await tester.pumpWidget(
          MaterialApp(
            home: Sas4Theme(
              child: RepaintBoundary(
                key: const ValueKey('capture'),
                child: Scaffold(
                  body: screen == 'details'
                      ? child
                      : SingleChildScrollView(
                          padding: const EdgeInsets.all(16),
                          child: child,
                        ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        if (screen == 'dashboard') {
          expect(find.byType(Sas4Panel), findsNothing);
          expect(find.byType(Sas4DashboardTile), findsNWidgets(7));
          expect(find.text('Account overview'), findsNothing);
          expect(find.text('From AirLink'), findsNothing);
          expect(find.text('Your AirLink account'), findsNothing);
        } else {
          expect(find.byType(Sas4Panel), findsWidgets);
        }
        if (screen == 'users' || screen == 'online') {
          expect(find.text('Status'), findsNothing);
          expect(find.text('Sessions'), findsNothing);
          final avatars = tester
              .widgetList<CircleAvatar>(find.byType(CircleAvatar))
              .toList();
          expect(avatars.take(4).map((avatar) => avatar.backgroundColor), [
            const Color(0xff168ac0),
            const Color(0xff27934a),
            const Color(0xffd97706),
            const Color(0xffd33d43),
          ]);
          expect(avatars.every((avatar) => avatar.child == null), isTrue);
          expect(find.byTooltip('active • online'), findsWidgets);
          expect(find.byTooltip('expired • offline'), findsOneWidget);
        }
        if (width == 360 && (screen == 'users' || screen == 'online')) {
          expect(find.byKey(const ValueKey('subscriber-list')), findsOneWidget);
          expect(find.byType(DataTable), findsNothing);
        } else if (width == 360 && screen == 'reports') {
          expect(
            find.byKey(const ValueKey('report-record-cards')),
            findsOneWidget,
          );
          expect(find.byType(DataTable), findsNothing);
        } else if (screen == 'users' ||
            screen == 'online' ||
            screen == 'cards' ||
            screen == 'reports') {
          expect(find.byType(DataTable), findsOneWidget);
          final horizontal = find.byWidgetPredicate(
            (widget) =>
                widget is SingleChildScrollView &&
                widget.scrollDirection == Axis.horizontal,
          );
          expect(horizontal, findsOneWidget);
          if (width == 360) {
            await tester.ensureVisible(horizontal);
            await tester.pumpAndSettle();
            await tester.drag(horizontal, const Offset(-200, 0));
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            await tester.drag(horizontal, const Offset(1000, 0));
            await tester.pumpAndSettle();
          }
        }
        if (const bool.fromEnvironment('SAS4_CAPTURE')) {
          if (screen != 'details') {
            final vertical = find
                .byWidgetPredicate(
                  (w) =>
                      w is SingleChildScrollView &&
                      w.scrollDirection == Axis.vertical,
                )
                .first;
            await tester.drag(vertical, const Offset(0, 2500));
            await tester.pumpAndSettle();
          }
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(const ValueKey('capture')),
          );
          await tester.runAsync(() async {
            final image = await boundary.toImage(pixelRatio: 1);
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            final directory = Directory('../test-results/isp-card-redesign')
              ..createSync(recursive: true);
            File(
              '${directory.path}/$screen-${width.toInt()}.png',
            ).writeAsBytesSync(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }
        await tester.pumpWidget(const SizedBox());
        api.client.close();
      });
    }
  }
}
