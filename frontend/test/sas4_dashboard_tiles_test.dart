import 'package:airlink_isp_os/app_language.dart';
import 'package:airlink_isp_os/sas4_dashboard_tiles.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const data = <String, dynamic>{
  'total_users': 1234567,
  'active_users': 1420,
  'online_users': 905,
  'expired_users': 430,
  'about_to_expire': 0,
  'balance': '123456789012.50',
  'reward_points': 320,
};

void main() {
  tearDown(() => appLanguage.value = AppLanguage.english);

  test('groups plain numbers and keeps other text', () {
    expect(groupedNumber(0), '0');
    expect(groupedNumber(999), '999');
    expect(groupedNumber(1000), '1,000');
    expect(groupedNumber('-1250000.75'), '-1,250,000.75');
    expect(groupedNumber('1,250 IQD'), '1,250 IQD');
  });

  for (final language in AppLanguage.values) {
    for (final width in [240.0, 328.0, 679.0, 680.0, 1200.0]) {
      testWidgets('tiles fit $width in ${language.name} with large text', (
        tester,
      ) async {
        appLanguage.value = language;
        for (final scale in [1.0, 1.6]) {
          await tester.pumpWidget(
            MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: Directionality(
                  textDirection: language == AppLanguage.english
                      ? TextDirection.ltr
                      : TextDirection.rtl,
                  child: Scaffold(
                    body: SingleChildScrollView(
                      child: Align(
                        child: SizedBox(
                          width: width,
                          child: const Sas4DashboardTiles(
                            data: data,
                            busy: false,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          expect(tester.takeException(), isNull);
          expect(find.byType(Sas4DashboardTile), findsNWidgets(7));
          expect(find.text('0'), findsOneWidget);
          expect(find.textContaining('1,234,567'), findsNWidgets(2));
        }
      });
    }
  }

  testWidgets('missing readings are never shown as zero', (tester) async {
    Future<void> show(Map<String, dynamic>? data, bool busy) =>
        tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: Sas4DashboardTiles(data: data, busy: busy),
              ),
            ),
          ),
        );
    await show(null, true);
    expect(find.text('—'), findsNWidgets(7));
    expect(find.text('Loading…'), findsNWidgets(7));
    await show({'online_users': 5}, false);
    expect(find.text('—'), findsNWidgets(6));
    expect(find.text('Unavailable'), findsNWidgets(6));
    expect(find.textContaining('of '), findsNothing);
  });
}
