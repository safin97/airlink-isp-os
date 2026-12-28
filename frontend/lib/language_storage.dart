export 'language_storage_stub.dart'
    if (dart.library.io) 'language_storage_native.dart'
    if (dart.library.js_interop) 'language_storage_web.dart';
