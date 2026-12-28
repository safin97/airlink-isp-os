import 'dart:async';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

const _storage = FlutterSecureStorage();
String? _language;
int _revision = 0;
Future<void> _pending = Future.value();

Future<void> initializeLanguageStorage() async {
  final revision = _revision;
  try {
    await _pending;
    final saved = await _storage.read(key: 'airlink.language');
    if (revision == _revision) _language = saved;
  } catch (_) {
    // Language selection still works if device storage is unavailable.
  }
}

String? readLanguage() => _language;

void writeLanguage(String code) {
  _language = code;
  _revision++;
  // Keep rapid selections in order so the final choice survives reopening.
  _pending = _pending
      .then((_) => _storage.write(key: 'airlink.language', value: code))
      .catchError((Object _) {});
  unawaited(_pending);
}

Stream<String?> languageChanges() => const Stream.empty();

String? readTheme() => null;
void writeTheme(String theme) {}
