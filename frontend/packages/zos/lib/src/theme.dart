import 'package:flutter/material.dart';

/// Semantic colours for phone screens, preserving the yellow taxi branding.
extension ZosAppearanceColors on BuildContext {
  bool get isTaxiu => Theme.of(this).extension<TaxiuStyle>() != null;
  bool get zosNight => Theme.of(this).brightness == Brightness.dark;
  Color get zosSurface => Theme.of(this).colorScheme.surface;
  Color get zosInk => Theme.of(this).colorScheme.onSurface;
  Color get zosMuted => zosNight ? const Color(0xFFB7C3CE) : ZosColors.muted;
  Color get zosLine => zosNight ? const Color(0xFF465361) : ZosColors.line;
  Color get zosGround => isTaxiu
      ? (zosNight ? const Color(0xff232323) : const Color(0xfff3f3f3))
      : zosNight
      ? const Color(0xFF101A26)
      : ZosColors.mapGround;
  Color get zosSelected => isTaxiu
      ? zosGround
      : zosNight
      ? const Color(0xFF393523)
      : const Color(0xFFFFF4D1);
}

/// Scoped to Taxiu. Other Transport and staff screens retain their own theme.
class TaxiuStyle extends ThemeExtension<TaxiuStyle> {
  const TaxiuStyle();
  @override
  TaxiuStyle copyWith() => this;
  @override
  TaxiuStyle lerp(covariant TaxiuStyle? other, double t) => this;
}

ThemeData taxiuTheme(Brightness brightness) {
  final night = brightness == Brightness.dark;
  final ink = night ? const Color(0xfff5f5f5) : const Color(0xff111111);
  final surface = night ? const Color(0xff141414) : Colors.white;
  final soft = night ? const Color(0xff252525) : const Color(0xfff3f3f3);
  final scheme =
      ColorScheme.fromSeed(
        seedColor: const Color(0xff252525),
        brightness: brightness,
      ).copyWith(
        primary: ink,
        onPrimary: surface,
        secondary: ink,
        onSecondary: surface,
        surface: surface,
        onSurface: ink,
        surfaceContainer: soft,
        secondaryContainer: soft,
        onSecondaryContainer: ink,
      );
  return ThemeData(
    colorScheme: scheme,
    extensions: const [TaxiuStyle()],
    scaffoldBackgroundColor: surface,
    dividerColor: night ? const Color(0xff363636) : const Color(0xffe6e6e6),
    appBarTheme: AppBarTheme(
      backgroundColor: surface,
      foregroundColor: ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 68,
      backgroundColor: surface,
      indicatorColor: soft,
      surfaceTintColor: Colors.transparent,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: soft,
      border: OutlineInputBorder(
        borderSide: BorderSide.none,
        borderRadius: BorderRadius.circular(12),
      ),
    ),
  );
}

ThemeData zosTheme(Brightness brightness) {
  final night = brightness == Brightness.dark;
  return ThemeData(
    brightness: brightness,
    colorScheme: ColorScheme.fromSeed(
      brightness: brightness,
      seedColor: ZosColors.yellow,
      primary: night ? ZosColors.yellow : ZosColors.black,
      onPrimary: night ? ZosColors.black : ZosColors.white,
      surface: night ? const Color(0xFF192532) : ZosColors.white,
      onSurface: night ? const Color(0xFFF1F5F9) : ZosColors.black,
    ),
    scaffoldBackgroundColor: night ? const Color(0xFF101A26) : ZosColors.white,
    dividerColor: night ? const Color(0xFF465361) : ZosColors.line,
  );
}

/// KSS colours from the design: yellow, black and white.
class ZosColors {
  static const yellow = Color(0xFFFFC21A);
  static const black = Color(0xFF14181B);
  static const white = Color(0xFFFFFFFF);
  static const panel = Color(0xFF2C3338);
  static const muted = Color(0xFF56616A);
  static const railText = Color(0xFFD5DBDF);
  static const line = Color(0xFFDDE3E6);
  static const mapGround = Color(0xFFE9EDEF);

  /// Stars: darker than the KSS yellow, so they show on white.
  static const starGold = Color(0xFFB98500);

  /// Bus lines: going to the final destination, and coming back.
  static const busGoing = Color(0xFF1F6FEB);
  static const busBack = Color(0xFFF07C12);
}

/// KSS project mark. Keep the widget API stable for existing app screens.
class ZosLogo extends StatelessWidget {
  const ZosLogo({super.key, this.size = 44});
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'KSS',
    image: true,
    child: ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: ZosColors.yellow,
          borderRadius: BorderRadius.circular(size * 10 / 44),
        ),
        child: Text(
          'K',
          textDirection: TextDirection.ltr,
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            color: ZosColors.black,
            fontSize: size * .64,
            fontWeight: FontWeight.w900,
            height: 1,
          ),
        ),
      ),
    ),
  );
}
