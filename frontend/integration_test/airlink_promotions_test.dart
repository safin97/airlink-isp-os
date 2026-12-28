import 'package:integration_test/integration_test.dart';
import '../test/airlink_promotions_test.dart' as promotions;

// Exercise the same public and owner journeys with the native Flutter engine,
// image decoder, text layout and URL-launcher widgets on Android and iOS.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  promotions.main();
}
