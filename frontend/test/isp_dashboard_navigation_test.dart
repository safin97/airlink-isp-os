import 'dart:convert';

import 'package:airlink_isp_os/api.dart';
import 'package:airlink_isp_os/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  for (final width in [360.0, 1440.0]) {
    testWidgets('dashboard tiles open their user lists at $width', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(Size(width, 1300));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final lists = <Uri>[];
      const user = {
        'role': 'manager',
        'username': 'Branch manager',
        'sections': ['isp_card'],
      };
      final api = Api(
        client: MockClient((request) async {
          final path = request.url.path;
          Object body = {};
          if (path == '/api/auth/me') {
            body = user;
          } else if (path == '/api/integrations/sas4') {
            body = {'configured': true};
          } else if (path.endsWith('/sas4/dashboard')) {
            body = {
              'total_users': 50,
              'active_users': 40,
              'online_users': 30,
              'expired_users': 10,
              'about_to_expire': 5,
              'balance': '100',
              'reward_points': 1,
            };
          } else if (path.endsWith('/clients') || path.endsWith('/online')) {
            lists.add(request.url);
            final page = int.parse(request.url.queryParameters['page']!);
            body = {
              'clients': [
                {'id': page, 'username': 'user-$page', 'status': 'active'},
              ],
              'total': 2,
              'page': page,
              'last_page': 2,
              'collection_status': 'available',
            };
          }
          return http.Response(jsonEncode(body), 200);
        }),
      )..user = user;
      await tester.pumpWidget(
        MaterialApp(
          home: Operations(api: api, logout: () async {}),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> sidebar(String label) async {
        if (width < 1050) {
          await tester.tap(find.byIcon(Icons.menu));
          await tester.pumpAndSettle();
        }
        final item = find.widgetWithText(ListTile, label);
        await tester.ensureVisible(item);
        await tester.tap(item);
        await tester.pumpAndSettle();
      }

      for (final (field, status, title) in [
        ('total_users', null, 'Users list'),
        ('active_users', 'active', 'Active users'),
        ('expired_users', 'expired', 'Expired users'),
        ('about_to_expire', 'expiring', 'About to expire'),
      ]) {
        await sidebar('Dashboard');
        final tile = find.byKey(ValueKey('tile-$field'));
        await tester.ensureVisible(tile);
        await tester.tap(tile);
        await tester.pumpAndSettle();
        expect(lists.last.path, endsWith('/clients'));
        expect(lists.last.queryParameters['status'], status);
        expect(find.text(title), findsWidgets);
        // The filter stays on while paging, searching and refreshing.
        await tester.ensureVisible(find.text('Next'));
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
        expect(lists.last.queryParameters['page'], '2');
        expect(lists.last.queryParameters['status'], status);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        expect(lists.last.queryParameters['status'], status);
        final clear = find.byKey(const ValueKey('show-all-isp-users'));
        expect(clear, status == null ? findsNothing : findsOneWidget);
        if (status == 'active') {
          await tester.ensureVisible(clear);
          await tester.tap(clear);
        } else {
          await sidebar('Users');
        }
        await tester.pumpAndSettle();
        expect(lists.last.queryParameters['status'], isNull);
        expect(find.text('Users list'), findsWidgets);
      }

      await sidebar('Dashboard');
      await tester.tap(find.byKey(const ValueKey('tile-online_users')));
      await tester.pumpAndSettle();
      expect(lists.last.path, endsWith('/online'));
      await sidebar('Dashboard');
      final before = lists.length;
      final balance = find.byKey(const ValueKey('tile-balance'));
      await tester.ensureVisible(balance);
      await tester.tap(balance);
      await tester.pumpAndSettle();
      expect(balance, findsOneWidget);
      expect(lists.length, before);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
