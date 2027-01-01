import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:airlink_isp_os/app_language.dart';
import 'package:airlink_isp_os/client_dashboard.dart';
import 'package:airlink_isp_os/kss_subscription_soft.dart';

const account = {
  'first_name': 'Safin',
  'username': 'safin.home',
  'phone': '07504572740',
  'profile': 'Home 20M',
  'recharge_cost': '25000',
  'currency': 'IQD',
};

Widget soft({
  Map<String, dynamic>? connection = const {
    'online': true,
    'signal_dbm': -62,
    'ethernet_mbps': 100,
  },
  bool loading = false,
  DateTime? expiry,
  bool noExpiry = false,
  Map<String, dynamic> details = account,
  ThemeData? theme,
  int tab = 0,
  VoidCallback? onRenew,
  ValueChanged<int>? onTab,
  Future<void> Function()? onRefresh,
  Future<void> Function()? onDisconnect,
}) => MaterialApp(
  theme: theme,
  home: KssSoftSubscription(
    account: details,
    connection: connection,
    connectionLoading: loading,
    expiry: noExpiry
        ? null
        : expiry ?? DateTime.now().add(const Duration(days: 18, hours: 6)),
    expiryLabel: '2027-01-18 · 21:00',
    selectedTab: tab,
    busy: false,
    rechargeOpen: false,
    rechargeKey: GlobalKey(),
    accountKey: GlobalKey(),
    onRenew: onRenew ?? () {},
    onTab: onTab ?? (_) {},
    onNotifications: () {},
    onRefresh: onRefresh ?? () async {},
    onDisconnect: onDisconnect ?? () async {},
    recharge: (_) => const Text('RECHARGE PANEL'),
    packages: (_) => const Text('PACKAGES PAGE'),
    support: (_) => const Text('SUPPORT PAGE'),
  ),
);

void main() {
  tearDown(() => appLanguage.value = AppLanguage.english);

  testWidgets('shows the plan, phone, Wi-Fi and Ethernet readings', (
    tester,
  ) async {
    await tester.pumpWidget(soft());
    expect(find.text('Hi, Safin'), findsOneWidget);
    expect(find.text('AirLink Company'), findsOneWidget);
    expect(find.text('18'), findsOneWidget);
    expect(find.text('days left'), findsOneWidget);
    expect(find.text('● Active'), findsOneWidget);
    expect(find.text('Home 20M'), findsOneWidget);
    expect(find.text('25,000 IQD'), findsOneWidget);
    expect(find.text('Expires 2027-01-18 · 21:00'), findsOneWidget);
    expect(find.text('07504572740'), findsOneWidget);
    expect(find.text('-62 dBm'), findsOneWidget);
    expect(find.text('Good'), findsOneWidget);
    expect(find.text('100 Mbps'), findsOneWidget);
    expect(find.text('Connected'), findsOneWidget);
    expect(find.text('Renew with FIB Bank'), findsOneWidget);
    expect(find.text('SpeedTest'), findsNothing);
  });

  testWidgets('buttons renew, switch tabs, refresh and disconnect', (
    tester,
  ) async {
    var renewed = 0, refreshed = 0, disconnected = 0;
    final tabs = <int>[];
    await tester.pumpWidget(
      soft(
        onRenew: () => renewed++,
        onTab: tabs.add,
        onRefresh: () async => refreshed++,
        onDisconnect: () async => disconnected++,
      ),
    );
    await tester.tap(find.byKey(const ValueKey('client-open-recharge')));
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('soft-packages')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const ValueKey('soft-packages')));
    await tester.tap(find.byKey(const ValueKey('soft-refresh')));
    await tester.tap(find.byKey(const ValueKey('soft-support')));
    expect((renewed, refreshed), (1, 1));
    expect(tabs, [1, 2]);

    await tester.tap(find.byKey(const ValueKey('soft-disconnect')));
    await tester.pumpAndSettle();
    expect(find.text('Disconnect subscription?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(disconnected, 0);

    await tester.tap(find.byKey(const ValueKey('soft-disconnect')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('soft-disconnect-confirm')));
    await tester.pumpAndSettle();
    expect(disconnected, 1);
  });

  testWidgets('says why a reading is missing instead of showing old numbers', (
    tester,
  ) async {
    await tester.pumpWidget(soft(connection: null, loading: true));
    expect(find.text('Checking…'), findsNWidgets(2));
    expect(find.text('—'), findsNWidgets(2));

    await tester.pumpWidget(soft(connection: const {'online': false}));
    expect(find.text('Offline'), findsNWidgets(2));

    await tester.pumpWidget(
      soft(connection: const {'online': true, 'signal_dbm': -80}),
    );
    expect(find.text('-80 dBm'), findsOneWidget);
    expect(find.text('Weak'), findsOneWidget);
    expect(find.text('No reading'), findsOneWidget);

    await tester.pumpWidget(soft(connection: null));
    expect(find.text('No reading'), findsNWidgets(2));
  });

  testWidgets('dial shows hours on the last day, expiry and missing dates', (
    tester,
  ) async {
    await tester.pumpWidget(
      soft(expiry: DateTime.now().add(const Duration(hours: 6, minutes: 30))),
    );
    expect(find.text('6'), findsOneWidget);
    expect(find.text('hours left'), findsOneWidget);

    await tester.pumpWidget(
      soft(expiry: DateTime.now().subtract(const Duration(hours: 1))),
    );
    expect(find.text('0'), findsOneWidget);
    expect(find.text('● Expired'), findsOneWidget);

    await tester.pumpWidget(soft(noExpiry: true));
    expect(find.text('● Status unavailable'), findsOneWidget);
  });

  testWidgets('greets by username when the first name is missing', (
    tester,
  ) async {
    await tester.pumpWidget(
      soft(details: const {'username': 'safin.home', 'phone': ''}),
    );
    expect(find.text('Hi, safin.home'), findsOneWidget);
    expect(find.byKey(const ValueKey('soft-phone')), findsNothing);
    expect(find.byKey(const ValueKey('soft-package-price')), findsNothing);
  });

  testWidgets('packages and support tabs show their pages', (tester) async {
    await tester.pumpWidget(soft(tab: 1));
    expect(find.text('PACKAGES PAGE'), findsOneWidget);
    expect(find.byKey(const ValueKey('soft-dial')), findsNothing);
    await tester.pumpWidget(soft(tab: 2));
    expect(find.text('SUPPORT PAGE'), findsOneWidget);
  });

  for (final dark in [false, true]) {
    testWidgets(
      'Arabic, right to left, ${dark ? 'dark' : 'light'}, small phone, large text',
      (tester) async {
        appLanguage.value = AppLanguage.arabic;
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 640),
              textScaler: TextScaler.linear(1.3),
            ),
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: soft(
                theme: ThemeData(
                  brightness: dark ? Brightness.dark : Brightness.light,
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(find.text('مرحباً، Safin'), findsOneWidget);
        expect(find.text('التجديد عبر FIB Bank'), findsOneWidget);
        await tester.drag(find.byType(ListView), const Offset(0, -600));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('إيثرنت'), findsOneWidget);
      },
    );
  }

  test('signal steps and link speeds', () {
    expect(softSignalQuality(-50).label, 'Excellent');
    expect(softSignalQuality(-62), (bars: 3, label: 'Good'));
    expect(softSignalQuality(-70).label, 'Fair');
    expect(softSignalQuality(-90).bars, 1);
    expect(softLinkSpeed(100), '100 Mbps');
    expect(softLinkSpeed(1000), '1 Gbps');
    expect(softLinkSpeed(2.5), '2.5 Mbps');
    expect(softPrice(25000, 'IQD'), '25,000 IQD');
    expect(softPrice('1500000', 'IQD'), '1,500,000 IQD');
    expect(softPrice('750', null), '750');
    expect(softPrice('12.5', 'USD'), '12.5 USD');
    expect(softPrice('', 'IQD'), isNull);
    expect(softPrice(null, 'IQD'), isNull);
    expect(softPrice('call us', 'IQD'), 'call us IQD');
  });

  testWidgets(
    'dashboard uses Soft only when asked and opens the recharge panel',
    (tester) async {
      final key = GlobalKey<ClientDashboardState>();
      Widget dashboard(bool isSoft) => MaterialApp(
        home: ClientDashboard(
          key: key,
          account: {...account, 'expiration': '2099-01-01 00:00:00'},
          selectedTab: 0,
          busy: false,
          embedded: true,
          navigation: false,
          soft: isSoft,
          connection: const {'online': true, 'signal_dbm': -62},
          onRefresh: () async {},
          onSignOut: () async {},
          onTab: (_) {},
          recharge: (_) => const Text('RECHARGE PANEL'),
          packages: (_) => const SizedBox(),
          support: (_) => const SizedBox(),
        ),
      );
      await tester.pumpWidget(dashboard(false));
      expect(find.byType(KssSoftSubscription), findsNothing);

      await tester.pumpWidget(dashboard(true));
      expect(find.byType(KssSoftSubscription), findsOneWidget);
      expect(find.text('RECHARGE PANEL'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('client-open-recharge')));
      await tester.pumpAndSettle();
      expect(find.text('RECHARGE PANEL'), findsOneWidget);
    },
  );
}
