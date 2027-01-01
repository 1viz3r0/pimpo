import 'package:flutter/material.dart';

/// Pimpo v0.9.0 palette — Zine Ink & Paper.
///
/// Light: Newsprint #F2EFE9 bg / #FFFFFF cards / #111111 2px ink borders.
/// Dark:  Charcoal Ink #0D0D0F bg / #16161A cards / #EDEAE2 chalk text.
/// Accents: Cobalt CTAs, Vermilion live/waves/alerts, Highlighter Vibe Notes,
/// Mint Online & Seen, Violet admin mode only. Hard offset shadows, zero blur.
class PimpoColors {
  PimpoColors._();

  // Zine accents.
  static const Color cobalt = Color(0xFF2563EB);
  static const Color vermilion = Color(0xFFF43F5E);
  static const Color highlighter = Color(0xFFFDE047);
  static const Color mint = Color(0xFF22C55E);
  static const Color violet = Color(0xFF8B5CF6);

  // Legacy accent names mapped onto Zine semantics.
  static const Color persimmon = cobalt;
  static const Color jade = mint;
  static const Color marigold = Color(0xFFEAB308);

  // Dark tokens (Obsidian Dark, v1.1).
  static const Color bgDark = Color(0xFF09090D);
  static const Color cardDark = Color(0xFF13131A);
  static const Color cardAltDark = Color(0xFF1C1C26);
  static const Color borderDark = Color(0xFF272733);
  static const Color fieldDark = Color(0xFF101014);
  static const Color textDark = Color(0xFFEDEAE2);
  static const Color mutedDark = Color(0xFFA1A1AA);

  // Light tokens (Newsprint).
  static const Color bgLight = Color(0xFFF2EFE9);
  static const Color cardLight = Color(0xFFFFFFFF);
  static const Color cardAltLight = Color(0xFFE9E5DC);
  static const Color borderLight = Color(0xFF111111);
  static const Color fieldLightColor = Color(0xFFFFFFFF);
  static const Color textLight = Color(0xFF111111);
  static const Color mutedLight = Color(0xFF4B5563);
  static const Color darkCard = cardDark;
  static const Color darkCardAlt = cardAltDark;

  // Hard ink shadow tokens.
  static const Color inkShadow = Color(0xFF111111);
  static const double borderLightWidth = 1.5;
  static const double borderDarkWidth = 1.0;
  static const Offset shadowOffset = Offset(2, 2);

  // Legacy aliases mapped onto the v0.8.1 tokens.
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
  static const Color warmCoral = persimmon;
  static const Color frost = text;
  static const Color midnight = bg;
  static const Color ink = textLight;
  static const Color muted = textMuted;
  static const Color darkMuted = mutedDark;
  static const Color lightBorder = border;
  static const Color darkBorder = border;
  static const Color fieldLight = field;
  static const Color amber = marigold;
  static const Color sky = violet;
  static const Color deepMintInk = bg;

  // Solid flat tokens (no gradients, no blur).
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
    colors: <Color>[persimmon, persimmon],
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
  );
  static const LinearGradient brandDiagGradient = LinearGradient(
    colors: <Color>[persimmon, persimmon],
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
  final double bw = dark ? PimpoColors.borderDarkWidth : PimpoColors.borderLightWidth;
  final ColorScheme scheme = ColorScheme(
    brightness: brightness,
    primary: PimpoColors.persimmon,
    onPrimary: Colors.white,
    secondary: PimpoColors.mint,
    onSecondary: Colors.white,
    tertiary: PimpoColors.marigold,
    onTertiary: PimpoColors.textLight,
    error: PimpoColors.vermilion,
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
    fontFamily: 'SpaceGrotesk',
    scaffoldBackgroundColor: bg,
    canvasColor: bg,
    dividerColor: border,
    splashColor: Colors.transparent,
    highlightColor: Colors.transparent,
    hoverColor: PimpoColors.cobalt.withValues(alpha: 0.05),
    visualDensity: VisualDensity.standard,
  );

  final TextTheme textTheme = base.textTheme
      .apply(bodyColor: ink, displayColor: ink, fontFamily: 'SpaceGrotesk')
      .copyWith(
        bodyMedium: TextStyle(
          fontFamily: 'SpaceGrotesk',
          fontSize: 14,
          height: 1.4,
          fontWeight: FontWeight.w500,
          color: ink,
        ),
        bodySmall: TextStyle(
          fontFamily: 'SpaceGrotesk',
          fontSize: 12,
          height: 1.35,
          fontWeight: FontWeight.w500,
          color: ink,
        ),
        labelLarge: TextStyle(
          fontFamily: 'SpaceGrotesk',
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
        fontFamily: 'BricolageGrotesque',
        fontSize: 16,
        fontWeight: FontWeight.w700,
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
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      titleTextStyle: TextStyle(
        fontFamily: 'BricolageGrotesque',
        fontSize: 16,
        fontWeight: FontWeight.w700,
        color: ink,
      ),
      contentTextStyle: TextStyle(
        fontFamily: 'SpaceGrotesk',
        fontSize: 13,
        height: 1.45,
        color: dark ? PimpoColors.mutedDark : PimpoColors.mutedLight,
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: dark ? PimpoColors.cardAltDark : PimpoColors.textLight,
      contentTextStyle: const TextStyle(
        fontFamily: 'SpaceGrotesk',
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: Colors.white,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(dark ? 16 : 6)),
      elevation: 0,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dark ? PimpoColors.fieldDark : PimpoColors.fieldLightColor,
      hintStyle: TextStyle(
        fontFamily: 'SpaceGrotesk',
        fontSize: 13,
        color: dark ? PimpoColors.mutedDark : PimpoColors.mutedLight,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(dark ? 16 : 6),
        borderSide: BorderSide(color: border, width: bw),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(dark ? 16 : 6),
        borderSide: BorderSide(color: border, width: bw),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(4),
        borderSide: const BorderSide(color: PimpoColors.cobalt, width: 2.5),
      ),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: PimpoColors.vermilion,
      inactiveTrackColor: border,
      thumbColor: PimpoColors.vermilion,
      overlayColor: PimpoColors.vermilion.withValues(alpha: 0.12),
      trackHeight: 4,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((Set<WidgetState> states) {
        return states.contains(WidgetState.selected) ? Colors.white : (dark ? PimpoColors.mutedDark : PimpoColors.mutedLight);
      }),
      trackColor: WidgetStateProperty.resolveWith((Set<WidgetState> states) {
        return states.contains(WidgetState.selected) ? PimpoColors.cobalt : border;
      }),
      trackOutlineColor: const WidgetStatePropertyAll<Color>(Colors.transparent),
    ),
    dividerTheme: DividerThemeData(color: border, thickness: 1, space: 1),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: PimpoColors.cobalt),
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
  Color get pAccent => PimpoColors.cobalt;
  Color get pPersimmon => PimpoColors.cobalt;
  Color get pJade => PimpoColors.mint;
  Color get pMarigold => PimpoColors.marigold;
  Color get pViolet => PimpoColors.violet;
  Color get pCobalt => PimpoColors.cobalt;
  Color get pVermilion => PimpoColors.vermilion;
  Color get pHighlighter => PimpoColors.highlighter;
  Color get pMint => PimpoColors.mint;
  double get pBorderWidth => pDark ? PimpoColors.borderDarkWidth : PimpoColors.borderLightWidth;
  List<BoxShadow> get pShadow => pDark
      ? const <BoxShadow>[]
      : <BoxShadow>[
          const BoxShadow(
            color: PimpoColors.inkShadow,
            offset: PimpoColors.shadowOffset,
            blurRadius: 0,
          ),
        ];
  BoxDecoration pZineCard({Color? color, double radius = 6, bool shadow = true, Color? borderColor}) {
    return BoxDecoration(
      color: color ?? pCard,
      borderRadius: BorderRadius.circular(pDark ? 16 : radius),
      border: Border.all(color: borderColor ?? pLine, width: pBorderWidth),
      boxShadow: shadow ? pShadow : null,
    );
  }

  TextStyle pStyle({
    double size = 14,
    FontWeight weight = FontWeight.w500,
    Color? color,
    double? height,
    double? letterSpacing,
  }) {
    final TextStyle base = Theme.of(this).textTheme.bodyMedium ?? const TextStyle(fontFamily: 'SpaceGrotesk');
    final bool display = weight.index >= FontWeight.w700.index;
    return base.copyWith(
      fontFamily: display ? 'BricolageGrotesque' : 'SpaceGrotesk',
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
