import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'mobile_session.dart';

// Preserve the existing HttpOnly refresh-cookie protocol on native platforms.
// Staff and customer cookies are stored separately and sent only to their API paths.
class NativeApiClient extends http.BaseClient {
  final http.Client inner;
  NativeApiClient({http.Client? inner}) : inner = inner ?? IOClient();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final origin = mobileServer ?? const String.fromEnvironment('API_BASE');
    final localDevelopment =
        kDebugMode &&
        const bool.fromEnvironment('ALLOW_LOCAL_API') &&
        request.url.scheme == 'http' &&
        const [
          '127.0.0.1',
          'localhost',
          '10.0.2.2',
          '::1',
        ].contains(request.url.host);
    if ((request.url.scheme != 'https' && !localDevelopment) ||
        request.url.origin != origin) {
      throw const FormatException(
        'Configure your trusted HTTPS AirLink server in the mobile app.',
      );
    }
    request.followRedirects = false;
    final auth = request.url.path.startsWith('/api/auth/');
    final customer = request.url.path.startsWith('/api/client/');
    final cookieName = customer ? 'airlink_client' : 'airlink_refresh';
    final storageKey = customer
        ? 'airlink.customer.$origin'
        : 'airlink.refresh.$origin';
    if (auth || customer) {
      final cookie = await mobileSecrets.read(key: storageKey);
      if (cookie != null) {
        request.headers[HttpHeaders.cookieHeader] = '$cookieName=$cookie';
      }
    }
    final response = await inner.send(request);
    if (auth || customer) {
      final header = response.headers[HttpHeaders.setCookieHeader];
      if (header != null) {
        final cookie = Cookie.fromSetCookieValue(header);
        if (cookie.name == cookieName) {
          if (cookie.value.isEmpty || cookie.maxAge == 0) {
            await mobileSecrets.delete(key: storageKey);
          } else {
            await mobileSecrets.write(key: storageKey, value: cookie.value);
          }
        }
      }
    }
    return response;
  }

  @override
  void close() => inner.close();
}

http.Client createApiClient() => NativeApiClient();

Future<void> clearNativeSession() => mobileSecrets.delete(
  key:
      'airlink.refresh.${mobileServer ?? const String.fromEnvironment('API_BASE')}',
);
