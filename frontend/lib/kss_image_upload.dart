import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:zos/zos.dart';

/// Uploads the photos the owner picks, at most [room] of them.
Future<List<String>> uploadKssPictures(
  ZosClient client,
  int room, {
  String endpoint = '/zos/airlink/assets',
}) async {
  final files = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: ['png', 'jpg', 'jpeg', 'webp'],
  );
  final pictures = <String>[];
  for (final file in files.take(room)) {
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in file.readAsByteStream()) {
      bytes.add(chunk);
      if (bytes.length > 8 * 1024 * 1024) {
        throw const FormatException('Image too large');
      }
    }
    final data = await client.upload(endpoint, [
      (name: file.name, bytes: bytes.takeBytes()),
    ]);
    pictures.add('${data['image']}');
  }
  return pictures;
}
