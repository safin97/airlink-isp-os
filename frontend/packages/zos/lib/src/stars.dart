import 'package:flutter/material.dart';

import 'strings.dart';
import 'theme.dart';

/// Shows stars from 0 to 5, for example 4.5 as four and a half yellow stars.
class ZosStars extends StatelessWidget {
  const ZosStars(this.value, {super.key, this.count, this.size = 18});
  final double value;

  /// How many trips gave stars, shown after them.
  final int? count;
  final double size;

  @override
  Widget build(BuildContext context) {
    final label = context
        .zos('starsLabel')
        .replaceAll('{n}', value.toStringAsFixed(value % 1 == 0 ? 0 : 1));
    return Semantics(
      label: count == null ? label : '$label ($count)',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 1; i <= 5; i++)
            Icon(
              value >= i
                  ? Icons.star_rounded
                  : value >= i - 0.5
                  ? Icons.star_half_rounded
                  : Icons.star_outline_rounded,
              size: size,
              color: value >= i - 0.5 ? ZosColors.starGold : context.zosMuted,
            ),
          if (count != null) ...[
            const SizedBox(width: 6),
            Text(
              '${value.toStringAsFixed(1)} ($count)',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ],
      ),
    );
  }
}

/// Five big stars the customer taps to give 1 to 5.
class ZosStarPicker extends StatelessWidget {
  const ZosStarPicker({super.key, required this.value, required this.onPick});
  final int value;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 1; i <= 5; i++)
        Semantics(
          button: true,
          selected: value == i,
          label: context.zos('giveStars').replaceAll('{n}', '$i'),
          excludeSemantics: true,
          child: IconButton(
            key: ValueKey('zos-star-$i'),
            iconSize: 44,
            constraints: const BoxConstraints(minWidth: 52, minHeight: 52),
            onPressed: () => onPick(i),
            icon: Icon(
              value >= i ? Icons.star_rounded : Icons.star_outline_rounded,
              color: value >= i ? ZosColors.starGold : context.zosMuted,
            ),
          ),
        ),
    ],
  );
}
