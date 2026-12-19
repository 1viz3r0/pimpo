import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/theme.dart';
import '../core/user_profile_sheet.dart';
import '../core/v8_widgets.dart';
import '../core/widgets.dart';
import 'admin_console.dart';
import 'chats_screen.dart';

/// Dedicated Activity tab: feed, friend requests and admin approvals.
class ActivityScreen extends StatefulWidget {
  const ActivityScreen({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends State<ActivityScreen> {
  int _filter = 0;

  static const List<String> _filters = <String>['All', 'Social', 'Radar', 'Admin'];

  void _openItem(ActivityItem item) {
    final PimpoController c = widget.controller;
    if (item.threadId.isNotEmpty) {
      final CircleThread? thread = c.threadById(item.threadId);
      if (thread != null) {
        openChatDetail(context, c, thread);
        return;
      }
    }
    if (item.type == 'approval' && c.isAdmin) {
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AdminConsole(controller: c)));
      return;
    }
    if (item.profileId.isNotEmpty) {
      final UserProfile? profile = c.profiles[item.profileId];
      if (profile != null) {
        showUserProfileSheet(
          context,
          c,
          profile,
          onOpenChat: (CircleThread thread) => openChatDetail(context, c, thread),
        );
        return;
      }
    }
    c.openActivity(item);
  }

  bool _matches(ActivityItem item) {
    switch (_filter) {
      case 1:
        return item.category == 'social';
      case 2:
        return item.category == 'radar';
      case 3:
        return item.category == 'admin';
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
        return CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: <Widget>[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text('Activity', style: context.pStyle(size: 22, weight: FontWeight.w800, letterSpacing: -0.5)),
                              const SizedBox(height: 2),
                              Text(
                                '${c.visibleActivityItems.length} live · ${c.outboxCount} queued',
                                style: context.pMono(size: 9.5, color: context.pMuted),
                              ),
                            ],
                          ),
                        ),
                        PimpoBadge(
                          label: c.notificationsMuted ? 'DND' : 'LIVE',
                          color: c.notificationsMuted ? PimpoColors.marigold : PimpoColors.jade,
                          icon: c.notificationsMuted ? Icons.do_not_disturb_on_rounded : Icons.notifications_active_rounded,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    PimpoSegmented(
                      labels: _filters,
                      selectedIndex: _filter,
                      expand: true,
                      onChanged: (int index) => setState(() => _filter = index),
                    ),
                    if (requests.isNotEmpty && _filter == 0) ...<Widget>[
                      const SizedBox(height: 14),
                      V8SectionHeader(
                        title: 'Friend requests',
                        subtitle: '${requests.length} waiting',
                        accent: PimpoColors.persimmon,
                        icon: Icons.person_add_alt_1_rounded,
                      ),
                      const SizedBox(height: 7),
                      for (final FriendRequest request in requests) ...<Widget>[
                        _FriendRequestTile(controller: c, request: request),
                        const SizedBox(height: 7),
                      ],
                    ],
                    if (c.isAdmin && _filter == 0 && pending.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 14),
                      V8SectionHeader(
                        title: 'Pending approvals',
                        subtitle: '${pending.length} waiting · admin',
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
                    const SizedBox(height: 14),
                    V8SectionHeader(
                      title: 'Timeline',
                      subtitle: _filter == 0 ? 'Everything recent' : _filters[_filter],
                      accent: PimpoColors.jade,
                      icon: Icons.bolt_rounded,
                    ),
                    const SizedBox(height: 7),
                  ],
                ),
              ),
            ),
            if (items.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 22),
                  child: V8EmptyHint(
                    icon: Icons.notifications_none_rounded,
                    title: _filter == 0 ? 'All quiet' : 'Nothing in ${_filters[_filter]}',
                    message: 'Waves, messages, requests and approvals land here.',
                  ),
                ),
              )
            else
              SliverList.builder(
                itemCount: items.length,
                itemBuilder: (BuildContext context, int index) {
                  final ActivityItem item = items[index];
                  return Padding(
                    padding: EdgeInsets.fromLTRB(14, 0, 14, index == items.length - 1 ? 22 : 7),
                    child: _ActivityTile(
                      item: item,
                      onOpen: () => _openItem(item),
                      onDismiss: () => c.dismissActivity(item.id),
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
      decoration: BoxDecoration(
        color: context.pCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.pLine),
      ),
      child: Row(
        children: <Widget>[
          AvatarCircle(name: name, size: 34, imageBase64: profile?.avatarBase64 ?? ''),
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
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: PimpoColors.violet.withValues(alpha: 0.30)),
      ),
      child: Row(
        children: <Widget>[
          AvatarCircle(name: profile.displayName, size: 34, imageBase64: profile.avatarBase64),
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

class _ActivityTile extends StatelessWidget {
  const _ActivityTile({required this.item, required this.onOpen, required this.onDismiss});

  final ActivityItem item;
  final VoidCallback onOpen;
  final VoidCallback onDismiss;

  (IconData, Color) get _visual {
    switch (item.type) {
      case 'message':
        return (Icons.chat_bubble_rounded, PimpoColors.jade);
      case 'wave':
        return (Icons.waving_hand_rounded, PimpoColors.persimmon);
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
    final (IconData icon, Color tone) = _visual;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onOpen,
      child: Container(
        padding: const EdgeInsets.fromLTRB(11, 10, 8, 10),
        decoration: BoxDecoration(
          color: context.pCard,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: context.pLine),
        ),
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
                ],
              ),
            ),
            InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: onDismiss,
              child: Padding(
                padding: const EdgeInsets.all(5),
                child: Icon(Icons.close_rounded, size: 15, color: context.pMuted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
