import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'browser.dart';

/// A refusal from the KSS server, with its reason in plain words.
class ZosError implements Exception {
  ZosError(this.message, this.status);
  final String message;
  final int status;
  @override
  String toString() => message;
}

/// Talks to the KSS server for one kind of sign-in (office, driver or
/// customer) and keeps that sign-in in the browser.
class ZosClient {
  ZosClient({
    required this.storageKey,
    this.base = '',
    http.Client? client,
    ZosStore? store,
  }) : client = client ?? http.Client(),
       store = store ?? browserStore {
    token = this.store.read(storageKey);
  }

  /// Where the sign-in is kept, for example zos.office.
  final String storageKey;
  final String base;
  final http.Client client;
  final ZosStore store;
  String? token;

  /// Called when the server says the sign-in has ended.
  void Function()? onSignedOut;

  bool get signedIn => token != null;

  void keep(String value) {
    token = value;
    store.write(storageKey, value);
  }

  void forget() {
    token = null;
    store.write(storageKey, null);
  }

  /// [path] starts after /api, for example /zos/cars.
  Future<dynamic> call(
    String path, {
    String method = 'GET',
    Object? body,
  }) async {
    final request = http.Request(method, Uri.parse('$base/api$path'));
    request.headers.addAll({
      'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    });
    if (body != null) request.body = jsonEncode(body);
    final response = await client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 30));
    if (response.statusCode >= 400) {
      final message = reason(response.body, response.statusCode);
      if (response.statusCode == 401 && token != null) {
        forget();
        onSignedOut?.call();
      }
      throw ZosError(message, response.statusCode);
    }
    if (response.statusCode == 204 || response.body.isEmpty) return null;
    return jsonDecode(response.body);
  }

  Future<dynamic> upload(
    String path,
    List<({String name, Uint8List bytes})> files,
  ) async {
    final request = http.MultipartRequest('POST', Uri.parse('$base/api$path'));
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
    for (final file in files) {
      request.files.add(
        http.MultipartFile.fromBytes('files', file.bytes, filename: file.name),
      );
    }
    final response = await client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(minutes: 3));
    if (response.statusCode >= 400) {
      throw ZosError(
        reason(response.body, response.statusCode),
        response.statusCode,
      );
    }
    return jsonDecode(response.body);
  }

  static String reason(String body, int status) {
    try {
      final detail = jsonDecode(body)['detail'];
      if (detail is String) return detail;
      if (detail is List && detail.isNotEmpty && detail.first is Map) {
        final text = '${(detail.first as Map)['msg'] ?? ''}';
        return text.replaceFirst('Value error, ', '');
      }
    } catch (_) {}
    return 'The KSS server refused ($status)';
  }
}
