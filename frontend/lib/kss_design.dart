import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:zos/zos.dart';
import 'app_language.dart';
import 'api.dart';

const kssNavy = Color(0xff062653);
const kssBlue = Color(0xff0066ff);
const kssYellow = Color(0xffffd000);
const kssBackground = Color(0xfff5f7fb);

// Midnight Glass night colours; [KssGlass] picks these or the day ones.
const kssMidnight = Color(0xff07152a);
const kssGlass = Color(0xff10213d);
const kssGlassRaised = Color(0xff1b3358);
const kssGlassBar = Color(0xff0b1b33);
const kssGlassBorder = Color(0x17ffffff);
const kssGlassMuted = Color(0xffa9b8d0);
const kssGlassLabel = Color(0xffdbe4f2);

/// Midnight Glass colours for the KSS home and its navigation: Night (the
/// original dark look) or Day, following the app's Light/Dark setting.
class KssGlass {
  const KssGlass({
    required this.background,
    required this.glass,
    required this.raised,
    required this.bar,
    required this.border,
    required this.muted,
    required this.label,
    required this.text,
    required this.active,
    required this.yellow,
    required this.violet,
    required this.blue,
    required this.orange,
    required this.pink,
    required this.green,
  });
  final Color background, glass, raised, bar, border, muted, label, text;

  /// The selected tab, and accent tints strong enough for the background.
  final Color active, yellow, violet, blue, orange, pink, green;

  static const night = KssGlass(
    background: kssMidnight,
    glass: kssGlass,
    raised: kssGlassRaised,
    bar: kssGlassBar,
    border: kssGlassBorder,
    muted: kssGlassMuted,
    label: kssGlassLabel,
    text: Colors.white,
    active: kssYellow,
    yellow: kssYellow,
    violet: Color(0xffb9a4ff),
    blue: Color(0xff77b1ff),
    orange: Color(0xffff9f7a),
    pink: Color(0xffff8fb1),
    green: Color(0xff5fd39a),
  );

  static const day = KssGlass(
    background: kssBackground,
    glass: Colors.white,
    raised: Color(0xffe9eef8),
    bar: Colors.white,
    border: Color(0x1a062653),
    muted: Color(0xff5b6b86),
    label: Color(0xff2a3a55),
    text: Color(0xff0d1b33),
    active: kssBlue,
    yellow: Color(0xffb07d00),
    violet: Color(0xff6d50e0),
    blue: kssBlue,
    orange: Color(0xffd9561f),
    pink: Color(0xffcf3567),
    green: Color(0xff138a52),
  );

  static KssGlass of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? night : day;
}

ThemeData kssTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme =
      ColorScheme.fromSeed(seedColor: kssBlue, brightness: brightness).copyWith(
        primary: dark ? const Color(0xff77b1ff) : kssBlue,
        secondary: kssYellow,
        surface: dark ? const Color(0xff10213d) : Colors.white,
      );
  return zosTheme(brightness).copyWith(
    colorScheme: scheme,
    scaffoldBackgroundColor: dark ? const Color(0xff07152a) : kssBackground,
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      elevation: 0,
    ),
    cardTheme: CardThemeData(
      color: scheme.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dark ? const Color(0xff152b48) : const Color(0xfff1f5fc),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
      ),
    ),
  );
}

String kssWords(Object? value) {
  if (value is! Map) return '$value';
  final chosen = '${value[appLanguage.value.code] ?? ''}'.trim();
  return chosen.isEmpty ? '${value['en'] ?? ''}' : chosen;
}

Map<String, dynamic> kssMap(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : {};
List<Map<String, dynamic>> kssRows(Object? value) =>
    value is List ? value.map(kssMap).toList() : [];
String kssAmount(Object? value) {
  final raw = '${value ?? 0}'.split('.').first;
  return '${raw.replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+(?!\d))'), (m) => '${m[1]},')} IQD';
}

class KssCard extends StatelessWidget {
  const KssCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.onTap,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(22),
      boxShadow: [
        BoxShadow(
          color: kssNavy.withValues(alpha: .045),
          blurRadius: 20,
          offset: const Offset(0, 7),
        ),
      ],
    ),
    child: Material(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Padding(padding: padding, child: child),
      ),
    ),
  );
}

class KssLogo extends StatelessWidget {
  const KssLogo({super.key, this.small = false});
  final bool small;
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'KSS, Kurdistan Smart Services',
    child: ExcludeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CustomPaint(
            size: Size(small ? 26 : 36, small ? 35 : 46),
            painter: _KssMark(),
          ),
          const SizedBox(width: 4),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'KSS',
                style: TextStyle(
                  fontSize: small ? 29 : 37,
                  fontWeight: FontWeight.w900,
                  fontStyle: FontStyle.italic,
                  color: Colors.white,
                  height: 1,
                  letterSpacing: -1,
                ),
              ),
              if (!small)
                const Text(
                  'Kurdistan Smart Services',
                  style: TextStyle(fontSize: 9, color: Colors.white),
                ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _KssMark extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Path()
      ..moveTo(0, size.height * .85)
      ..quadraticBezierTo(size.width * .18, size.height * .08, size.width, 0)
      ..quadraticBezierTo(
        size.width * .43,
        size.height * .35,
        size.width * .42,
        size.height * .85,
      )
      ..close();
    canvas.drawPath(p, Paint()..color = kssYellow);
  }

  @override
  bool shouldRepaint(_KssMark oldDelegate) => false;
}

class KurdistanFlag extends StatelessWidget {
  const KurdistanFlag({super.key});
  @override
  Widget build(BuildContext context) => Semantics(
    label: tr('Kurdistan'),
    child: CustomPaint(size: const Size(34, 22), painter: _FlagPainter()),
  );
}

class _FlagPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    canvas.save();
    canvas.clipRRect(
      RRect.fromRectAndRadius(Offset.zero & s, const Radius.circular(3)),
    );
    for (var i = 0; i < 3; i++) {
      canvas.drawRect(
        Rect.fromLTWH(0, i * s.height / 3, s.width, s.height / 3),
        Paint()
          ..color = [
            const Color(0xffec3343),
            Colors.white,
            const Color(0xff19a360),
          ][i],
      );
    }
    final center = Offset(s.width / 2, s.height / 2), path = Path();
    for (var i = 0; i < 42; i++) {
      final angle = -math.pi / 2 + i * math.pi / 21;
      final r = i.isEven ? s.height * .28 : s.height * .17;
      final p = center + Offset(math.cos(angle) * r, math.sin(angle) * r);
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    path.close();
    canvas.drawPath(path, Paint()..color = kssYellow);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FlagPainter oldDelegate) => false;
}

/// One cached sprite sheet supplies all twelve matching 3D miniatures.
/// The grid is clipped by layout; the original generated asset is unchanged.
class KssIllustration extends StatelessWidget {
  const KssIllustration(this.index, {super.key, this.size = 62});
  final int index;
  final double size;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(size * .25),
      child: OverflowBox(
        maxWidth: size * 4,
        maxHeight: size * 3,
        alignment: Alignment(
          -1 + (index % 4) * 2 / 3,
          -1.0 + (index ~/ 4).clamp(0, 2),
        ),
        child: Image.asset(
          'assets/kss/service-atlas.png',
          width: size * 4,
          height: size * 3,
          fit: BoxFit.fill,
          excludeFromSemantics: true,
        ),
      ),
    ),
  );
}

class KssImage extends StatelessWidget {
  const KssImage(
    this.source, {
    super.key,
    this.fit = BoxFit.cover,
    this.width,
    this.height,
    this.fallback,
  });
  final String source;
  final BoxFit fit;
  final double? width, height;
  final Widget? fallback;
  @override
  Widget build(BuildContext context) => Image.network(
    source.startsWith('/') ? '${Api.base}$source' : source,
    width: width,
    height: height,
    fit: fit,
    cacheWidth: ((width ?? 800) * MediaQuery.devicePixelRatioOf(context))
        .clamp(64, 1600)
        .round(),
    errorBuilder: (_, _, _) =>
        fallback ?? const Icon(Icons.image_not_supported_outlined),
    loadingBuilder: (context, child, progress) => progress == null
        ? child
        : Container(
            width: width,
            height: height,
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
          ),
  );
}

/// Keeps transparent and wide logos readable without cropping their artwork.
class KssLogoImage extends StatelessWidget {
  const KssLogoImage(
    this.source, {
    super.key,
    required this.size,
    this.fallback = Icons.apps_rounded,
  });
  final String source;
  final double size;
  final IconData fallback;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    clipBehavior: Clip.antiAlias,
    padding: EdgeInsets.all(size * .08),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(size * .25),
    ),
    child: KssImage(
      source,
      width: size * .84,
      height: size * .84,
      fit: BoxFit.contain,
      fallback: Icon(fallback, color: kssNavy, size: size * .5),
    ),
  );
}

class KssPageBody extends StatelessWidget {
  const KssPageBody({
    super.key,
    required this.children,
    this.title,
    this.actions = const [],
  });
  final List<Widget> children, actions;
  final String? title;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(18, 20, 18, 30),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1120),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 20),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr(title!),
                        style: const TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    ...actions,
                  ],
                ),
              ),
            ...children,
          ],
        ),
      ),
    ),
  );
}

class KssEmpty extends StatelessWidget {
  const KssEmpty(
    this.message, {
    super.key,
    this.icon = Icons.inbox_outlined,
    this.retry,
  });
  final String message;
  final IconData icon;
  final VoidCallback? retry;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(28),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 42, color: Theme.of(context).colorScheme.primary),
        const SizedBox(height: 14),
        Text(tr(message), textAlign: TextAlign.center),
        if (retry != null)
          TextButton(onPressed: retry, child: Text(tr('Try again'))),
      ],
    ),
  );
}

class KssLoadingSkeleton extends StatefulWidget {
  const KssLoadingSkeleton({super.key});
  @override
  State<KssLoadingSkeleton> createState() => _KssLoadingSkeletonState();
}

class _KssLoadingSkeletonState extends State<KssLoadingSkeleton>
    with SingleTickerProviderStateMixin {
  late final animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      animation.stop();
    } else {
      animation.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: tr('Loading'),
    child: ColoredBox(
      color: kssBackground,
      child: SafeArea(
        child: SingleChildScrollView(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1120),
              child: AnimatedBuilder(
                animation: animation,
                builder: (context, _) {
                  Widget block(
                    double height, {
                    double? width,
                    bool navy = false,
                  }) => Container(
                    height: height,
                    width: width,
                    decoration: BoxDecoration(
                      color: navy
                          ? kssNavy
                          : Color.lerp(
                              const Color(0xffe0e7f2),
                              const Color(0xfff0f4fa),
                              animation.value,
                            ),
                      borderRadius: BorderRadius.circular(22),
                    ),
                  );
                  return Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      children: [
                        block(260, navy: true),
                        const SizedBox(height: 24),
                        LayoutBuilder(
                          builder: (context, box) => Wrap(
                            spacing: 16,
                            runSpacing: 16,
                            children: [
                              for (var i = 0; i < 12; i++)
                                block(90, width: (box.maxWidth - 48) / 4),
                            ],
                          ),
                        ),
                        const SizedBox(height: 24),
                        block(200),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
