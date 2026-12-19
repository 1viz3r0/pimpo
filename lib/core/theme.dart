import 'package:flutter/material.dart';

/// Pimpo v0.8.0 palette — Refined Signal.
///
/// Dark:  #0B0D11 bg / #14171F card / #232834 border / #F4F2ED text
/// Light: #F6F4EF bg / #FFFFFF card / #E4E0D8 border / #14171F text
/// Accents: Persimmon (CTAs), Jade (Online/Radar/receipts),
/// Marigold (Stories/Vibe Notes), Violet (Admin ON only).
class PimpoColors {
  PimpoColors._();

  // Accents (identical in both themes).
  static const Color persimmon = Color(0xFFF05D3B);
  static const Color jade = Color(0xFF16B981);
  static const Color marigold = Color(0xFFEAB308);
  static const Color violet = Color(0xFF8B5CF6);

  // Dark tokens.
  static const Color bgDark = Color(0xFF0B0D11);
  static const Color cardDark = Color(0xFF14171F);
  static const Color cardAltDark = Color(0xFF1A1E28);
  static const Color borderDark = Color(0xFF232834);
  static const Color fieldDark = Color(0xFF0F1218);
  static const Color textDark = Color(0xFFF4F2ED);
  static const Color mutedDark = Color(0xFF8B93A5);

  // Light tokens (Warm Paper).
  static const Color bgLight = Color(0xFFF6F4EF);
  static const Color cardLight = Color(0xFFFFFFFF);
  static const Color cardAltLight = Color(0xFFF0EDE6);
  static const Color borderLight = Color(0xFFE4E0D8);
  static const Color fieldLightColor = Color(0xFFFAF8F4);
  static const Color textLight = Color(0xFF14171F);
  static const Color mutedLight = Color(0xFF6F7683);
  static const Color darkCard = cardDark;
  static const Color darkCardAlt = cardAltDark;

  // Legacy aliases mapped onto the v0.8.0 tokens so older shared widgets stay
  // flat and on-palette.
  static const Color bg = bgDark;
  static const Color card = cardDark;
  static const Color cardAlt = cardAltDark;
  static const Color border = borderDark;
  static const Color field = fieldDark;
  static const Color lime = persimmon;
  static const Color coral = persimmon;
  static const Color text = textDark;
  static const Color textMuted = mutedDark;
  static const Color teal = jade;
  static const Color mint = jade;
  static const Color warmCoral = persimmon;
  static const Color frost = text;
  static const Color midnight = bg;
  static const Color ink = bg;
  static const Color muted = textMuted;
  static const Color darkMuted = mutedDark;
  static const Color lightBorder = border;
  static const Color darkBorder = border;
  static const Color fieldLight = field;
  static const Color amber = marigold;
  static const Color sky = violet;
  static const Color deepMintInk = bg;

  // Solid, flat gradients (no neon glow, no blur).
  static const LinearGradient tealGradient = LinearGradient(
    colors: <Color>[persimmon, persimmon],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  static const LinearGradient coralGradient = LinearGradient(
    colors: <Color>[persimmon, persimmon],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  static const LinearGradient jadeGradient = LinearGradient(
    colors: <Color>[jade, jade],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  static const LinearGradient brandGradient = LinearGradient(
    colors: <Color>[persimmon, jade],
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
  );
  static const LinearGradient brandDiagGradient = LinearGradient(
    colors: <Color>[persimmon, jade],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}

ThemeData pimpoLightTheme() => _buildTheme(
      brightness: Brightness.light,
      bg: PimpoColors.bgLight,
      card: PimpoColors.cardLight,
      border: PimpoColors.borderLight,
      ink: PimpoColors.textLight,
    );

ThemeData pimpoDarkTheme() => _buildTheme(
      brightness: Brightness.dark,
      bg: PimpoColors.bgDark,
      card: PimpoColors.cardDark,
      border: PimpoColors.borderDark,
      ink: PimpoColors.textDark,
    );

ThemeData _buildTheme({
  required Brightness brightness,
  required Color bg,
  required Color card,
  required Color border,
  required Color ink,
}) {
  final bool dark = brightness == Brightness.dark;
  final ColorScheme scheme = ColorScheme(
    brightness: brightness,
    primary: PimpoColors.persimmon,
    onPrimary: Colors.white,
    secondary: PimpoColors.jade,
    onSecondary: Colors.white,
    tertiary: PimpoColors.marigold,
    onTertiary: PimpoColors.textLight,
    error: PimpoColors.persimmon,
    onError: Colors.white,
    surface: bg,
    onSurface: ink,
    surfaceContainerHighest: card,
    surfaceContainerHigh: dark ? PimpoColors.cardAltDark : PimpoColors.cardAltLight,
    outline: border,
    outlineVariant: border,
  );

  final ThemeData base = ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    fontFamily: 'PlusJakartaSans',
    scaffoldBackgroundColor: bg,
    canvasColor: bg,
    dividerColor: border,
    splashColor: Colors.transparent,
    highlightColor: Colors.transparent,
    hoverColor: PimpoColors.jade.withValues(alpha: 0.05),
    visualDensity: VisualDensity.standard,
  );

  final TextTheme textTheme = base.textTheme
      .apply(bodyColor: ink, displayColor: ink, fontFamily: 'PlusJakartaSans')
      .copyWith(
        bodyMedium: TextStyle(
          fontFamily: 'PlusJakartaSans',
          fontSize: 14,
          height: 1.4,
          fontWeight: FontWeight.w500,
          color: ink,
        ),
        bodySmall: TextStyle(
          fontFamily: 'PlusJakartaSans',
          fontSize: 12,
          height: 1.35,
          fontWeight: FontWeight.w500,
          color: ink,
        ),
        labelLarge: TextStyle(
          fontFamily: 'PlusJakartaSans',
          fontSize: 13,
          height: 1.2,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.1,
          color: ink,
        ),
      );

  return base.copyWith(
    textTheme: textTheme,
    primaryTextTheme: textTheme,
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      foregroundColor: ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      iconTheme: IconThemeData(color: ink),
      titleTextStyle: TextStyle(
        fontFamily: 'PlusJakartaSans',
        fontSize: 16,
        fontWeight: FontWeight.w800,
        color: ink,
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: card,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: card,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      titleTextStyle: TextStyle(
        fontFamily: 'PlusJakartaSans',
        fontSize: 16,
        fontWeight: FontWeight.w800,
        color: ink,
      ),
      contentTextStyle: TextStyle(
        fontFamily: 'PlusJakartaSans',
        fontSize: 13,
        height: 1.45,
        color: dark ? PimpoColors.mutedDark : PimpoColors.mutedLight,
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: dark ? PimpoColors.cardAltDark : PimpoColors.textLight,
      contentTextStyle: const TextStyle(
        fontFamily: 'PlusJakartaSans',
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: Colors.white,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      elevation: 0,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dark ? PimpoColors.fieldDark : PimpoColors.fieldLightColor,
      hintStyle: TextStyle(
        fontFamily: 'PlusJakartaSans',
        fontSize: 13,
        color: dark ? PimpoColors.mutedDark : PimpoColors.mutedLight,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: PimpoColors.persimmon, width: 1.5),
      ),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: PimpoColors.jade,
      inactiveTrackColor: border,
      thumbColor: PimpoColors.jade,
      overlayColor: PimpoColors.jade.withValues(alpha: 0.12),
      trackHeight: 4,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((Set<WidgetState> states) {
        return states.contains(WidgetState.selected) ? Colors.white : (dark ? PimpoColors.mutedDark : PimpoColors.mutedLight);
      }),
      trackColor: WidgetStateProperty.resolveWith((Set<WidgetState> states) {
        return states.contains(WidgetState.selected) ? PimpoColors.persimmon : border;
      }),
      trackOutlineColor: const WidgetStatePropertyAll<Color>(Colors.transparent),
    ),
    dividerTheme: DividerThemeData(color: border, thickness: 1, space: 1),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: PimpoColors.persimmon),
  );
}

/// Theme-aware design tokens.
extension PimpoContext on BuildContext {
  bool get pDark => Theme.of(this).brightness == Brightness.dark;
  Color get pBg => pDark ? PimpoColors.bgDark : PimpoColors.bgLight;
  Color get pCard => pDark ? PimpoColors.cardDark : PimpoColors.cardLight;
  Color get pCardAlt => pDark ? PimpoColors.cardAltDark : PimpoColors.cardAltLight;
  Color get pInk => pDark ? PimpoColors.textDark : PimpoColors.textLight;
  Color get pMuted => pDark ? PimpoColors.mutedDark : PimpoColors.mutedLight;
  Color get pLine => pDark ? PimpoColors.borderDark : PimpoColors.borderLight;
  Color get pField => pDark ? PimpoColors.fieldDark : PimpoColors.fieldLightColor;
  Color get pAccent => PimpoColors.persimmon;
  Color get pPersimmon => PimpoColors.persimmon;
  Color get pJade => PimpoColors.jade;
  Color get pMarigold => PimpoColors.marigold;
  Color get pViolet => PimpoColors.violet;

  TextStyle pStyle({
    double size = 14,
    FontWeight weight = FontWeight.w500,
    Color? color,
    double? height,
    double? letterSpacing,
  }) {
    final TextStyle base = Theme.of(this).textTheme.bodyMedium ?? const TextStyle(fontFamily: 'PlusJakartaSans');
    return base.copyWith(
      fontFamily: 'PlusJakartaSans',
      fontSize: size,
      fontWeight: weight,
      color: color ?? pInk,
      height: height,
      letterSpacing: letterSpacing,
    );
  }

  /// JetBrains Mono for @handles, timestamps, device tags and badges.
  TextStyle pMono({
    double size = 11.5,
    FontWeight weight = FontWeight.w600,
    Color? color,
    double? height,
    double? letterSpacing,
  }) {
    return TextStyle(
      fontFamily: 'JetBrainsMono',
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
// Presence display helpers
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
      return PimpoColors.marigold;
    case 'OFFLINE':
      return PimpoColors.mutedDark;
    default:
      return PimpoColors.jade;
  }
}

/// Exact local `HH:mm` label for LinkedIn-style last seen.
String pimpoLastSeenLabel(DateTime? seen, [DateTime? now]) {
  if (seen == null) return 'Last seen --:--';
  final DateTime local = seen.toLocal();
  final DateTime current = now ?? DateTime.now();
  final bool sameDay = local.year == current.year && local.month == current.month && local.day == current.day;
  if (sameDay) return 'Last seen ${pimpoClock(local)}';
  return 'Last seen ${local.day}/${local.month} ${pimpoClock(local)}';
}
