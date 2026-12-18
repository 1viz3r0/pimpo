import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Flat dark acid-lime palette for Pimpo v0.7.0.
class PimpoColors {
  PimpoColors._();

  // Core flat dark tokens.
  static const Color bg = Color(0xFF0C0E12);
  static const Color card = Color(0xFF141820);
  static const Color cardAlt = Color(0xFF1A2029);
  static const Color border = Color(0xFF242B38);
  static const Color field = Color(0xFF0F131A);
  static const Color lime = Color(0xFFC8FF3E);
  static const Color coral = Color(0xFFFF5A36);
  static const Color text = Color(0xFFF4F6F9);
  static const Color textMuted = Color(0xFF8C95A6);

  // Legacy aliases mapped onto the v0.7.0 tokens so every screen stays flat.
  static const Color teal = lime;
  static const Color mint = Color(0xFF6EE7A0);
  static const Color warmCoral = Color(0xFFFF7A5C);
  static const Color frost = text;
  static const Color midnight = bg;
  static const Color darkCard = card;
  static const Color darkCardAlt = cardAlt;
  static const Color ink = bg;
  static const Color muted = textMuted;
  static const Color darkMuted = textMuted;
  static const Color lightBorder = border;
  static const Color darkBorder = border;
  static const Color fieldLight = field;
  static const Color amber = Color(0xFFFFC857);
  static const Color sky = Color(0xFF7CC8FF);
  static const Color deepMintInk = bg;

  // Solid, flat gradients (no neon glow / glass).
  static const LinearGradient tealGradient = LinearGradient(
    colors: <Color>[lime, lime],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  static const LinearGradient coralGradient = LinearGradient(
    colors: <Color>[coral, coral],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  static const LinearGradient brandGradient = LinearGradient(
    colors: <Color>[lime, coral],
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
  );
  static const LinearGradient brandDiagGradient = LinearGradient(
    colors: <Color>[lime, coral],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}

ThemeData pimpoLightTheme() => _buildTheme();
ThemeData pimpoDarkTheme() => _buildTheme();

ThemeData _buildTheme() {
  const Color ink = PimpoColors.text;
  const Color surface = PimpoColors.bg;
  const Color card = PimpoColors.card;
  const Color line = PimpoColors.border;

  final TextTheme base = GoogleFonts.spaceGroteskTextTheme().apply(
    bodyColor: ink,
    displayColor: ink,
  );
  final TextTheme textTheme = base.copyWith(
    bodyMedium: GoogleFonts.spaceGrotesk(fontSize: 14, height: 1.4, color: ink),
    bodySmall: GoogleFonts.spaceGrotesk(fontSize: 12, height: 1.35, color: ink),
    labelLarge: GoogleFonts.spaceGrotesk(
      fontSize: 13,
      fontWeight: FontWeight.w700,
      color: ink,
      letterSpacing: 0.1,
    ),
  );

  const ColorScheme scheme = ColorScheme.dark(
    primary: PimpoColors.lime,
    onPrimary: PimpoColors.bg,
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
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: surface,
    canvasColor: surface,
    textTheme: textTheme,
    dividerColor: line,
    splashColor: Colors.transparent,
    highlightColor: Colors.transparent,
    hoverColor: PimpoColors.lime.withValues(alpha: 0.06),
    visualDensity: VisualDensity.standard,
  );
}

/// Flat dark design tokens resolved from the active theme.
extension PimpoContext on BuildContext {
  bool get pDark => true;
  Color get pBg => PimpoColors.bg;
  Color get pCard => PimpoColors.card;
  Color get pCardAlt => PimpoColors.cardAlt;
  Color get pInk => PimpoColors.text;
  Color get pMuted => PimpoColors.textMuted;
  Color get pLine => PimpoColors.border;
  Color get pField => PimpoColors.field;
  Color get pAccent => PimpoColors.lime;

  TextStyle pStyle({
    double size = 14,
    FontWeight weight = FontWeight.w500,
    Color? color,
    double? height,
    double? letterSpacing,
  }) {
    final TextStyle base =
        Theme.of(this).textTheme.bodyMedium ?? const TextStyle(fontFamily: 'SpaceGrotesk');
    return base.copyWith(
      fontSize: size,
      fontWeight: weight,
      color: color ?? pInk,
      height: height,
      letterSpacing: letterSpacing,
    );
  }

  /// JetBrains Mono for @handles, timestamps, device tags, badges.
  TextStyle pMono({
    double size = 11.5,
    FontWeight weight = FontWeight.w600,
    Color? color,
    double? height,
    double? letterSpacing,
  }) {
    return GoogleFonts.jetBrainsMono(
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

// ---------------------------------------------------------------------------
// Presence display helpers (v0.7.0)
// ---------------------------------------------------------------------------

/// Compact presence tag: ONLINE, DND or OFFLINE.
String pimpoPresenceTag(String? raw) {
  final String value = (raw ?? '').trim().toLowerCase();
  if (value == 'dnd' || value == 'do_not_disturb' || value == 'do not disturb') return 'DND';
  if (value == 'offline' || value == 'inactive') return 'OFFLINE';
  return 'ONLINE';
}

/// Long human label used in the profile presence selector.
String pimpoPresenceLongLabel(String? raw) {
  switch (pimpoPresenceTag(raw)) {
    case 'DND':
      return 'DO NOT DISTURB';
    case 'OFFLINE':
      return 'OFFLINE / INACTIVE';
    default:
      return 'ONLINE / ACTIVE';
  }
}

Color pimpoPresenceColor(String? raw) {
  switch (pimpoPresenceTag(raw)) {
    case 'DND':
      return PimpoColors.coral;
    case 'OFFLINE':
      return PimpoColors.textMuted;
    default:
      return PimpoColors.lime;
  }
}
