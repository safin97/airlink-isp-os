import 'package:flutter/widgets.dart';

/// Temporarily disables embedded vehicle views while a neighboring control is
/// being dragged. Web iframes need this in addition to Flutter's hit testing.
class VehicleInteraction extends InheritedWidget {
  const VehicleInteraction({
    super.key,
    required this.enabled,
    required super.child,
  });

  final bool enabled;

  static bool of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<VehicleInteraction>()
          ?.enabled ??
      true;

  @override
  bool updateShouldNotify(VehicleInteraction oldWidget) =>
      oldWidget.enabled != enabled;
}
