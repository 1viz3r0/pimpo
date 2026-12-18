import 'package:flutter/material.dart';

import 'app_state.dart';
import 'theme.dart';
import 'widgets.dart';

/// Reusable, compact profile modal used everywhere a neighbour is tapped:
/// Home posts, Radar, Discover search/QR results and Chats.
Future<void> showUserProfileSheet(
  BuildContext context,
  PimpoController controller,
  UserProfile profile,
) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) {
      return _UserProfileSheet(controller: controller, profile: profile);
    },
  );
}

class _UserProfileSheet extends StatelessWidget {
  const _UserProfileSheet({required this.controller, required this.profile});

  final PimpoController controller;
  final UserProfile profile;

  Future<void> _sendRequest(BuildContext context) async {
    final bool sent = await controller.sendFriendRequest(profile.id);
    if (!context.mounted) return;
    showPimpoToast(
      context,
      sent ? 'Friend request sent to ${profile.displayName}.' : 'Could not send friend request.',
      coral: !sent,
    );
  }

  Future<void> _accept(BuildContext context) async {
    for (final FriendRequest r in controller.incomingRequests) {
      if (r.fromUserId == profile.id) {
        final bool ok = await controller.respondToFriendRequest(r.id, true);
        if (!context.mounted) return;
        showPimpoToast(
          context,
          ok ? 'You are now friends with ${profile.displayName}.' : 'Could not accept request.',
          coral: !ok,
        );
        return;
      }
    }
  }

  Future<void> _reject(BuildContext context) async {
    for (final FriendRequest r in controller.incomingRequests) {
      if (r.fromUserId == profile.id) {
        final bool ok = await controller.respondToFriendRequest(r.id, false);
        if (!context.mounted) return;
        showPimpoToast(context, ok ? 'Request rejected.' : 'Could not reject request.', coral: !ok);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(14, 14, 14, 14 + MediaQuery.viewInsetsOf(context).bottom),
        child: PimpoCard(
          radius: 24,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: ListenableBuilder(
            listenable: controller,
            builder: (BuildContext context, Widget? _) {
              final bool own = profile.id == controller.selfId || profile.id == controller.identity.id;
              final bool friend = controller.isFriend(profile.id);
              final bool outgoing = controller.hasPendingOutgoingTo(profile.id);
              final bool incoming = controller.hasPendingIncomingFrom(profile.id);
              final String handle = profile.handle.trim();
              final String bio = profile.bio.trim();
              final String area = profile.area.trim();
              final String presence = pimpoPresenceLongLabel(profile.presenceMode);

              final Widget action;
              if (own) {
                action = GradientButton(
                  label: 'EDIT PROFILE',
                  icon: Icons.edit_rounded,
                  height: 44,
                  expand: true,
                  onPressed: () {
                    Navigator.of(context).pop();
                    controller.selectTab(4);
                  },
                );
              } else if (friend) {
                action = GradientButton(
                  label: 'MESSAGE',
                  icon: Icons.chat_bubble_rounded,
                  height: 44,
                  expand: true,
                  onPressed: () {
                    Navigator.of(context).pop();
                    controller.openDirectWithProfile(profile);
                    controller.selectTab(1);
                  },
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
                        onPressed: () => _accept(context),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: PimpoOutlineButton(
                        label: 'REJECT',
                        icon: Icons.close_rounded,
                        color: PimpoColors.coral,
                        height: 44,
                        fontSize: 11.5,
                        radius: 14,
                        expand: true,
                        onPressed: () => _reject(context),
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
                  onPressed: profile.id.trim().isEmpty ? null : () => _sendRequest(context),
                );
              }

              return Column(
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
                      AvatarCircle(
                        name: profile.displayName,
                        size: 52,
                        imageBase64: profile.avatarBase64,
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
                                    profile.displayName.trim().isEmpty ? 'Neighbour' : profile.displayName.trim(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.pStyle(size: 17, weight: FontWeight.w800),
                                  ),
                                ),
                                if (profile.isAdmin) ...<Widget>[
                                  const SizedBox(width: 6),
                                  const PimpoBadge(label: 'Admin', color: PimpoColors.amber),
                                ],
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              handle.isEmpty ? '@unknown' : '@$handle',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.pStyle(size: 12.5, weight: FontWeight.w700, color: PimpoColors.lime),
                            ),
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
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      PimpoPresencePill(
                        mode: profile.presenceMode,
                        realOnline: pimpoProfileRealOnline(profile),
                        adminView: controller.isAdmin,
                      ),
                      Text(
                        presence,
                        style: context.pMono(size: 9.5, weight: FontWeight.w700, color: PimpoColors.textMuted),
                      ),
                    ],
                  ),
                  if (area.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 9),
                    Row(
                      children: <Widget>[
                        const Icon(Icons.place_rounded, size: 14, color: PimpoColors.textMuted),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            area,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.pStyle(size: 11.5, color: PimpoColors.textMuted),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (bio.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 9),
                    Text(
                      bio,
                      style: context.pStyle(size: 12.5, color: PimpoColors.textMuted, height: 1.45),
                    ),
                  ],
                  const SizedBox(height: 15),
                  action,
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
