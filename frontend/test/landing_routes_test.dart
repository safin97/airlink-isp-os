import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:airlink_isp_os/main.dart';
import 'package:airlink_isp_os/client_portal.dart';

void main() {
  for (final path in ['/', '/?from=bookmark', '/airlink', '/airlink/']) {
    testWidgets('opens the correct application at $path', (tester) async {
      final customer = path == '/' || path.startsWith('/?');
      await tester.pumpWidget(
        AirLinkApp(location: Uri.parse('http://airlink.local$path')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byType(ClientPortal),
        customer ? findsOneWidget : findsNothing,
      );
      expect(
        find.byType(SessionGate),
        customer ? findsNothing : findsOneWidget,
      );
      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(app.title, customer ? 'AirLink Client Portal' : 'AirLink ISP OS');
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
