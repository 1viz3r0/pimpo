import 'dart:async';

import 'package:flutter/material.dart';

import '../features/v1_pack/chill_social_pack.dart';
import '../features/v1_pack/safety_privacy_pack.dart';
import '../screens/call_screen.dart';
import '../screens/profile_screen.dart';
import 'app_state.dart';
import 'call_service.dart';
import 'music_player_service.dart';
import 'see_more_widgets.dart';
import 'theme.dart';
import 'track_cover_art.dart';
import 'v8_widgets.dart';
import 'widgets.dart';

Future<void> _v1ToggleGhost(BuildContext context, UserProfile current) async {
  final V1SafetyService svc = V1SafetyService.instance;
  final bool wasGhosted = svc.isGhosted(current.id);
  final bool ok = await svc.toggleGhost(current.id);
  if (!context.mounted) return;
  if (!ok) {
    showPimpoToast(context, 'Could not update Ghost mode.', coral: true);
    return;
  }
  showPimpoToast(
    context,
    wasGhosted
        ? '${current.displayName} is visible again.'
        : '${current.displayName} ghosted. They stay hidden from your Radar and nearby alerts.',
  );
}

Future<void> _v1ToggleBlocked(
  BuildContext context,
  PimpoController controller,
  UserProfile current,
) async {
  final bool wasBlocked = controller.isBlocked(current.id);
  final bool confirm = await showV8Confirm(
    context,
    title: wasBlocked ? 'Unblock ${current.displayName}?' : 'Block ${current.displayName}?',
    message: wasBlocked
        ? 'They will be able to message you and appear in your Radar, Chats, Waves and Stories again.'
        : 'They will be hidden from your Radar, Chats, Waves and Stories, and their incoming calls will be rejected.',
    confirmLabel: wasBlocked ? 'Unblock' : 'Block',
    destructive: !wasBlocked,
  );
  if (!confirm || !context.mounted) return;
  final bool ok = await controller.toggleBlocked(current.id);
  if (!context.mounted) return;
  final bool nowBlocked = controller.isBlocked(current.id);
  showPimpoToast(
    context,
    ok
        ? (nowBlocked ? '${current.displayName} blocked.' : '${current.displayName} unblocked.')
        : 'Could not update blocked users.',
    coral: !ok,
  );
}

Future<void> _v1ReportUser(
  BuildContext context,
  PimpoController controller,
  UserProfile current,
) async {
  final bool confirm = await showV8Confirm(
    context,
    title: 'Report ${current.displayName}?',
    message: 'Send this profile to the admin team for review.',
    confirmLabel: 'Report',
    destructive: false,
  );
  if (!confirm || !context.mounted) return;
  final bool ok = await controller.reportUser(current.id, 'Reported from profile');
  if (!context.mounted) return;
  showPimpoToast(
    context,
    ok ? 'Report submitted.' : 'Could not submit report.',
    coral: !ok,
  );
}

Future<void> _v1DedicateToProfile(
  BuildContext context,
  PimpoController controller,
  UserProfile current,
) async {
  final List<MusicTrack> tracks = List<MusicTrack>.from(controller.musicTracks);
  final String nowUrl = current.nowPlayingUrl.trim();
  if (nowUrl.isNotEmpty && !tracks.any((MusicTrack t) => t.audioUrl.trim() == nowUrl)) {
    tracks.insert(
      0,
      MusicTrack(
        id: 'profile-now-${current.id}',
        title: current.nowPlaying.trim().isEmpty ? 'Current track' : current.nowPlaying.trim(),
        artist: current.displayName,
        audioUrl: nowUrl,
        artworkUrl: current.avatarUrl,
      ),
    );
  }
  if (tracks.isEmpty) {
    if (context.mounted) showPimpoToast(context, 'No tracks available to dedicate yet.', coral: true);
    return;
  }
  final MusicTrack? picked = await showModalBottomSheet<MusicTrack>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (BuildContext sheetContext) => SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.all(12),
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 14),
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.7),
        decoration: sheetContext.pZineCard(radius: 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'DEDICATE TO ${current.displayName.toUpperCase()}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: sheetContext.pMono(size: 10.5, weight: FontWeight.w900),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: <Widget>[
                  for (final MusicTrack track in tracks.take(30))
                    ListTile(
                      dense: true,
                      leading: TrackCoverArt(url: track.artworkUrl, title: track.title, size: 34, radius: 8),
                      title: Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: sheetContext.pStyle(size: 12, weight: FontWeight.w700)),
                      subtitle: Text(track.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: sheetContext.pMono(size: 8.5, color: sheetContext.pMuted)),
                      trailing: const Icon(Icons.favorite_rounded, color: PimpoColors.vermilion, size: 18),
                      onTap: () => Navigator.of(sheetContext).pop(track),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
  if (picked == null || !context.mounted) return;
  final bool ok = await dedicateTrackToFriend(controller, picked, current);
  if (context.mounted) {
    showPimpoToast(
      context,
      ok ? 'Dedicated ${picked.title} to ${current.displayName}.' : 'Could not send dedication.',
      coral: !ok,
    );
  }
}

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
            listenable: Listenable.merge(<Listenable>[controller, V1SafetyService.instance]),
            builder: (BuildContext context, Widget? _) {
              final UserProfile current = controller.profiles[profile.id] ?? profile;
              final bool own = current.id == controller.selfId || current.id == controller.identity.id;
              final bool friend = controller.isFriend(current.id);
              final bool ghosted = V1SafetyService.instance.isGhosted(current.id);
              final bool blocked = controller.isBlocked(current.id);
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
                      ExpandableText(
                        bio,
                        maxLines: 3,
                        style: context.pStyle(size: 12.5, color: context.pMuted, height: 1.45),
                      ),
                    ],
                    V1AnthemCard(profile: current, controller: controller, compact: true),
                    if (current.badges.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: V1BadgePills(badges: current.badges),
                      ),
                    const SizedBox(height: 14),
                    action,
                    if (!own) ...<Widget>[
                      const SizedBox(height: 8),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: V8PillButton(
                              label: ghosted ? 'Unghost' : 'Ghost',
                              icon: ghosted ? Icons.visibility_rounded : Icons.visibility_off_rounded,
                              color: PimpoColors.violet,
                              filled: ghosted,
                              height: 36,
                              fontSize: 10,
                              expand: true,
                              onTap: () => unawaited(_v1ToggleGhost(context, current)),
                            ),
                          ),
                          if (friend) ...<Widget>[
                            const SizedBox(width: 7),
                            Expanded(
                              child: V8PillButton(
                                label: 'Dedicate',
                                icon: Icons.favorite_rounded,
                                color: PimpoColors.vermilion,
                                height: 36,
                                fontSize: 10,
                                expand: true,
                                onTap: () => unawaited(_v1DedicateToProfile(context, controller, current)),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 7),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: V8PillButton(
                              label: blocked ? 'Unblock' : 'Block',
                              icon: blocked ? Icons.lock_open_rounded : Icons.block_rounded,
                              color: PimpoColors.persimmon,
                              filled: blocked,
                              height: 36,
                              fontSize: 10,
                              expand: true,
                              onTap: () => unawaited(_v1ToggleBlocked(context, controller, current)),
                            ),
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: V8PillButton(
                              label: 'Report',
                              icon: Icons.flag_rounded,
                              color: PimpoColors.marigold,
                              height: 36,
                              fontSize: 10,
                              expand: true,
                              onTap: () => unawaited(_v1ReportUser(context, controller, current)),
                            ),
                          ),
                        ],
                      ),
                    ],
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

/// v0.9.12: sleek top-anchored user info card. Slides down from the top of
/// the screen (not a bottom sheet) with live presence, now playing with
/// Listen Along, recent activity and quick DM / Call / Wave actions.
Future<void> showTopUserCard(
  BuildContext context,
  PimpoController controller,
  UserProfile profile, {
  ValueChanged<CircleThread>? onOpenChat,
  Future<void> Function(UserProfile)? onListenAlong,
}) async {
  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close user card',
    barrierColor: Colors.black.withValues(alpha: 0.45),
    transitionDuration: const Duration(milliseconds: 240),
    pageBuilder: (BuildContext dialogContext, Animation<double> animation, Animation<double> secondaryAnimation) {
      return Align(
        alignment: Alignment.topCenter,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(dialogContext).height * 0.78,
              ),
              child: Material(
                color: Colors.transparent,
                child: _TopUserCard(
                  controller: controller,
                  profile: profile,
                  onOpenChat: onOpenChat,
                  onListenAlong: onListenAlong,
                ),
              ),
            ),
          ),
        ),
      );
    },
    transitionBuilder: (BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) {
      final Animation<Offset> offset = Tween<Offset>(
        begin: const Offset(0, -0.35),
        end: Offset.zero,
      ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic));
      return FadeTransition(
        opacity: animation,
        child: SlideTransition(position: offset, child: child),
      );
    },
  );
}

class _TopUserCard extends StatelessWidget {
  const _TopUserCard({
    required this.controller,
    required this.profile,
    this.onOpenChat,
    this.onListenAlong,
  });

  final PimpoController controller;
  final UserProfile profile;
  final ValueChanged<CircleThread>? onOpenChat;
  final Future<void> Function(UserProfile)? onListenAlong;

  Future<void> _listenAlong(BuildContext context, UserProfile user) async {
    if (onListenAlong != null) {
      await onListenAlong!(user);
      return;
    }
    final String url = user.nowPlayingUrl.trim();
    if (url.isEmpty) {
      if (context.mounted) {
        showPimpoToast(context, '${user.displayName} is not sharing a playable track right now.');
      }
      return;
    }
    String raw = user.nowPlaying.trim();
    raw = raw
        .replaceFirst(RegExp(r'^[🎵📻]\s*'), '')
        .replaceFirst(RegExp(r'^LIVE\s*'), '')
        .trim();
    String title = raw;
    String artist = user.handle.trim().isEmpty ? user.displayName : '@${user.handle.trim()}';
    final int split = raw.indexOf(' · ');
    if (split > 0) {
      title = raw.substring(0, split).trim();
      artist = raw.substring(split + 3).trim();
    }
    if (title.isEmpty) title = 'Live track';
    final MusicTrack track = MusicTrack(
      id: 'listen_${user.id}_${url.hashCode}',
      title: title,
      artist: artist.isEmpty ? user.displayName : artist,
      audioUrl: url,
      uploadedBy: user.id,
      uploaderName: user.displayName,
      artworkUrl: user.avatarUrl,
    );
    await MusicPlayerService.instance.playTrack(track);
    if (context.mounted) {
      final String? err = MusicPlayerService.instance.error;
      showPimpoToast(context, err ?? 'Playing $title', coral: err != null);
    }
  }

  Future<void> _message(BuildContext dialogContext, UserProfile current) async {
    final NavigatorState nav = Navigator.of(dialogContext, rootNavigator: true);
    final BuildContext rootContext = nav.context;
    Navigator.of(dialogContext).pop();
    final CircleThread? thread = controller.openDirectWithProfile(current);
    if (thread == null) {
      if (rootContext.mounted) {
        showPimpoToast(rootContext, 'Add ${current.displayName} as a friend to chat.', coral: true);
      }
      return;
    }
    if (onOpenChat != null) {
      onOpenChat!(thread);
    } else {
      controller.selectTab(1);
    }
  }

  Future<void> _call(BuildContext dialogContext, UserProfile current) async {
    final NavigatorState nav = Navigator.of(dialogContext, rootNavigator: true);
    final BuildContext rootContext = nav.context;
    Navigator.of(dialogContext).pop();
    final CallService calls = CallService.instance;
    calls.startListening(
      userId: controller.selfId,
      displayName: controller.identity.name,
      handle: controller.handle,
    );
    final String label = current.displayName.trim().isNotEmpty
        ? current.displayName.trim()
        : (current.handle.isNotEmpty ? '@${current.handle}' : 'Pimpo user');
    final bool ok = await calls.startCall(
      peerId: current.id,
      peerName: label,
      video: false,
      selfName: controller.identity.name,
      selfHandle: controller.handle,
    );
    if (!rootContext.mounted) return;
    if (!ok) {
      showPimpoToast(rootContext, calls.lastError ?? 'Could not start the call.', coral: true);
      return;
    }
    await nav.push(
      MaterialPageRoute<void>(builder: (_) => CallScreen(controller: controller)),
    );
  }

  Future<void> _wave(BuildContext dialogContext, UserProfile current) async {
    final bool ok = await controller.waveUser(current);
    if (!dialogContext.mounted) return;
    final String handleText = current.handle.isEmpty ? current.displayName : '@${current.handle}';
    showPimpoToast(
      dialogContext,
      ok
          ? '👋 Wave sent to $handleText'
          : (controller.hasWaved(current.id) ? 'Wave cooldown active. Try again soon.' : 'Could not send wave.'),
      coral: !ok,
    );
  }

  @override
  Widget build(BuildContext context) {
    return PimpoCard(
      radius: 24,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: ListenableBuilder(
        listenable: Listenable.merge(<Listenable>[controller, V1SafetyService.instance]),
        builder: (BuildContext context, Widget? _) {
          final UserProfile current = controller.profiles[profile.id] ?? profile;
          final bool ownCard = current.id == controller.selfId || current.id == controller.identity.id;
          final bool friendCard = controller.isFriend(current.id);
          final bool ghostedCard = V1SafetyService.instance.isGhosted(current.id);
          final bool blockedCard = controller.isBlocked(current.id);
          final String handle = current.handle.trim();
          final String bio = current.bio.trim();
          final String nowPlaying = current.nowPlaying.trim();
          final DateTime? seen = current.realLastSeen ?? current.lastSeen;

          VibeNote? latestVibe;
          for (final VibeNote note in controller.activeVibeNotes) {
            if (note.authorId != current.id) continue;
            if (latestVibe == null || note.createdAt.isAfter(latestVibe.createdAt)) {
              latestVibe = note;
            }
          }
          PulseStory? latestStory;
          for (final PulseStory story in controller.activeStories) {
            if (story.authorId != current.id) continue;
            latestStory ??= story;
          }
          HangoutDrop? latestDrop;
          for (final HangoutDrop drop in controller.activeHangoutDrops) {
            if (drop.authorId == current.id || drop.hasAttendee(current.id)) {
              if (latestDrop == null || drop.createdAt.isAfter(latestDrop.createdAt)) {
                latestDrop = drop;
              }
            }
          }

          final List<Widget> activity = <Widget>[
            if (latestVibe != null)
              _TopActivityRow(
                icon: Icons.music_note_rounded,
                color: PimpoColors.marigold,
                title: 'Vibe · ${latestVibe.text}',
                time: pimpoAgo(latestVibe.createdAt),
              ),
            if (latestStory != null)
              _TopActivityRow(
                icon: Icons.auto_awesome_rounded,
                color: PimpoColors.cobalt,
                title: 'Story · ${latestStory.title}',
                time: latestStory.timeLabel,
              ),
            if (latestDrop != null)
              _TopActivityRow(
                icon: Icons.local_fire_department_rounded,
                color: PimpoColors.vermilion,
                title: 'Hangout · ${latestDrop.title} · ${latestDrop.place}',
                time: 'ends ${pimpoClock(latestDrop.expiresAt.toLocal())}',
              ),
          ];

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
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Stack(
                      clipBehavior: Clip.none,
                      children: <Widget>[
                        AvatarCircle(
                          name: current.displayName,
                          size: 50,
                          imageUrl: current.avatarUrl,
                          cacheKey: current.id,
                        ),
                        Positioned(
                          right: -1,
                          bottom: -1,
                          child: Container(
                            padding: const EdgeInsets.all(2.5),
                            decoration: BoxDecoration(color: context.pCard, shape: BoxShape.circle),
                            child: PresenceDot(state: pimpoPresenceInfo(current).state, size: 10),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 11),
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
                                  style: context.pStyle(size: 16, weight: FontWeight.w800),
                                ),
                              ),
                              if (current.isAdmin) ...<Widget>[
                                const SizedBox(width: 5),
                                const PimpoBadge(label: 'Admin', color: PimpoColors.violet),
                              ],
                            ],
                          ),
                          const SizedBox(height: 1),
                          Text(
                            handle.isEmpty ? '@unknown' : '@$handle',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.pMono(size: 11, weight: FontWeight.w700, color: context.pPersimmon),
                          ),
                          const SizedBox(height: 4),
                          PresenceBadge(profile: current),
                          const SizedBox(height: 2),
                          Text(
                            pimpoLastSeenLabel(seen),
                            style: context.pMono(size: 8.5, color: context.pMuted),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    PimpoIconButton(
                      icon: Icons.close_rounded,
                      tooltip: 'Close user card',
                      size: 30,
                      onTap: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                if (bio.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 10),
                  ExpandableText(
                    bio,
                    maxLines: 3,
                    style: context.pStyle(size: 11.5, color: context.pMuted, height: 1.4),
                  ),
                ],
                V1AnthemCard(profile: current, controller: controller, compact: true),
                if (current.badges.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: V1BadgePills(badges: current.badges),
                  ),
                const SizedBox(height: 12),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: V8PillButton(
                        label: 'DM',
                        icon: Icons.chat_bubble_rounded,
                        color: PimpoColors.cobalt,
                        filled: true,
                        height: 34,
                        fontSize: 10.5,
                        expand: true,
                        onTap: () => unawaited(_message(context, current)),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: V8PillButton(
                        label: 'Call',
                        icon: Icons.call_rounded,
                        color: PimpoColors.jade,
                        filled: true,
                        height: 34,
                        fontSize: 10.5,
                        expand: true,
                        onTap: () => unawaited(_call(context, current)),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: V8PillButton(
                        label: 'Wave',
                        icon: Icons.waving_hand_rounded,
                        color: PimpoColors.marigold,
                        height: 34,
                        fontSize: 10.5,
                        expand: true,
                        onTap: () => unawaited(_wave(context, current)),
                      ),
                    ),
                  ],
                ),
                if (!ownCard) ...<Widget>[
                  const SizedBox(height: 8),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: V8PillButton(
                          label: ghostedCard ? 'Unghost' : 'Ghost',
                          icon: ghostedCard ? Icons.visibility_rounded : Icons.visibility_off_rounded,
                          color: PimpoColors.violet,
                          filled: ghostedCard,
                          height: 34,
                          fontSize: 10,
                          expand: true,
                          onTap: () => unawaited(_v1ToggleGhost(context, current)),
                        ),
                      ),
                      if (friendCard) ...<Widget>[
                        const SizedBox(width: 6),
                        Expanded(
                          child: V8PillButton(
                            label: 'Dedicate',
                            icon: Icons.favorite_rounded,
                            color: PimpoColors.vermilion,
                            height: 34,
                            fontSize: 10,
                            expand: true,
                            onTap: () => unawaited(_v1DedicateToProfile(context, controller, current)),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: V8PillButton(
                          label: blockedCard ? 'Unblock' : 'Block',
                          icon: blockedCard ? Icons.lock_open_rounded : Icons.block_rounded,
                          color: PimpoColors.persimmon,
                          filled: blockedCard,
                          height: 34,
                          fontSize: 10,
                          expand: true,
                          onTap: () => unawaited(_v1ToggleBlocked(context, controller, current)),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: V8PillButton(
                          label: 'Report',
                          icon: Icons.flag_rounded,
                          color: PimpoColors.marigold,
                          height: 34,
                          fontSize: 10,
                          expand: true,
                          onTap: () => unawaited(_v1ReportUser(context, controller, current)),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                  decoration: BoxDecoration(
                    color: context.pField,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: context.pLine.withValues(alpha: 0.75)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          const Icon(Icons.graphic_eq_rounded, size: 14, color: PimpoColors.cobalt),
                          const SizedBox(width: 5),
                          Text(
                            'NOW PLAYING',
                            style: context.pMono(size: 8.5, weight: FontWeight.w900, color: PimpoColors.cobalt, letterSpacing: 0.6),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      if (nowPlaying.isEmpty)
                        Text(
                          'Not playing anything right now.',
                          style: context.pStyle(size: 10.5, color: context.pMuted),
                        )
                      else
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                nowPlaying,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: context.pStyle(size: 11.5, weight: FontWeight.w700, height: 1.3),
                              ),
                            ),
                            const SizedBox(width: 8),
                            V8PillButton(
                              label: 'Listen Along',
                              icon: Icons.headphones_rounded,
                              color: PimpoColors.cobalt,
                              filled: true,
                              height: 30,
                              fontSize: 9.5,
                              onTap: () => unawaited(_listenAlong(context, current)),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: <Widget>[
                    const Icon(Icons.history_rounded, size: 14, color: PimpoColors.violet),
                    const SizedBox(width: 5),
                    Text(
                      'RECENT ACTIVITY',
                      style: context.pMono(size: 8.5, weight: FontWeight.w900, color: PimpoColors.violet, letterSpacing: 0.6),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                if (activity.isEmpty)
                  Text(
                    'No recent activity yet.',
                    style: context.pStyle(size: 10.5, color: context.pMuted),
                  )
                else
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      for (int i = 0; i < activity.length; i++) ...<Widget>[
                        if (i > 0) const SizedBox(height: 5),
                        activity[i],
                      ],
                    ],
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _TopActivityRow extends StatelessWidget {
  const _TopActivityRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.time,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String time;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
      decoration: BoxDecoration(
        color: context.pField,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: context.pLine.withValues(alpha: 0.6)),
      ),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.pStyle(size: 10.5, weight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 6),
          Text(time, style: context.pMono(size: 8, color: context.pMuted)),
        ],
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
