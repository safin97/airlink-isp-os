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
import 'package:airlink_isp_os/sas4_design.dart';
import 'package:airlink_isp_os/sas4_clients.dart';
import 'package:airlink_isp_os/sas4_reports.dart';
import 'package:airlink_isp_os/card_system.dart';

Api fixture() => Api(
  client: MockClient((request) async {
    expect(request.method, 'GET');
    final path = request.url.path;
    Object result;
    if (path == '/api/integrations/sas4') {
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
              'status': i == 3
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
          {'key': 'date', 'label': 'Date'},
          {'key': 'manager', 'label': 'Manager'},
          {'key': 'activations', 'label': 'Activations'},
          {'key': 'value', 'label': 'Value'},
        ],
        'rows': [
          for (var i = 1; i <= 3; i++)
            {
              'date': '2026-12-0$i',
              'manager': 'Branch manager',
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
)..user = {'role': 'owner'};

void main() {
  setUpAll(() async {
    const font = String.fromEnvironment('SAS4_FONT');
    if (const bool.fromEnvironment('SAS4_CAPTURE') && font.isNotEmpty) {
      final bytes = await File(font).readAsBytes();
      await (FontLoader('sans-serif')..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
  });
  for (final width in [360.0, 1440.0]) {
    for (final screen in [
      'dashboard',
      'users',
      'online',
      'cards',
      'reports',
      'saved',
    ]) {
      testWidgets('SAS4 $screen fits at $width without changing data', (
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
          _ => SavedCardInventory(api: api),
        };
        await tester.pumpWidget(
          MaterialApp(
            home: Sas4Theme(
              child: RepaintBoundary(
                key: const ValueKey('capture'),
                child: Scaffold(
                  body: SingleChildScrollView(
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
        expect(find.byType(Sas4Panel), findsWidgets);
        if (screen == 'users' ||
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
            await tester.drag(horizontal, const Offset(-200, 0));
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            await tester.drag(horizontal, const Offset(1000, 0));
            await tester.pumpAndSettle();
          }
        }
        if (const bool.fromEnvironment('SAS4_CAPTURE')) {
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
