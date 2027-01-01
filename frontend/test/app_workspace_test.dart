import 'package:airlink_isp_os/app_workspace.dart';
import 'package:airlink_isp_os/app_language.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zos/zos.dart';

void main() {
  setUp(() => zosAppearance.useStore(MemoryStore()));
  tearDown(() => zosAppearance.useStore(MemoryStore()));
  for (final width in [390.0, 1440.0]) {
    testWidgets(
      'KSS management is beside sections and Transport stays a sibling at $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        const sections = [
          WorkspaceAppDefinition(
            id: 'section-transport',
            name: 'Transport',
            description: '',
            path: '/KSS?section=section-transport',
            icon: Icons.directions_bus,
            colors: [Colors.blue, Colors.cyan],
          ),
          WorkspaceAppDefinition(
            id: 'section-restaurant',
            name: 'Restaurant',
            description: '',
            path: '/KSS?section=section-restaurant',
            icon: Icons.restaurant,
            colors: [Colors.orange, Colors.yellow],
          ),
        ];
        var transportStarts = 0, managementStarts = 0, refreshes = 0;
        final paths = <String>[];
        await tester.pumpWidget(
          AppWorkspace(
            sectionsFirst: true,
            sections: sections,
            apps: [workspaceApps.firstWhere((a) => a.id == 'zos')],
            appSections: const {'zos': 'section-transport'},
            managementBuilder: (_) {
              managementStarts++;
              return const Text('Global section editor');
            },
            onManagementClosed: () => refreshes++,
            appBuilders: {
              'zos': (_) {
                transportStarts++;
                return const Text('Transport tools');
              },
            },
            onLocationChanged: paths.add,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Transport'), findsOneWidget);
        expect(find.text('Restaurant'), findsOneWidget);
        expect(transportStarts + managementStarts, 0);
        final manage = find.byKey(const ValueKey('workspace-manage'));
        expect(manage, findsOneWidget);
        await tester.ensureVisible(manage);
        await tester.tap(manage);
        await tester.pumpAndSettle();
        expect(find.text('KSS management'), findsOneWidget);
        expect(find.text('Global section editor'), findsOneWidget);
        expect(find.text('Transport'), findsNothing);
        expect(paths.last, '/KSS/manage');
        expect(transportStarts, 0);
        await tester.tap(find.byKey(const ValueKey('workspace-home')));
        await tester.pumpAndSettle();
        expect(paths.last, '/KSS');
        expect(refreshes, 1);
        await tester.tap(
          find.byKey(const ValueKey('workspace-section-section-transport')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('workspace-app-zos')), findsOneWidget);
        expect(find.text('Restaurant'), findsNothing);
        expect(manage, findsNothing);
        await tester.tap(find.byKey(const ValueKey('workspace-app-zos')));
        await tester.pumpAndSettle();
        expect(find.text('Transport tools'), findsOneWidget);
        expect(find.text('Global section editor'), findsNothing);
        expect(transportStarts, 1);
        final router = tester
            .widget<MaterialApp>(find.byType(MaterialApp))
            .routerConfig!
            .routerDelegate;
        await router.setNewRoutePath(Uri.parse('/KSS/manage'));
        await tester.pumpAndSettle();
        expect(find.text('Global section editor'), findsOneWidget);
        expect(find.text('Transport tools'), findsNothing);
        expect(managementStarts, 1);
        await router.popRoute();
        await tester.pumpAndSettle();
        expect(find.text('Restaurant'), findsOneWidget);
        expect(refreshes, 2);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  for (final width in [320.0, 390.0, 430.0, 1440.0]) {
    testWidgets('KSS workspace opens and resumes Transport at $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var starts = 0;
      final paths = <String>[];
      await tester.pumpWidget(
        AppWorkspace(
          appBuilders: {
            'zos': (_) {
              starts++;
              return const _TestApp();
            },
          },
          onLocationChanged: paths.add,
        ),
      );
      await tester.pumpAndSettle();
      final mode = find.byKey(const ValueKey('zos-appearance-toggle'));
      expect(mode, findsOneWidget);
      final language = find.byKey(
        ValueKey(
          width < 360 ? 'workspace-language-selector' : 'language-selector',
        ),
      );
      expect(
        tester.getRect(mode).right,
        lessThanOrEqualTo(tester.getRect(language).left),
      );
      await tester.tap(mode);
      await tester.pumpAndSettle();
      expect(
        Theme.of(
          tester.element(find.byKey(const ValueKey('workspace-app-zos'))),
        ).brightness,
        Brightness.dark,
      );
      expect(starts, 0); // The launcher does not initialize or sign into KSS.
      expect(find.text('KSS'), findsOneWidget);
      expect(find.text('Transport'), findsOneWidget);
      expect(find.text('Restaurant'), findsOneWidget);
      expect(find.text('Barber'), findsOneWidget);
      expect(find.text('Coming soon'), findsNWidgets(workspaceApps.length - 1));
      for (final name in [
        'Market',
        'Apartments',
        'Home Rental',
        'Hotel & Motel',
        'Flight Tickets',
      ]) {
        expect(find.text(name), findsOneWidget);
      }
      expect(
        tester
            .widget<InkWell>(
              find.byKey(const ValueKey('workspace-app-restaurant')),
            )
            .onTap,
        isNull,
      );
      await tester.tap(find.byKey(const ValueKey('workspace-app-zos')));
      await tester.pumpAndSettle();
      expect(paths.last, '/KSS/office');
      expect(starts, 1);
      await tester.enterText(
        find.byKey(const ValueKey('workspace-draft')),
        'Keep my work',
      );
      await tester.tap(find.byKey(const ValueKey('zos-appearance-toggle')));
      await tester.pumpAndSettle();
      expect(find.text('Keep my work'), findsOneWidget);
      expect(starts, 1);
      expect(
        Theme.of(
          tester.element(find.byKey(const ValueKey('workspace-draft'))),
        ).brightness,
        Brightness.light,
      );
      await tester.tap(find.byKey(const ValueKey('workspace-home')));
      await tester.pumpAndSettle();
      expect(paths.last, '/KSS');
      expect(find.byKey(const ValueKey('workspace-draft')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('workspace-app-zos')));
      await tester.pumpAndSettle();
      expect(starts, 1);
      expect(find.text('Keep my work'), findsOneWidget);
      final router = tester
          .widget<MaterialApp>(find.byType(MaterialApp))
          .routerConfig!
          .routerDelegate;
      await router.setNewRoutePath(Uri.parse('/KSS'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('workspace-app-zos')), findsOneWidget);
      await router.setNewRoutePath(Uri.parse('/KSS/office'));
      await tester.pumpAndSettle();
      expect(find.text('Keep my work'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final width in [320.0, 390.0, 430.0, 1440.0]) {
    testWidgets('Customer All apps stays in the customer launcher at $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final paths = <String>[];
      await tester.pumpWidget(
        AppWorkspace(
          homePath: '/KSS/customer',
          headline: 'Your everyday services.',
          apps: customerWorkspaceApps,
          appBuilders: {'zos': (_) => const _TestApp()},
          onLocationChanged: paths.add,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('zos-appearance-toggle')));
      await tester.pumpAndSettle();
      expect(zosAppearance.value, Brightness.dark);
      expect(find.text('KSS'), findsOneWidget);
      expect(find.text('Restaurant'), findsOneWidget);
      expect(find.text('Barber'), findsOneWidget);
      expect(find.text('Coming soon'), findsNWidgets(workspaceApps.length - 1));
      for (final name in [
        'Market',
        'Apartments',
        'Home Rental',
        'Hotel & Motel',
        'Flight Tickets',
      ]) {
        expect(find.text(name), findsOneWidget);
      }
      await tester.tap(find.byKey(const ValueKey('workspace-app-zos')));
      await tester.pumpAndSettle();
      expect(paths.last, '/KSS/customer/zos');
      await tester.enterText(
        find.byKey(const ValueKey('workspace-draft')),
        'Customer draft',
      );
      await tester.tap(find.byKey(const ValueKey('workspace-home')));
      await tester.pumpAndSettle();
      expect(paths.last, '/KSS/customer');
      await tester.tap(find.byKey(const ValueKey('workspace-app-zos')));
      await tester.pumpAndSettle();
      expect(find.text('Customer draft'), findsOneWidget);
      final router = tester
          .widget<MaterialApp>(find.byType(MaterialApp))
          .routerConfig!
          .routerDelegate;
      await router.setNewRoutePath(Uri.parse('/KSS/customer'));
      await tester.pumpAndSettle();
      expect(find.text('KSS'), findsOneWidget);
      await router.setNewRoutePath(Uri.parse('/KSS/customer/zos'));
      await tester.pumpAndSettle();
      expect(find.text('Customer draft'), findsOneWidget);
      await router.setNewRoutePath(Uri.parse('/KSS/office'));
      await tester.pumpAndSettle();
      expect(find.text('KSS'), findsOneWidget);
      expect(router.currentConfiguration.toString(), '/KSS/customer');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
    'Small phone supports large RTL text, safe areas and the keyboard',
    (tester) async {
      final previousLanguage = appLanguage.value;
      appLanguage.value = AppLanguage.arabic;
      addTearDown(() => appLanguage.value = previousLanguage);
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(top: 44, bottom: 24);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewInsets);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        AppWorkspace(appBuilders: {'zos': (_) => const _TestApp()}),
      );
      await tester.pumpAndSettle();
      final header = tester.getRect(find.text('KSS'));
      expect(header.top, greaterThanOrEqualTo(44));
      final scroll = find.descendant(
        of: find.byKey(const ValueKey('workspace-phone-scroll')),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('workspace-app-flights')),
        300,
        scrollable: scroll,
      );
      expect(tester.getRect(find.text('KSS')), header);
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('workspace-app-zos')),
        -300,
        scrollable: scroll,
      );
      await tester.tap(find.byKey(const ValueKey('workspace-app-zos')));
      await tester.pumpAndSettle();
      final home = find.byKey(const ValueKey('workspace-home'));
      expect(tester.getSize(home).height, greaterThanOrEqualTo(48));
      await tester.enterText(
        find.byKey(const ValueKey('workspace-draft')),
        'Phone draft',
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      await tester.pumpAndSettle();
      final draft = find.byKey(const ValueKey('workspace-draft'));
      expect(tester.getSize(draft).height, greaterThanOrEqualTo(44));
      expect(tester.getRect(draft).bottom, lessThanOrEqualTo(360));
      expect(tester.takeException(), isNull);
      await tester.tap(home);
      await tester.pumpAndSettle();
      expect(find.text('KSS'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('Direct office entry opens the app with a way back to all apps', (
    tester,
  ) async {
    await tester.pumpWidget(
      AppWorkspace(
        initialAppId: 'zos',
        appBuilders: {'zos': (_) => const _TestApp()},
        onLocationChanged: (_) {},
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('workspace-draft')), findsOneWidget);
    expect(find.byKey(const ValueKey('workspace-home')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('workspace-home')));
    await tester.pumpAndSettle();
    expect(find.text('Restaurant'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('A future app becomes available when its builder is registered', (
    tester,
  ) async {
    final paths = <String>[];
    await tester.pumpWidget(
      AppWorkspace(
        appBuilders: {
          'restaurant': (_) =>
              const Material(child: Center(child: Text('Restaurant app'))),
        },
        onLocationChanged: paths.add,
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('workspace-app-restaurant')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('workspace-app-restaurant')));
    await tester.pumpAndSettle();
    expect(paths.last, '/KSS/restaurant');
    expect(find.text('Restaurant app'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}

class _TestApp extends StatelessWidget {
  const _TestApp();
  @override
  Widget build(BuildContext context) => const Scaffold(
    body: Center(
      child: SizedBox(
        width: 260,
        child: TextField(
          key: ValueKey('workspace-draft'),
          decoration: InputDecoration(labelText: 'Draft'),
        ),
      ),
    ),
  );
}
