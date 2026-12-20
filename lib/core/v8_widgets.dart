import 'package:flutter/material.dart';

import 'app_state.dart';
import 'theme.dart';
import 'widgets.dart';

enum PresenceState { online, away, offline }

class PresenceInfo {
  const PresenceInfo({
    required this.state,
    required this.label,
    required this.detail,
    required this.color,
  });

  final PresenceState state;
  final String label;
  final String detail;
  final Color color;

  bool get showLastSeen => state == PresenceState.offline;
}

/// LinkedIn-style presence derived from server heartbeat + chosen mode.
/// Solid Jade dot = Online, hollow Jade ring = Away (background/backgrounded),
/// Offline + exact `Last seen HH:mm`.
PresenceInfo pimpoPresenceInfo(UserProfile? profile, {DateTime? now}) {
  if (profile == null) {
    return const PresenceInfo(
      state: PresenceState.offline,
      label: 'Offline',
      detail: 'Last seen --:--',
      color: PimpoColors.mutedDark,
    );
  }
  final DateTime current = now ?? DateTime.now();
  final String tag = pimpoPresenceTag(profile.presenceMode);
  final DateTime? seen = profile.realLastSeen ?? profile.lastSeen;
  final bool recent = seen != null && current.difference(seen) <= const Duration(minutes: 3);
  if (tag == 'OFFLINE') {
    return PresenceInfo(
      state: PresenceState.offline,
      label: 'Offline',
      detail: pimpoLastSeenLabel(seen, current),
      color: PimpoColors.mutedDark,
    );
  }
  if (tag == 'DND') {
    return PresenceInfo(
      state: PresenceState.away,
      label: 'Away',
      detail: 'Do not disturb',
      color: PimpoColors.jade,
    );
  }
  if (profile.realOnline && (recent || seen == null)) {
    return const PresenceInfo(
      state: PresenceState.online,
      label: 'Online',
      detail: 'Online now',
      color: PimpoColors.jade,
    );
  }
  if (profile.realOnline || seen == null) {
    return const PresenceInfo(
      state: PresenceState.away,
      label: 'Away',
      detail: 'Away · background',
      color: PimpoColors.jade,
    );
  }
  if (!recent) {
    return PresenceInfo(
      state: PresenceState.offline,
      label: 'Offline',
      detail: pimpoLastSeenLabel(seen, current),
      color: PimpoColors.mutedDark,
    );
  }
  return const PresenceInfo(
    state: PresenceState.away,
    label: 'Away',
    detail: 'Away · background',
    color: PimpoColors.jade,
  );
}

class PresenceDot extends StatelessWidget {
  const PresenceDot({super.key, required this.state, this.size = 10, this.color});

  final PresenceState state;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final Color tone = color ?? (state == PresenceState.online ? PimpoColors.jade : (state == PresenceState.away ? PimpoColors.jade : context.pMuted));
    switch (state) {
      case PresenceState.online:
        return Container(
          width: size,
          height: size,
          decoration: BoxDecoration(shape: BoxShape.circle, color: PimpoColors.jade),
        );
      case PresenceState.away:
        return Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.transparent,
            border: Border.all(color: tone, width: 1.8),
          ),
        );
      case PresenceState.offline:
        return Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.transparent,
            border: Border.all(color: context.pMuted.withValues(alpha: 0.75), width: 1.5),
          ),
        );
    }
  }
}

/// Presence on every profile row / sheet / chat header.
class PresenceBadge extends StatelessWidget {
  const PresenceBadge({
    super.key,
    required this.profile,
    this.showLastSeen = true,
    this.compact = false,
  });

  final UserProfile? profile;
  final bool showLastSeen;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final PresenceInfo info = pimpoPresenceInfo(profile);
    final TextStyle labelStyle = context.pStyle(
      size: compact ? 10.5 : 11.5,
      weight: FontWeight.w700,
      color: info.state == PresenceState.online ? PimpoColors.jade : (info.state == PresenceState.away ? PimpoColors.jade : context.pMuted),
      height: 1.15,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        PresenceDot(state: info.state, size: compact ? 8 : 10),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            info.showLastSeen && showLastSeen ? '${info.label} · ${info.detail}' : info.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: info.showLastSeen && showLastSeen
                ? context.pMono(size: compact ? 9.5 : 10.5, weight: FontWeight.w600, color: context.pMuted, height: 1.15)
                : labelStyle,
          ),
        ),
      ],
    );
  }
}

class V8SectionHeader extends StatelessWidget {
  const V8SectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.accent,
    this.actionLabel,
    this.onAction,
    this.icon,
  });

  final String title;
  final String? subtitle;
  final Color? accent;
  final String? actionLabel;
  final VoidCallback? onAction;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final Color tone = accent ?? context.pPersimmon;
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 14, 2, 6),
      child: Row(
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 14, color: tone),
            const SizedBox(width: 6),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(width: 3, height: 12, color: tone),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        title.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.pMono(
                          size: 11.5,
                          weight: FontWeight.w900,
                          color: context.pInk,
                          letterSpacing: 1.1,
                        ),
                      ),
                    ),
                  ],
                ),
                if (subtitle != null && subtitle!.trim().isNotEmpty) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!.trim(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.pStyle(size: 11.5, color: context.pMuted, height: 1.3),
                  ),
                ],
              ],
            ),
          ),
          if (actionLabel != null && onAction != null) ...<Widget>[
            const SizedBox(width: 8),
            V8PillButton(label: actionLabel!, icon: Icons.add_rounded, color: tone, onTap: onAction, height: 30, fontSize: 10.5),
          ],
        ],
      ),
    );
  }
}

class V8PillButton extends StatelessWidget {
  const V8PillButton({
    super.key,
    required this.label,
    this.icon,
    this.onTap,
    this.color,
    this.filled = false,
    this.height = 34,
    this.fontSize = 11.5,
    this.expand = false,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final Color? color;
  final bool filled;
  final double height;
  final double fontSize;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final Color tone = color ?? context.pPersimmon;
    final bool enabled = onTap != null;
    final Color fg = filled ? Colors.white : tone;
    final Widget row = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        if (icon != null) ...<Widget>[
          Icon(icon, size: fontSize + 4, color: enabled ? fg : fg.withValues(alpha: 0.45)),
          const SizedBox(width: 5),
        ],
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.pStyle(size: fontSize, weight: FontWeight.w700, color: enabled ? fg : fg.withValues(alpha: 0.45), height: 1.1),
          ),
        ),
      ],
    );
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: filled ? (enabled ? tone : tone.withValues(alpha: 0.4)) : context.pCard,
            borderRadius: BorderRadius.circular(3),
            border: Border.all(color: enabled ? tone : tone.withValues(alpha: 0.35), width: context.pBorderWidth),
            boxShadow: filled && enabled && context.pDark == false
                ? <BoxShadow>[BoxShadow(color: PimpoColors.inkShadow, offset: PimpoColors.shadowOffset, blurRadius: 0)]
                : null,
          ),
          child: expand ? SizedBox(width: double.infinity, child: row) : row,
        ),
      ),
    );
  }
}

class V8IconAction extends StatelessWidget {
  const V8IconAction({
    super.key,
    required this.icon,
    required this.tooltip,
    this.onTap,
    this.color,
    this.size = 30,
    this.background,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final Color? color;
  final double size;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: MouseRegion(
        cursor: onTap == null ? SystemMouseCursors.basic : SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: background ?? context.pField,
              shape: BoxShape.circle,
              border: Border.all(color: context.pLine),
            ),
            child: Icon(icon, size: size * 0.52, color: color ?? context.pMuted),
          ),
        ),
      ),
    );
  }
}

/// Reusable bottom-sheet text editor for inline edits (own or admin).
Future<String?> showV8TextSheet(
  BuildContext context, {
  required String title,
  String initial = '',
  String hint = '',
  String saveLabel = 'Save',
  int maxLength = 240,
  int maxLines = 3,
  int? minLines,
  TextInputType? keyboardType,
}) async {
  final TextEditingController controller = TextEditingController(text: initial);
  final String? result = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext sheetContext) {
      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheetContext).bottom),
        child: SafeArea(
          top: false,
          child: Container(
            margin: const EdgeInsets.all(12),
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            decoration: BoxDecoration(
              color: sheetContext.pCard,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: sheetContext.pLine),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(color: sheetContext.pLine, borderRadius: BorderRadius.circular(2)),
                  ),
                ),
                const SizedBox(height: 13),
                Text(title, style: sheetContext.pStyle(size: 16, weight: FontWeight.w800)),
                const SizedBox(height: 12),
                TextField(
                  controller: controller,
                  autofocus: true,
                  maxLength: maxLength,
                  maxLines: maxLines,
                  minLines: minLines,
                  keyboardType: keyboardType,
                  style: sheetContext.pStyle(size: 14, height: 1.4),
                  decoration: InputDecoration(hintText: hint),
                ),
                const SizedBox(height: 6),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: PimpoOutlineButton(
                        label: 'Cancel',
                        color: sheetContext.pMuted,
                        height: 44,
                        radius: 13,
                        expand: true,
                        onPressed: () => Navigator.of(sheetContext).pop(),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: GradientButton(
                        label: saveLabel,
                        icon: Icons.check_rounded,
                        height: 44,
                        radius: 13,
                        expand: true,
                        onPressed: () => Navigator.of(sheetContext).pop(controller.text.trim()),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
  controller.dispose();
  if (result == null || result.isEmpty) return null;
  return result;
}

/// Multi-field user editor for @1vi admin mode.
Future<({String displayName, String handle, String bio})?> showV8EditUserSheet(
  BuildContext context, {
  required String initialName,
  required String initialHandle,
  required String initialBio,
}) async {
  final TextEditingController name = TextEditingController(text: initialName);
  final TextEditingController handle = TextEditingController(text: initialHandle);
  final TextEditingController bio = TextEditingController(text: initialBio);
  final ({String displayName, String handle, String bio})? result =
      await showModalBottomSheet<({String displayName, String handle, String bio})>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext sheetContext) {
      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheetContext).bottom),
        child: SafeArea(
          top: false,
          child: Container(
            margin: const EdgeInsets.all(12),
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            decoration: BoxDecoration(
              color: sheetContext.pCard,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: sheetContext.pLine),
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(color: sheetContext.pLine, borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
                  const SizedBox(height: 13),
                  Row(
                    children: <Widget>[
                      Icon(Icons.admin_panel_settings_rounded, size: 18, color: sheetContext.pViolet),
                      const SizedBox(width: 6),
                      Text('Admin · Edit user', style: sheetContext.pStyle(size: 16, weight: FontWeight.w800)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: name,
                    style: sheetContext.pStyle(size: 13.5),
                    decoration: const InputDecoration(labelText: 'Display name', hintText: 'Display name'),
                  ),
                  const SizedBox(height: 9),
                  TextField(
                    controller: handle,
                    style: sheetContext.pStyle(size: 13.5),
                    decoration: const InputDecoration(labelText: '@handle', hintText: 'handle'),
                  ),
                  const SizedBox(height: 9),
                  TextField(
                    controller: bio,
                    maxLines: 3,
                    maxLength: 160,
                    style: sheetContext.pStyle(size: 13.5),
                    decoration: const InputDecoration(labelText: 'Bio', hintText: 'Short bio'),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: PimpoOutlineButton(
                          label: 'Cancel',
                          color: sheetContext.pMuted,
                          height: 44,
                          radius: 13,
                          expand: true,
                          onPressed: () => Navigator.of(sheetContext).pop(),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: GradientButton(
                          label: 'Save user',
                          icon: Icons.check_rounded,
                          height: 44,
                          radius: 13,
                          expand: true,
                          onPressed: () {
                            final String cleanName = name.text.trim();
                            final String cleanHandle = handle.text.trim().replaceFirst(RegExp(r'^@+'), '');
                            if (cleanName.isEmpty || cleanHandle.isEmpty) return;
                            Navigator.of(sheetContext).pop((
                              displayName: cleanName,
                              handle: cleanHandle,
                              bio: bio.text.trim(),
                            ));
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
  name.dispose();
  handle.dispose();
  bio.dispose();
  return result;
}

Future<bool> showV8Confirm(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Delete',
  String cancelLabel = 'Cancel',
  bool destructive = true,
}) async {
  final bool? result = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) {
      final Color tone = destructive ? PimpoColors.persimmon : PimpoColors.jade;
      return AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(cancelLabel, style: dialogContext.pStyle(size: 12.5, weight: FontWeight.w700, color: dialogContext.pMuted)),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(confirmLabel, style: dialogContext.pStyle(size: 12.5, weight: FontWeight.w800, color: tone)),
          ),
        ],
      );
    },
  );
  return result == true;
}

class V8EmptyHint extends StatelessWidget {
  const V8EmptyHint({super.key, required this.icon, required this.title, this.message});

  final IconData icon;
  final String title;
  final String? message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      decoration: context.pZineCard(radius: 4, shadow: false),
      child: Row(
        children: <Widget>[
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: context.pField,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: context.pLine),
            ),
            child: Icon(icon, size: 18, color: context.pMuted),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: context.pStyle(size: 12.5, weight: FontWeight.w800)),
                if (message != null && message!.trim().isNotEmpty) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(message!.trim(), style: context.pStyle(size: 11.5, color: context.pMuted, height: 1.35)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}


// ---------------------------------------------------------------------------
// Zine Ink & Paper components
// ---------------------------------------------------------------------------

/// Semicircle notched ticket shape for Hangout Drops and the QR Pass.
class NotchedTicketClipper extends CustomClipper<Path> {
  const NotchedTicketClipper({this.notchRadius = 9, this.notchY = 0.76});

  final double notchRadius;
  final double notchY;

  @override
  Path getClip(Size size) {
    final double cy = (size.height * notchY).clamp(notchRadius, size.height - notchRadius);
    final double r = notchRadius;
    return Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, cy - r)
      ..arcToPoint(Offset(size.width, cy + r), radius: Radius.circular(r), clockwise: false)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..lineTo(0, cy + r)
      ..arcToPoint(Offset(0, cy - r), radius: Radius.circular(r), clockwise: false)
      ..close();
  }

  @override
  bool shouldReclip(covariant NotchedTicketClipper oldClipper) {
    return oldClipper.notchRadius != notchRadius || oldClipper.notchY != notchY;
  }
}

/// Notched paper ticket with a crisp ink border and hard offset shadow.
class ZineTicket extends StatelessWidget {
  const ZineTicket({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(12, 11, 12, 12),
    this.notchY = 0.78,
    this.color,
    this.notchRadius = 9,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double notchY;
  final Color? color;
  final double notchRadius;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        boxShadow: context.pShadow,
        borderRadius: BorderRadius.circular(4),
      ),
      child: ClipPath(
        clipper: NotchedTicketClipper(notchRadius: notchRadius, notchY: notchY),
        child: Container(
          decoration: BoxDecoration(
            color: color ?? context.pCard,
            border: Border.all(color: context.pLine, width: context.pBorderWidth),
          ),
          padding: padding,
          child: child,
        ),
      ),
    );
  }
}

/// White Polaroid frame used for Flash Stories.
class ZinePolaroid extends StatelessWidget {
  const ZinePolaroid({
    super.key,
    required this.child,
    this.width,
    this.height,
    this.caption,
    this.padding = const EdgeInsets.fromLTRB(6, 6, 6, 8),
  });

  final Widget child;
  final double? width;
  final double? height;
  final Widget? caption;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final bool dark = context.pDark;
    return Container(
      width: width,
      height: height,
      padding: padding,
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF141418) : const Color(0xFFFFFFFF),
        borderRadius: BorderRadius.circular(3),
        border: Border.all(
          color: dark ? const Color(0xFF26262E) : PimpoColors.inkShadow,
          width: dark ? 1.0 : 2.0,
        ),
        boxShadow: dark
            ? const <BoxShadow>[]
            : const <BoxShadow>[
                BoxShadow(color: PimpoColors.inkShadow, offset: Offset(3, 3), blurRadius: 0),
              ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(1), child: child)),
          if (caption != null) ...<Widget>[const SizedBox(height: 5), caption!],
        ],
      ),
    );
  }
}

/// Highlighter marker card for Vibe Notes.
class ZineHighlighterCard extends StatelessWidget {
  const ZineHighlighterCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(11, 9, 11, 9),
    this.width,
    this.height,
    this.onTap,
    this.onLongPress,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double? width;
  final double? height;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final bool dark = context.pDark;
    final Widget card = Container(
      width: width,
      height: height,
      padding: padding,
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF141418) : PimpoColors.highlighter,
        borderRadius: BorderRadius.circular(3),
        border: Border.all(
          color: dark ? const Color(0xFFFDE047) : PimpoColors.inkShadow,
          width: 1.5,
        ),
        boxShadow: dark
            ? const <BoxShadow>[]
            : const <BoxShadow>[
                BoxShadow(color: PimpoColors.inkShadow, offset: Offset(2, 2), blurRadius: 0),
              ],
      ),
      child: child,
    );
    if (onTap == null && onLongPress == null) return card;
    return InkWell(onTap: onTap, onLongPress: onLongPress, child: card);
  }
}

/// Bold rubber-stamp label (ADMIN MODE // ON, EDIT, DEL).
class ZineStamp extends StatelessWidget {
  const ZineStamp({
    super.key,
    required this.label,
    this.color = PimpoColors.violet,
    this.filled = false,
    this.fontSize = 9,
    this.onTap,
  });

  final String label;
  final Color color;
  final bool filled;
  final double fontSize;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final Widget stamp = Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: filled ? color : Colors.transparent,
        borderRadius: BorderRadius.circular(2),
        border: Border.all(color: color, width: 1.8),
      ),
      child: Text(
        label.toUpperCase(),
        style: context.pMono(
          size: fontSize,
          weight: FontWeight.w900,
          color: filled ? Colors.white : color,
          letterSpacing: 0.7,
        ),
      ),
    );
    if (onTap == null) return stamp;
    return InkWell(onTap: onTap, child: stamp);
  }
}

/// Zine Admin Console KPI box.
class ZineKpiBox extends StatelessWidget {
  const ZineKpiBox({
    super.key,
    required this.label,
    required this.value,
    this.color = PimpoColors.violet,
    this.icon,
  });

  final String label;
  final String value;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
      decoration: context.pZineCard(radius: 3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              if (icon != null) ...<Widget>[
                Icon(icon, size: 13, color: color),
                const SizedBox(width: 4),
              ],
              Expanded(
                child: Text(
                  label.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.pMono(size: 8, weight: FontWeight.w800, color: context.pMuted, letterSpacing: 0.5),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.pStyle(size: 20, weight: FontWeight.w900, color: color, height: 1.05),
          ),
        ],
      ),
    );
  }
}
