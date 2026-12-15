import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Locked pimpo brand palette.
class PimpoColors {
  PimpoColors._();

  static const Color teal = Color(0xFF00F0C8);
  static const Color mint = Color(0xFF02C39A);
  static const Color coral = Color(0xFFFF6B4A);
  static const Color warmCoral = Color(0xFFFF8A5B);
  static const Color frost = Color(0xFFF7FAFA);
  static const Color midnight = Color(0xFF0B131A);
  static const Color darkCard = Color(0xFF121E29);
  static const Color darkCardAlt = Color(0xFF172633);
  static const Color ink = Color(0xFF0E1B22);
  static const Color muted = Color(0xFF65767F);
  static const Color darkMuted = Color(0xFF8FA4B2);
  static const Color lightBorder = Color(0xFFE0EAEA);
  static const Color darkBorder = Color(0xFF203442);
  static const Color fieldLight = Color(0xFFF0F5F5);
  static const Color amber = Color(0xFFFFC857);
  static const Color sky = Color(0xFF5CC8FF);
  static const Color deepMintInk = Color(0xFF007D66);

  static const LinearGradient tealGradient = LinearGradient(
    colors: [teal, mint],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  static const LinearGradient coralGradient = LinearGradient(
    colors: [coral, warmCoral],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  static const LinearGradient brandGradient = LinearGradient(
    colors: [teal, coral],
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
  );
  static const LinearGradient brandDiagGradient = LinearGradient(
    colors: [teal, mint, warmCoral, coral],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}

ThemeData pimpoLightTheme() => _buildTheme(Brightness.light);
ThemeData pimpoDarkTheme() => _buildTheme(Brightness.dark);

ThemeData _buildTheme(Brightness brightness) {
  final bool dark = brightness == Brightness.dark;
  final Color ink = dark ? const Color(0xFFF1F7F7) : PimpoColors.ink;
  final Color surface = dark ? PimpoColors.midnight : PimpoColors.frost;
  final Color card = dark ? PimpoColors.darkCard : Colors.white;
  final Color line = dark ? PimpoColors.darkBorder : PimpoColors.lightBorder;

  final TextTheme textTheme = GoogleFonts.plusJakartaSansTextTheme()
      .apply(bodyColor: ink, displayColor: ink)
      .copyWith(
        bodyMedium: GoogleFonts.plusJakartaSans(
          fontSize: 14,
          height: 1.4,
          color: ink,
        ),
        labelLarge: GoogleFonts.plusJakartaSans(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: ink,
          letterSpacing: 0.1,
        ),
      );

  final ColorScheme scheme = ColorScheme.fromSeed(
    seedColor: PimpoColors.mint,
    brightness: brightness,
  ).copyWith(
    primary: PimpoColors.mint,
    onPrimary: PimpoColors.midnight,
    secondary: PimpoColors.coral,
    onSecondary: Colors.white,
    surface: surface,
    onSurface: ink,
    error: PimpoColors.coral,
    onError: Colors.white,
    outline: line,
    surfaceContainerHighest: card,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: surface,
    canvasColor: surface,
    textTheme: textTheme,
    dividerColor: line,
    splashColor: Colors.transparent,
    highlightColor: Colors.transparent,
    hoverColor: PimpoColors.teal.withValues(alpha: 0.06),
    visualDensity: VisualDensity.standard,
  );
}

/// Ambient design tokens resolved from the active (or locally forced) theme.
extension PimpoContext on BuildContext {
  bool get pDark => Theme.of(this).brightness == Brightness.dark;
  Color get pBg => pDark ? PimpoColors.midnight : PimpoColors.frost;
  Color get pCard => pDark ? PimpoColors.darkCard : Colors.white;
  Color get pCardAlt => pDark ? PimpoColors.darkCardAlt : PimpoColors.fieldLight;
  Color get pInk => pDark ? const Color(0xFFF1F7F7) : PimpoColors.ink;
  Color get pMuted => pDark ? PimpoColors.darkMuted : PimpoColors.muted;
  Color get pLine => pDark ? PimpoColors.darkBorder : PimpoColors.lightBorder;
  Color get pField => pDark ? const Color(0xFF0F1A23) : PimpoColors.fieldLight;
  Color get pAccent => pDark ? PimpoColors.teal : PimpoColors.deepMintInk;

  TextStyle pStyle({
    double size = 14,
    FontWeight weight = FontWeight.w500,
    Color? color,
    double? height,
    double? letterSpacing,
  }) {
    final TextStyle base =
        Theme.of(this).textTheme.bodyMedium ?? const TextStyle(fontFamily: 'sans-serif');
    return base.copyWith(
      fontSize: size,
      fontWeight: weight,
      color: color ?? pInk,
      height: height,
      letterSpacing: letterSpacing,
    );
  }
}

/// Tiny time formatting helpers used across modules.
String pimpoClock(DateTime time) {
  final String h = time.hour.toString().padLeft(2, '0');
  final String m = time.minute.toString().padLeft(2, '0');
  return '$h:$m';
}

String pimpoAgo(DateTime time, [DateTime? now]) {
  final int seconds = (now ?? DateTime.now()).difference(time).inSeconds;
  if (seconds < 10) return 'just now';
  if (seconds < 60) return '${seconds}s ago';
  if (seconds < 3600) return '${seconds ~/ 60}m ago';
  if (seconds < 86400) return '${seconds ~/ 3600}h ago';
  return '${seconds ~/ 86400}d ago';
}

String pimpoDuration(int seconds) {
  final int m = seconds ~/ 60;
  final int s = seconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}
