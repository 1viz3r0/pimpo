import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/deep_link_router.dart';
import '../core/see_more_widgets.dart';
import '../core/theme.dart';
import '../core/v8_widgets.dart';
import '../core/widgets.dart';
import '../features/v1_pack/motion_kit.dart';
import 'admin_console.dart';
import 'call_history_screen.dart';

/// Dedicated Activity tab: feed, friend requests and admin approvals.
class ActivityScreen extends StatefulWidget {
  const ActivityScreen({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends State<ActivityScreen> {
  int _filter = 0;

  static const List<_ActivityChip> _filters = <_ActivityChip>[
    _ActivityChip('All', Icons.all_inclusive_rounded, PimpoColors.cobalt),
    _ActivityChip('Stories', Icons.auto_awesome_outlined, PimpoColors.marigold),
    _ActivityChip('Music', Icons.music_note_outlined, PimpoColors.violet),
    _ActivityChip('Social', Icons.forum_outlined, PimpoColors.jade),
    _ActivityChip('Hangouts', Icons.local_fire_department_outlined, PimpoColors.vermilion),
    _ActivityChip('Calls', Icons.phone_in_talk_outlined, PimpoColors.mint),
  ];

  void _openItem(ActivityItem item) {
    unawaited(openActivityItem(context, widget.controller, item));
  }

  bool _matches(ActivityItem item) {
    final String category = item.category.trim().toLowerCase();
    final String type = item.type.trim().toLowerCase();
    switch (_filter) {
      case 1:
        return category == 'stories' ||
            type == 'story' ||
            type == 'story_view' ||
            type == 'story_react';
      case 2:
        return category == 'music' ||
            type == 'music' ||
            type == 'dedication' ||
            type == 'chill_room';
      case 3:
        return category == 'social' ||
            category == 'messages' ||
            category == 'radar' ||
            category == 'admin' ||
            type == 'message' ||
            type == 'wave' ||
            type == 'post' ||
            type == 'reaction' ||
            type == 'comment' ||
            type == 'friend_request' ||
            type == 'friend_accepted' ||
            type == 'admin_notice' ||
            type == 'radar_request' ||
            type == 'radar_ping' ||
            type == 'approval' ||
            type == 'walk_alert';
      case 4:
        return category == 'hangouts' ||
            type == 'hangout' ||
            type == 'hangout_join' ||
            type == 'hangout_chat' ||
            type == 'drop';
      case 5:
        return category == 'calls' || type == 'call' || type.startsWith('call');
      default:
        return true;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (BuildContext context, Widget? _) {
        final PimpoController c = widget.controller;
        final List<ActivityItem> items = c.visibleActivityItems.where(_matches).toList()
          ..sort((ActivityItem a, ActivityItem b) => b.createdAt.compareTo(a.createdAt));
        final List<FriendRequest> requests = c.incomingRequests;
        final List<UserProfile> pending = c.pendingProfiles;
        final bool showRequests = _filter == 0 || _filter == 3;
        final bool showTimeline = items.isNotEmpty;
        return CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: <Widget>[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Row(
                            children: <Widget>[
                              Container(width: 5, height: 20, color: PimpoColors.cobalt),
                              const SizedBox(width: 7),
                              Flexible(
                                child: Text(
                                  'ACTIVITY',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.pMono(
                                    size: 13,
                                    weight: FontWeight.w900,
                                    color: context.pInk,
                                    letterSpacing: 1.1,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: context.pCard,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: context.pLine, width: 1),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Text(
                                c.notificationsMuted ? 'DND' : 'LIVE',
                                style: context.pMono(size: 8.5, weight: FontWeight.w800, color: context.pMuted),
                              ),
                              const SizedBox(width: 6),
                              PimpoToggle(
                                value: c.notificationsMuted,
                                width: 34,
                                height: 20,
                                activeColor: context.pInk,
                                onChanged: (bool value) => c.setPresenceMode(value ? 'dnd' : 'online'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 36,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        physics: const BouncingScrollPhysics(),
                        itemCount: _filters.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (BuildContext context, int index) {
                          final _ActivityChip chip = _filters[index];
                          final bool selected = _filter == index;
                          return _CategoryChip(
                            chip: chip,
                            selected: selected,
                            onTap: () => setState(() => _filter = index),
                          );
                        },
                      ),
                    ),
                    if (requests.isNotEmpty && showRequests) ...<Widget>[
                      const SizedBox(height: 14),
                      const V8SectionHeader(
                        title: 'Friend requests',
                        accent: PimpoColors.cobalt,
                        icon: Icons.person_add_alt_1_rounded,
                      ),
                      const SizedBox(height: 7),
                      for (final FriendRequest request in requests) ...<Widget>[
                        _FriendRequestTile(controller: c, request: request),
                        const SizedBox(height: 7),
                      ],
                    ],
                    if (c.isAdmin && showRequests && pending.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 14),
                      V8SectionHeader(
                        title: 'Pending approvals',
                        accent: PimpoColors.violet,
                        icon: Icons.verified_user_rounded,
                        actionLabel: 'Console',
                        onAction: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(builder: (_) => AdminConsole(controller: c)),
                        ),
                      ),
                      const SizedBox(height: 7),
                      for (final UserProfile profile in pending.take(3)) ...<Widget>[
                        _ApprovalTile(controller: c, profile: profile),
                        const SizedBox(height: 7),
                      ],
                    ],
                    if (showTimeline) ...<Widget>[
                      const SizedBox(height: 14),
                      V8SectionHeader(
                        title: 'Timeline',
                        subtitle: _filter == 0 ? null : _filters[_filter].label,
                        accent: PimpoColors.vermilion,
                        icon: Icons.bolt_rounded,
                      ),
                      const SizedBox(height: 7),
                    ],
                  ],
                ),
              ),
            ),
            if (showTimeline)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: SeeMoreList(
                    visibleCount: 8,
                    spacing: 7,
                    children: <Widget>[
                      for (final ActivityItem item in items)
                        _ActivityTile(
                          key: ValueKey<String>('activity-${item.id}'),
                          controller: c,
                          item: item,
                          onOpen: () => _openItem(item),
                          onDismiss: () => c.dismissActivity(item.id),
                        ),
                    ],
                  ),
                ),
              ),
            if (!showTimeline && _filter != 5)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 22),
                  child: V8EmptyHint(
                    icon: Icons.notifications_none_rounded,
                    title: _filter == 0 ? 'Nothing yet' : 'No ${_filters[_filter].label}',
                  ),
                ),
              ),
            if (_filter == 5)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 22),
                  child: CallHistoryList(controller: c),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ActivityChip {
  const _ActivityChip(this.label, this.icon, this.color);

  final String label;
  final IconData icon;
  final Color color;
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.chip,
    required this.selected,
    required this.onTap,
  });

  final _ActivityChip chip;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color fg = selected ? context.pBg : context.pInk;
    final Color iconTone = selected ? context.pBg : context.pMuted;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? context.pInk : context.pCardAlt,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: context.pLine, width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(chip.icon, size: 14, color: iconTone),
              const SizedBox(width: 5),
              Text(
                chip.label,
                style: context.pStyle(
                  size: 11.5,
                  weight: FontWeight.w700,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FriendRequestTile extends StatelessWidget {
  const _FriendRequestTile({required this.controller, required this.request});

  final PimpoController controller;
  final FriendRequest request;

  @override
  Widget build(BuildContext context) {
    final UserProfile? profile = controller.profiles[request.fromUserId];
    final String name = profile?.displayName ?? 'Neighbour';
    return Container(
      padding: const EdgeInsets.fromLTRB(11, 9, 9, 9),
      decoration: context.pZineCard(radius: 4),
      child: Row(
        children: <Widget>[
          AvatarCircle(
            name: name,
            size: 34,
            imageUrl: profile?.avatarUrl ?? '',
            cacheKey: profile?.id ?? request.fromUserId,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.pStyle(size: 12, weight: FontWeight.w800)),
                Text(
                  profile?.handle.isEmpty == false ? '@${profile!.handle}' : pimpoAgo(request.createdAt),
                  style: context.pMono(size: 8.5, color: context.pMuted),
                ),
              ],
            ),
          ),
          V8PillButton(
            label: 'Accept',
            color: PimpoColors.jade,
            filled: true,
            height: 28,
            fontSize: 9.5,
            onTap: () => controller.respondToFriendRequest(request.id, true),
          ),
          const SizedBox(width: 5),
          V8PillButton(
            label: 'No',
            color: PimpoColors.persimmon,
            height: 28,
            fontSize: 9.5,
            onTap: () => controller.respondToFriendRequest(request.id, false),
          ),
        ],
      ),
    );
  }
}

class _ApprovalTile extends StatelessWidget {
  const _ApprovalTile({required this.controller, required this.profile});

  final PimpoController controller;
  final UserProfile profile;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(11, 9, 9, 9),
      decoration: BoxDecoration(
        color: PimpoColors.violet.withValues(alpha: context.pDark ? 0.10 : 0.07),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: PimpoColors.violet, width: 1.5),
      ),
      child: Row(
        children: <Widget>[
          AvatarCircle(
            name: profile.displayName,
            size: 34,
            imageUrl: profile.avatarUrl,
            cacheKey: profile.id,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  profile.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.pStyle(size: 12, weight: FontWeight.w800),
                ),
                Text('@${profile.handle}', style: context.pMono(size: 8.5, color: context.pMuted)),
              ],
            ),
          ),
          V8PillButton(
            label: 'Approve',
            color: PimpoColors.jade,
            filled: true,
            height: 28,
            fontSize: 9.5,
            onTap: () => controller.setProfileStatus(profile.id, 'approved'),
          ),
          const SizedBox(width: 5),
          V8PillButton(
            label: 'Later',
            color: PimpoColors.marigold,
            height: 28,
            fontSize: 9.5,
            onTap: () => controller.reviewLaterApproval(profile.id),
          ),
        ],
      ),
    );
  }
}

class _ActivityTile extends StatefulWidget {
  const _ActivityTile({
    super.key,
    required this.controller,
    required this.item,
    required this.onOpen,
    required this.onDismiss,
  });

  final PimpoController controller;
  final ActivityItem item;
  final VoidCallback onOpen;
  final VoidCallback onDismiss;

  @override
  State<_ActivityTile> createState() => _ActivityTileState();
}

class _ActivityTileState extends State<_ActivityTile> {
  bool _collapsing = false;

  bool get _isHangout {
    final String t = widget.item.type.toLowerCase();
    final String c = widget.item.category.toLowerCase();
    return t == 'hangout' || t == 'hangout_join' || t == 'hangout_chat' || t == 'drop' || c == 'hangouts';
  }

  bool get _isCall {
    final String t = widget.item.type.toLowerCase();
    return t == 'call' || t.startsWith('call') || widget.item.category.toLowerCase() == 'calls';
  }

  (IconData, Color) get _visual {
    switch (widget.item.type) {
      case 'message':
        return (Icons.chat_bubble_rounded, PimpoColors.jade);
      case 'wave':
        return (Icons.waving_hand_rounded, PimpoColors.vermilion);
      case 'call':
        return (Icons.phone_in_talk_rounded, PimpoColors.mint);
      case 'drop':
      case 'hangout':
      case 'hangout_join':
      case 'hangout_chat':
        return (Icons.local_fire_department_rounded, PimpoColors.vermilion);
      case 'story':
      case 'story_view':
      case 'story_react':
        return (Icons.auto_awesome_rounded, PimpoColors.marigold);
      case 'music':
        return (Icons.music_note_rounded, PimpoColors.violet);
      case 'dedication':
        return (Icons.favorite_rounded, PimpoColors.vermilion);
      case 'chill_room':
        return (Icons.nightlife_rounded, PimpoColors.cobalt);
      case 'walk_alert':
        return (Icons.directions_walk_rounded, PimpoColors.marigold);
      case 'post':
        return (Icons.dynamic_feed_rounded, PimpoColors.cobalt);
      case 'reaction':
      case 'comment':
        return (Icons.favorite_border_rounded, PimpoColors.vermilion);
      case 'admin_notice':
        return (Icons.campaign_rounded, PimpoColors.violet);
      case 'friend_request':
      case 'friend_accepted':
        return (Icons.person_add_alt_1_rounded, PimpoColors.jade);
      case 'approval':
        return (Icons.verified_user_rounded, PimpoColors.violet);
      case 'radar_ping':
        return (Icons.radar_rounded, PimpoColors.jade);
      default:
        return (Icons.bolt_rounded, PimpoColors.marigold);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ActivityItem item = widget.item;
    final (IconData icon, Color tone) = _visual;
    return DeleteCollapseItem(
      collapsed: _collapsing,
      onCollapsed: widget.onDismiss,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: widget.onOpen,
        child: Container(
          padding: const EdgeInsets.fromLTRB(11, 10, 8, 10),
          decoration: context.pZineCard(radius: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: tone.withValues(alpha: context.pDark ? 0.15 : 0.10),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, size: 17, color: tone),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.pStyle(size: 12, weight: FontWeight.w800),
                          ),
                        ),
                        Text(pimpoAgo(item.createdAt), style: context.pMono(size: 8, color: context.pMuted)),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(item.body, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.pStyle(size: 10.5, color: context.pMuted, height: 1.3)),
                    if (item.incomingWave && !item.resolved) ...<Widget>[
                      const SizedBox(height: 7),
                      V8PillButton(
                        label: 'Wave back',
                        icon: Icons.waving_hand_outlined,
                        color: context.pMuted,
                        height: 27,
                        fontSize: 9,
                        onTap: () async {
                          final bool ok = await widget.controller.waveBack(item);
                          if (context.mounted) {
                            showPimpoToast(
                              context,
                              ok ? 'Waved back!' : 'Could not wave back right now.',
                              coral: !ok,
                            );
                          }
                        },
                      ),
                    ] else if (_isHangout && !item.resolved) ...<Widget>[
                      const SizedBox(height: 7),
                      V8PillButton(
                        label: 'Join',
                        icon: Icons.group_outlined,
                        color: context.pMuted,
                        height: 27,
                        fontSize: 9,
                        onTap: widget.onOpen,
                      ),
                    ] else if (_isCall) ...<Widget>[
                      const SizedBox(height: 7),
                      V8PillButton(
                        label: 'Call back',
                        icon: Icons.phone_outlined,
                        color: context.pMuted,
                        height: 27,
                        fontSize: 9,
                        onTap: widget.onOpen,
                      ),
                    ],
                  ],
                ),
              ),
              Semantics(
                button: true,
                label: 'Dismiss ${item.title}',
                child: InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: () {
                    if (!mounted) return;
                    setState(() => _collapsing = true);
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(5),
                    child: Icon(Icons.close_rounded, size: 15, color: context.pMuted),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 1, top: 3),
                child: Icon(Icons.chevron_right_rounded, size: 19, color: context.pMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
