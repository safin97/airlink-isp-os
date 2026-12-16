import 'package:flutter/material.dart';
import 'app_language.dart';

/// AirLink ISP workspace design, shared by its pages and dialogs.
abstract final class Sas4Style {
  static const canvas = Color(0xfff5f7fb);
  static const header = Color(0xff0b1b35);
  static const accent = Color(0xff0866ff);
  static const border = Color(0xffdce3ef);
  static const ink = Color(0xff142036);
  static const muted = Color(0xff62718a);
  static const sidebarText = Color(0xffd7e3f7);
  static const sidebarDivider = Color(0xff263d5e);

  static ThemeData navigationTheme() => theme().copyWith(
    iconTheme: const IconThemeData(color: sidebarText, size: 20),
    textTheme: theme().textTheme
        .apply(bodyColor: sidebarText)
        .copyWith(
          bodyLarge: theme().textTheme.bodyLarge?.copyWith(
            color: sidebarText,
            fontSize: 13,
          ),
        ),
    listTileTheme: const ListTileThemeData(
      textColor: sidebarText,
      iconColor: sidebarText,
      selectedColor: Colors.white,
      minTileHeight: 44,
      horizontalTitleGap: 10,
      shape: RoundedRectangleBorder(),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: sidebarText),
    ),
  );

  static ThemeData theme() {
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      fontFamily: 'sans-serif',
      colorScheme:
          ColorScheme.fromSeed(
            seedColor: accent,
            brightness: Brightness.light,
          ).copyWith(
            primary: accent,
            surface: Colors.white,
            onSurface: ink,
            outline: const Color(0xff8b969d),
            outlineVariant: border,
          ),
    );
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
    );
    final button = ButtonStyle(
      shape: WidgetStatePropertyAll(shape),
      minimumSize: const WidgetStatePropertyAll(Size(44, 44)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      ),
      textStyle: const WidgetStatePropertyAll(
        TextStyle(
          fontFamily: 'sans-serif',
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    return base.copyWith(
      scaffoldBackgroundColor: canvas,
      dividerColor: border,
      visualDensity: VisualDensity.compact,
      popupMenuTheme: PopupMenuThemeData(
        color: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: shape,
        textStyle: const TextStyle(fontSize: 13, color: ink),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.white,
        foregroundColor: ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: accent),
        ),
        labelStyle: const TextStyle(fontSize: 13, color: muted),
      ),
      filledButtonTheme: FilledButtonThemeData(style: button),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: button.copyWith(
          side: const WidgetStatePropertyAll(BorderSide(color: border)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(style: button),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          shape: shape,
          minimumSize: const Size(40, 40),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        shape: shape,
        side: const BorderSide(color: border),
        selectedColor: const Color(0xffe8f0ff),
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: shape.copyWith(side: const BorderSide(color: border)),
        margin: EdgeInsets.zero,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: shape,
      ),
      dataTableTheme: const DataTableThemeData(
        headingRowColor: WidgetStatePropertyAll(Color(0xffedf2fa)),
        headingTextStyle: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: ink,
        ),
        dataTextStyle: TextStyle(fontSize: 13, color: ink),
        headingRowHeight: 42,
        dataRowMinHeight: 54,
        dataRowMaxHeight: 72,
        columnSpacing: 24,
        horizontalMargin: 14,
        dividerThickness: .7,
      ),
    );
  }
}

class Sas4Theme extends StatelessWidget {
  const Sas4Theme({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) =>
      Theme(data: Sas4Style.theme(), child: child);
}

class Sas4Page extends StatelessWidget {
  const Sas4Page({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.child,
    this.summary,
    this.overview,
    this.actions = const [],
    this.panelTitle,
  });
  final String title, subtitle;
  final String? summary, panelTitle;
  final IconData icon;
  final Widget child;
  final Widget? overview;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppText(
                  title,
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    color: Sas4Style.ink,
                  ),
                ),
                const SizedBox(height: 6),
                AppText(
                  subtitle,
                  style: const TextStyle(fontSize: 14, color: Sas4Style.muted),
                ),
              ],
            ),
          ),
          ...actions,
        ],
      ),
      const SizedBox(height: 18),
      if (overview != null) ...[overview!, const SizedBox(height: 16)],
      Sas4Panel(
        title: panelTitle ?? title,
        icon: icon,
        summary: summary,
        child: child,
      ),
    ],
  );
}

class Sas4SummaryGrid extends StatelessWidget {
  const Sas4SummaryGrid({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final columns = box.maxWidth >= 260 && box.maxWidth < 540
          ? 2.clamp(1, children.length)
          : (box.maxWidth / 245).floor().clamp(1, children.length);
      return Wrap(
        spacing: 16,
        runSpacing: 16,
        children: [
          for (final child in children)
            SizedBox(
              width: (box.maxWidth - 16 * (columns - 1)) / columns,
              child: child,
            ),
        ],
      );
    },
  );
}

/// Compact context that keeps search and results near the top of the page.
class Sas4SummaryLine extends StatelessWidget {
  const Sas4SummaryLine({super.key, required this.items});
  final List<({String label, String value})> items;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 10,
    runSpacing: 8,
    children: [
      for (final item in items)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: Sas4Style.border),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '${item.value}  ',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: Sas4Style.ink,
                  ),
                ),
                TextSpan(
                  text: tr(item.label),
                  style: const TextStyle(color: Sas4Style.muted),
                ),
              ],
            ),
          ),
        ),
    ],
  );
}

/// Stacked report fields on phones; the full comparison table stays on desktop.
class Sas4ReportRecords extends StatelessWidget {
  const Sas4ReportRecords({
    super.key,
    required this.columns,
    required this.rows,
    required this.display,
  });
  final List<dynamic> columns, rows;
  final String Function(dynamic, String) display;
  @override
  Widget build(BuildContext context) => Column(
    key: const ValueKey('report-record-cards'),
    children: [
      for (final row in rows)
        Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Sas4Style.canvas,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Sas4Style.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final column in columns)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppText(
                        '${column['label']}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Sas4Style.muted,
                        ),
                      ),
                      const SizedBox(height: 3),
                      SelectableText(
                        display(row[column['key']], '${column['key']}'),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
    ],
  );
}

class Sas4StatusBadge extends StatelessWidget {
  const Sas4StatusBadge({super.key, required this.label, required this.color});
  final String label;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .10),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            color: color,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}

class Sas4Identity extends StatelessWidget {
  const Sas4Identity({
    super.key,
    required this.username,
    this.name,
    this.statusColor,
    this.statusLabel,
    this.showInitials = true,
  });
  final String username;
  final String? name;
  final Color? statusColor;
  final String? statusLabel;
  final bool showInitials;
  @override
  Widget build(BuildContext context) {
    final display = name == null || name!.trim().isEmpty || name == '—'
        ? username
        : name!;
    final words = display
        .trim()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .toList();
    final initials = words
        .take(2)
        .map((s) => s.characters.first)
        .join()
        .toUpperCase();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Tooltip(
          message: statusLabel ?? display,
          child: CircleAvatar(
            radius: 18,
            backgroundColor: statusColor ?? const Color(0xffe8f0ff),
            child: showInitials
                ? Text(
                    initials,
                    style: TextStyle(
                      color: statusColor == null
                          ? Sas4Style.accent
                          : Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  )
                : null,
          ),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                display,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Sas4Style.ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (display != username)
                Text(
                  username,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Sas4Style.muted, fontSize: 12),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class Sas4InfoStrip extends StatelessWidget {
  const Sas4InfoStrip({super.key, required this.text});
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0xffeaf2ff),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      children: [
        const Icon(Icons.info_outline, color: Sas4Style.accent, size: 20),
        const SizedBox(width: 12),
        Expanded(
          child: AppText(
            text,
            style: const TextStyle(color: Sas4Style.ink, fontSize: 13),
          ),
        ),
      ],
    ),
  );
}

/// Matches the compact path above AirLink work areas, wrapping on small screens.
class Sas4Breadcrumb extends StatelessWidget {
  const Sas4Breadcrumb({super.key, required this.items});
  final List<String> items;

  @override
  Widget build(BuildContext context) => Semantics(
    label: items.map(tr).join(' / '),
    excludeSemantics: true,
    child: Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        const Icon(Icons.home_outlined, size: 15, color: Sas4Style.muted),
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0)
            const Icon(Icons.chevron_right, size: 14, color: Sas4Style.muted),
          AppText(
            items[i],
            style: TextStyle(
              fontSize: 12,
              color: i == items.length - 1 ? Sas4Style.ink : Sas4Style.muted,
            ),
          ),
        ],
      ],
    ),
  );
}

/// Content tabs stay reachable on phones without requiring sidebar navigation.
class Sas4Tabs extends StatelessWidget {
  const Sas4Tabs({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelected,
  });
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    decoration: const BoxDecoration(color: Colors.transparent),
    child: Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (var i = 0; i < labels.length; i++)
          Semantics(
            selected: i == selected,
            child: TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 44),
                foregroundColor: i == selected ? Colors.white : Sas4Style.ink,
                backgroundColor: i == selected
                    ? Sas4Style.accent
                    : Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 12,
                ),
              ),
              onPressed: () => onSelected(i),
              child: AppText(labels[i]),
            ),
          ),
      ],
    ),
  );
}

class Sas4Panel extends StatelessWidget {
  const Sas4Panel({
    super.key,
    required this.title,
    required this.icon,
    required this.child,
    this.summary,
    this.actions = const [],
    this.padding = const EdgeInsets.all(16),
  });
  final String title;
  final IconData icon;
  final String? summary;
  final List<Widget> actions;
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: Sas4Style.border),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: Sas4Style.border)),
          ),
          padding: const EdgeInsetsDirectional.only(
            start: 20,
            end: 12,
            top: 12,
            bottom: 12,
          ),
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              Icon(icon, color: Sas4Style.accent, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Wrap(
                  spacing: 16,
                  runSpacing: 3,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    AppText(
                      title,
                      style: const TextStyle(
                        color: Sas4Style.ink,
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (summary != null)
                      Text(
                        summary!,
                        style: const TextStyle(
                          color: Sas4Style.muted,
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              ),
              IconButtonTheme(
                data: IconButtonThemeData(
                  style: IconButton.styleFrom(
                    foregroundColor: Sas4Style.ink,
                    disabledForegroundColor: Sas4Style.muted,
                    iconSize: 19,
                  ),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: actions),
              ),
            ],
          ),
        ),
        Padding(padding: padding, child: child),
      ],
    ),
  );
}

class Sas4Table extends StatefulWidget {
  const Sas4Table({super.key, required this.child});
  final Widget child;
  @override
  State<Sas4Table> createState() => _Sas4TableState();
}

class _Sas4TableState extends State<Sas4Table> {
  final controller = ScrollController();
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        border: Border.all(color: Sas4Style.border),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Scrollbar(
        controller: controller,
        thumbVisibility: true,
        interactive: true,
        child: SingleChildScrollView(
          controller: controller,
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: (constraints.maxWidth - 2).clamp(0, double.infinity),
            ),
            child: widget.child,
          ),
        ),
      ),
    ),
  );
}

class Sas4Toolbar extends StatelessWidget {
  const Sas4Toolbar({
    super.key,
    this.actions = const [],
    required this.filters,
  });
  final List<Widget> actions, filters;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final filterRow = Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: filters,
      );
      final actionRow = Wrap(spacing: 8, runSpacing: 8, children: actions);
      return constraints.maxWidth >= 850
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                actionRow,
                const SizedBox(width: 16),
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: filterRow,
                  ),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (actions.isNotEmpty) ...[
                  actionRow,
                  const SizedBox(height: 10),
                ],
                filterRow,
              ],
            );
    },
  );
}

class Sas4Metric extends StatelessWidget {
  const Sas4Metric({
    super.key,
    required this.label,
    required this.value,
    required this.note,
    required this.icon,
    required this.color,
  });
  final String label, value, note;
  final IconData icon;
  final Color color;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final compact = box.maxWidth < 210;
      final number = FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Text(
          value,
          style: const TextStyle(
            color: Sas4Style.ink,
            fontSize: 30,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
      final labelWidget = AppText(
        label,
        style: const TextStyle(
          color: Sas4Style.muted,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      );
      return Container(
        padding: EdgeInsets.all(compact ? 14 : 18),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: Sas4Style.border),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (compact) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, color: color, size: 18),
                  const SizedBox(width: 8),
                  Expanded(child: labelWidget),
                ],
              ),
              const SizedBox(height: 12),
              number,
            ] else
              Row(
                children: [
                  Container(
                    width: 50,
                    height: 56,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: .09),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(icon, color: color, size: 28),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        labelWidget,
                        const SizedBox(height: 6),
                        number,
                      ],
                    ),
                  ),
                ],
              ),
            if (note.isNotEmpty) ...[
              const SizedBox(height: 12),
              AppText(
                note,
                style: const TextStyle(color: Sas4Style.muted, fontSize: 11),
              ),
            ],
          ],
        ),
      );
    },
  );
}

class Sas4StatusLegend extends StatelessWidget {
  const Sas4StatusLegend({super.key});
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 16,
    runSpacing: 8,
    children: [
      for (final item in const [
        ('Active', Color(0xff27934a)),
        ('Online', Color(0xff168ac0)),
        ('Expired', Color(0xffbb7100)),
        ('Disabled', Color(0xffd33d43)),
      ])
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 10, height: 10, color: item.$2),
            const SizedBox(width: 6),
            AppText(
              item.$1,
              style: const TextStyle(fontSize: 12, color: Sas4Style.muted),
            ),
          ],
        ),
    ],
  );
}
