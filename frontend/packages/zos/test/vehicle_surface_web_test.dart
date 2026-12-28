@TestOn('browser')
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zos/src/vehicle_surface.dart';

void main() {
  testWidgets(
    'web renderer initializes without overflowing JavaScript integers',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 320,
              child: VehicleSurface(
                base: 'http://127.0.0.1:18080',
                state: {},
                fallback: Text('2D preview'),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byType(HtmlElementView), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
