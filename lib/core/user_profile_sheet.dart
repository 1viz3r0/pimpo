import 'package:flutter/material.dart';

import '../screens/profile_screen.dart';
import 'app_state.dart';
import 'theme.dart';
import 'v8_widgets.dart';
import 'widgets.dart';

/// Reusable, compact profile modal used everywhere a neighbour is tapped:
/// Home posts/stories/vibe notes/drops, Chats, Radar, QR scans and Admin.
Future<void> showUserProfileSheet(
  BuildContext context,
  PimpoController controller,
  UserProfile profile, {
  ValueChanged<CircleThread>? onOpenChat,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) {
      return _UserProfileSheet(
        controller: controller,
        profile: profile,
        onOpenChat: onOpenChat,
      );
    },
  );
}

class _UserProfileSheet extends StatelessWidget {
  const _UserProfileSheet({
    required this.controller,
    required this.profile,
    this.onOpenChat,
  });

  final PimpoController controller;
  final UserProfile profile;
  final ValueChanged<CircleThread>? onOpenChat;

  Future<void> _sendRequest(BuildContext context) async {
    final bool sent = await controller.sendFriendRequest(profile.id);
    if (!context.mounted) return;
    showPimpoToast(
      context,
      sent ? 'Friend request sent to ${profile.displayName}.' : 'Could not send friend request.',
      coral: !sent,
    );
  }

  Future<void> _respond(BuildContext context, bool accept) async {
    for (final FriendRequest r in controller.incomingRequests) {
      if (r.fromUserId == profile.id) {
        final bool ok = await controller.respondToFriendRequest(r.id, accept);
        if (!context.mounted) return;
        showPimpoToast(
          context,
          ok
              ? (accept ? 'You are now friends with ${profile.displayName}.' : 'Request rejected.')
              : (accept ? 'Could not accept request.' : 'Could not reject request.'),
          coral: !ok,
        );
        return;
      }
    }
  }

  Future<void> _adminEdit(BuildContext context, UserProfile current) async {
    final ({String displayName, String handle, String bio})? result = await showV8EditUserSheet(
      context,
      initialName: current.displayName,
      initialHandle: current.handle,
      initialBio: current.bio,
    );
    if (result == null) return;
    final bool ok = await controller.adminUpdateUser(
      current.id,
      displayName: result.displayName,
      handle: result.handle,
      bio: result.bio,
    );
    if (!context.mounted) return;
    showPimpoToast(context, ok ? 'User updated.' : 'Could not update user.', coral: !ok);
  }

  Future<void> _adminStatus(BuildContext context, String status) async {
    final bool ok = await controller.setProfileStatus(profile.id, status);
    if (!context.mounted) return;
    showPimpoToast(
      context,
      ok ? '${profile.displayName} set to $status.' : (controller.adminActionError ?? 'Could not update status.'),
      coral: !ok,
    );
  }

  Future<void> _adminDelete(BuildContext context) async {
    final bool confirm = await showV8Confirm(
      context,
      title: 'Delete user?',
      message: 'Remove ${profile.displayName} (@${profile.handle}) from the directory? This cannot be undone.',
      confirmLabel: 'Delete user',
    );
    if (!confirm || !context.mounted) return;
    final bool ok = await controller.adminDeleteUser(profile.id);
    if (!context.mounted) return;
    if (ok) {
      Navigator.of(context).pop();
      showPimpoToast(context, 'User deleted.');
    } else {
      showPimpoToast(context, controller.adminActionError ?? 'Could not delete user.', coral: true);
    }
  }

  void _message(BuildContext context) {
    Navigator.of(context).pop();
    final CircleThread? thread = controller.openDirectWithProfile(profile);
    if (thread == null) {
      showPimpoToast(context, 'Add ${profile.displayName} as a friend to chat.', coral: true);
      return;
    }
    if (onOpenChat != null) {
      onOpenChat!(thread);
    } else {
      controller.selectTab(1);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(12, 12, 12, 12 + MediaQuery.viewInsetsOf(context).bottom),
        child: PimpoCard(
          radius: 24,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          child: ListenableBuilder(
            listenable: controller,
            builder: (BuildContext context, Widget? _) {
              final UserProfile current = controller.profiles[profile.id] ?? profile;
              final bool own = current.id == controller.selfId || current.id == controller.identity.id;
              final bool friend = controller.isFriend(current.id);
              final bool outgoing = controller.hasPendingOutgoingTo(current.id);
              final bool incoming = controller.hasPendingIncomingFrom(current.id);
              final String handle = current.handle.trim();
              final String bio = current.bio.trim();
              final String area = current.area.trim();
              final bool adminEditing = controller.adminMode && !own;

              final Widget action;
              if (own) {
                action = GradientButton(
                  label: 'EDIT PROFILE',
                  icon: Icons.edit_rounded,
                  height: 44,
                  expand: true,
                  onPressed: () {
                    Navigator.of(context).pop();
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (BuildContext routeContext) => Scaffold(
                          backgroundColor: routeContext.pBg,
                          appBar: AppBar(
                            backgroundColor: routeContext.pBg,
                            surfaceTintColor: Colors.transparent,
                            elevation: 0,
                            leading: IconButton(
                              icon: const Icon(Icons.arrow_back_rounded, size: 21),
                              onPressed: () => Navigator.of(routeContext).pop(),
                            ),
                            title: Text(
                              'PROFILE',
                              style: routeContext.pMono(
                                size: 12.5,
                                weight: FontWeight.w900,
                                color: routeContext.pInk,
                                letterSpacing: 1.0,
                              ),
                            ),
                          ),
                          body: SafeArea(top: false, child: ProfileScreen(controller: controller)),
                        ),
                      ),
                    );
                  },
                );
              } else if (friend) {
                action = GradientButton(
                  label: 'MESSAGE',
                  icon: Icons.chat_bubble_rounded,
                  height: 44,
                  expand: true,
                  onPressed: () => _message(context),
                );
              } else if (incoming) {
                action = Row(
                  children: <Widget>[
                    Expanded(
                      child: GradientButton(
                        label: 'ACCEPT',
                        icon: Icons.check_rounded,
                        height: 44,
                        expand: true,
                        onPressed: () => _respond(context, true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: PimpoOutlineButton(
                        label: 'REJECT',
                        icon: Icons.close_rounded,
                        color: PimpoColors.persimmon,
                        height: 44,
                        fontSize: 11.5,
                        radius: 14,
                        expand: true,
                        onPressed: () => _respond(context, false),
                      ),
                    ),
                  ],
                );
              } else if (outgoing) {
                action = GradientButton(
                  label: 'REQUEST SENT',
                  icon: Icons.hourglass_top_rounded,
                  height: 44,
                  expand: true,
                  onPressed: null,
                );
              } else {
                action = GradientButton(
                  label: 'ADD FRIEND',
                  icon: Icons.person_add_alt_1_rounded,
                  height: 44,
                  expand: true,
                  onPressed: current.id.trim().isEmpty ? null : () => _sendRequest(context),
                );
              }

              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Center(
                      child: Container(
                        width: 42,
                        height: 4,
                        decoration: BoxDecoration(
                          color: context.pLine,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Stack(
                          clipBehavior: Clip.none,
                          children: <Widget>[
                            AvatarCircle(
                              name: current.displayName,
                              size: 54,
                              imageUrl: current.avatarUrl,
                              cacheKey: current.id,
                            ),
                            Positioned(
                              right: -1,
                              bottom: -1,
                              child: Container(
                                padding: const EdgeInsets.all(2.5),
                                decoration: BoxDecoration(color: context.pCard, shape: BoxShape.circle),
                                child: PresenceDot(
                                  state: pimpoPresenceInfo(current).state,
                                  size: 11,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Row(
                                children: <Widget>[
                                  Flexible(
                                    child: Text(
                                      current.displayName.trim().isEmpty ? 'Neighbour' : current.displayName.trim(),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.pStyle(size: 17, weight: FontWeight.w800),
                                    ),
                                  ),
                                  if (current.isAdmin) ...<Widget>[
                                    const SizedBox(width: 6),
                                    const PimpoBadge(label: 'Admin', color: PimpoColors.violet),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                handle.isEmpty ? '@unknown' : '@$handle',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.pMono(size: 11.5, weight: FontWeight.w700, color: context.pPersimmon),
                              ),
                              const SizedBox(height: 5),
                              PresenceBadge(profile: current),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        PimpoIconButton(
                          icon: Icons.close_rounded,
                          tooltip: 'Close profile',
                          size: 32,
                          onTap: () => Navigator.of(context).pop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: <Widget>[
                        if (area.isNotEmpty)
                          _MetaChip(icon: Icons.place_rounded, label: area),
                        if (current.deviceName.trim().isNotEmpty)
                          _MetaChip(icon: Icons.phone_android_rounded, label: current.deviceName.trim()),
                        if (current.status == 'pending')
                          const _MetaChip(icon: Icons.hourglass_top_rounded, label: 'Pending approval', color: PimpoColors.marigold),
                        if (current.status == 'rejected')
                          const _MetaChip(icon: Icons.block_rounded, label: 'Rejected', color: PimpoColors.persimmon),
                      ],
                    ),
                    if (bio.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 10),
                      Text(
                        bio,
                        style: context.pStyle(size: 12.5, color: context.pMuted, height: 1.45),
                      ),
                    ],
                    const SizedBox(height: 14),
                    action,
                    if (adminEditing) ...<Widget>[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: PimpoColors.violet.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: PimpoColors.violet.withValues(alpha: 0.4)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                const Icon(Icons.admin_panel_settings_rounded, size: 15, color: PimpoColors.violet),
                                const SizedBox(width: 5),
                                Text(
                                  'ADMIN ACTIONS',
                                  style: context.pMono(size: 9.5, weight: FontWeight.w800, color: PimpoColors.violet, letterSpacing: 0.6),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 7,
                              runSpacing: 7,
                              children: <Widget>[
                                V8PillButton(
                                  label: 'Edit',
                                  icon: Icons.edit_rounded,
                                  color: PimpoColors.violet,
                                  onTap: () => _adminEdit(context, current),
                                ),
                                if (current.status != 'approved')
                                  V8PillButton(
                                    label: 'Approve',
                                    icon: Icons.check_rounded,
                                    color: PimpoColors.jade,
                                    onTap: () => _adminStatus(context, 'approved'),
                                  ),
                                if (current.status != 'rejected')
                                  V8PillButton(
                                    label: 'Reject',
                                    icon: Icons.block_rounded,
                                    color: PimpoColors.persimmon,
                                    onTap: () => _adminStatus(context, 'rejected'),
                                  ),
                                if (current.isPending)
                                  V8PillButton(
                                    label: 'Review later',
                                    icon: Icons.schedule_rounded,
                                    color: PimpoColors.marigold,
                                    onTap: () {
                                      controller.reviewLaterApproval(current.id);
                                      Navigator.of(context).pop();
                                      showPimpoToast(context, '${current.displayName} moved to Review Later.');
                                    },
                                  ),
                                V8PillButton(
                                  label: 'Delete',
                                  icon: Icons.delete_outline_rounded,
                                  color: PimpoColors.persimmon,
                                  onTap: () => _adminDelete(context),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({required this.icon, required this.label, this.color});

  final IconData icon;
  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final Color tone = color ?? context.pMuted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: context.pField,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: context.pLine),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 12, color: tone),
          const SizedBox(width: 4),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.pStyle(size: 10.5, weight: FontWeight.w600, color: tone, height: 1.1),
          ),
        ],
      ),
    );
  }
}
