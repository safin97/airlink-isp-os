import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zos/src/bus_lines_page.dart' show ZosStationBadge;
import 'package:zos/src/theme.dart';

void main() {
  testWidgets('stations on the map are dots with no numbers', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Row(
          children: [
            ZosStationBadge(index: 0, count: 3),
            ZosStationBadge(index: 1, count: 3),
            ZosStationBadge(index: 2, count: 3),
          ],
        ),
      ),
    );
    expect(find.byType(Text), findsNothing);
    final colors = [
      for (final box in tester.widgetList<Container>(find.byType(Container)))
        (box.decoration as BoxDecoration).color,
    ];
    expect(colors, [ZosColors.busGoing, ZosColors.white, ZosColors.busBack]);
  });
}
