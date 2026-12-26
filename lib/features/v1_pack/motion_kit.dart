import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';

/// Global key attached to the theme toggle in the top app bar so
/// [DarkModeWipeOverlay] can originate its circular reveal from that control.
final GlobalKey pimpoThemeToggleKey = GlobalKey(debugLabel: 'pimpoThemeToggleKey');

// -----------------------------------------------------------------------------
// 1. DarkModeWipeOverlay + CircleRevealClipper
// -----------------------------------------------------------------------------

class CircleRevealClipper extends CustomClipper<Path> {
  const CircleRevealClipper({
    required this.center,
    required this.radius,
    this.inverted = false,
  });

  final Offset center;
  final double radius;
  final bool inverted;

  @override
  Path getClip(Size size) {
    final Path circle = Path()
      ..addOval(Rect.fromCircle(center: center, radius: math.max(0, radius)));
    if (!inverted) return circle;
    return Path.combine(
      PathOperation.difference,
      Path()..addRect(Offset.zero & size),
      circle,
    );
  }

  @override
  bool shouldReclip(covariant CircleRevealClipper oldClipper) {
    return oldClipper.center != center ||
        oldClipper.radius != radius ||
        oldClipper.inverted != inverted;
  }
}

class DarkModeWipeOverlay extends StatefulWidget {
  const DarkModeWipeOverlay({
    super.key,
    required this.child,
    required this.isDark,
    this.duration = const Duration(milliseconds: 620),
  });

  final Widget child;
  final bool isDark;
  final Duration duration;

  @override
  State<DarkModeWipeOverlay> createState() => _DarkModeWipeOverlayState();
}

class _DarkModeWipeOverlayState extends State<DarkModeWipeOverlay>
    with SingleTickerProviderStateMixin {
  final GlobalKey _rootKey = GlobalKey();
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  );
  late Color _oldColor;
  Offset? _origin;
  Offset? _pointerDown;

  @override
  void initState() {
    super.initState();
    _oldColor = widget.isDark ? PimpoColors.bgDark : PimpoColors.bgLight;
  }

  @override
  void didUpdateWidget(covariant DarkModeWipeOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isDark != widget.isDark) {
      _oldColor = oldWidget.isDark ? PimpoColors.bgDark : PimpoColors.bgLight;
      _origin = _resolveOrigin();
      _pointerDown = null;
      _controller.duration = widget.duration;
      _controller.forward(from: 0);
    }
  }

  Offset? _resolveOrigin() {
    try {
      final RenderBox? rootBox =
          _rootKey.currentContext?.findRenderObject() as RenderBox?;
      final Offset? tap = _pointerDown;
      if (tap != null && rootBox != null && rootBox.hasSize) {
        return rootBox.globalToLocal(tap);
      }
      final BuildContext? toggleContext = pimpoThemeToggleKey.currentContext;
      final RenderBox? toggleBox = toggleContext?.findRenderObject() as RenderBox?;
      if (toggleBox != null && rootBox != null && toggleBox.hasSize && rootBox.hasSize) {
        final Offset global = toggleBox.localToGlobal(toggleBox.size.center(Offset.zero));
        return rootBox.globalToLocal(global);
      }
    } catch (_) {
      // Fallback origin below.
    }
    return null;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final Size size = Size(
          constraints.hasBoundedWidth ? constraints.maxWidth : 400,
          constraints.hasBoundedHeight ? constraints.maxHeight : 800,
        );
        final Offset fallback = Offset(size.width - 26, 42);
        final Offset origin = _origin ?? fallback;
        final double maxRadius = <Offset>[
          origin,
          Offset(size.width, origin.dy),
          Offset(origin.dx, size.height),
          Offset(size.width, size.height),
        ].map((Offset corner) => (corner - origin).distance).fold<double>(0, math.max);
        return Stack(
          key: _rootKey,
          fit: StackFit.expand,
          children: <Widget>[
            Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: (PointerDownEvent event) {
                _pointerDown = event.position;
              },
              child: widget.child,
            ),
            AnimatedBuilder(
              animation: _controller,
              builder: (BuildContext context, Widget? _) {
                if (!_controller.isAnimating || _controller.value >= 1) {
                  return const SizedBox.shrink();
                }
                final double eased = Curves.easeOutCubic.transform(_controller.value);
                return Positioned.fill(
                  child: IgnorePointer(
                    child: ClipPath(
                      clipper: CircleRevealClipper(
                        center: origin,
                        radius: maxRadius * eased,
                        inverted: true,
                      ),
                      child: ColoredBox(color: _oldColor),
                    ),
                  ),
                );
              },
            ),
          ],
        );
      },
    );
  }
}

// -----------------------------------------------------------------------------
// 2. OdometerNumber
// -----------------------------------------------------------------------------

class OdometerNumber extends StatefulWidget {
  const OdometerNumber({
    super.key,
    required this.value,
    this.style,
    this.prefix = '',
    this.suffix = '',
    this.duration = const Duration(milliseconds: 520),
    this.groupDigits = true,
  });

  final num value;
  final TextStyle? style;
  final String prefix;
  final String suffix;
  final Duration duration;
  final bool groupDigits;

  @override
  State<OdometerNumber> createState() => _OdometerNumberState();
}

class _OdometerNumberState extends State<OdometerNumber> {
  late String _current = _format(widget.value);
  String _previous = '';

  String _format(num raw) {
    String text;
    if (raw is int || raw == raw.roundToDouble()) {
      final int n = raw.round();
      text = n.toString();
      if (widget.groupDigits && n.abs() >= 1000) {
        final bool negative = text.startsWith('-');
        final String digits = negative ? text.substring(1) : text;
        final StringBuffer out = StringBuffer();
        for (int i = 0; i < digits.length; i++) {
          if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
          out.write(digits[i]);
        }
        text = '${negative ? '-' : ''}$out';
      }
    } else {
      text = raw.toString();
    }
    return text;
  }

  @override
  void didUpdateWidget(covariant OdometerNumber oldWidget) {
    super.didUpdateWidget(oldWidget);
    final String next = _format(widget.value);
    if (next != _current) {
      _previous = _current;
      _current = next;
    }
  }

  @override
  Widget build(BuildContext context) {
    final TextStyle style = widget.style ??
        const TextStyle(
          fontFamily: 'SpaceGrotesk',
          fontSize: 14,
          fontWeight: FontWeight.w800,
          color: PimpoColors.textDark,
        );
    final double fontSize = style.fontSize ?? 14;
    final double lineHeight = fontSize * 1.28;
    final List<String> chars = _current.split('');
    final bool sameLength = _previous.length == _current.length;
    final String semantics = '${widget.prefix}${_current}${widget.suffix}';
    return Semantics(
      label: semantics,
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            if (widget.prefix.isNotEmpty) Text(widget.prefix, style: style),
            for (int i = 0; i < chars.length; i++)
              ClipRect(
                child: SizedBox(
                  height: lineHeight,
                  child: AnimatedSwitcher(
                    duration: widget.duration,
                    transitionBuilder: (Widget child, Animation<double> animation) {
                      final Animation<Offset> slide = Tween<Offset>(
                        begin: Offset(0, sameLength ? 0.85 : 0.35),
                        end: Offset.zero,
                      ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic));
                      return FadeTransition(
                        opacity: animation,
                        child: SlideTransition(position: slide, child: child),
                      );
                    },
                    layoutBuilder: (Widget? currentChild, List<Widget> previousChildren) {
                      return Stack(
                        alignment: Alignment.center,
                        children: <Widget>[
                          ...previousChildren,
                          if (currentChild != null) currentChild,
                        ],
                      );
                    },
                    child: Text(
                      chars[i],
                      key: ValueKey<String>('$i-${chars[i]}'),
                      style: style,
                    ),
                  ),
                ),
              ),
            if (widget.suffix.isNotEmpty) Text(widget.suffix, style: style),
          ],
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 3. TextDecodeWidget
// -----------------------------------------------------------------------------

class TextDecodeWidget extends StatefulWidget {
  const TextDecodeWidget({
    super.key,
    required this.text,
    this.style,
    this.duration = const Duration(milliseconds: 650),
    this.textAlign,
    this.maxLines,
  });

  final String text;
  final TextStyle? style;
  final Duration duration;
  final TextAlign? textAlign;
  final int? maxLines;

  @override
  State<TextDecodeWidget> createState() => _TextDecodeWidgetState();
}

class _TextDecodeWidgetState extends State<TextDecodeWidget> {
  static const String _garbage = '01#%&@+=-_/\\|*<>';
  Timer? _timer;
  late String _shown = widget.text;
  int _frame = 0;
  bool _animating = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(covariant TextDecodeWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) _start();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _start() {
    _timer?.cancel();
    if (widget.text.isEmpty || widget.text.length > 28) {
      _shown = widget.text;
      _animating = false;
      return;
    }
    _frame = 0;
    _animating = true;
    _shown = _scramble(0);
    final int totalFrames = 14;
    final int stepMs = math.max(22, widget.duration.inMilliseconds ~/ totalFrames);
    _timer = Timer.periodic(Duration(milliseconds: stepMs), (Timer timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      _frame++;
      if (_frame >= totalFrames) {
        timer.cancel();
        setState(() {
          _shown = widget.text;
          _animating = false;
        });
      } else {
        setState(() => _shown = _scramble(_frame));
      }
    });
  }

  String _scramble(int frame) {
    final String source = widget.text;
    final double progress = (frame / 14).clamp(0.0, 1.0);
    final int reveal = (source.length * Curves.easeOut.transform(progress)).round();
    final math.Random random = math.Random(source.hashCode + frame * 97);
    final StringBuffer out = StringBuffer();
    for (int i = 0; i < source.length; i++) {
      final String ch = source[i];
      if (i < reveal || ch.trim().isEmpty || _garbage.length == 1) {
        out.write(ch);
      } else {
        out.write(_garbage[random.nextInt(_garbage.length)]);
      }
    }
    return out.toString();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: widget.text,
      child: ExcludeSemantics(
        child: Text(
          _animating ? _shown : widget.text,
          style: widget.style,
          textAlign: widget.textAlign,
          maxLines: widget.maxLines,
          overflow: widget.maxLines == null ? null : TextOverflow.ellipsis,
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 4. DragLiftList
// -----------------------------------------------------------------------------

/// Reorderable list with a lifted card proxy (scale + elevation) while dragged.
/// [onReorder] receives a normalized destination index suitable for `removeAt`
/// followed by `insert`.
class DragLiftList extends StatelessWidget {
  const DragLiftList({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    required this.onReorder,
    this.padding = EdgeInsets.zero,
    this.shrinkWrap = false,
    this.physics,
    this.buildDefaultDragHandles = true,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final void Function(int oldIndex, int newIndex) onReorder;
  final EdgeInsetsGeometry padding;
  final bool shrinkWrap;
  final ScrollPhysics? physics;
  final bool buildDefaultDragHandles;

  @override
  Widget build(BuildContext context) {
    return ReorderableListView.builder(
      itemCount: itemCount,
      shrinkWrap: shrinkWrap,
      physics: physics,
      padding: padding.resolve(Directionality.of(context)),
      buildDefaultDragHandles: buildDefaultDragHandles,
      itemBuilder: itemBuilder,
      onReorder: (int oldIndex, int newIndex) {
        int target = newIndex;
        if (target > oldIndex) target -= 1;
        if (target == oldIndex) return;
        onReorder(oldIndex, target);
      },
      proxyDecorator: (Widget child, int index, Animation<double> animation) {
        final double t = Curves.easeOut.transform(animation.value);
        return AnimatedBuilder(
          animation: animation,
          builder: (BuildContext context, Widget? _) {
            return Transform.scale(
              scale: 1 + 0.035 * t,
              child: Material(
                color: Colors.transparent,
                elevation: 8 * t,
                shadowColor: Colors.black.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(14),
                child: child,
              ),
            );
          },
        );
      },
    );
  }
}

// -----------------------------------------------------------------------------
// 5. AvatarFanOut
// -----------------------------------------------------------------------------

class AvatarFanItem {
  const AvatarFanItem({
    required this.name,
    this.imageUrl = '',
    this.id = '',
  });

  final String name;
  final String imageUrl;
  final String id;
}

class AvatarFanOut extends StatefulWidget {
  const AvatarFanOut({
    super.key,
    required this.items,
    this.size = 32,
    this.maxVisible = 5,
    this.label,
  });

  final List<AvatarFanItem> items;
  final double size;
  final int maxVisible;
  final String? label;

  @override
  State<AvatarFanOut> createState() => _AvatarFanOutState();
}

class _AvatarFanOutState extends State<AvatarFanOut> {
  bool _fanned = false;

  @override
  Widget build(BuildContext context) {
    final List<AvatarFanItem> visible =
        widget.items.take(widget.maxVisible).toList(growable: false);
    if (visible.isEmpty) return const SizedBox.shrink();
    final int overflow = widget.items.length - visible.length;
    final double step = _fanned ? widget.size * 0.78 : widget.size * 0.58;
    final double width = widget.size + step * (visible.length - 1) +
        (overflow > 0 ? widget.size * 0.72 : 0);
    return Semantics(
      button: true,
      label: widget.label ?? '${widget.items.length} people',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _fanned = !_fanned),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          width: width,
          height: widget.size + 8,
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              for (int i = 0; i < visible.length; i++)
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOutBack,
                  left: i * step,
                  top: _fanned ? (i.isOdd ? 3 : 0) : 2,
                  child: _FanAvatar(
                    item: visible[i],
                    size: widget.size,
                    borderColor: context.pCard,
                  ),
                ),
              if (overflow > 0)
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOutCubic,
                  left: visible.length * step,
                  top: 2,
                  child: Container(
                    width: widget.size,
                    height: widget.size,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: context.pField,
                      border: Border.all(color: context.pLine, width: 1.2),
                    ),
                    child: Text(
                      '+$overflow',
                      style: context.pMono(
                        size: widget.size * 0.27,
                        weight: FontWeight.w900,
                        color: context.pInk,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FanAvatar extends StatelessWidget {
  const _FanAvatar({
    required this.item,
    required this.size,
    required this.borderColor,
  });

  final AvatarFanItem item;
  final double size;
  final Color borderColor;

  String _initials(String raw) {
    final List<String> parts = raw
        .trim()
        .split(RegExp(r'\s+'))
        .where((String part) => part.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final String name = item.name.trim().isEmpty ? 'Pimpo user' : item.name.trim();
    final String url = item.imageUrl.trim();
    final Widget initials = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const LinearGradient(
          colors: <Color>[PimpoColors.cobalt, PimpoColors.violet],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Text(
        _initials(name),
        style: context.pStyle(
          size: size * 0.34,
          weight: FontWeight.w900,
          color: Colors.white,
          height: 1.0,
        ),
      ),
    );
    return Semantics(
      label: name,
      image: true,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: borderColor, width: 2),
        ),
        child: ClipOval(
          child: url.isEmpty
              ? initials
              : Image.network(
                  url,
                  width: size,
                  height: size,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => initials,
                ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 6. ToastStackOverlay
// -----------------------------------------------------------------------------

class _ToastEntry {
  _ToastEntry({required this.id, required this.message, required this.coral});

  final int id;
  final String message;
  final bool coral;
}

/// Hosts the global stacked toast layer. [showPimpoToast] forwards to this
/// overlay when mounted and falls back to SnackBars otherwise.
class ToastStackOverlay extends StatefulWidget {
  const ToastStackOverlay({super.key, required this.child});

  final Widget child;

  static _ToastStackOverlayState? _active;

  static bool get isMounted => _active != null && _active!.mounted;

  static void show(String message, {bool coral = false}) {
    final _ToastStackOverlayState? state = _active;
    if (state != null && state.mounted) {
      state._push(message, coral: coral);
    }
  }

  @override
  State<ToastStackOverlay> createState() => _ToastStackOverlayState();
}

class _ToastStackOverlayState extends State<ToastStackOverlay> {
  final List<_ToastEntry> _toasts = <_ToastEntry>[];
  final Map<int, Timer> _timers = <int, Timer>{};
  int _nextId = 0;

  @override
  void initState() {
    super.initState();
    ToastStackOverlay._active = this;
  }

  @override
  void dispose() {
    for (final Timer timer in _timers.values) {
      timer.cancel();
    }
    _timers.clear();
    if (identical(ToastStackOverlay._active, this)) {
      ToastStackOverlay._active = null;
    }
    super.dispose();
  }

  void _push(String message, {required bool coral}) {
    final String clean = message.trim();
    if (clean.isEmpty) return;
    final int id = _nextId++;
    setState(() {
      _toasts.insert(0, _ToastEntry(id: id, message: clean, coral: coral));
      if (_toasts.length > 3) {
        final _ToastEntry dropped = _toasts.removeLast();
        _timers.remove(dropped.id)?.cancel();
      }
    });
    _timers[id] = Timer(const Duration(milliseconds: 2400), () {
      if (!mounted) return;
      _remove(id);
    });
  }

  void _remove(int id) {
    _timers.remove(id)?.cancel();
    if (!mounted) return;
    setState(() => _toasts.removeWhere((_ToastEntry t) => t.id == id));
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        widget.child,
        Positioned(
          top: MediaQuery.paddingOf(context).top + 10,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                for (final _ToastEntry toast in _toasts)
                  Padding(
                    key: ValueKey<int>(toast.id),
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 7),
                    child: Semantics(
                      liveRegion: true,
                      label: toast.message,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 440),
                        child: Dismissible(
                          key: ValueKey<String>('toast-${toast.id}'),
                          direction: DismissDirection.horizontal,
                          onDismissed: (_) => _remove(toast.id),
                          child: Material(
                            color: Colors.transparent,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
                              decoration: BoxDecoration(
                                color: context.pCard,
                                borderRadius: BorderRadius.circular(15),
                                border: Border.all(
                                  color: (toast.coral ? PimpoColors.vermilion : PimpoColors.mint)
                                      .withValues(alpha: 0.65),
                                ),
                                boxShadow: <BoxShadow>[
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.18),
                                    blurRadius: 14,
                                    offset: const Offset(0, 5),
                                  ),
                                ],
                              ),
                              child: Row(
                                children: <Widget>[
                                  Icon(
                                    toast.coral
                                        ? Icons.error_outline_rounded
                                        : Icons.check_circle_rounded,
                                    size: 18,
                                    color: toast.coral ? PimpoColors.vermilion : PimpoColors.mint,
                                  ),
                                  const SizedBox(width: 9),
                                  Expanded(
                                    child: Text(
                                      toast.message,
                                      style: context.pStyle(
                                        size: 12,
                                        weight: FontWeight.w700,
                                        color: context.pInk,
                                        height: 1.3,
                                      ),
                                    ),
                                  ),
                                  InkWell(
                                    borderRadius: BorderRadius.circular(999),
                                    onTap: () => _remove(toast.id),
                                    child: Padding(
                                      padding: const EdgeInsets.all(3),
                                      child: Icon(
                                        Icons.close_rounded,
                                        size: 15,
                                        color: context.pMuted,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// 7. SwipeActionRow
// -----------------------------------------------------------------------------

class SwipeAction {
  const SwipeAction({
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
}

class SwipeActionRow extends StatefulWidget {
  const SwipeActionRow({
    super.key,
    required this.child,
    required this.actions,
    this.actionWidth = 76,
  });

  final Widget child;
  final List<SwipeAction> actions;
  final double actionWidth;

  @override
  State<SwipeActionRow> createState() => _SwipeActionRowState();
}

class _SwipeActionRowState extends State<SwipeActionRow> {
  double _offset = 0;
  bool _dragging = false;

  double get _maxReveal => widget.actionWidth * widget.actions.length;

  void _onUpdate(DragUpdateDetails details) {
    if (widget.actions.isEmpty) return;
    setState(() {
      _dragging = true;
      _offset = (_offset + details.delta.dx).clamp(-_maxReveal, 0.0);
    });
  }

  void _onEnd(DragEndDetails details) {
    if (widget.actions.isEmpty) return;
    final double velocity = details.primaryVelocity ?? 0;
    final bool open = velocity < -220 || _offset.abs() > _maxReveal * 0.36;
    setState(() {
      _dragging = false;
      _offset = open ? -_maxReveal : 0;
    });
  }

  void _close() {
    if (mounted) setState(() => _offset = 0);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.actions.isEmpty) return widget.child;
    final double revealProgress = (_offset.abs() / _maxReveal).clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: Align(
              alignment: Alignment.centerRight,
              child: Opacity(
                opacity: revealProgress,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    for (final SwipeAction action in widget.actions)
                      Semantics(
                        button: true,
                        label: action.label,
                        child: InkWell(
                          onTap: () {
                            unawaited(HapticFeedback.selectionClick());
                            _close();
                            action.onTap();
                          },
                          child: Container(
                            width: widget.actionWidth,
                            color: action.color.withValues(alpha: context.pDark ? 0.24 : 0.16),
                            alignment: Alignment.center,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Icon(action.icon, size: 18, color: action.color),
                                const SizedBox(height: 2),
                                Text(
                                  action.label,
                                  style: context.pMono(
                                    size: 8.5,
                                    weight: FontWeight.w900,
                                    color: action.color,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragUpdate: _onUpdate,
            onHorizontalDragEnd: _onEnd,
            child: AnimatedContainer(
              duration: _dragging ? Duration.zero : const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              transform: Matrix4.translationValues(_offset, 0, 0),
              child: widget.child,
            ),
          ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 8. AnimatedCheckmark + overlay helper
// -----------------------------------------------------------------------------

class AnimatedCheckmark extends StatelessWidget {
  const AnimatedCheckmark({
    super.key,
    this.size = 38,
    this.color = PimpoColors.mint,
    this.duration = const Duration(milliseconds: 460),
  });

  final double size;
  final Color color;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Done',
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: 1),
        duration: duration,
        curve: Curves.easeOutCubic,
        builder: (BuildContext context, double value, Widget? _) {
          return CustomPaint(
            size: Size.square(size),
            painter: _CheckmarkPainter(progress: value, color: color),
          );
        },
      ),
    );
  }
}

class _CheckmarkPainter extends CustomPainter {
  const _CheckmarkPainter({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = size.center(Offset.zero);
    final double radius = size.shortestSide / 2;
    final Paint fill = Paint()
      ..color = color.withValues(alpha: 0.16)
      ..style = PaintingStyle.fill;
    final Paint ring = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.6, radius * 0.12)
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, radius - 1, fill);
    final double ringSweep = Curves.easeOutCubic.transform((progress * 2).clamp(0.0, 1.0));
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius - 1),
      -math.pi / 2,
      2 * math.pi * ringSweep,
      false,
      ring,
    );
    final double checkProgress = ((progress - 0.35) / 0.65).clamp(0.0, 1.0);
    if (checkProgress <= 0) return;
    final Offset p1 = Offset(size.width * 0.27, size.height * 0.52);
    final Offset p2 = Offset(size.width * 0.43, size.height * 0.68);
    final Offset p3 = Offset(size.width * 0.74, size.height * 0.34);
    final Path path = Path()
      ..moveTo(p1.dx, p1.dy)
      ..lineTo(p2.dx, p2.dy)
      ..lineTo(p3.dx, p3.dy);
    for (final PathMetric metric in path.computeMetrics()) {
      final Path partial = metric.extractPath(0, metric.length * checkProgress);
      canvas.drawPath(
        partial,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(2.2, radius * 0.18)
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CheckmarkPainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.color != color;
  }
}

/// Shows a brief centered checkmark confirmation overlay.
Future<void> showMotionCheckmark(
  BuildContext context, {
  String label = 'Done',
  String? message,
  bool coral = false,
  Duration duration = const Duration(milliseconds: 880),
}) async {
  final OverlayState? overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  final Color tone = coral ? PimpoColors.vermilion : PimpoColors.mint;
  final OverlayEntry entry = OverlayEntry(
    builder: (BuildContext overlayContext) {
      final Color card = overlayContext.pCard;
      final Color ink = overlayContext.pInk;
      final Color muted = overlayContext.pMuted;
      return IgnorePointer(
        child: Material(
          color: Colors.transparent,
          child: Center(
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: 1),
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutBack,
              builder: (BuildContext context, double value, Widget? child) {
                return Opacity(
                  opacity: value.clamp(0.0, 1.0),
                  child: Transform.scale(scale: 0.86 + 0.14 * value, child: child),
                );
              },
              child: Container(
                constraints: const BoxConstraints(maxWidth: 290),
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
                decoration: BoxDecoration(
                  color: card,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: tone.withValues(alpha: 0.7), width: 1.4),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.28),
                      blurRadius: 22,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    AnimatedCheckmark(size: 46, color: tone),
                    const SizedBox(height: 8),
                    Text(
                      label,
                      textAlign: TextAlign.center,
                      style: overlayContext.pStyle(
                        size: 13,
                        weight: FontWeight.w800,
                        color: ink,
                      ),
                    ),
                    if (message != null && message.trim().isNotEmpty) ...<Widget>[
                      const SizedBox(height: 3),
                      Text(
                        message.trim(),
                        textAlign: TextAlign.center,
                        style: overlayContext.pStyle(
                          size: 10.5,
                          color: muted,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
  overlay.insert(entry);
  await Future<void>.delayed(duration);
  if (entry.mounted) entry.remove();
}

// -----------------------------------------------------------------------------
// 9. DepthCarousel
// -----------------------------------------------------------------------------

class DepthCarousel extends StatefulWidget {
  const DepthCarousel({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.height,
    this.viewportFraction = 0.84,
    this.onPageChanged,
    this.initialPage = 0,
    this.controller,
    this.padEnds = true,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final double? height;
  final double viewportFraction;
  final ValueChanged<int>? onPageChanged;
  final int initialPage;
  final PageController? controller;
  final bool padEnds;

  @override
  State<DepthCarousel> createState() => _DepthCarouselState();
}

class _DepthCarouselState extends State<DepthCarousel> {
  PageController? _ownedController;

  PageController get _pageController =>
      widget.controller ??
      (_ownedController ??= PageController(
        viewportFraction: widget.viewportFraction,
        initialPage: widget.initialPage,
      ));

  @override
  void dispose() {
    _ownedController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Widget pager = PageView.builder(
      controller: _pageController,
      padEnds: widget.padEnds,
      itemCount: widget.itemCount,
      onPageChanged: widget.onPageChanged,
      itemBuilder: (BuildContext context, int index) {
        final Widget item = widget.itemBuilder(context, index);
        return AnimatedBuilder(
          animation: _pageController,
          builder: (BuildContext context, Widget? _) {
            double page = widget.initialPage.toDouble();
            if (_pageController.hasClients && _pageController.position.haveDimensions) {
              page = _pageController.page ?? page;
            } else if (_pageController.hasClients) {
              page = _pageController.initialPage.toDouble();
            }
            final double delta = (page - index).clamp(-1.0, 1.0);
            final double distance = delta.abs();
            final double scale = 1 - distance * 0.13;
            final double opacity = (1 - distance * 0.28).clamp(0.58, 1.0);
            final double angle = -delta * 0.10;
            final Matrix4 transform = Matrix4.identity()
              ..setEntry(3, 2, 0.0012)
              ..rotateY(angle);
            return Transform(
              alignment: Alignment.center,
              transform: transform,
              child: Opacity(
                opacity: opacity,
                child: Transform.scale(scale: scale, child: item),
              ),
            );
          },
        );
      },
    );
    if (widget.height == null) return pager;
    return SizedBox(height: widget.height, child: pager);
  }
}

// -----------------------------------------------------------------------------
// 10. DeleteCollapseItem
// -----------------------------------------------------------------------------

/// Collapses its child to zero size, then calls [onCollapsed] once. Parent
/// controls [collapsed] so it can remove the underlying model after animation.
class DeleteCollapseItem extends StatefulWidget {
  const DeleteCollapseItem({
    super.key,
    required this.child,
    required this.collapsed,
    required this.onCollapsed,
    this.duration = const Duration(milliseconds: 240),
    this.axis = Axis.vertical,
  });

  final Widget child;
  final bool collapsed;
  final VoidCallback onCollapsed;
  final Duration duration;
  final Axis axis;

  @override
  State<DeleteCollapseItem> createState() => _DeleteCollapseItemState();
}

class _DeleteCollapseItemState extends State<DeleteCollapseItem>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
    value: widget.collapsed ? 1 : 0,
  );
  late final Animation<double> _curve = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeInOutCubic,
  );
  bool _fired = false;

  @override
  void initState() {
    super.initState();
    _controller.addStatusListener(_onStatus);
  }

  @override
  void didUpdateWidget(covariant DeleteCollapseItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.duration != oldWidget.duration) {
      _controller.duration = widget.duration;
    }
    if (widget.collapsed && !oldWidget.collapsed) {
      _controller.forward(from: 0);
    } else if (!widget.collapsed && oldWidget.collapsed) {
      _fired = false;
      _controller.reverse();
    }
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && !_fired) {
      _fired = true;
      widget.onCollapsed();
    }
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_onStatus);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizeTransition(
      sizeFactor: ReverseAnimation(_curve),
      axis: widget.axis,
      axisAlignment: -1,
      child: FadeTransition(
        opacity: ReverseAnimation(_curve),
        child: widget.child,
      ),
    );
  }
}
