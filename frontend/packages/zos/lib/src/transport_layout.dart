import 'package:flutter/material.dart';

import 'theme.dart';

/// Keeps the map usable after app bars, safe areas and the keyboard take space.
/// The panel supplies its own scroll view so every trip action stays reachable.
class ZosMapPanel extends StatelessWidget {
  const ZosMapPanel({super.key, required this.map, required this.panel});

  final Widget map;
  final Widget panel;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      final wide = size.maxWidth >= 700;
      final details = Material(
        key: const ValueKey('transport-details-pane'),
        elevation: 8,
        color: context.zosSurface,
        clipBehavior: Clip.antiAlias,
        borderRadius: wide
            ? null
            : const BorderRadius.vertical(top: Radius.circular(20)),
        child: panel,
      );
      final mapPane = KeyedSubtree(
        key: const ValueKey('transport-map-pane'),
        child: map,
      );
      if (wide) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: mapPane),
            SizedBox(
              width: (size.maxWidth * .42).clamp(280, 380).toDouble(),
              child: details,
            ),
          ],
        );
      }
      return Column(
        children: [
          Expanded(child: mapPane),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: size.maxHeight * .55),
            child: details,
          ),
        ],
      );
    },
  );
}
