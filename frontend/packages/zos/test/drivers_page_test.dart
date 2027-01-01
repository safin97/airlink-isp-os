import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zos/zos.dart';

class EmptyFeed implements ZosLiveFeed {
  @override
  Stream<ZosFeedUpdate> cars() => const Stream.empty();
}

/// Driver accounts in memory, with the same rules as the ZOS server.
class FakeServer {
  final calls = <String>[];
  String? refuseWith;
  final drivers = <Map<String, dynamic>>[
    driver('1', 'Hassan', 'pending', plate: 'TX 151'),
    driver('2', 'Omar', 'active', status: 'free'),
    driver('3', 'Adam', 'stopped'),
    driver('4', 'Mina', 'refused'),
    driver('5', 'Sara', 'active', must: true),
  ];

  static Map<String, dynamic> driver(
    String id,
    String name,
    String account, {
    String status = 'stopped',
    String plate = 'TX 100',
    bool must = false,
  }) => {
    'id': id,
    'name': name,
    'phone': '0750000000$id',
    'car': 'Yellow sedan',
    'plate': plate,
    'account': account,
    'status': status,
    'must_change_password': must,
  };

  Future<dynamic> call(String path, {String method = 'GET', Object? body}) {
    calls.add('$method $path');
    if (path == '/zos/drivers' && method == 'GET') {
      return Future.value({'drivers': drivers});
    }
    if (refuseWith != null) return Future.error(Exception(refuseWith));
    if (path == '/zos/bus-drivers/buses') {
      return Future.value({
        'buses': [
          {'id': 'b1', 'number': 'B-7', 'plate': 'P7'},
        ],
      });
    }
    if (path == '/zos/bus-drivers') {
      final data = Map<String, dynamic>.from(body as Map);
      calls.add(
        'bus driver ${data['name']} ${data['username']} ${data['bus_id']}',
      );
      return Future.value({'id': 's9', 'role': 'bus_driver'});
    }
    if (path == '/zos/drivers') {
      final data = Map<String, dynamic>.from(body as Map);
      calls.add('made ${data['name']} ${data['phone']} ${data['password']}');
      drivers.add(driver('9', data['name'], 'active', must: true));
      return Future.value(drivers.last);
    }
    final match = RegExp(r'^/zos/drivers/(\w+)/(\w+)$').firstMatch(path)!;
    final row = drivers.firstWhere((d) => d['id'] == match[1]);
    row['account'] = {
      'accept': 'active',
      'refuse': 'refused',
      'stop': 'stopped',
      'start': 'active',
    }[match[2]];
    return Future.value(row);
  }
}

Future<FakeServer> openDrivers(
  WidgetTester tester, {
  Size size = const Size(1440, 1100),
  ZosLanguage language = ZosLanguage.english,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final server = FakeServer();
  await tester.pumpWidget(
    MaterialApp(
      home: ZosApp(feed: EmptyFeed(), call: server.call, language: language),
    ),
  );
  await tester.tap(find.byKey(const ValueKey('zos-page-drivers')));
  await tester.pump();
  await tester.pump();
  return server;
}

Finder inRow(String id, Finder finder) => find.descendant(
  of: find.byKey(ValueKey('zos-driver-row-$id')),
  matching: finder,
);

void main() {
  testWidgets('drivers are split into waiting and your drivers', (
    tester,
  ) async {
    await openDrivers(tester);
    expect(find.text('Driver accounts'), findsOneWidget);
    expect(find.text('Waiting for your yes'), findsOneWidget);
    expect(inRow('1', find.text('Yellow sedan, TX 151')), findsOneWidget);
    expect(inRow('2', find.text('Can work')), findsOneWidget);
    expect(inRow('2', find.text('Free')), findsOneWidget);
    expect(inRow('3', find.text('Account stopped')), findsOneWidget);
    expect(inRow('4', find.text('Refused')), findsOneWidget);
    expect(inRow('5', find.text('Has not signed in yet')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('accept, stop with a question, and turn on', (tester) async {
    final server = await openDrivers(tester);
    await tester.tap(find.byKey(const ValueKey('zos-driver-accept-1')));
    await tester.pump();
    await tester.pump();
    expect(server.calls, contains('POST /zos/drivers/1/accept'));
    expect(find.text('No new drivers are waiting.'), findsOneWidget);
    expect(inRow('1', find.text('Can work')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('zos-driver-stop-2')));
    await tester.pumpAndSettle();
    expect(find.text('Stop Omar?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('zos-confirm-no')));
    await tester.pumpAndSettle();
    expect(server.calls.where((c) => c.contains('/stop')), isEmpty);
    await tester.tap(find.byKey(const ValueKey('zos-driver-stop-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('zos-confirm-yes')));
    await tester.pumpAndSettle();
    expect(server.calls, contains('POST /zos/drivers/2/stop'));
    expect(inRow('2', find.text('Account stopped')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('zos-driver-start-3')));
    await tester.pumpAndSettle();
    expect(server.calls, contains('POST /zos/drivers/3/start'));
    expect(inRow('3', find.text('Can work')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a refused change shows the reason', (tester) async {
    final server = await openDrivers(tester);
    server.refuseWith =
        'This driver is on a trip; stop the account after the trip';
    await tester.tap(find.byKey(const ValueKey('zos-driver-stop-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('zos-confirm-yes')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Could not change the account: This driver is on a trip; stop the account after the trip',
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('make a bus driver account from the Drivers page', (
    tester,
  ) async {
    final server = await openDrivers(tester);
    await tester.tap(find.byKey(const ValueKey('zos-new-driver-kind-bus')));
    await tester.pumpAndSettle();
    expect(server.calls, contains('GET /zos/bus-drivers/buses'));
    expect(find.byKey(const ValueKey('zos-new-driver-phone')), findsNothing);
    expect(find.byKey(const ValueKey('zos-new-driver-plate')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('zos-new-driver-make')));
    await tester.pump();
    expect(find.text('Choose a bus for this driver'), findsOneWidget);

    Future<void> type(String key, String text) =>
        tester.enterText(find.byKey(ValueKey('zos-new-driver-$key')), text);
    await type('name', 'Bus Ali');
    await type('username', 'Bus-Ali');
    await type('password', 'first-pass-1');
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('B-7 · P7').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('zos-new-driver-make')));
    await tester.pumpAndSettle();
    expect(server.calls, contains('bus driver Bus Ali bus-ali b1'));
    expect(
      find.text('Account made. Bus Ali signs in with bus-ali.'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('make a driver account checks the fields first', (tester) async {
    final server = await openDrivers(tester);
    await tester.tap(find.byKey(const ValueKey('zos-new-driver-make')));
    await tester.pump();
    expect(find.text('Fill in this field'), findsNWidgets(3));
    expect(find.text('Enter 7–20 digits'), findsOneWidget);
    expect(find.text('Use at least 8 characters'), findsOneWidget);
    expect(server.calls.where((c) => c.startsWith('POST')), isEmpty);

    Future<void> type(String key, String text) =>
        tester.enterText(find.byKey(ValueKey('zos-new-driver-$key')), text);
    await type('name', ' Hassan ');
    await type('phone', '0750 111 2222');
    await type('car', 'White sedan');
    await type('plate', 'TX 151');
    await type('password', 'first-pass-1');
    await tester.tap(find.byKey(const ValueKey('zos-new-driver-make')));
    await tester.pump();
    await tester.pump();
    expect(server.calls, contains('made Hassan 07501112222 first-pass-1'));
    expect(
      find.text('Account made. Hassan signs in with 07501112222.'),
      findsOneWidget,
    );
    final password = tester.widget<EditableText>(
      find.descendant(
        of: find.byKey(const ValueKey('zos-new-driver-password')),
        matching: find.byType(EditableText),
      ),
    );
    expect(password.controller.text, isEmpty); // the form is cleared
    expect(password.obscureText, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Badini and Arabic read right to left', (tester) async {
    for (final (language, title, accept) in [
      (ZosLanguage.badini, 'ئەکاونتێن شوفێران', 'شوفێری پەسەند بکە'),
      (ZosLanguage.arabic, 'حسابات السائقين', 'قبول السائق'),
    ]) {
      await openDrivers(tester, language: language);
      expect(find.text(title), findsOneWidget);
      expect(find.text(accept), findsWidgets);
      expect(
        Directionality.of(tester.element(find.text(title))),
        TextDirection.rtl,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('fits a narrow screen with the form below', (tester) async {
    await openDrivers(tester, size: const Size(700, 900));
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('zos-new-driver-make')),
      300,
      scrollable: find
          .descendant(
            of: find.byType(DriversPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.byKey(const ValueKey('zos-new-driver-make')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
