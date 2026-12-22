import 'package:flutter/material.dart';

import 'app_language.dart';

/// Adds thousands separators to plain numbers; any other text is kept as sent.
String groupedNumber(Object value) {
  final text = '$value';
  final match = RegExp(r'^(-?)(\d+)(\.\d+)?$').firstMatch(text);
  if (match == null) return text;
  final digits = match[2]!.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+$)'),
    (_) => ',',
  );
  return '${match[1]}$digits${match[3] ?? ''}';
}

/// Colour tiles for the ISP Card dashboard, with the online count largest.
class Sas4DashboardTiles extends StatelessWidget {
  const Sas4DashboardTiles({
    super.key,
    required this.data,
    required this.busy,
    this.onOpen,
  });
  final Map<String, dynamic>? data;
  final bool busy;

  /// Opens the user list behind a tile, named by its data field.
  final ValueChanged<String>? onOpen;

  Widget tile(
    String label,
    String field,
    IconData icon,
    Color color, {
    Color ink = Colors.white,
    double height = 170,
    double size = 48,
  }) {
    final value = data?[field];
    final total = data?['total_users'];
    final note = value == null
        ? tr(busy ? 'Loading…' : 'Unavailable')
        : field == 'online_users' && total != null
        ? tr('of {count} users').replaceAll('{count}', groupedNumber(total))
        : '';
    final opens = field != 'balance' && field != 'reward_points';
    return Sas4DashboardTile(
      key: ValueKey('tile-$field'),
      onTap: opens && onOpen != null ? () => onOpen!(field) : null,
      label: label,
      value: value == null ? '—' : groupedNumber(value),
      note: note,
      icon: icon,
      color: color,
      ink: ink,
      height: height,
      numberSize: size,
    );
  }

  Widget row(List<(int, Widget)> tiles) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, item) in tiles.indexed) ...[
          if (index > 0) const SizedBox(width: 16),
          Expanded(flex: item.$1, child: item.$2),
        ],
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wide = box.maxWidth >= 680;
      final online = tile(
        'Online users',
        'online_users',
        Icons.wifi,
        const Color(0xff0866ff),
        height: wide ? 250 : 190,
        size: wide ? 104 : 76,
      );
      final active = tile(
        'Active users',
        'active_users',
        Icons.verified_user_outlined,
        const Color(0xff137a43),
        height: wide ? 250 : 140,
        size: wide ? 76 : 40,
      );
      final small = wide ? 170.0 : 140.0;
      final number = wide ? 48.0 : 40.0;
      final expiring = tile(
        'About to expire',
        'about_to_expire',
        Icons.schedule,
        const Color(0xffffc24a),
        ink: const Color(0xff2b1c00),
        height: small,
        size: number,
      );
      final expired = tile(
        'Expired users',
        'expired_users',
        Icons.event_busy_outlined,
        const Color(0xffc62f3a),
        height: small,
        size: number,
      );
      final total = tile(
        'Total users',
        'total_users',
        Icons.people_outline,
        const Color(0xff0b1b35),
        height: small,
        size: number,
      );
      final balance = tile(
        'Balance',
        'balance',
        Icons.account_balance_wallet_outlined,
        const Color(0xffe2d9f5),
        ink: const Color(0xff33205c),
        height: 130,
        size: number,
      );
      final points = tile(
        'Reward points',
        'reward_points',
        Icons.stars_outlined,
        const Color(0xffd9e4ea),
        ink: const Color(0xff1d3540),
        height: 130,
        size: number,
      );
      final rows = wide
          ? [
              [(9, online), (5, active)],
              [(1, expiring), (1, expired), (1, total)],
              [(9, balance), (5, points)],
            ]
          : box.maxWidth >= 300
          ? [
              [(1, online)],
              [(1, active), (1, total)],
              [(1, expiring), (1, expired)],
              [(1, balance)],
              [(1, points)],
            ]
          : [
              for (final item in [
                online,
                active,
                total,
                expiring,
                expired,
                balance,
                points,
              ])
                [(1, item)],
            ];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, tiles) in rows.indexed) ...[
            if (index > 0) const SizedBox(height: 16),
            row(tiles),
          ],
        ],
      );
    },
  );
}

class Sas4DashboardTile extends StatelessWidget {
  const Sas4DashboardTile({
    super.key,
    required this.label,
    required this.value,
    required this.note,
    required this.icon,
    required this.color,
    required this.ink,
    required this.height,
    required this.numberSize,
    this.onTap,
  });
  final VoidCallback? onTap;
  final String label, value, note;
  final IconData icon;
  final Color color, ink;
  final double height, numberSize;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Material(
      color: color,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        hoverColor: ink.withValues(alpha: .1),
        focusColor: ink.withValues(alpha: .2),
        child: content(),
      ),
    ),
  );

  Widget content() => Container(
    constraints: BoxConstraints(minHeight: height),
    padding: EdgeInsets.all(height < 150 ? 18 : 24),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: ink, size: 24),
            const SizedBox(width: 10),
            Expanded(
              child: AppText(
                label,
                style: TextStyle(
                  color: ink,
                  fontSize: 16,
                  height: 1.4,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            if (onTap != null) Icon(Icons.chevron_right, color: ink),
          ],
        ),
        const SizedBox(height: 14),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                value,
                textDirection: TextDirection.ltr,
                style: TextStyle(
                  color: ink,
                  fontSize: numberSize,
                  height: 1,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (note.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(note, style: TextStyle(color: ink, fontSize: 15)),
            ],
          ],
        ),
      ],
    ),
  );
}
