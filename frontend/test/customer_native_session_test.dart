import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:airlink_isp_os/api_client_native.dart';
import 'package:airlink_isp_os/mobile_session.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => mobileServer = null);
  test(
    'Native customer cookie persists, is isolated, and clears on logout',
    () async {
      mobileServer = 'https://airlink.example';
      FlutterSecureStorage.setMockInitialValues({
        'airlink.refresh.$mobileServer': 'staff-session',
      });
      final seen = <http.Request>[];
      final client = NativeApiClient(
        inner: MockClient((r) async {
          seen.add(r);
          return http.Response(
            '{}',
            200,
            headers: {
              if (r.url.path.endsWith('/login'))
                'set-cookie':
                    'airlink_client=customer-session; Path=/api/client; Secure; HttpOnly',
              if (r.url.path.endsWith('/logout'))
                'set-cookie':
                    'airlink_client=; Max-Age=0; Path=/api/client; Secure; HttpOnly',
            },
          );
        }),
      );
      await client.post(Uri.parse('$mobileServer/api/client/login'));
      await client.get(Uri.parse('$mobileServer/api/client/account'));
      expect(seen.last.headers['cookie'], 'airlink_client=customer-session');
      await client.get(Uri.parse('$mobileServer/api/zos/customer/me'));
      expect(seen.last.headers['cookie'], isNull);
      await client.get(Uri.parse('$mobileServer/api/auth/me'));
      expect(seen.last.headers['cookie'], 'airlink_refresh=staff-session');
      await client.post(Uri.parse('$mobileServer/api/client/logout'));
      await client.get(Uri.parse('$mobileServer/api/client/account'));
      expect(seen.last.headers['cookie'], isNull);
      expect(
        () => client.get(Uri.parse('https://other.example/api/client/account')),
        throwsFormatException,
      );
      client.close();
    },
  );
}
