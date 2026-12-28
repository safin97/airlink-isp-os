import 'package:airlink_isp_os/app_language.dart';
import 'package:airlink_isp_os/app_workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zos/zos.dart';

void main() {
  setUp(() {
    appLanguage.value = AppLanguage.english;
    zosAppearance.useStore(MemoryStore());
  });
  tearDown(() {
    appLanguage.value = AppLanguage.english;
    zosAppearance.useStore(MemoryStore());
  });

  for (final language in AppLanguage.values) {
    for (final size in [
      const Size(320, 568),
      const Size(844, 390),
      const Size(1440, 1000),
    ]) {
      testWidgets(
        'Help stays top right and searches at $size ${language.code}',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          appLanguage.value = language;
          if (language == AppLanguage.badini || size.width == 844) {
            zosAppearance.toggle();
          }
          var starts = 0;
          await tester.pumpWidget(
            AppWorkspace(
              appBuilders: {
                'zos': (_) {
                  starts++;
                  return const _DraftApp();
                },
              },
            ),
          );
          await tester.pumpAndSettle();
          final help = find.byKey(const ValueKey('zos-help-center'));
          final header = find.byKey(
            const ValueKey('workspace-launcher-header'),
          );
          expect(
            tester.getRect(help).right,
            closeTo(tester.getRect(header).right, .1),
          );
          expect(tester.getSize(help).height, greaterThanOrEqualTo(48));
          await tester.tap(help);
          await tester.pumpAndSettle();
          expect(starts, 0);
          final dialog = find.byKey(const ValueKey('zos-help-dialog'));
          expect(
            Theme.of(tester.element(dialog)).brightness,
            zosAppearance.value,
          );
          expect(
            Directionality.of(
              tester.element(find.byKey(const ValueKey('zos-help-search'))),
            ),
            language.rtl ? TextDirection.rtl : TextDirection.ltr,
          );
          expect(
            tester.getSize(dialog).width,
            lessThanOrEqualTo(size.width < 600 ? size.width : 720),
          );
          final search = find.byKey(const ValueKey('zos-help-search'));
          await tester.enterText(search, switch (language) {
            AppLanguage.english || AppLanguage.sorani => 'BUS',
            AppLanguage.badini => 'پاسان',
            AppLanguage.arabic => 'الْحَافِلَات',
          });
          await tester.pumpAndSettle();
          final bus = find.byKey(const PageStorageKey('zos-help-topic-bus'));
          expect(bus, findsOneWidget);
          expect(
            find.byKey(const PageStorageKey('zos-help-topic-taxi')),
            findsNothing,
          );
          await tester.tap(bus);
          await tester.pumpAndSettle();
          expect(
            find.textContaining(switch (language) {
              AppLanguage.english ||
              AppLanguage.sorani => 'Blue shows the going route',
              AppLanguage.badini => 'شین ڕێکا چوونێ',
              AppLanguage.arabic => 'الأزرق لمسار الذهاب',
            }),
            findsOneWidget,
          );
          await tester.enterText(search, 'zzzz-no-match');
          await tester.pumpAndSettle();
          expect(
            find.text(tr('No matching help. Try another word.')),
            findsOneWidget,
          );
          if (size.width < 600) {
            tester.view.viewInsets = const FakeViewPadding(bottom: 240);
            await tester.pumpAndSettle();
            expect(
              tester.getRect(search).bottom,
              lessThanOrEqualTo(size.height - 240),
            );
            tester.view.resetViewInsets();
          }
          await tester.tap(find.byKey(const ValueKey('zos-help-clear-search')));
          await tester.pumpAndSettle();
          await tester.scrollUntilVisible(
            find.byKey(const PageStorageKey('zos-help-topic-taxi')),
            180,
            scrollable: find.descendant(
              of: find.byKey(const PageStorageKey('zos-help-topics')),
              matching: find.byType(Scrollable),
            ),
          );
          expect(
            find.byKey(const PageStorageKey('zos-help-topic-taxi')),
            findsOneWidget,
          );
          await tester.tap(find.byKey(const ValueKey('zos-help-close')));
          await tester.pumpAndSettle();
          expect(dialog, findsNothing);
          expect(starts, 0);
          await tester.ensureVisible(
            find.byKey(const ValueKey('workspace-app-zos')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('workspace-app-zos')));
          await tester.pumpAndSettle();
          expect(
            tester.getRect(help).right,
            closeTo(
              tester
                  .getRect(
                    find.byKey(const ValueKey('workspace-active-header')),
                  )
                  .right,
              .1,
            ),
          );
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        },
      );
    }
  }

  testWidgets('Help follows language changes and Back preserves an app draft', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var starts = 0;
    await tester.pumpWidget(
      AppWorkspace(
        apps: customerWorkspaceApps,
        homePath: '/KSS/customer',
        appBuilders: {
          'zos': (_) {
            starts++;
            return const _DraftApp();
          },
        },
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('workspace-app-zos')));
    await tester.pumpAndSettle();
    final draft = find.byKey(const ValueKey('help-draft'));
    await tester.enterText(draft, 'Keep my trip');
    final help = find.byKey(const ValueKey('zos-help-center'));
    expect(
      tester.getRect(help).right,
      closeTo(
        tester
            .getRect(find.byKey(const ValueKey('workspace-active-header')))
            .right,
        .1,
      ),
    );
    await tester.tap(help);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('zos-help-search')),
      'bus',
    );
    await tester.pumpAndSettle();
    appLanguage.value = AppLanguage.arabic;
    await tester.pumpAndSettle();
    expect(find.text('مركز المساعدة'), findsOneWidget);
    expect(find.text('أين أجد خطوط الحافلات وأسعارها؟'), findsOneWidget);
    expect(find.text('bus'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('zos-help-dialog')), findsNothing);
    expect(find.text('Keep my trip'), findsOneWidget);
    expect(starts, 1);
    expect(
      tester.getRect(help).right,
      closeTo(
        tester
            .getRect(find.byKey(const ValueKey('workspace-active-header')))
            .right,
        .1,
      ),
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}

class _DraftApp extends StatelessWidget {
  const _DraftApp();
  @override
  Widget build(BuildContext context) => const Scaffold(
    body: Padding(
      padding: EdgeInsets.all(16),
      child: TextField(key: ValueKey('help-draft')),
    ),
  );
}
