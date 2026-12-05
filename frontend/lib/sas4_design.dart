import 'package:flutter/material.dart';
import 'app_language.dart';

/// The classic SAS4 portal palette is scoped to ISP Card, including its dialogs.
abstract final class Sas4Style {
  static const canvas = Color(0xffe4e5e6);
  static const header = Color(0xff354047);
  static const accent = Color(0xff0085a3);
  static const border = Color(0xffd8dde2);
  static const ink = Color(0xff263238);
  static const muted = Color(0xff596970);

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
      borderRadius: BorderRadius.circular(2),
    );
    final button = ButtonStyle(
      shape: WidgetStatePropertyAll(shape),
      minimumSize: const WidgetStatePropertyAll(Size(36, 38)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      ),
      textStyle: const WidgetStatePropertyAll(
        TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
      ),
    );
    return base.copyWith(
      scaffoldBackgroundColor: canvas,
      dividerColor: border,
      appBarTheme: const AppBarTheme(
        backgroundColor: header,
        foregroundColor: Colors.white,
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
          borderRadius: BorderRadius.circular(2),
          borderSide: const BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(2),
          borderSide: const BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(2),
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
        selectedColor: const Color(0xffd7f0f6),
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
        headingRowColor: WidgetStatePropertyAll(Color(0xfff5f6f7)),
        headingTextStyle: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: ink,
        ),
        dataTextStyle: TextStyle(fontSize: 13, color: ink),
        headingRowHeight: 42,
        dataRowMinHeight: 40,
        dataRowMaxHeight: 56,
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
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          color: Sas4Style.header,
          padding: const EdgeInsetsDirectional.only(
            start: 16,
            end: 6,
            top: 5,
            bottom: 5,
          ),
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              Icon(icon, color: Colors.white, size: 18),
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
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (summary != null)
                      Text(
                        summary!,
                        style: const TextStyle(
                          color: Color(0xffdde5e9),
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              ),
              IconButtonTheme(
                data: IconButtonThemeData(
                  style: IconButton.styleFrom(
                    foregroundColor: Colors.white,
                    disabledForegroundColor: Colors.white38,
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
      decoration: BoxDecoration(border: Border.all(color: Sas4Style.border)),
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
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: Sas4Style.border),
      borderRadius: BorderRadius.circular(2),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(height: 4, color: color),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppText(
                      label,
                      style: const TextStyle(
                        color: Sas4Style.muted,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 6),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        value,
                        style: const TextStyle(
                          color: Sas4Style.ink,
                          fontSize: 28,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Container(
                padding: const EdgeInsets.all(10),
                color: color.withValues(alpha: .1),
                child: Icon(icon, color: color, size: 26),
              ),
            ],
          ),
        ),
        Container(
          color: const Color(0xfff5f6f7),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: AppText(
            note,
            style: const TextStyle(color: Sas4Style.muted, fontSize: 11),
          ),
        ),
      ],
    ),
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
