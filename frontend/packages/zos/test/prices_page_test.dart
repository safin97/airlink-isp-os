import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zos/zos.dart';

class EmptyFeed implements ZosLiveFeed {
  @override
  Stream<ZosFeedUpdate> cars() => const Stream.empty();
}

class FakeServer {
  final calls = <String>[];
  bool down = false;
  String? refuseWith;
  final busPrices = <Map<String, dynamic>>[
    {
      'id': 1,
      'name': 'Hospital line',
      'status': 'active',
      'fare': null,
      'currency': 'IQD',
    },
    {
      'id': 2,
      'name': 'Bazaar line',
      'status': 'active',
      'fare': 1800,
      'currency': 'IQD',
    },
  ];
  Map<String, dynamic> prices = {
    'start_price': 1000,
    'per_km': 500,
    'minimum': 3000,
    'currency': 'IQD',
  };

  Future<dynamic> call(String path, {String method = 'GET', Object? body}) {
    calls.add('$method $path${body == null ? '' : ' $body'}');
    if (down) return Future.error(Exception('offline'));
    if (path == '/zos/bus-prices') return Future.value({'lines': busPrices});
    if (path.startsWith('/zos/bus-prices/') && method == 'PUT') {
      if (refuseWith != null) return Future.error(ZosError(refuseWith!, 404));
      final id = int.parse(path.split('/').last);
      final line = busPrices.firstWhere((line) => line['id'] == id);
      line.addAll(Map<String, dynamic>.from(body as Map));
      return Future.value(Map<String, dynamic>.from(line));
    }
    if (method == 'PUT') {
      if (refuseWith != null) return Future.error(Exception(refuseWith));
      prices = Map<String, dynamic>.from(body as Map);
    }
    return Future.value(prices);
  }
}

Future<FakeServer> openPrices(
  WidgetTester tester, {
  FakeServer? server,
  Size size = const Size(1440, 1000),
  ZosLanguage language = ZosLanguage.english,
  bool canEdit = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  server ??= FakeServer();
  await tester.pumpWidget(
    MaterialApp(
      home: ZosApp(
        feed: EmptyFeed(),
        call: server.call,
        language: language,
        account: canEdit
            ? null
            : const ZosStaffAccount(
                id: 'v',
                username: 'viewer',
                name: 'Viewer',
                role: 'viewer',
                permissions: {'prices'},
              ),
      ),
    ),
  );
  final phoneMenu = find.byKey(const ValueKey('zos-mobile-menu'));
  if (phoneMenu.evaluate().isNotEmpty) {
    await tester.tap(phoneMenu);
    await tester.pumpAndSettle();
  }
  await tester.tap(find.byKey(const ValueKey('zos-page-prices')));
  await tester.pump();
  await tester.pump();
  return server;
}

String total(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const ValueKey('zos-test-total'))).data!;

Finder field(String key) => find.byKey(ValueKey('zos-price-$key'));

Future<void> press(WidgetTester tester, String key) async {
  await tester.pumpAndSettle();
  final button = find.byKey(ValueKey(key));
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  test('the price rule matches the server', () {
    expect(tripPrice(1.5, 1000, 500, 3000), 3000);
    expect(tripPrice(4.2, 1000, 500, 3000), 3100);
    expect(tripPrice(6, 1000, 500, 3000), 4000);
  });

  testWidgets('shows saved prices and tests a 6 km trip', (tester) async {
    await openPrices(tester);
    expect(find.text('Taxi prices'), findsOneWidget);
    expect(find.text('Distance: 6 km'), findsOneWidget);
    expect(find.text('6 km × 500 IQD'), findsOneWidget);
    expect(total(tester), '4,000 IQD');
    expect(find.text('The customer pays the full sum.'), findsOneWidget);
    final oneKm = find.byKey(const ValueKey('zos-other-trip-1'));
    expect(
      find.descendant(of: oneKm, matching: find.text('minimum price')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: oneKm, matching: find.text('3,000 IQD')),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the calculator follows the fields before saving', (
    tester,
  ) async {
    final server = await openPrices(tester);
    await tester.enterText(field('minimum'), '5000');
    await tester.pump();
    expect(total(tester), '5,000 IQD');
    expect(
      find.text('Short trip: the customer pays the minimum price.'),
      findsOneWidget,
    );
    expect(
      find.text('Not saved yet. Orders still use the old prices.'),
      findsOneWidget,
    );
    expect(server.calls.where((c) => c.startsWith('PUT')), isEmpty);

    await tester.tap(find.byKey(const ValueKey('zos-prices-save')));
    await tester.pump();
    await tester.pump();
    expect(
      server.calls,
      contains(
        'PUT /zos/prices {start_price: 1000, per_km: 500, minimum: 5000, currency: IQD}',
      ),
    );
    expect(find.text('Saved. New orders use these prices.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('bad fields are refused before saving', (tester) async {
    final server = await openPrices(tester);
    await tester.enterText(field('per-km'), '');
    await tester.enterText(field('start'), '99999999');
    await tester.enterText(field('currency'), '  ');
    await tester.tap(find.byKey(const ValueKey('zos-prices-save')));
    await tester.pump();
    expect(
      find.text('Enter a whole number from 0 to 10,000,000'),
      findsNWidgets(2),
    );
    expect(find.text('Fill in this field'), findsOneWidget);
    expect(server.calls.where((c) => c.startsWith('PUT')), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a refused save shows the reason', (tester) async {
    final server = await openPrices(tester);
    server.refuseWith = 'Only a manager account can open KSS';
    await tester.tap(find.byKey(const ValueKey('zos-prices-save')));
    await tester.pump();
    await tester.pump();
    expect(
      find.text(
        'Could not save the prices: Only a manager account can open KSS',
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a lost server can be tried again', (tester) async {
    final server = FakeServer()..down = true;
    await openPrices(tester, server: server);
    expect(find.text('Could not read the prices.'), findsOneWidget);
    server.down = false;
    await tester.tap(find.byKey(const ValueKey('zos-prices-retry')));
    await tester.pump();
    await tester.pump();
    expect(total(tester), '4,000 IQD');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Badini, Arabic and a narrow screen', (tester) async {
    for (final (language, title) in [
      (ZosLanguage.badini, 'بهایێن تاکسیێ'),
      (ZosLanguage.arabic, 'أسعار التاكسي'),
    ]) {
      await openPrices(tester, language: language);
      expect(find.text(title), findsOneWidget);
      expect(
        Directionality.of(tester.element(find.text(title))),
        TextDirection.rtl,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }
    await openPrices(tester, size: const Size(700, 900));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('each line saves its own fare and tab switches preserve drafts', (
    tester,
  ) async {
    final server = await openPrices(tester);
    await tester.enterText(field('minimum'), '5000');
    await press(tester, 'zos-prices-bus-tab');
    expect(find.text('Bus prices'), findsOneWidget);
    expect(find.text('Fare not set yet'), findsOneWidget);
    expect(find.text('1,800 IQD per passenger'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('zos-bus-fare-1')),
      '1200',
    );
    await tester.enterText(
      find.byKey(const ValueKey('zos-bus-currency-1')),
      'USD',
    );
    await press(tester, 'zos-prices-taxi-tab');
    expect(
      tester.widget<TextFormField>(field('minimum')).controller!.text,
      '5000',
    );
    await press(tester, 'zos-prices-bus-tab');
    expect(
      tester
          .widget<TextFormField>(find.byKey(const ValueKey('zos-bus-fare-1')))
          .controller!
          .text,
      '1200',
    );
    await press(tester, 'zos-bus-fare-save-1');
    expect(
      server.calls,
      contains('PUT /zos/bus-prices/1 {fare: 1200, currency: USD}'),
    );
    expect(server.prices['minimum'], 3000);
    expect(server.busPrices[1]['fare'], 1800);
    expect(find.text('1,200 USD per passenger'), findsOneWidget);
    expect(find.text('Saved. Customers now see this fare.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await openPrices(tester, server: server);
    await press(tester, 'zos-prices-bus-tab');
    expect(find.text('1,200 USD per passenger'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('bus fares validate input and distinguish free from unset', (
    tester,
  ) async {
    final server = await openPrices(tester);
    await press(tester, 'zos-prices-bus-tab');
    final fare = find.byKey(const ValueKey('zos-bus-fare-1'));
    final currency = find.byKey(const ValueKey('zos-bus-currency-1'));
    await tester.enterText(fare, '10000001');
    await tester.enterText(currency, ' ');
    await press(tester, 'zos-bus-fare-save-1');
    expect(
      find.text('Enter a whole number from 0 to 10,000,000'),
      findsOneWidget,
    );
    expect(find.text('Fill in this field'), findsOneWidget);
    expect(server.calls.where((call) => call.startsWith('PUT')), isEmpty);
    await tester.enterText(fare, '0');
    await tester.enterText(currency, 'IQD');
    await press(tester, 'zos-bus-fare-save-1');
    expect(find.text('0 IQD per passenger'), findsOneWidget);
    await tester.enterText(fare, '');
    await press(tester, 'zos-bus-fare-save-1');
    expect(server.busPrices[0]['fare'], isNull);
    expect(find.text('Fare not set yet'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('bus price viewers cannot edit fares', (tester) async {
    final server = await openPrices(tester, canEdit: false);
    await press(tester, 'zos-prices-bus-tab');
    expect(
      find.byKey(const ValueKey('zos-bus-prices-view-only')),
      findsOneWidget,
    );
    expect(
      tester
          .widget<TextFormField>(find.byKey(const ValueKey('zos-bus-fare-1')))
          .enabled,
      isFalse,
    );
    expect(find.byKey(const ValueKey('zos-bus-fare-save-1')), findsNothing);
    expect(server.calls.where((call) => call.startsWith('PUT')), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('bus price load and save errors can be retried', (tester) async {
    final server = await openPrices(tester);
    server.down = true;
    await press(tester, 'zos-prices-bus-tab');
    expect(find.byKey(const ValueKey('zos-bus-prices-retry')), findsOneWidget);
    server.down = false;
    await press(tester, 'zos-bus-prices-retry');
    await tester.enterText(
      find.byKey(const ValueKey('zos-bus-fare-1')),
      '1500',
    );
    server.refuseWith = 'Bus line not found';
    await press(tester, 'zos-bus-fare-save-1');
    expect(find.text('Bus line not found'), findsOneWidget);
    expect(server.busPrices[0]['fare'], isNull);
    server.refuseWith = null;
    await press(tester, 'zos-bus-fare-save-1');
    expect(server.busPrices[0]['fare'], 1500);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('bus prices support no lines, Arabic and narrow screens', (
    tester,
  ) async {
    final server = FakeServer()..busPrices.clear();
    await openPrices(tester, server: server);
    await press(tester, 'zos-prices-bus-tab');
    expect(
      find.text('Add a bus line on the Bus lines page first.'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
    await openPrices(
      tester,
      size: const Size(430, 900),
      language: ZosLanguage.arabic,
    );
    await press(tester, 'zos-prices-bus-tab');
    expect(find.text('أسعار الحافلات'), findsOneWidget);
    expect(
      Directionality.of(tester.element(find.text('أسعار الحافلات'))),
      TextDirection.rtl,
    );
    await press(tester, 'zos-bus-fare-save-1');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
