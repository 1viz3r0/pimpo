import 'package:flutter/material.dart';

import 'theme.dart';

/// Clamps long posts, notes and bios to [maxLines] with a Cobalt
/// `See more` / `See less` toggle. Only renders the toggle when the text
/// actually overflows the clamped height.
class ExpandableText extends StatefulWidget {
  const ExpandableText(
    this.text, {
    super.key,
    this.style,
    this.maxLines = 3,
    this.linkColor = PimpoColors.cobalt,
    this.textAlign = TextAlign.start,
  });

  final String text;
  final TextStyle? style;
  final int maxLines;
  final Color linkColor;
  final TextAlign textAlign;

  @override
  State<ExpandableText> createState() => _ExpandableTextState();
}

class _ExpandableTextState extends State<ExpandableText> {
  bool _expanded = false;

  bool _overflows(BuildContext context, TextStyle style, double maxWidth) {
    if (!maxWidth.isFinite || maxWidth <= 0) return false;
    final TextPainter painter = TextPainter(
      text: TextSpan(text: widget.text, style: style),
      maxLines: widget.maxLines,
      textDirection: Directionality.of(context),
      textAlign: widget.textAlign,
    )..layout(maxWidth: maxWidth);
    final bool over = painter.didExceedMaxLines;
    painter.dispose();
    return over;
  }

  @override
  Widget build(BuildContext context) {
    final String text = widget.text;
    if (text.trim().isEmpty) return const SizedBox.shrink();
    final TextStyle baseStyle = widget.style ??
        context.pStyle(
          size: 12.5,
          color: context.pInk,
          height: 1.4,
        );
    final TextStyle linkStyle = baseStyle.copyWith(
      color: widget.linkColor,
      fontWeight: FontWeight.w800,
    );
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool over = _overflows(context, baseStyle, constraints.maxWidth);
        if (!over) {
          return Text(
            text,
            style: baseStyle,
            textAlign: widget.textAlign,
          );
        }
        return Column(
          crossAxisAlignment: widget.textAlign == TextAlign.center
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              text,
              style: baseStyle,
              textAlign: widget.textAlign,
              maxLines: _expanded ? null : widget.maxLines,
              overflow: _expanded ? TextOverflow.visible : TextOverflow.ellipsis,
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _expanded = !_expanded),
              child: Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(
                  _expanded ? 'See less' : 'See more',
                  style: linkStyle,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Caps long vertical lists to [visibleCount] rows with a tappable
/// `See more (N more)` / `Show less` toggle.
class SeeMoreList extends StatefulWidget {
  const SeeMoreList({
    super.key,
    required this.children,
    this.visibleCount = 5,
    this.spacing = 8,
    this.linkColor = PimpoColors.cobalt,
  });

  final List<Widget> children;
  final int visibleCount;
  final double spacing;
  final Color linkColor;

  @override
  State<SeeMoreList> createState() => _SeeMoreListState();
}

class _SeeMoreListState extends State<SeeMoreList> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final List<Widget> all = widget.children;
    if (all.isEmpty) return const SizedBox.shrink();
    final int limit = widget.visibleCount < 1 ? 1 : widget.visibleCount;
    final bool needsToggle = all.length > limit;
    final List<Widget> shown = (_expanded || !needsToggle)
        ? all
        : all.take(limit).toList(growable: false);
    final int hidden = all.length - limit;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (int i = 0; i < shown.length; i++) ...<Widget>[
          if (i > 0) SizedBox(height: widget.spacing),
          shown[i],
        ],
        if (needsToggle) ...<Widget>[
          if (shown.isNotEmpty) SizedBox(height: widget.spacing),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                _expanded ? 'Show less' : 'See more ($hidden more)',
                style: context.pMono(
                  size: 10.5,
                  weight: FontWeight.w800,
                  color: widget.linkColor,
                  letterSpacing: 0.3,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
