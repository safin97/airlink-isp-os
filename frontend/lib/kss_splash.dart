import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'app_language.dart';
import 'kss_design.dart';

/// The KSS opening ad ("reklam"): it plays for five seconds when KSS opens,
/// while the KSS home loads underneath. A tap skips it.
///
/// There are ten designs. [kssSplashDesign] is the one KSS shows; any of them
/// can be tried with /KSS?splash=1 … /KSS?splash=10, and all of them seen side
/// by side with /KSS?splash=all.
const kssSplashDesign = 10;
const kssSplashSeconds = 5;

const kssSplashNames = [
  'Midnight Glow',
  'Sunrise Yellow',
  'Kurdistan Flag',
  'Kurdistan Hero',
  'Service Grid',
  'Blue Wave',
  'Service Orbit',
  'Clean White',
  'Transport Promo',
  'Split Reveal',
];

/// Words the opening ad needs, as [Badini, Sorani, Arabic].
const _words = {
  'All your services in one app': [
    'هەمی خزمەتگوزاریێن تە د ئێک ئەپێدا',
    'هەموو خزمەتگوزارییەکانت لە یەک ئەپدا',
    'كل خدماتك في تطبيق واحد',
  ],
  'Taxi': ['تەکسی', 'تاکسی', 'تاكسي'],
  'Bus': ['پاس', 'پاس', 'حافلة'],
  'Wallet': ['جزدان', 'جزدان', 'المحفظة'],
  'Flights': ['گەشت', 'گەشت', 'رحلات'],
  'Internet': ['ئینتەرنێت', 'ئینتەرنێت', 'الإنترنت'],
  'Delivery': ['گەهاندن', 'گەیاندن', 'توصيل'],
  'Skip': ['دەرباز بکە', 'تێپەڕاندن', 'تخطي'],
};

String _say(String text) {
  final row = _words[text];
  if (row == null) return tr(text);
  return switch (appLanguage.value) {
    AppLanguage.english => text,
    AppLanguage.badini => row[0],
    AppLanguage.sorani => row[1],
    _ => row[2],
  };
}

/// The design number asked for in the address, if any: 1–10, or 0 for "all".
int? kssSplashPreview(Uri uri) {
  final value = uri.queryParameters['splash'];
  if (value == null) return null;
  if (value == 'all') return 0;
  final number = int.tryParse(value);
  return number != null && number >= 1 && number <= 10 ? number : null;
}

/// Shows the opening ad over [child] for [seconds], then fades it away.
class KssSplashGate extends StatefulWidget {
  const KssSplashGate({
    super.key,
    required this.child,
    this.design = kssSplashDesign,
    this.seconds = kssSplashSeconds,
  });
  final Widget child;
  final int design, seconds;

  @override
  State<KssSplashGate> createState() => _KssSplashGateState();
}

class _KssSplashGateState extends State<KssSplashGate>
    with SingleTickerProviderStateMixin {
  late final clock = AnimationController(
    vsync: this,
    duration: Duration(seconds: widget.seconds),
  );
  bool showing = true, leaving = false;

  @override
  void initState() {
    super.initState();
    clock.addStatusListener((status) {
      if (status == AnimationStatus.completed) close();
    });
    clock.forward();
  }

  void close() {
    if (leaving || !mounted) return;
    setState(() => leaving = true);
  }

  @override
  void dispose() {
    clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (showing)
          AnimatedOpacity(
            opacity: leaving ? 0 : 1,
            duration: const Duration(milliseconds: 350),
            onEnd: () {
              if (leaving && mounted) setState(() => showing = false);
            },
            child: IgnorePointer(
              ignoring: leaving,
              child: MediaQuery.fromView(
                view: View.of(context),
                child: GestureDetector(
                  key: const ValueKey('kss-splash'),
                  behavior: HitTestBehavior.opaque,
                  onTap: close,
                  child: KssSplash(design: widget.design, progress: clock),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// /KSS?splash=all: every design side by side, so the owner can choose one.
class KssSplashGallery extends StatefulWidget {
  const KssSplashGallery({super.key});
  @override
  State<KssSplashGallery> createState() => _KssSplashGalleryState();
}

class _KssSplashGalleryState extends State<KssSplashGallery>
    with SingleTickerProviderStateMixin {
  late final clock = AnimationController(
    vsync: this,
    duration: const Duration(seconds: kssSplashSeconds),
  )..repeat();

  @override
  void dispose() {
    clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MediaQuery.fromView(
    view: View.of(context),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: Material(
        color: const Color(0xff0b1220),
        child: LayoutBuilder(
          builder: (context, box) {
            final columns = (box.maxWidth / 260).floor().clamp(2, 5);
            return GridView.builder(
              padding: const EdgeInsets.all(20),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                mainAxisSpacing: 20,
                crossAxisSpacing: 20,
                childAspectRatio: 9 / 18,
              ),
              itemCount: 10,
              itemBuilder: (context, i) => Column(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(22),
                      child: KssSplash(design: i + 1, progress: clock),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${i + 1}. ${kssSplashNames[i]}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    ),
  );
}

/// One opening ad design. [progress] runs from 0 to 1 over the five seconds.
class KssSplash extends StatelessWidget {
  const KssSplash({super.key, required this.design, required this.progress});
  final int design;
  final Animation<double> progress;

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: DefaultTextStyle(
      style: Theme.of(
        context,
      ).textTheme.bodyMedium!.copyWith(color: Colors.white),
      child: AnimatedBuilder(
        animation: progress,
        builder: (context, _) {
          final t = progress.value;
          return LayoutBuilder(
            builder: (context, box) {
              final s = _Stage(t, box.biggest);
              return Directionality(
                textDirection: appLanguage.value.rtl
                    ? TextDirection.rtl
                    : TextDirection.ltr,
                child: switch (design) {
                  2 => _sunrise(s),
                  3 => _flag(s),
                  4 => _hero(s),
                  5 => _grid(s),
                  6 => _wave(s),
                  7 => _orbit(s),
                  8 => _white(s),
                  9 => _transport(s),
                  10 => _split(s),
                  _ => _midnight(s),
                },
              );
            },
          );
        },
      ),
    ),
  );
}

/// The time and size every design is drawn for.
class _Stage {
  _Stage(this.t, this.size);
  final double t;
  final Size size;
  double get unit => math.min(size.width, size.height * .6);

  /// 0→1 between [from] and [to] seconds-fractions, eased.
  double at(double from, double to, [Curve curve = Curves.easeOutCubic]) =>
      curve.transform(((t - from) / (to - from)).clamp(0.0, 1.0));
}

// Shared pieces ----------------------------------------------------------------

Widget _wordmark(
  double unit, {
  Color color = Colors.white,
  Color mark = kssYellow,
  bool tagline = true,
  Color? taglineColor,
}) => Column(
  mainAxisSize: MainAxisSize.min,
  children: [
    Row(
      mainAxisSize: MainAxisSize.min,
      textDirection: TextDirection.ltr,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        CustomPaint(
          size: Size(unit * .16, unit * .21),
          painter: _MarkPainter(mark),
        ),
        SizedBox(width: unit * .02),
        Text(
          'KSS',
          textDirection: TextDirection.ltr,
          style: TextStyle(
            fontSize: unit * .2,
            fontWeight: FontWeight.w900,
            fontStyle: FontStyle.italic,
            letterSpacing: -unit * .006,
            height: 1,
            color: color,
          ),
        ),
      ],
    ),
    if (tagline) ...[
      SizedBox(height: unit * .03),
      Text(
        tr('Kurdistan Smart Services'),
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: unit * .048,
          letterSpacing: unit * .002,
          fontWeight: FontWeight.w500,
          color: taglineColor ?? color.withValues(alpha: .85),
        ),
      ),
    ],
  ],
);

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.color);
  final Color color;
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
    canvas.drawPath(p, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.color != color;
}

/// Fades in and rises by [rise] as [v] goes 0→1.
Widget _rise(double v, Widget child, {double rise = 24}) => Opacity(
  opacity: v.clamp(0.0, 1.0),
  child: Transform.translate(offset: Offset(0, (1 - v) * rise), child: child),
);

/// The time bar along the bottom.
Widget _timeBar(_Stage s, Color color, {Color? track}) => Positioned(
  left: s.size.width * .3,
  right: s.size.width * .3,
  bottom: s.size.height * .07,
  child: ClipRRect(
    borderRadius: BorderRadius.circular(4),
    child: LinearProgressIndicator(
      value: s.t,
      minHeight: 4,
      color: color,
      backgroundColor: track ?? color.withValues(alpha: .2),
    ),
  ),
);

Widget _skip(_Stage s, Color color) => PositionedDirectional(
  top: s.size.height * .04 + 8,
  end: 16,
  child: Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .14),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('${_say('Skip')}  ', style: TextStyle(color: color, fontSize: 13)),
        Text(
          '${(kssSplashSeconds * (1 - s.t)).ceil().clamp(1, kssSplashSeconds)}',
          style: TextStyle(
            color: color,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
  ),
);

const _services = [
  ('Taxi', Icons.local_taxi_rounded, Color(0xffffc21a)),
  ('Bus', Icons.directions_bus_rounded, Color(0xff2bb673)),
  ('Wallet', Icons.account_balance_wallet_rounded, Color(0xff0066ff)),
  ('Flights', Icons.flight_rounded, Color(0xff7a5cff)),
  ('Internet', Icons.wifi_rounded, Color(0xff00a8c8)),
  ('Delivery', Icons.delivery_dining_rounded, Color(0xffff6b4a)),
];

// 1. Midnight Glow -------------------------------------------------------------

Widget _midnight(_Stage s) {
  final logo = s.at(0, .35, Curves.easeOutBack);
  final glow = s.at(0, .6);
  return Stack(
    fit: StackFit.expand,
    children: [
      DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            radius: .5 + glow * .5,
            colors: const [Color(0xff173a6e), kssMidnight],
          ),
        ),
      ),
      Center(
        child: Container(
          width: s.unit * (.5 + glow * .5),
          height: s.unit * (.5 + glow * .5),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [
                kssYellow.withValues(alpha: .22 * glow),
                kssYellow.withValues(alpha: 0),
              ],
            ),
          ),
        ),
      ),
      Center(
        child: Transform.scale(
          scale: .6 + .4 * logo,
          child: Opacity(
            opacity: s.at(0, .2),
            child: _wordmark(s.unit, tagline: false),
          ),
        ),
      ),
      Align(
        alignment: const Alignment(0, .32),
        child: _rise(
          s.at(.3, .55),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                tr('Kurdistan Smart Services'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: s.unit * .055,
                  fontWeight: FontWeight.w600,
                ),
              ),
              SizedBox(height: s.unit * .02),
              Text(
                _say('All your services in one app'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: s.unit * .04, color: kssGlassMuted),
              ),
            ],
          ),
        ),
      ),
      _timeBar(s, kssYellow),
      _skip(s, Colors.white),
    ],
  );
}

// 2. Sunrise Yellow ------------------------------------------------------------

Widget _sunrise(_Stage s) {
  final reveal = s.at(0, .4, Curves.easeInOutCubic);
  final diagonal = math.sqrt(
    s.size.width * s.size.width + s.size.height * s.size.height,
  );
  return Stack(
    fit: StackFit.expand,
    children: [
      const ColoredBox(color: kssNavy),
      OverflowBox(
        maxWidth: double.infinity,
        maxHeight: double.infinity,
        child: Container(
          width: diagonal * reveal,
          height: diagonal * reveal,
          decoration: const BoxDecoration(
            color: kssYellow,
            shape: BoxShape.circle,
          ),
        ),
      ),
      Center(
        child: _rise(
          s.at(.25, .5),
          _wordmark(s.unit, color: kssNavy, mark: kssNavy),
          rise: 30,
        ),
      ),
      Align(
        alignment: const Alignment(0, .45),
        child: _rise(
          s.at(.45, .7),
          Container(
            padding: EdgeInsets.symmetric(
              horizontal: s.unit * .06,
              vertical: s.unit * .025,
            ),
            decoration: BoxDecoration(
              color: kssNavy,
              borderRadius: BorderRadius.circular(40),
            ),
            child: Text(
              _say('All your services in one app'),
              style: TextStyle(
                fontSize: s.unit * .04,
                fontWeight: FontWeight.w600,
                color: kssYellow,
              ),
            ),
          ),
        ),
      ),
      _timeBar(s, kssNavy),
      _skip(s, kssNavy),
    ],
  );
}

// 3. Kurdistan Flag ------------------------------------------------------------

Widget _flag(_Stage s) {
  const bands = [Color(0xffec3343), Colors.white, Color(0xff19a360)];
  final sun = s.at(.2, .55, Curves.easeOutBack);
  return Stack(
    fit: StackFit.expand,
    children: [
      Column(
        children: [
          for (var i = 0; i < 3; i++)
            Expanded(
              child: Align(
                alignment: i.isEven
                    ? Alignment.centerLeft
                    : Alignment.centerRight,
                child: FractionallySizedBox(
                  widthFactor: s.at(i * .06, .3 + i * .06, Curves.easeOutCubic),
                  heightFactor: 1,
                  child: ColoredBox(color: bands[i]),
                ),
              ),
            ),
        ],
      ),
      Center(
        child: Transform.rotate(
          angle: s.t * math.pi * .6,
          child: Transform.scale(
            scale: sun,
            child: CustomPaint(
              size: Size.square(s.unit * .62),
              painter: _SunPainter(),
            ),
          ),
        ),
      ),
      Center(
        child: Opacity(
          opacity: s.at(.45, .65),
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: s.unit * .06,
              vertical: s.unit * .04,
            ),
            decoration: BoxDecoration(
              color: kssNavy.withValues(alpha: .92),
              borderRadius: BorderRadius.circular(s.unit * .06),
            ),
            child: _wordmark(s.unit * .8),
          ),
        ),
      ),
      _timeBar(s, kssNavy, track: Colors.white.withValues(alpha: .6)),
      _skip(s, kssNavy),
    ],
  );
}

class _SunPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    final center = s.center(Offset.zero), path = Path();
    for (var i = 0; i < 42; i++) {
      final angle = -math.pi / 2 + i * math.pi / 21;
      final r = i.isEven ? s.width / 2 : s.width * .32;
      final p = center + Offset(math.cos(angle) * r, math.sin(angle) * r);
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(path..close(), Paint()..color = kssYellow);
  }

  @override
  bool shouldRepaint(_SunPainter old) => false;
}

// 4. Kurdistan Hero ------------------------------------------------------------

Widget _hero(_Stage s) => Stack(
  fit: StackFit.expand,
  children: [
    const ColoredBox(color: kssNavy),
    Transform.scale(
      scale: 1.18 - s.t * .14,
      child: Image.asset(
        'assets/kss/kurdistan-hero.png',
        fit: BoxFit.cover,
        cacheWidth: 1400,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
    ),
    const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [0, .45, 1],
          colors: [Color(0x55062653), Color(0x22062653), Color(0xf2062653)],
        ),
      ),
    ),
    Align(
      alignment: const Alignment(0, .5),
      child: _rise(s.at(.1, .4), _wordmark(s.unit), rise: 40),
    ),
    Align(
      alignment: const Alignment(0, .72),
      child: _rise(
        s.at(.35, .6),
        Text(
          _say('All your services in one app'),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: s.unit * .045,
            color: Colors.white.withValues(alpha: .9),
          ),
        ),
      ),
    ),
    _timeBar(s, kssYellow),
    _skip(s, Colors.white),
  ],
);

// 5. Service Grid --------------------------------------------------------------

Widget _grid(_Stage s) {
  final tile = s.unit * .2;
  return Stack(
    fit: StackFit.expand,
    children: [
      const ColoredBox(color: kssBackground),
      Align(
        alignment: const Alignment(0, -.35),
        child: SizedBox(
          width: tile * 4 + s.unit * .09,
          child: Wrap(
            spacing: s.unit * .03,
            runSpacing: s.unit * .03,
            children: [
              for (var i = 0; i < 12; i++)
                Transform.scale(
                  scale: s.at(i * .025, .2 + i * .025, Curves.easeOutBack),
                  child: KssIllustration(i, size: tile),
                ),
            ],
          ),
        ),
      ),
      Align(
        alignment: const Alignment(0, .5),
        child: _rise(
          s.at(.4, .6),
          _wordmark(
            s.unit * .85,
            color: kssNavy,
            mark: kssBlue,
            taglineColor: const Color(0xff5b6b86),
          ),
        ),
      ),
      _timeBar(s, kssBlue),
      _skip(s, kssNavy),
    ],
  );
}

// 6. Blue Wave -----------------------------------------------------------------

Widget _wave(_Stage s) => Stack(
  fit: StackFit.expand,
  children: [
    const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [kssBlue, Color(0xff0a3fa8), kssNavy],
        ),
      ),
    ),
    CustomPaint(painter: _WavePainter(s.t, s.at(0, .5))),
    Align(
      alignment: const Alignment(0, -.2),
      child: Transform.scale(
        scale: .8 + .2 * s.at(.1, .4, Curves.easeOutBack),
        child: Opacity(opacity: s.at(.1, .3), child: _wordmark(s.unit)),
      ),
    ),
    Align(
      alignment: const Alignment(0, .55),
      child: _rise(
        s.at(.4, .6),
        Text(
          _say('All your services in one app'),
          style: TextStyle(
            fontSize: s.unit * .045,
            fontWeight: FontWeight.w600,
            color: kssNavy,
          ),
        ),
      ),
    ),
    _timeBar(s, kssNavy, track: Colors.white.withValues(alpha: .5)),
    _skip(s, Colors.white),
  ],
);

class _WavePainter extends CustomPainter {
  _WavePainter(this.t, this.rise);
  final double t, rise;
  @override
  void paint(Canvas canvas, Size size) {
    const colors = [Color(0x33ffffff), Color(0x6677b1ff), kssYellow];
    for (var layer = 0; layer < 3; layer++) {
      final level = size.height * (1.02 - rise * (.42 - layer * .05));
      final amp = size.height * (.03 - layer * .006);
      final phase = t * math.pi * 2 * (1 + layer * .5) + layer;
      final path = Path()..moveTo(0, size.height);
      for (var x = 0.0; x <= size.width; x += 6) {
        path.lineTo(
          x,
          level + math.sin(x / size.width * math.pi * 2 + phase) * amp,
        );
      }
      path
        ..lineTo(size.width, size.height)
        ..close();
      canvas.drawPath(path, Paint()..color = colors[layer]);
    }
  }

  @override
  bool shouldRepaint(_WavePainter old) => old.t != t || old.rise != rise;
}

// 7. Service Orbit -------------------------------------------------------------

Widget _orbit(_Stage s) {
  final radius = s.unit * .38;
  final spin = s.t * math.pi * .8;
  return Stack(
    fit: StackFit.expand,
    children: [
      const ColoredBox(color: kssMidnight),
      Center(
        child: Container(
          width: radius * 2,
          height: radius * 2,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: Colors.white.withValues(alpha: .12 * s.at(0, .3)),
              width: 1.5,
            ),
          ),
        ),
      ),
      for (var i = 0; i < _services.length; i++)
        Builder(
          builder: (_) {
            final (name, icon, color) = _services[i];
            final show = s.at(.05 + i * .05, .3 + i * .05, Curves.easeOutBack);
            final angle = -math.pi / 2 + i * math.pi * 2 / 6 + spin;
            final r = radius * show;
            return Center(
              child: Transform.translate(
                offset: Offset(math.cos(angle) * r, math.sin(angle) * r),
                child: Opacity(
                  opacity: show.clamp(0.0, 1.0),
                  child: Container(
                    width: s.unit * .15,
                    height: s.unit * .15,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: color.withValues(alpha: .45),
                          blurRadius: 16,
                        ),
                      ],
                    ),
                    child: Icon(
                      icon,
                      color: Colors.white,
                      size: s.unit * .075,
                      semanticLabel: _say(name),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      Center(
        child: Transform.scale(
          scale: .5 + .5 * s.at(0, .3, Curves.easeOutBack),
          child: _wordmark(s.unit * .62, tagline: false),
        ),
      ),
      Align(
        alignment: const Alignment(0, .6),
        child: _rise(
          s.at(.45, .65),
          Text(
            tr('Kurdistan Smart Services'),
            style: TextStyle(
              fontSize: s.unit * .05,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
      _timeBar(s, kssYellow),
      _skip(s, Colors.white),
    ],
  );
}

// 8. Clean White ---------------------------------------------------------------

Widget _white(_Stage s) {
  const letters = ['K', 'S', 'S'];
  return Stack(
    fit: StackFit.expand,
    children: [
      const ColoredBox(color: Colors.white),
      Align(
        alignment: const Alignment(0, -.1),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              textDirection: TextDirection.ltr,
              children: [
                for (var i = 0; i < 3; i++)
                  _rise(
                    s.at(i * .1, .2 + i * .1, Curves.easeOutBack),
                    Text(
                      letters[i],
                      style: TextStyle(
                        fontSize: s.unit * .3,
                        fontWeight: FontWeight.w900,
                        color: kssNavy,
                        height: 1,
                      ),
                    ),
                    rise: -s.unit * .15,
                  ),
              ],
            ),
            SizedBox(height: s.unit * .03),
            Container(
              width: s.unit * .5 * s.at(.35, .6),
              height: 4,
              decoration: BoxDecoration(
                color: kssYellow,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            SizedBox(height: s.unit * .04),
            _rise(
              s.at(.5, .7),
              Text(
                tr('Kurdistan Smart Services'),
                style: TextStyle(
                  fontSize: s.unit * .05,
                  color: kssNavy,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            SizedBox(height: s.unit * .015),
            _rise(
              s.at(.6, .8),
              Text(
                _say('All your services in one app'),
                style: TextStyle(
                  fontSize: s.unit * .038,
                  color: const Color(0xff5b6b86),
                ),
              ),
            ),
          ],
        ),
      ),
      _timeBar(s, kssNavy, track: const Color(0xffe9eef8)),
      _skip(s, kssNavy),
    ],
  );
}

// 9. Transport Promo -----------------------------------------------------------

Widget _transport(_Stage s) => Stack(
  fit: StackFit.expand,
  children: [
    const ColoredBox(color: kssNavy),
    Transform.translate(
      offset: Offset(s.size.width * .04 * (1 - s.t), 0),
      child: Transform.scale(
        scale: 1.1,
        child: Image.asset(
          'assets/kss/transport-promo.png',
          fit: BoxFit.cover,
          cacheWidth: 1400,
          excludeFromSemantics: true,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
      ),
    ),
    const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [0, .5, 1],
          colors: [Color(0x00062653), Color(0x44062653), Color(0xee062653)],
        ),
      ),
    ),
    PositionedDirectional(
      start: 24,
      top: s.size.height * .04 + 8,
      child: Opacity(
        opacity: s.at(0, .2),
        child: _wordmark(s.unit * .5, tagline: false),
      ),
    ),
    Positioned(
      left: 20,
      right: 20,
      bottom: s.size.height * .13,
      child: Transform.translate(
        offset: Offset(0, s.size.height * .3 * (1 - s.at(.15, .45))),
        child: Container(
          padding: EdgeInsets.all(s.unit * .05),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _say('All your services in one app'),
                style: TextStyle(
                  fontSize: s.unit * .055,
                  fontWeight: FontWeight.w800,
                  color: kssNavy,
                ),
              ),
              SizedBox(height: s.unit * .04),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (var i = 0; i < 4; i++)
                    Opacity(
                      opacity: s.at(.4 + i * .06, .55 + i * .06),
                      child: Column(
                        children: [
                          Container(
                            width: s.unit * .13,
                            height: s.unit * .13,
                            decoration: BoxDecoration(
                              color: _services[i].$3.withValues(alpha: .15),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Icon(
                              _services[i].$2,
                              color: _services[i].$3,
                              size: s.unit * .07,
                            ),
                          ),
                          SizedBox(height: s.unit * .015),
                          Text(
                            _say(_services[i].$1),
                            style: TextStyle(
                              fontSize: s.unit * .035,
                              color: kssNavy,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
    _timeBar(s, kssYellow),
    _skip(s, Colors.white),
  ],
);

// 10. Split Reveal -------------------------------------------------------------

Widget _split(_Stage s) {
  final open = s.at(.15, .45, Curves.easeInOutCubic);
  final half = s.size.height / 2;
  return Stack(
    fit: StackFit.expand,
    children: [
      const ColoredBox(color: kssMidnight),
      Center(
        child: Transform.scale(
          scale: .85 + .15 * s.at(.3, .6, Curves.easeOutBack),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _wordmark(s.unit),
              SizedBox(height: s.unit * .06),
              Opacity(
                opacity: s.at(.5, .7),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: s.unit * .025,
                  runSpacing: s.unit * .025,
                  children: [
                    for (final (name, icon, color) in _services)
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: s.unit * .03,
                          vertical: s.unit * .015,
                        ),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: .18),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(icon, size: s.unit * .04, color: color),
                            SizedBox(width: s.unit * .012),
                            Text(
                              _say(name),
                              style: TextStyle(fontSize: s.unit * .035),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      Positioned(
        left: 0,
        right: 0,
        top: -half * open,
        height: half,
        child: ColoredBox(
          color: kssYellow,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: CustomPaint(
              size: Size(s.unit * .16, s.unit * .105),
              painter: _HalfMark(top: true),
            ),
          ),
        ),
      ),
      Positioned(
        left: 0,
        right: 0,
        bottom: -half * open,
        height: half,
        child: ColoredBox(
          color: kssNavy,
          child: Align(
            alignment: Alignment.topCenter,
            child: CustomPaint(
              size: Size(s.unit * .16, s.unit * .105),
              painter: _HalfMark(top: false),
            ),
          ),
        ),
      ),
      _timeBar(s, kssYellow),
      _skip(s, Colors.white),
    ],
  );
}

/// One half of the KSS mark, drawn on each closing panel.
class _HalfMark extends CustomPainter {
  _HalfMark({required this.top});
  final bool top;
  @override
  void paint(Canvas canvas, Size size) {
    final full = Size(size.width, size.height * 2);
    canvas.save();
    if (!top) canvas.translate(0, -size.height);
    canvas.clipRect(
      Rect.fromLTWH(0, top ? 0 : size.height, size.width, size.height),
    );
    _MarkPainter(top ? kssNavy : kssYellow).paint(canvas, full);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_HalfMark old) => old.top != top;
}
