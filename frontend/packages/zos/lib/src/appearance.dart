import 'package:flutter/material.dart';

import 'browser.dart';
import 'strings.dart';

/// One saved appearance for the ZOS project, independent of AirLink OS.
class ZosAppearance extends ValueNotifier<Brightness>
    with WidgetsBindingObserver {
  ZosAppearance({ZosStore? store})
    : _store = store ?? browserStore,
      super(Brightness.light) {
    WidgetsFlutterBinding.ensureInitialized().addObserver(this);
    restore();
  }

  static const storageKey = 'zos.appearance';
  ZosStore _store;

  void useStore(ZosStore store) {
    _store = store;
    restore();
  }

  String mode = 'system';
  void restore() {
    final saved = _store.read(storageKey);
    mode = const ['day', 'night', 'system'].contains(saved) ? saved! : 'system';
    _apply();
  }

  void _apply() {
    value = mode == 'night'
        ? Brightness.dark
        : mode == 'day'
        ? Brightness.light
        : WidgetsBinding.instance.platformDispatcher.platformBrightness;
  }

  void setMode(String next) {
    if (!const ['day', 'night', 'system'].contains(next)) return;
    mode = next;
    _store.write(storageKey, mode);
    final previous = value;
    _apply();
    if (previous == value) notifyListeners();
  }

  @override
  void didChangePlatformBrightness() {
    if (mode == 'system') _apply();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void toggle() {
    setMode(value == Brightness.dark ? 'day' : 'night');
  }
}

final zosAppearance = ZosAppearance();

/// The workspace supplies the control beside Language. Standalone phone apps
/// keep their own control without duplicating it inside embedded apps.
class ZosAppearanceHost extends InheritedWidget {
  const ZosAppearanceHost({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ZosAppearanceHost>() != null;

  @override
  bool updateShouldNotify(ZosAppearanceHost oldWidget) => false;
}

/// The icon and label name the mode that tapping will select.
class ZosAppearanceToggle extends StatelessWidget {
  const ZosAppearanceToggle({
    super.key,
    this.onDarkBar = false,
    this.compact = false,
  });
  final bool onDarkBar;
  final bool compact;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Brightness>(
    valueListenable: zosAppearance,
    builder: (context, brightness, _) {
      if (ZosAppearanceHost.of(context)) return const SizedBox.shrink();
      final night = brightness == Brightness.dark;
      final label = context.zos(night ? 'dayMode' : 'nightMode');
      final icon = Icon(
        night ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
        size: 20,
      );
      if (compact || onDarkBar) {
        return IconButton(
          key: const ValueKey('zos-appearance-toggle'),
          tooltip: label,
          onPressed: zosAppearance.toggle,
          color: onDarkBar
              ? Colors.white
              : Theme.of(context).colorScheme.onSurface,
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          icon: icon,
        );
      }
      return TextButton.icon(
        key: const ValueKey('zos-appearance-toggle'),
        onPressed: zosAppearance.toggle,
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 10),
        ),
        icon: icon,
        label: Text(label),
      );
    },
  );
}
