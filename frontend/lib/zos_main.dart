import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:zos/zos.dart';
import 'zos_entry.dart';
import 'app_language.dart';

/// Dedicated mobile entrypoint; set ZOS_PART and API_BASE at build time.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeAppLanguage();
  const chosen = String.fromEnvironment('ZOS_PART', defaultValue: 'customer');
  final part = ZosPart.values.firstWhere(
    (p) => p.name == chosen,
    orElse: () => ZosPart.customer,
  );
  ZosStore? store;
  if (!kIsWeb) {
    store = await _SecureZosStore.open();
    zosAppearance.useStore(store);
  }
  if (part == ZosPart.customer) {
    if (kIsWeb) usePathUrlStrategy();
    runApp(withKssOpeningAd(Uri.base, zosCustomerWorkspace(store: store))!);
  } else {
    runApp(ZosWebApp(part: part, store: store));
  }
}

class _SecureZosStore implements ZosStore {
  static const secure = FlutterSecureStorage();
  final Map<String, String> values;
  Future<void> pending = Future.value();
  _SecureZosStore(this.values);
  static Future<_SecureZosStore> open() async {
    final values = <String, String>{};
    for (final key in [
      ZosAppearance.storageKey,
      'kss.catalog.cache',
      'kss.shell.cache',
      for (final part in ZosPart.values) 'zos.${part.name}',
    ]) {
      final token = await secure.read(key: key);
      if (token != null) values[key] = token;
    }
    return _SecureZosStore(values);
  }

  @override
  String? read(String key) => values[key];
  @override
  void write(String key, String? value) {
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
    pending = pending
        .catchError((Object _) {})
        .then(
          (_) => value == null
              ? secure.delete(key: key)
              : secure.write(key: key, value: value),
        );
    unawaited(pending.catchError((Object _) {}));
  }
}
