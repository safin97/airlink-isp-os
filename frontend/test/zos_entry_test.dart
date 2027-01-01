import 'package:airlink_isp_os/zos_entry.dart';
import 'package:airlink_isp_os/app_workspace.dart';
import 'package:airlink_isp_os/kss_apps.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:zos/zos.dart';

void main() {
  test('KSS has its own addresses, in any letter case', () {
    Uri at(String path) => Uri.parse('https://airlink.example$path');
    for (final path in ['/KSS', '/zos', '/Zos/', '/zos/']) {
      expect(zosPartFor(at(path)), ZosPart.office);
    }
    for (final path in ['/KSS/customer', '/zos/Customer/']) {
      expect(zosPartFor(at(path)), ZosPart.customer);
    }
    expect(zosPartFor(at('/KSS/driver')), ZosPart.driver);
    expect(zosPartFor(at('/zos/BUS')), ZosPart.bus);
    expect((zosAppFor(at('/KSS/bus?key=abc'))! as ZosWebApp).linkKey, 'abc');
    // AirLink OS addresses never open KSS.
    // The old /ZOS address still opens the same pages.
    expect(zosPartFor(at('/ZOS/driver')), ZosPart.driver);
    expect(zosPartFor(at('/kss/Customer')), ZosPart.customer);
    for (final path in [
      '/',
      '/airlink',
      '/zos/orders',
      '/kss/orders',
      '/client',
      '/zosx',
      '/kssx',
    ]) {
      expect(zosPartFor(at(path)), isNull);
      expect(zosAppFor(at(path)), isNull);
    }
  });

  test('KSS root is the launcher and office links open the KSS app', () {
    for (final path in ['/KSS', '/zos/']) {
      final app =
          zosAppFor(Uri.parse('https://airlink.example$path'))! as KssWorkspace;
      expect(app.initialAppId, isNull);
      expect(app.appBuilders.keys, ['airlink-company', 'zos']);
    }
    for (final path in ['/KSS/office', '/zos/Office/']) {
      final uri = Uri.parse('https://airlink.example$path');
      expect(zosPartFor(uri), ZosPart.office);
      expect((zosAppFor(uri)! as KssWorkspace).initialAppId, 'zos');
    }
  });

  testWidgets(
    'management is a KSS route, separate from the Transport builder',
    (tester) async {
      for (final path in ['/KSS/manage', '/zos/Manage/']) {
        final workspace =
            zosAppFor(Uri.parse('https://airlink.example$path'))!
                as KssWorkspace;
        expect(workspace.initialManagement, isTrue);
        expect(workspace.initialAppId, isNull);
        expect(workspace.homePath, '/KSS');
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) {
                final management =
                    workspace.managementBuilder!(context) as ZosWebApp;
                final transport =
                    workspace.appBuilders['zos']!(context) as ZosWebApp;
                expect(management.management, isTrue);
                expect(management.part, ZosPart.office);
                expect(transport.management, isFalse);
                return const SizedBox();
              },
            ),
          ),
        );
      }
      final root =
          zosAppFor(Uri.parse('https://airlink.example/KSS'))! as KssWorkspace;
      expect(root.managementBuilder, isNotNull);
      expect(root.initialManagement, isFalse);
      expect(zosCustomerWorkspace().managementBuilder, isNull);
    },
  );

  test('Customer launcher and direct KSS link use customer-only paths', () {
    for (final path in ['/KSS/customer', '/zos/Customer/']) {
      final app =
          zosAppFor(Uri.parse('https://airlink.example$path'))! as KssWorkspace;
      expect(app.initialAppId, isNull);
      expect(app.homePath, '/KSS/customer');
      expect(
        app.defaults.map((app) => app.id),
        workspaceApps.map((app) => app.id),
      );
      expect(
        app.defaults.every((app) => app.path.startsWith('/KSS/customer/')),
        isTrue,
      );
      expect(app.appBuilders.keys, ['airlink-company', 'zos']);
    }
    for (final path in ['/KSS/customer/zos', '/zos/customer/ZOS/']) {
      final uri = Uri.parse('https://airlink.example$path');
      expect(zosPartFor(uri), ZosPart.customer);
      expect((zosAppFor(uri)! as KssWorkspace).initialAppId, 'zos');
    }
  });

  testWidgets(
    'Customer web and mobile launcher retain the customer token store',
    (tester) async {
      final store = _MemoryStore();
      final workspace = zosCustomerWorkspace(store: store);
      late ZosWebApp embedded;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              embedded = workspace.appBuilders['zos']!(context) as ZosWebApp;
              return const SizedBox();
            },
          ),
        ),
      );
      expect(embedded.part, ZosPart.customer);
      expect(embedded.embedded, isTrue);
      expect(embedded.store, same(store));
    },
  );

  test('AirLink direct links open the customer portal in either launcher', () {
    for (final path in [
      '/KSS/airlink-company',
      '/zos/customer/AirLink-Company/',
    ]) {
      final app =
          zosAppFor(Uri.parse('https://airlink.example$path'))! as KssWorkspace;
      expect(app.initialAppId, 'airlink-company');
      expect(app.appBuilders.containsKey('airlink-company'), isTrue);
    }
  });

  test('?section= restores a section in the correct launcher', () {
    for (final home in ['/KSS', '/KSS/customer']) {
      final app =
          zosAppFor(
                Uri.parse(
                  'https://airlink.example$home?section=section-restaurant',
                ),
              )!
              as KssWorkspace;
      expect(app.initialSectionId, 'section-restaurant');
      expect(app.homePath, home);
      expect(app.initialAppId, isNull);
    }
  });

  test('?app= opens an app the owner made', () {
    for (final path in [
      '/KSS?app=app-1a2b3c4d',
      '/KSS/customer?app=app-1a2b3c4d',
    ]) {
      final app =
          zosAppFor(Uri.parse('https://airlink.example$path'))! as KssWorkspace;
      expect(app.initialAppId, 'app-1a2b3c4d');
    }
  });

  test('/admin and /KSS/admin open the owner admin panel', () {
    for (final path in [
      '/admin',
      '/admin/',
      '/KSS/admin',
      '/kss/Admin',
      '/zos/admin',
    ]) {
      final uri = Uri.parse('https://airlink.example$path');
      expect(zosPartFor(uri), ZosPart.admin, reason: path);
      final app = zosAppFor(uri)! as ZosWebApp;
      expect(app.part, ZosPart.admin);
    }
    // Other addresses are not the admin panel.
    expect(
      zosPartFor(Uri.parse('https://airlink.example/administrator')),
      isNull,
    );
    expect(zosAppFor(Uri.parse('https://airlink.example/airlink')), isNull);
  });

  test('?mode=test is ignored: there is no test mode', () {
    final app = zosAppFor(
      Uri.parse('https://airlink.example/KSS/customer?mode=test'),
    );
    expect(
      zosPartFor(Uri.parse('https://airlink.example/KSS/customer?mode=test')),
      ZosPart.customer,
    );
    expect((app! as KssWorkspace).initialAppId, isNull);
  });
}

class _MemoryStore implements ZosStore {
  final values = <String, String>{};
  @override
  String? read(String key) => values[key];
  @override
  void write(String key, String? value) {
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }
}
