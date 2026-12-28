import 'package:airlink_isp_os/zos_entry.dart';
import 'package:airlink_isp_os/app_workspace.dart';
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
          zosAppFor(Uri.parse('https://airlink.example$path'))! as AppWorkspace;
      expect(app.initialAppId, isNull);
      expect(app.appBuilders.keys, ['airlink-company', 'zos']);
    }
    for (final path in ['/KSS/office', '/zos/Office/']) {
      final uri = Uri.parse('https://airlink.example$path');
      expect(zosPartFor(uri), ZosPart.office);
      expect((zosAppFor(uri)! as AppWorkspace).initialAppId, 'zos');
    }
  });

  test('Customer launcher and direct KSS link use customer-only paths', () {
    for (final path in ['/KSS/customer', '/zos/Customer/']) {
      final app =
          zosAppFor(Uri.parse('https://airlink.example$path'))! as AppWorkspace;
      expect(app.initialAppId, isNull);
      expect(app.homePath, '/KSS/customer');
      expect(app.title, 'KSS');
      expect(app.apps.map((app) => app.id), workspaceApps.map((app) => app.id));
      expect(
        app.apps.every((app) => app.path.startsWith('/KSS/customer/')),
        isTrue,
      );
      expect(app.appBuilders.keys, ['airlink-company', 'zos']);
    }
    for (final path in ['/KSS/customer/zos', '/zos/customer/ZOS/']) {
      final uri = Uri.parse('https://airlink.example$path');
      expect(zosPartFor(uri), ZosPart.customer);
      expect((zosAppFor(uri)! as AppWorkspace).initialAppId, 'zos');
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
          zosAppFor(Uri.parse('https://airlink.example$path'))! as AppWorkspace;
      expect(app.initialAppId, 'airlink-company');
      expect(app.appBuilders.containsKey('airlink-company'), isTrue);
    }
  });

  test('?mode=test is ignored: there is no test mode', () {
    final app = zosAppFor(
      Uri.parse('https://airlink.example/KSS/customer?mode=test'),
    );
    expect(
      zosPartFor(Uri.parse('https://airlink.example/KSS/customer?mode=test')),
      ZosPart.customer,
    );
    expect((app! as AppWorkspace).initialAppId, isNull);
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
