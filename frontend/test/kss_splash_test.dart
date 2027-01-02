import 'package:airlink_isp_os/kss_splash.dart';
import 'package:airlink_isp_os/zos_entry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Uri at(String path) => Uri.parse('https://airlink.example$path');

void main() {
  const home = MaterialApp(home: Scaffold(body: Text('KSS home')));

  testWidgets('the KSS ad shows for five seconds, then the home', (
    tester,
  ) async {
    await tester.pumpWidget(const KssSplashGate(child: home));
    expect(find.byKey(const ValueKey('kss-splash')), findsOneWidget);
    // The home loads underneath while the ad plays.
    expect(find.text('KSS home'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 4900));
    expect(find.byKey(const ValueKey('kss-splash')), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('kss-splash')), findsNothing);
    expect(find.text('KSS home'), findsOneWidget);
  });

  testWidgets('a tap skips the KSS ad', (tester) async {
    await tester.pumpWidget(const KssSplashGate(child: home));
    await tester.tap(find.byKey(const ValueKey('kss-splash')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('kss-splash')), findsNothing);
  });

  for (var design = 1; design <= 10; design++) {
    testWidgets('design $design draws through its five seconds', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(KssSplashGate(design: design, child: home));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('kss-splash')), findsNothing);
    });
  }

  test('the KSS home and customer pages open with the ad', () {
    for (final path in ['/KSS', '/KSS/customer', '/KSS/customer/zos']) {
      final app = withKssOpeningAd(at(path), zosAppFor(at(path)));
      expect(app, isA<KssSplashGate>(), reason: path);
      expect((app! as KssSplashGate).design, kssSplashDesign);
    }
    for (final path in [
      '/KSS/manage',
      '/KSS/office',
      '/KSS/driver',
      '/KSS?screen',
    ]) {
      expect(
        withKssOpeningAd(at(path), zosAppFor(at(path))),
        isNot(isA<KssSplashGate>()),
        reason: path,
      );
    }
    expect(withKssOpeningAd(at('/'), zosAppFor(at('/'))), isNull);
  });

  test('?splash picks a design to try, or shows them all', () {
    final tried = withKssOpeningAd(at('/KSS?splash=7'), zosAppFor(at('/KSS')));
    expect((tried! as KssSplashGate).design, 7);
    expect(
      withKssOpeningAd(at('/KSS?splash=all'), zosAppFor(at('/KSS'))),
      isA<KssSplashGallery>(),
    );
    expect(kssSplashPreview(at('/KSS?splash=11')), isNull);
  });
}
