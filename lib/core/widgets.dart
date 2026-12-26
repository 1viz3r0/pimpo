import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../features/v1_pack/motion_kit.dart';
import 'media_storage_service.dart';
import 'theme.dart';

// -----------------------------------------------------------------------------
// Brand logo
// -----------------------------------------------------------------------------

/// Official Pimpo logo: fedora, sunglasses and PIMPO wordmark rendered from the
/// bundled artwork inside a clean rounded matte-black badge.
class PimpoLogo extends StatelessWidget {
  const PimpoLogo({super.key, this.iconSize = 34, this.showWordmark = true});

  final double iconSize;
  final bool showWordmark;

  @override
  Widget build(BuildContext context) {
    final double height = iconSize;
    final double width = showWordmark ? iconSize * 1.12 : iconSize;
    return Semantics(
      image: true,
      label: 'Pimpo logo',
      child: ExcludeSemantics(
        child: Container(
          width: width,
          height: height,
          padding: EdgeInsets.all(iconSize * 0.055),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: const Color(0xFF0A0A0A),
            borderRadius: BorderRadius.circular(iconSize * 0.24),
            border: Border.all(color: const Color(0xFF232326), width: 1),
          ),
          child: Image.asset(
            'assets/images/pimpo_logo.jpg',
            fit: BoxFit.contain,
            filterQuality: FilterQuality.high,
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// pimp.bot mascot
// -----------------------------------------------------------------------------

/// pimp.bot: a white-and-teal robot with glowing cyan eyes and dual antennas.
class PimpoBot extends StatefulWidget {
  const PimpoBot({super.key, this.size = 56});

  final double size;

  @override
  State<PimpoBot> createState() => _PimpoBotState();
}

class _PimpoBotState extends State<PimpoBot> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1700),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (BuildContext context, Widget? child) {
          return CustomPaint(painter: _PimpoBotPainter(glow: _controller.value));
        },
      ),
    );
  }
}

class _PimpoBotPainter extends CustomPainter {
  _PimpoBotPainter({required this.glow});

  final double glow;

  @override
  void paint(Canvas canvas, Size size) {
    final double s = size.shortestSide / 100.0;
    canvas.save();
    canvas.scale(s, s);

    const Color teal = PimpoColors.teal;
    const Color mint = PimpoColors.mint;
    const Color cyan = Color(0xFF6CFBFF);

    // Dual antennas.
    final Paint antennaPaint = Paint()
      ..color = mint
      ..strokeWidth = 3.3
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(38, 25), const Offset(30.5, 10.5), antennaPaint);
    canvas.drawLine(const Offset(62, 25), const Offset(69.5, 10.5), antennaPaint);
    final Paint tipGlow = Paint()
      ..color = teal.withValues(alpha: 0.55)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 3.5 + glow * 3.0);
    canvas.drawCircle(const Offset(30.5, 10.5), 6.4, tipGlow);
    canvas.drawCircle(const Offset(69.5, 10.5), 6.4, tipGlow);
    final Paint tipPaint = Paint()..color = teal;
    canvas.drawCircle(const Offset(30.5, 10.5), 4.6, tipPaint);
    canvas.drawCircle(const Offset(69.5, 10.5), 4.6, tipPaint);
    final Paint tipShine = Paint()..color = Colors.white.withValues(alpha: 0.8);
    canvas.drawCircle(const Offset(29.2, 9.2), 1.4, tipShine);
    canvas.drawCircle(const Offset(68.2, 9.2), 1.4, tipShine);

    // Ears.
    final Paint earPaint = Paint()
      ..shader = const LinearGradient(colors: <Color>[teal, mint]).createShader(const Rect.fromLTWH(6, 38, 14, 24));
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(6.5, 40, 9.5, 19), const Radius.circular(4.8)),
      earPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(84, 40, 9.5, 19), const Radius.circular(4.8)),
      earPaint,
    );

    // Torso.
    final RRect torso = RRect.fromRectAndRadius(const Rect.fromLTWH(30, 77, 40, 18), const Radius.circular(8));
    final Paint torsoPaint = Paint()
      ..shader = const LinearGradient(
        colors: <Color>[PimpoColors.teal, PimpoColors.mint],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ).createShader(torso.outerRect);
    canvas.drawRRect(torso, torsoPaint);
    canvas.drawCircle(const Offset(50, 86), 5.4, Paint()..color = Colors.white.withValues(alpha: 0.92));
    canvas.drawCircle(const Offset(50, 86), 2.4, Paint()..color = PimpoColors.deepMintInk);

    // Head.
    final RRect head = RRect.fromRectAndRadius(const Rect.fromLTWH(16, 23, 68, 51), const Radius.circular(19));
    final Path headPath = Path()..addRRect(head);
    canvas.drawShadow(headPath, mint.withValues(alpha: 0.35), 5.0, false);
    final Paint headPaint = Paint()
      ..shader = const LinearGradient(
        colors: <Color>[Colors.white, Color(0xFFE7FBF6)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ).createShader(head.outerRect);
    canvas.drawRRect(head, headPaint);
    canvas.drawRRect(
      head,
      Paint()
        ..color = mint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2,
    );

    // Visor.
    final RRect visor = RRect.fromRectAndRadius(const Rect.fromLTWH(26, 35, 48, 24), const Radius.circular(9.5));
    canvas.drawRRect(visor, Paint()..color = PimpoColors.midnight);
    canvas.drawRRect(
      visor,
      Paint()
        ..color = teal.withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );

    // Glowing cyan eyes.
    final Paint eyeGlow = Paint()
      ..color = cyan.withValues(alpha: 0.55 + glow * 0.25)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 4.0 + glow * 4.0);
    canvas.drawCircle(const Offset(40.5, 46), 6.4, eyeGlow);
    canvas.drawCircle(const Offset(59.5, 46), 6.4, eyeGlow);
    final Paint eyePaint = Paint()..color = cyan;
    canvas.drawCircle(const Offset(40.5, 46), 4.7, eyePaint);
    canvas.drawCircle(const Offset(59.5, 46), 4.7, eyePaint);
    final Paint eyeCore = Paint()..color = Colors.white;
    canvas.drawCircle(const Offset(39.2, 44.7), 1.6, eyeCore);
    canvas.drawCircle(const Offset(58.2, 44.7), 1.6, eyeCore);

    // Friendly smile inside the visor.
    final Paint smile = Paint()
      ..color = cyan.withValues(alpha: 0.9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.1
      ..strokeCap = StrokeCap.round;
    final Path smilePath = Path()
      ..moveTo(45.3, 52.0)
      ..quadraticBezierTo(50.0, 55.0, 54.7, 52.0);
    canvas.drawPath(smilePath, smile);

    // Teal cheek accents.
    final Paint cheek = Paint()..color = teal.withValues(alpha: 0.8);
    canvas.drawCircle(const Offset(22.5, 62.5), 2.0, cheek);
    canvas.drawCircle(const Offset(77.5, 62.5), 2.0, cheek);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _PimpoBotPainter oldDelegate) => oldDelegate.glow != glow;
}

// -----------------------------------------------------------------------------
// Core surfaces & controls
// -----------------------------------------------------------------------------

String pimpoInitials(String name) {
  final List<String> parts = name.trim().split(RegExp(r'\s+')).where((String p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return 'P';
  if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
  return (parts[0].substring(0, 1) + parts[1].substring(0, 1)).toUpperCase();
}

class PimpoCard extends StatelessWidget {
  const PimpoCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.margin,
    this.color,
    this.borderColor,
    this.radius = 20,
    this.onTap,
    this.gradient,
    this.boxShadow,
    this.width,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final Color? color;
  final Color? borderColor;
  final double radius;
  final VoidCallback? onTap;
  final Gradient? gradient;
  final List<BoxShadow>? boxShadow;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final Widget surface = Container(
      width: width,
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: gradient == null ? (color ?? context.pCard) : null,
        gradient: gradient,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: borderColor ?? (gradient == null ? context.pLine : Colors.transparent),
          width: 1,
        ),
        boxShadow: boxShadow,
      ),
      child: child,
    );
    if (onTap == null) return surface;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: surface),
    );
  }
}

/// Compact inline banner for non-fatal warnings with an optional action.
/// Used for profile sync failures and other retryable cloud errors.
class PimpoNoticeBanner extends StatelessWidget {
  const PimpoNoticeBanner({
    super.key,
    required this.message,
    this.title,
    this.icon = Icons.warning_amber_rounded,
    this.color = PimpoColors.amber,
    this.actionLabel,
    this.onAction,
    this.busy = false,
    this.margin,
  });

  final String message;
  final String? title;
  final IconData icon;
  final Color color;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool busy;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: margin,
      padding: const EdgeInsets.fromLTRB(13, 11, 11, 11),
      decoration: BoxDecoration(
        color: color.withValues(alpha: context.pDark ? 0.16 : 0.12),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if (title != null && title!.trim().isNotEmpty) ...<Widget>[
                      Text(
                        title!,
                        style: context.pStyle(size: 12, weight: FontWeight.w800, color: color, height: 1.3),
                      ),
                      const SizedBox(height: 2),
                    ],
                    Text(
                      message,
                      style: context.pStyle(
                        size: 11.5,
                        weight: FontWeight.w600,
                        color: context.pInk,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (onAction != null && actionLabel != null) ...<Widget>[
            const SizedBox(height: 9),
            GradientButton(
              label: busy ? 'Retrying…' : actionLabel!,
              icon: Icons.refresh_rounded,
              height: 32,
              fontSize: 10.5,
              radius: 10,
              padding: const EdgeInsets.symmetric(horizontal: 11),
              onPressed: busy ? null : onAction,
            ),
          ],
        ],
      ),
    );
  }
}

class GradientButton extends StatelessWidget {
  const GradientButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.gradient,
    this.foreground,
    this.height = 48,
    this.padding,
    this.expand = false,
    this.fontSize = 13.5,
    this.radius = 15,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final Gradient? gradient;
  final Color? foreground;
  final double height;
  final EdgeInsetsGeometry? padding;
  final bool expand;
  final double fontSize;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final Gradient effectiveGradient = gradient ?? PimpoColors.tealGradient;
    final bool enabled = onPressed != null;
    final bool firstIsCoral = effectiveGradient is LinearGradient &&
        effectiveGradient.colors.isNotEmpty &&
        effectiveGradient.colors.first == PimpoColors.coral;
    final Color fg = foreground ?? (firstIsCoral ? Colors.white : PimpoColors.ink);
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: Opacity(
          opacity: enabled ? 1.0 : 0.45,
          child: Container(
            height: height,
            padding: padding ?? const EdgeInsets.symmetric(horizontal: 18),
            decoration: BoxDecoration(
              gradient: effectiveGradient,
              borderRadius: BorderRadius.circular(radius),
            ),
            child: Row(
              mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                if (icon != null) ...<Widget>[
                  Icon(icon, size: fontSize + 5, color: fg),
                  const SizedBox(width: 7),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.pStyle(size: fontSize, weight: FontWeight.w700, color: fg, height: 1.1),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Flat outlined action button (coral reject, matte review later, etc.).
class PimpoOutlineButton extends StatelessWidget {
  const PimpoOutlineButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.color = PimpoColors.coral,
    this.height = 46,
    this.fontSize = 12.5,
    this.radius = 14,
    this.expand = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final Color color;
  final double height;
  final double fontSize;
  final double radius;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final bool enabled = onPressed != null;
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: Opacity(
          opacity: enabled ? 1.0 : 0.45,
          child: Container(
            height: height,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(color: color.withValues(alpha: 0.85), width: 1.2),
            ),
            child: Row(
              mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                if (icon != null) ...<Widget>[
                  Icon(icon, size: fontSize + 5, color: color),
                  const SizedBox(width: 7),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.pMono(
                      size: fontSize,
                      weight: FontWeight.w700,
                      color: color,
                      height: 1.1,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class PimpoIconButton extends StatelessWidget {
  const PimpoIconButton({
    super.key,
    required this.icon,
    this.onTap,
    this.tooltip,
    this.color,
    this.background,
    this.borderColor,
    this.size = 40,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final Color? color;
  final Color? background;
  final Color? borderColor;
  final double size;

  @override
  Widget build(BuildContext context) {
    final Widget button = MouseRegion(
      cursor: onTap == null ? SystemMouseCursors.basic : SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: background ?? context.pCard,
            shape: BoxShape.circle,
            border: Border.all(color: borderColor ?? context.pLine),
          ),
          child: Icon(icon, size: size * 0.48, color: color ?? context.pInk),
        ),
      ),
    );
    final Widget semanticButton = Semantics(
      button: true,
      label: tooltip ?? 'Icon button',
      child: button,
    );
    if (tooltip == null) return semanticButton;
    return Tooltip(message: tooltip!, child: semanticButton);
  }
}

class PimpoBadge extends StatelessWidget {
  const PimpoBadge({
    super.key,
    required this.label,
    required this.color,
    this.icon,
    this.filled = false,
    this.textColor,
    this.fontSize = 10,
  });

  final String label;
  final Color color;
  final IconData? icon;
  final bool filled;
  final Color? textColor;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final Color fg = textColor ??
        (filled
            ? (color.computeLuminance() > 0.55 ? PimpoColors.ink : Colors.white)
            : (context.pDark
                ? Color.lerp(color, Colors.white, 0.25)!
                : Color.lerp(color, PimpoColors.ink, 0.36)!));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4.5),
      decoration: BoxDecoration(
        color: filled ? color : color.withValues(alpha: context.pDark ? 0.16 : 0.11),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: filled ? 0.0 : 0.24)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: fontSize + 2.5, color: fg),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.pMono(size: fontSize, weight: FontWeight.w700, color: fg, height: 1.1),
          ),
        ],
      ),
    );
  }
}

const List<List<Color>> _avatarPalettes = <List<Color>>[
  <Color>[Color(0xFF00C9A7), Color(0xFF008E78)],
  <Color>[Color(0xFFFF7A5C), Color(0xFFD94B2B)],
  <Color>[Color(0xFF5B7CFA), Color(0xFF3448C8)],
  <Color>[Color(0xFF9C6BFF), Color(0xFF6A3FD8)],
  <Color>[Color(0xFFE5A100), Color(0xFFBE7300)],
  <Color>[Color(0xFF35A7E8), Color(0xFF1474B8)],
  <Color>[Color(0xFFFF6B9E), Color(0xFFD33C74)],
];

List<Color> pimpoAvatarPalette(String name) {
  int hash = 7;
  for (final int unit in name.codeUnits) {
    hash = (hash * 31 + unit) & 0x7FFFFFFF;
  }
  return _avatarPalettes[hash % _avatarPalettes.length];
}

class AvatarCircle extends StatelessWidget {
  const AvatarCircle({
    super.key,
    required this.name,
    this.size = 40,
    this.palette,
    this.imageBase64 = '',
    this.imageUrl = '',
    this.cacheKey = '',
  });

  final String name;
  final double size;
  final List<Color>? palette;
  final String imageBase64;
  final String imageUrl;
  final String cacheKey;

  Uint8List? _decodeAvatar() {
    final String raw = imageBase64.trim();
    if (raw.isEmpty) return null;
    try {
      final Uint8List bytes = base64Decode(raw);
      return bytes.isEmpty ? null : bytes;
    } catch (_) {
      return null;
    }
  }

  Widget _imageBytes(Uint8List bytes) {
    return ClipOval(
      child: Image.memory(
        bytes,
        width: size,
        height: size,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => _initialsAvatarForPlaceholder(),
      ),
    );
  }

  Widget _initialsAvatarForPlaceholder() => _AvatarInitials(name: name, size: size, palette: palette);

  Widget _withSemantics(Widget child) {
    final String clean = name.trim();
    return Semantics(
      image: true,
      label: clean.isEmpty ? 'User avatar' : '$clean avatar',
      child: ExcludeSemantics(child: child),
    );
  }

  @override
  Widget build(BuildContext context) {
    final String key = cacheKey.trim().isNotEmpty
        ? cacheKey.trim()
        : MediaStorageService.avatarUserIdFromUrl(imageUrl);
    if (key.isNotEmpty) {
      final Uint8List? cached = MediaStorageService.readAvatarBytes(key);
      if (cached != null) return _withSemantics(_imageBytes(cached));
    }
    final String url = imageUrl.trim();
    if (url.isNotEmpty) {
      return _withSemantics(
        ClipOval(
          child: Image.network(
            url,
            width: size,
            height: size,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) {
              final Uint8List? legacy = _decodeAvatar();
              if (legacy != null) return _imageBytes(legacy);
              return _initialsAvatar(context);
            },
          ),
        ),
      );
    }
    final Uint8List? bytes = _decodeAvatar();
    if (bytes != null) return _withSemantics(_imageBytes(bytes));
    return _withSemantics(_initialsAvatar(context));
  }

  Widget _initialsAvatar(BuildContext context) {
    final List<Color> colors = palette ?? pimpoAvatarPalette(name);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          colors: colors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Text(
        pimpoInitials(name),
        style: context.pStyle(
          size: size * 0.36,
          weight: FontWeight.w800,
          color: Colors.white,
          height: 1.0,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}

class _AvatarInitials extends StatelessWidget {
  const _AvatarInitials({required this.name, required this.size, this.palette});

  final String name;
  final double size;
  final List<Color>? palette;

  @override
  Widget build(BuildContext context) {
    final List<Color> colors = palette ?? pimpoAvatarPalette(name);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          colors: colors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Text(
        pimpoInitials(name),
        style: context.pStyle(
          size: size * 0.36,
          weight: FontWeight.w800,
          color: Colors.white,
          height: 1.0,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}

class GradientRingAvatar extends StatelessWidget {
  const GradientRingAvatar({
    super.key,
    required this.name,
    this.size = 64,
    this.ringWidth = 3.0,
    this.ringColors,
    this.showRing = true,
    this.palette,
  });

  final String name;
  final double size;
  final double ringWidth;
  final List<Color>? ringColors;
  final bool showRing;
  final List<Color>? palette;

  @override
  Widget build(BuildContext context) {
    final double gap = showRing ? 2.5 : 0.0;
    final double innerSize = size - (ringWidth + gap) * 2;
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(showRing ? ringWidth : 0),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: showRing
            ? LinearGradient(
                colors: ringColors ?? const <Color>[PimpoColors.lime, PimpoColors.coral],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              )
            : null,
      ),
      child: Container(
        padding: EdgeInsets.all(gap),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: showRing ? context.pCard : Colors.transparent,
        ),
        child: AvatarCircle(name: name, size: innerSize, palette: palette),
      ),
    );
  }
}

class PimpoToggle extends StatelessWidget {
  const PimpoToggle({
    super.key,
    required this.value,
    required this.onChanged,
    this.activeColor,
    this.width = 46,
    this.height = 26,
  });

  final bool value;
  final ValueChanged<bool> onChanged;
  final Color? activeColor;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final double thumb = height - 6;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged(!value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          width: width,
          height: height,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: value ? (activeColor ?? PimpoColors.lime) : context.pField,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: value ? Colors.transparent : context.pLine, width: 1),
          ),
          child: AnimatedAlign(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: thumb,
              height: thumb,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: value ? PimpoColors.bg : context.pMuted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class PimpoSegmented extends StatelessWidget {
  const PimpoSegmented({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onChanged,
    this.icons,
    this.activeGradient,
    this.expand = false,
  });

  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final List<IconData>? icons;
  final Gradient? activeGradient;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final Gradient gradient = activeGradient ?? PimpoColors.tealGradient;
    final bool darkText = gradient.colors.first.computeLuminance() > 0.45;
    final List<Widget> tabs = List<Widget>.generate(labels.length, (int index) {
      final bool selected = index == selectedIndex;
      final Widget tab = MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onChanged(index),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 9),
            decoration: BoxDecoration(
              color: selected ? gradient.colors.first : null,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                if (icons != null && index < icons!.length) ...<Widget>[
                  Icon(
                    icons![index],
                    size: 15,
                    color: selected ? (darkText ? PimpoColors.ink : Colors.white) : context.pMuted,
                  ),
                  const SizedBox(width: 5),
                ],
                Flexible(
                  child: Text(
                    labels[index],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.pStyle(
                      size: 12.5,
                      weight: selected ? FontWeight.w700 : FontWeight.w600,
                      color: selected
                          ? (darkText ? PimpoColors.ink : Colors.white)
                          : context.pMuted,
                      height: 1.1,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      if (expand) return Expanded(child: tab);
      return tab;
    });

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: context.pField,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: context.pLine),
      ),
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        children: tabs,
      ),
    );
  }
}

class PimpoChoiceChip extends StatelessWidget {
  const PimpoChoiceChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.accent,
    this.dark = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final Color? accent;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final Color base = accent ?? PimpoColors.teal;
    final Color selectedFg = base.computeLuminance() > 0.5 ? PimpoColors.bg : Colors.white;
    final Color fg = selected ? selectedFg : (dark ? PimpoColors.darkMuted : context.pMuted);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: selected ? base : (dark ? PimpoColors.darkCardAlt : context.pCard),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? Colors.transparent : (dark ? PimpoColors.darkBorder : context.pLine),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (icon != null) ...<Widget>[
                Icon(icon, size: 15, color: fg),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                maxLines: 1,
                style: context.pStyle(
                  size: 12.5,
                  weight: selected ? FontWeight.w700 : FontWeight.w600,
                  color: fg,
                  height: 1.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Voice waveform
// -----------------------------------------------------------------------------

/// Playable voice waveform. Playback advances through bars in real time.
class WaveformPlayer extends StatefulWidget {
  const WaveformPlayer({
    super.key,
    required this.seconds,
    required this.seed,
    this.activeColor,
    this.inactiveColor,
    this.labelColor,
    this.background,
  });

  final int seconds;
  final int seed;
  final Color? activeColor;
  final Color? inactiveColor;
  final Color? labelColor;
  final Color? background;

  @override
  State<WaveformPlayer> createState() => _WaveformPlayerState();
}

class _WaveformPlayerState extends State<WaveformPlayer> {
  Timer? _timer;
  bool _playing = false;
  double _progress = 0.0;

  int get _totalSeconds => math.max(1, widget.seconds);

  @override
  void didUpdateWidget(covariant WaveformPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.seed != widget.seed || oldWidget.seconds != widget.seconds) {
      _timer?.cancel();
      _playing = false;
      _progress = 0.0;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _toggle() {
    if (_playing) {
      _timer?.cancel();
      setState(() => _playing = false);
      return;
    }
    if (_progress >= 1.0) _progress = 0.0;
    setState(() => _playing = true);
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 100), (Timer timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {
        _progress += 0.1 / _totalSeconds;
        if (_progress >= 1.0) {
          _progress = 1.0;
          _playing = false;
          timer.cancel();
        }
      });
    });
  }

  List<double> _bars(int count) {
    final math.Random random = math.Random(widget.seed);
    return List<double>.generate(count, (int i) {
      final double wave = (math.sin(i * 0.82 + (widget.seed % 11)) + 1) / 2;
      final double noise = random.nextDouble();
      return (0.24 + 0.5 * wave + 0.28 * noise).clamp(0.22, 1.0);
    });
  }

  @override
  Widget build(BuildContext context) {
    final Color active = widget.activeColor ?? context.pAccent;
    final Color inactive = widget.inactiveColor ?? active.withValues(alpha: 0.22);
    final Color labelColor = widget.labelColor ?? active;
    final IconData icon = _playing
        ? Icons.pause_rounded
        : (_progress >= 1.0 ? Icons.replay_rounded : Icons.play_arrow_rounded);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _toggle,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: widget.background ?? context.pField,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: active.withValues(alpha: 0.15),
                ),
                child: Icon(icon, color: active, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints constraints) {
                    final int count = (constraints.maxWidth / 5.0).floor().clamp(10, 30);
                    final List<double> bars = _bars(count);
                    return SizedBox(
                      height: 28,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: List<Widget>.generate(count, (int i) {
                          final bool played = (i + 1) / count <= _progress + 0.0001;
                          return Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 1.15),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 90),
                                height: 26 * bars[i],
                                decoration: BoxDecoration(
                                  color: played ? active : inactive,
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                            ),
                          );
                        }),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '${pimpoDuration((_progress * _totalSeconds).round().clamp(0, _totalSeconds))} / ${pimpoDuration(_totalSeconds)}',
                style: context.pStyle(size: 10.5, weight: FontWeight.w700, color: labelColor, height: 1.1),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Shared helpers
// -----------------------------------------------------------------------------

void showPimpoToast(BuildContext context, String message, {bool coral = false}) {
  if (ToastStackOverlay.isMounted) {
    ToastStackOverlay.show(message, coral: coral);
    return;
  }
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  final Color accent = coral ? PimpoColors.persimmon : PimpoColors.jade;
  final double screenWidth = MediaQuery.sizeOf(context).width;
  final bool wide = screenWidth > 560;
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      backgroundColor: context.pCard,
      elevation: 0,
      width: wide ? 440 : null,
      margin: wide ? null : const EdgeInsets.fromLTRB(16, 0, 16, 18),
      padding: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: accent.withValues(alpha: 0.65)),
      ),
      duration: const Duration(milliseconds: 2200),
      content: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: <Widget>[
            Icon(coral ? Icons.error_outline_rounded : Icons.check_circle_rounded, color: accent, size: 19),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  fontFamily: 'PlusJakartaSans',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: context.pInk,
                  height: 1.3,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class PimpoEmptyState extends StatelessWidget {
  const PimpoEmptyState({
    super.key,
    required this.title,
    required this.message,
    this.icon = Icons.inbox_rounded,
    this.dark = false,
  });

  final String title;
  final String message;
  final IconData icon;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final Color titleColor = dark ? Colors.white : context.pInk;
    final Color bodyColor = dark ? PimpoColors.darkMuted : context.pMuted;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
      decoration: BoxDecoration(
        color: dark ? PimpoColors.darkCard : context.pCard,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: dark ? PimpoColors.darkBorder : context.pLine),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          PimpoBot(size: 58),
          const SizedBox(height: 10),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 17, color: bodyColor),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  style: context.pStyle(size: 15, weight: FontWeight.w700, color: titleColor),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: context.pStyle(size: 12.5, weight: FontWeight.w500, color: bodyColor, height: 1.4),
          ),
        ],
      ),
    );
  }
}


// -----------------------------------------------------------------------------
// v0.7.0 presence & scanning pills
// -----------------------------------------------------------------------------

/// Lime-dot SCANNING pill shown in the Home header while background scan is on.
class PimpoScanningPill extends StatelessWidget {
  const PimpoScanningPill({super.key, this.label = 'SCANNING'});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: PimpoColors.lime.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: PimpoColors.lime.withValues(alpha: 0.55)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 7,
            height: 7,
            decoration: const BoxDecoration(shape: BoxShape.circle, color: PimpoColors.lime),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: context.pMono(size: 9.5, weight: FontWeight.w800, color: PimpoColors.lime, letterSpacing: 0.6),
          ),
        ],
      ),
    );
  }
}

class _PresenceGlyph extends StatelessWidget {
  const _PresenceGlyph({required this.tag, required this.color});

  final String tag;
  final Color color;

  @override
  Widget build(BuildContext context) {
    const double size = 11;
    if (tag == 'DND') {
      return Icon(Icons.dark_mode_rounded, size: size + 1, color: color);
    }
    if (tag == 'OFFLINE') {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: color, width: 1.6),
        ),
      );
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(shape: BoxShape.circle, color: color),
    );
  }
}

/// Presence pill. Regular users see only the chosen mode; admin views show
/// both `MODE: ...` and `REAL: ONLINE/OFFLINE`.
class PimpoPresencePill extends StatelessWidget {
  const PimpoPresencePill({
    super.key,
    required this.mode,
    this.realOnline,
    this.adminView = false,
  });

  final String mode;
  final bool? realOnline;
  final bool adminView;

  @override
  Widget build(BuildContext context) {
    final String tag = pimpoPresenceTag(mode);
    final Color color = pimpoPresenceColor(tag);
    final Widget modePill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _PresenceGlyph(tag: tag, color: color),
          const SizedBox(width: 5),
          Text(
            adminView ? 'MODE: $tag' : tag,
            style: context.pMono(size: 9.5, weight: FontWeight.w800, color: color, letterSpacing: 0.4),
          ),
        ],
      ),
    );
    if (!adminView) return modePill;
    final bool online = realOnline ?? false;
    final Color realColor = online ? PimpoColors.lime : PimpoColors.textMuted;
    final Widget realPill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: realColor.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: realColor.withValues(alpha: 0.42)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _PresenceGlyph(tag: online ? 'ONLINE' : 'OFFLINE', color: realColor),
          const SizedBox(width: 5),
          Text(
            online ? 'REAL: ONLINE' : 'REAL: OFFLINE',
            style: context.pMono(size: 9.5, weight: FontWeight.w800, color: realColor, letterSpacing: 0.4),
          ),
        ],
      ),
    );
    return Wrap(
      spacing: 6,
      runSpacing: 5,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[modePill, realPill],
    );
  }
}
