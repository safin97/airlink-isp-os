import 'dart:js_interop';

@JS('airlinkRendering')
external JSAny? get _rendering;

Map<String, dynamic> renderingStatus() {
  final value = _rendering?.dartify();
  return value is Map ? Map<String, dynamic>.from(value) : {};
}
