import 'dart:async';

import 'package:flutter/material.dart';

import '../features/v1_pack/motion_kit.dart';
import 'notification_engine.dart';
import 'theme.dart';

/// Wraps the app child and renders a tappable in-app top banner whenever
/// [NotificationEngine.banner] receives an incoming DM, Admin notice, Wave or
/// Incoming Call while the app is open.
class NotificationBannerHost extends StatefulWidget {
  const NotificationBannerHost({
    super.key,
    required this.child,
    required this.onOpen,
    this.onUnsubscribe,
  });

  final Widget child;
  final void Function(NotificationBannerData data) onOpen;
  final VoidCallback? onUnsubscribe;

  @override
  State<NotificationBannerHost> createState() => _NotificationBannerHostState();
}

class _NotificationBannerHostState extends State<NotificationBannerHost> {
  NotificationBannerData? _data;
  Timer? _timer;
  bool _collapsing = false;

  @override
  void initState() {
    super.initState();
    _data = NotificationEngine.banner.value;
    NotificationEngine.banner.addListener(_onBanner);
  }

  @override
  void dispose() {
    NotificationEngine.banner.removeListener(_onBanner);
    _timer?.cancel();
    super.dispose();
  }

  void _onBanner() {
    final NotificationBannerData? next = NotificationEngine.banner.value;
    _timer?.cancel();
    if (!mounted) return;
    setState(() {
      _data = next;
      if (next != null) _collapsing = false;
    });
    if (next != null) {
      _timer = Timer(const Duration(seconds: 5), () {
        if (!mounted) return;
        if (identical(NotificationEngine.banner.value, next)) {
          NotificationEngine.banner.value = null;
        }
      });
    }
  }

  Color _accentFor(String kind) {
    switch (kind) {
      case 'call':
        return PimpoColors.mint;
      case 'admin':
        return PimpoColors.violet;
      case 'wave':
        return PimpoColors.vermilion;
      default:
        return PimpoColors.cobalt;
    }
  }

  IconData _iconFor(String kind) {
    switch (kind) {
      case 'call':
        return Icons.phone_in_talk_rounded;
      case 'admin':
        return Icons.campaign_rounded;
      case 'wave':
        return Icons.waving_hand_rounded;
      default:
        return Icons.chat_bubble_rounded;
    }
  }

  void _collapseCard() {
    _timer?.cancel();
    if (!mounted || _collapsing) return;
    setState(() => _collapsing = true);
  }

  void _finishCollapse() {
    if (!mounted) return;
    if (identical(NotificationEngine.banner.value, _data)) {
      NotificationEngine.banner.value = null;
    }
  }

  void _openBanner(NotificationBannerData data) {
    _timer?.cancel();
    _collapsing = false;
    NotificationEngine.banner.value = null;
    widget.onOpen(data);
  }

  void _unsubscribeFromBanner() {
    _timer?.cancel();
    _collapsing = false;
    NotificationEngine.banner.value = null;
    widget.onUnsubscribe?.call();
  }

  Widget _card(BuildContext context, NotificationBannerData data) {
    final Color accent = _accentFor(data.kind);
    final IconData icon = _iconFor(data.kind);
    return Material(
      color: Colors.transparent,
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: const Color(0xF5141418),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: accent.withValues(alpha: 0.7), width: 1.4),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.5),
              blurRadius: 20,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _openBanner(data),
              child: Padding(
                padding: EdgeInsets.fromLTRB(12, 10, 8, data.broadcast ? 5 : 10),
                child: Row(
                  children: <Widget>[
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Icon(icon, size: 18, color: accent),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            data.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xFFEDEAE2),
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            data.body,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: PimpoColors.mutedDark,
                              fontSize: 11.5,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    Semantics(
                      button: true,
                      label: 'Dismiss notification',
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _collapseCard,
                        child: const Padding(
                          padding: EdgeInsets.all(5),
                          child: Icon(
                            Icons.close_rounded,
                            size: 16,
                            color: PimpoColors.mutedDark,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (data.broadcast)
              Semantics(
                button: true,
                label: 'Unsubscribe from Broadcasts and Alerts',
                child: InkWell(
                  onTap: _unsubscribeFromBanner,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(12, 7, 12, 9),
                    decoration: BoxDecoration(
                      border: Border(
                        top: BorderSide(color: accent.withValues(alpha: 0.3)),
                      ),
                    ),
                    child: Row(
                      children: <Widget>[
                        const Icon(
                          Icons.unsubscribe_rounded,
                          size: 13,
                          color: PimpoColors.mutedDark,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Unsubscribe from Broadcasts & Alerts',
                            style: TextStyle(
                              fontFamily: 'PlusJakartaSans',
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: PimpoColors.mutedDark,
                              decoration: TextDecoration.underline,
                              decorationColor: PimpoColors.mutedDark,
                            ),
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
    );
  }

  @override
  Widget build(BuildContext context) {
    final NotificationBannerData? data = _data;
    final double top = MediaQuery.paddingOf(context).top + 8;
    return Stack(
      children: <Widget>[
        widget.child,
        Positioned(
          top: top,
          left: 10,
          right: 10,
          child: IgnorePointer(
            ignoring: data == null,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              child: data == null
                  ? const SizedBox.shrink(key: ValueKey<String>('banner-none'))
                  : KeyedSubtree(
                      key: ValueKey<int>(data.at.microsecondsSinceEpoch),
                      child: DeleteCollapseItem(
                        collapsed: _collapsing,
                        onCollapsed: _finishCollapse,
                        child: _card(context, data),
                      ),
                    ),
            ),
          ),
        ),
      ],
    );
  }
}
