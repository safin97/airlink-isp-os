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
import 'package:airlink_isp_os/app_language.dart';
import 'package:airlink_isp_os/app_theme.dart';
import 'package:airlink_isp_os/client_portal.dart';

// Optional local previews; ordinary tests need no font file or disk output.
const previewDirectory = String.fromEnvironment('AIRLINK_PREVIEW_DIRECTORY');
const previewFont = String.fromEnvironment('AIRLINK_PREVIEW_FONT');
Future<void> capture(WidgetTester tester, GlobalKey key, String name) async {
  if (previewDirectory.isEmpty) return;
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await Directory(previewDirectory).create(recursive: true);
    await File(
      '$previewDirectory/$name.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  setUpAll(() async {
    if (previewFont.isNotEmpty) {
      final loader = FontLoader('sans-serif');
      loader.addFont(
        File(previewFont).readAsBytes().then(ByteData.sublistView),
      );
      await loader.load();
      final icons = FontLoader('MaterialIcons');
      icons.addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
      await icons.load();
    }
  });
  tearDown(() {
    setAppLanguage(AppLanguage.english);
    setAppTheme(ThemeMode.dark);
  });
  for (final sample in [
    (
      name: 'large-iphone-dark',
      size: const Size(440, 956),
      scale: 1.0,
      light: false,
      rtl: false,
    ),
    (
      name: 'large-iphone-light',
      size: const Size(440, 956),
      scale: 1.0,
      light: true,
      rtl: false,
    ),
    (
      name: 'landscape',
      size: const Size(956, 440),
      scale: 1.0,
      light: false,
      rtl: false,
    ),
    (
      name: 'small-phone-large-text',
      size: const Size(320, 812),
      scale: 1.6,
      light: false,
      rtl: false,
    ),
    (
      name: 'large-iphone-rtl',
      size: const Size(440, 956),
      scale: 1.3,
      light: true,
      rtl: true,
    ),
  ]) {
    testWidgets('${sample.name}: safe areas, names, recharge and keyboard', (
      tester,
    ) async {
      tester.view.physicalSize = sample.size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      setAppTheme(sample.light ? ThemeMode.light : ThemeMode.dark);
      setAppLanguage(sample.rtl ? AppLanguage.badini : AppLanguage.english);
      final landscape = sample.size.width > sample.size.height;
      final insets = landscape
          ? const EdgeInsets.fromLTRB(62, 0, 62, 21)
          : const EdgeInsets.only(top: 62, bottom: 34);
      final keyboard = ValueNotifier<double>(0);
      addTearDown(keyboard.dispose);
      final captureKey = GlobalKey();
      final api = Api(
        client: MockClient((request) async {
          expect(request.url.path, '/api/client/account');
          return http.Response(
            jsonEncode({
              'username': 'safin.airlink',
              'first_name': 'Safin',
              'last_name': 'Ahmed',
              'phone': '07500000000',
              'profile': 'AirLink Plus',
              'expiration': DateTime.now()
                  .add(const Duration(days: 14))
                  .toUtc()
                  .toIso8601String(),
              'recharge_cost': '25000',
              'currency': 'IQD',
              'payments': [],
              'can_recharge': true,
              'fib_configured': true,
            }),
            200,
          );
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => ValueListenableBuilder<double>(
            valueListenable: keyboard,
            builder: (context, bottom, _) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(sample.scale),
                padding: insets.copyWith(
                  bottom: bottom > 0 ? 0 : insets.bottom,
                ),
                viewPadding: insets,
                viewInsets: EdgeInsets.only(bottom: bottom),
              ),
              child: Directionality(
                textDirection: sample.rtl
                    ? TextDirection.rtl
                    : TextDirection.ltr,
                child: child!,
              ),
            ),
          ),
          home: RepaintBoundary(
            key: captureKey,
            child: ClientPortal(api: api),
          ),
        ),
      );
      await tester.pumpAndSettle();
      if (previewDirectory.isNotEmpty) {
        await tester.runAsync(
          () => precacheImage(
            const AssetImage('assets/branding/airlink-horizontal.png'),
            captureKey.currentContext!,
          ),
        );
        await tester.pumpAndSettle();
      }
      expect(find.text(tr('Your subscription')), findsOneWidget);
      expect(find.text('Safin'), findsOneWidget);
      expect(find.text('Ahmed'), findsOneWidget);
      expect(find.text('07500000000'), findsOneWidget);
      expect(find.text(tr('SpeedTest')), findsNothing);
      expect(find.text(tr('Our Cards')), findsNothing);
      expect(find.text(tr('Profile')), findsNothing);
      expect(find.byTooltip(tr('Open profile')), findsNothing);
      final signOut = find.byTooltip(tr('Sign out'));
      expect(signOut.hitTestable(), findsOneWidget);
      expect(
        tester.getRect(signOut).center.dx,
        greaterThan(sample.size.width / 2),
      );
      expect(find.byType(NavigationDestination), findsNWidgets(3));
      final navigation = tester.getRect(find.byType(NavigationBar));
      expect(
        navigation.bottom,
        lessThanOrEqualTo(sample.size.height - insets.bottom),
      );
      expect(tester.takeException(), isNull);
      await capture(tester, captureKey, '${sample.name}-home');
      await tester.ensureVisible(find.byType(TextField));
      await tester.pumpAndSettle();
      expect(find.byType(TextField).hitTestable(), findsOneWidget);
      await capture(tester, captureKey, '${sample.name}-recharge');
      await tester.enterText(find.byType(TextField), 'DRAFT-PIN');
      keyboard.value = landscape ? 200 : 340;
      await tester.pumpAndSettle();
      expect(find.byType(NavigationBar), findsNothing);
      expect(signOut.hitTestable(), findsOneWidget);
      await tester.ensureVisible(find.byType(TextField));
      await tester.pumpAndSettle();
      expect(find.byType(TextField).hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      keyboard.value = 0;
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      expect(find.byType(NavigationDestination), findsNWidgets(3));
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'DRAFT-PIN',
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
