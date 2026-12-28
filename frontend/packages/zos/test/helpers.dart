import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zos/zos.dart';

class OfflineTiles extends TileProvider {
  @override
  ImageProvider getImage(
    TileCoordinates coordinates,
    TileLayer options,
  ) => MemoryImage(
    base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    ),
  );
}

/// A pretend ZOS server: each test answers the requests it cares about.
class FakeZos {
  FakeZos(this.answer);

  /// Returns (status, body) for METHOD /path, or null for 404.
  final (int, Object?)? Function(
    String method,
    String path,
    Map<String, dynamic>? body,
    String? token,
  )
  answer;
  final seen = <String>[];
  final bodies = <String, Map<String, dynamic>?>{};

  ZosClient client({String key = 'zos.test', MemoryStore? store}) => ZosClient(
    storageKey: key,
    store: store ?? MemoryStore(),
    client: MockClient((request) async {
      final path = request.url.path.replaceFirst('/api', '');
      final body = request.body.isEmpty
          ? null
          : Map<String, dynamic>.from(jsonDecode(request.body) as Map);
      final token = request.headers['Authorization']?.replaceFirst(
        'Bearer ',
        '',
      );
      seen.add('${request.method} $path');
      bodies['${request.method} $path'] = body;
      final result = answer(request.method, path, body, token);
      if (result == null) {
        return http.Response(jsonEncode({'detail': 'Not Found'}), 404);
      }
      return http.Response(jsonEncode(result.$2), result.$1);
    }),
  );
}

/// Sets the test screen size until the test ends.
void screen(
  dynamic tester,
  Size size,
  void Function(void Function()) tearDown,
) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  tearDown(tester.view.reset);
}
