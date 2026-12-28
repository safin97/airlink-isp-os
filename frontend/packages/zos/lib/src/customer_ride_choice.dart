import 'package:flutter/material.dart';

import 'frame.dart';
import 'appearance.dart';
import 'strings.dart';
import 'theme.dart';

enum CustomerRide { taxi, bus }

/// The first customer screen inside Transport, before sign-in or either map.
class CustomerRideChoice extends StatelessWidget {
  const CustomerRideChoice({
    super.key,
    required this.language,
    required this.onLanguage,
    required this.onChoose,
  });

  final ZosLanguage language;
  final ValueChanged<ZosLanguage> onLanguage;
  final ValueChanged<CustomerRide> onChoose;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.zosNight ? context.zosGround : const Color(0xFFF7F8FA),
    child: LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        key: const ValueKey('zos-customer-ride-choice'),
        padding: EdgeInsets.all(constraints.maxWidth < 600 ? 20 : 40),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (ZosLanguageControls.isVisible(context) ||
                    !ZosAppearanceHost.of(context)) ...[
                  Wrap(
                    spacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (ZosLanguageControls.isVisible(context))
                        ZosLanguageBar(language: language, onPick: onLanguage),
                      const ZosAppearanceToggle(),
                    ],
                  ),
                  const SizedBox(height: 32),
                ],
                Text(
                  context.zos('chooseRide'),
                  style: TextStyle(
                    fontSize: 32,
                    height: 1.15,
                    fontWeight: FontWeight.w900,
                    color: context.zosInk,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  context.zos('chooseRideNote'),
                  style: TextStyle(fontSize: 17, color: context.zosMuted),
                ),
                const SizedBox(height: 28),
                LayoutBuilder(
                  builder: (context, space) {
                    final taxi = _RideCard(
                      ride: CustomerRide.taxi,
                      onChoose: onChoose,
                    );
                    final bus = _RideCard(
                      ride: CustomerRide.bus,
                      onChoose: onChoose,
                    );
                    return space.maxWidth >= 620
                        ? IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(child: taxi),
                                const SizedBox(width: 20),
                                Expanded(child: bus),
                              ],
                            ),
                          )
                        : Column(
                            children: [taxi, const SizedBox(height: 16), bus],
                          );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _RideCard extends StatelessWidget {
  const _RideCard({required this.ride, required this.onChoose});
  final CustomerRide ride;
  final ValueChanged<CustomerRide> onChoose;

  @override
  Widget build(BuildContext context) {
    final taxi = ride == CustomerRide.taxi;
    final title = context.zos(taxi ? 'taxiRide' : 'busRide');
    final note = context.zos(taxi ? 'taxiRideNote' : 'busRideNote');
    final accent = taxi ? ZosColors.yellow : const Color(0xFF2466BA);
    return Material(
      color: context.zosNight
          ? (taxi ? const Color(0xFF393523) : const Color(0xFF1D314A))
          : (taxi ? const Color(0xFFFFF3CC) : const Color(0xFFEAF2FE)),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: accent.withValues(alpha: .35)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('zos-customer-choose-${ride.name}'),
        onTap: () => onChoose(ride),
        child: Semantics(
          button: true,
          label: '$title. $note',
          excludeSemantics: true,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: accent,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Icon(
                        taxi
                            ? Icons.local_taxi_rounded
                            : Icons.directions_bus_rounded,
                        size: 32,
                        color: taxi ? ZosColors.black : ZosColors.white,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        title,
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: context.zosInk,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(Icons.arrow_forward_rounded, color: context.zosInk),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  note,
                  style: TextStyle(
                    fontSize: 16,
                    height: 1.4,
                    color: context.zosMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
