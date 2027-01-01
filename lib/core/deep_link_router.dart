import 'dart:async';

import 'package:flutter/material.dart';

import '../features/v1_pack/chill_social_pack.dart';
import '../features/v1_pack/comms_pack.dart';
import '../screens/admin_console.dart';
import '../screens/call_screen.dart';
import '../screens/chats_screen.dart';
import '../screens/social_sections.dart';
import 'app_state.dart';
import 'call_service.dart';
import 'music_player_service.dart';
import 'theme.dart';
import 'update_checker.dart';
import 'user_profile_sheet.dart';
import 'widgets.dart';

/// Shared router for Activity rows and local notification payloads (v0.9.5).
Future<void> handleNotificationPayload(
  BuildContext context,
  PimpoController controller,
  String payload,
) async {
  final String clean = payload.trim();
  if (clean.isEmpty) return;
  if (clean == 'admin_approval') {
    if (controller.isAdmin) {
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AdminConsole(controller: controller)));
    } else {
      controller.selectTab(2);
    }
    return;
  }
  if (clean == 'update') {
    await _showUpdateDialog(context, controller);
    return;
  }
  if (clean == 'sync' || clean == 'scanning') return;
  if (clean == 'radar') {
    controller.selectTab(3);
    return;
  }
  if (clean.startsWith('story:')) {
    await _openStoryById(context, controller, clean.substring('story:'.length).trim());
    return;
  }
  if (clean.startsWith('chill:')) {
    await _openChill(context, controller, roomId: clean.substring('chill:'.length).trim());
    return;
  }
  if (clean.startsWith('hangout:')) {
    await _openHangout(context, controller, clean.substring('hangout:'.length).trim());
    return;
  }
  if (clean.startsWith('activity:')) {
    final String id = clean.substring('activity:'.length).trim();
    for (final ActivityItem item in controller.activityFeed) {
      if (item.id == id) {
        await openActivityItem(context, controller, item);
        return;
      }
    }
    if (id.startsWith('dedication_')) {
      final String msgId = id.substring('dedication_'.length).trim();
      for (final ActivityItem item in controller.activityFeed) {
        if (item.type == 'dedication' && item.targetId == msgId) {
          await openActivityItem(context, controller, item);
          return;
        }
      }
      controller.selectTab(4);
      return;
    }
    if (id.startsWith('story_')) {
      await _openStoryById(context, controller, id.substring('story_'.length).trim());
      return;
    }
    if (id.startsWith('hangout_')) {
      await _openHangout(context, controller, id.substring('hangout_'.length).trim());
      return;
    }
    return;
  }
  if (clean.startsWith('call:')) {
    final String callId = clean.substring('call:'.length).trim();
    await _openCall(context, controller, callId: callId);
    return;
  }
  if (clean.startsWith('admin:')) {
    final String id = clean.substring('admin:'.length).trim();
    for (final ActivityItem item in controller.activityFeed) {
      if (item.targetId == id || item.id == 'admin_$id') {
        if (item.type == 'radar_request') {
          await _showRadarRequestDialog(context, controller);
          return;
        }
        await _showAdminNotice(context, controller, item.title, item.body, targetId: id);
        return;
      }
    }
    await _showAdminNotice(context, controller, 'Admin notice', 'Open Activity to view this notice.', targetId: id);
    return;
  }
}

Future<void> openActivityItem(
  BuildContext context,
  PimpoController controller,
  ActivityItem item,
) async {
  switch (item.type) {
    case 'message':
      final CircleThread? thread = item.threadId.isNotEmpty
          ? controller.threadById(item.threadId)
          : _directThreadFor(controller, item.profileId);
      if (thread != null) {
        openChatDetail(context, controller, thread, highlightMessageId: item.targetId);
        return;
      }
      if (item.profileId.isNotEmpty) {
        _openProfile(context, controller, item.profileId);
        return;
      }
      controller.selectTab(1);
      return;
    case 'wave':
      final CircleThread? thread = _directThreadFor(controller, item.profileId);
      if (thread != null) {
        openChatDetail(context, controller, thread);
      } else if (item.profileId.isNotEmpty) {
        _openProfile(context, controller, item.profileId);
      } else {
        controller.selectTab(3);
      }
      return;
    case 'call':
      await _openCall(context, controller, callId: item.targetId, profileId: item.profileId);
      return;
    case 'drop':
      final String id = item.targetId.isNotEmpty ? item.targetId : item.postId;
      if (id.isNotEmpty) {
        controller.focusHomeDrop(id);
      } else {
        controller.selectTab(0);
      }
      return;
    case 'story':
    case 'story_view':
    case 'story_react':
      await _openStoryById(context, controller, item.targetId);
      return;
    case 'music':
      await _openChill(context, controller, trackId: item.targetId);
      return;
    case 'chill_room':
      await _openChill(context, controller, roomId: item.targetId);
      return;
    case 'dedication':
      if (item.threadId.isNotEmpty) {
        final CircleThread? thread = controller.threadById(item.threadId);
        if (thread != null) {
          openChatDetail(context, controller, thread, highlightMessageId: item.targetId);
          return;
        }
      }
      if (item.profileId.isNotEmpty && controller.profiles.containsKey(item.profileId)) {
        _openProfile(context, controller, item.profileId);
        return;
      }
      controller.selectTab(4);
      return;
    case 'hangout':
    case 'hangout_join':
    case 'hangout_chat':
      final String hangoutId = item.targetId.isNotEmpty ? item.targetId : item.postId;
      await _openHangout(context, controller, hangoutId);
      return;
    case 'walk_alert':
      controller.selectTab(3);
      return;
    case 'post':
      final String id = item.targetId.isNotEmpty ? item.targetId : item.postId;
      if (id.isNotEmpty) {
        controller.focusHomePost(id);
      } else {
        controller.selectTab(0);
      }
      return;
    case 'admin_notice':
      await _showAdminNotice(context, controller, item.title, item.body, targetId: item.targetId);
      return;
    case 'radar_request':
      await _showRadarRequestDialog(context, controller);
      return;
    case 'approval':
      if (controller.isAdmin) {
        await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AdminConsole(controller: controller)));
      } else {
        controller.selectTab(2);
      }
      return;
    case 'friend_request':
    case 'friend_accepted':
    case 'radar_ping':
      if (item.profileId.isNotEmpty && controller.profiles.containsKey(item.profileId)) {
        _openProfile(context, controller, item.profileId);
      } else if (item.type == 'radar_ping') {
        controller.selectTab(3);
      } else {
        controller.selectTab(2);
      }
      return;
    default:
      if (item.threadId.isNotEmpty) {
        final CircleThread? thread = controller.threadById(item.threadId);
        if (thread != null) {
          openChatDetail(context, controller, thread, highlightMessageId: item.targetId);
          return;
        }
      }
      if (item.profileId.isNotEmpty) {
        _openProfile(context, controller, item.profileId);
        return;
      }
      controller.openActivity(item);
  }
}

Future<void> _openStoryById(
  BuildContext context,
  PimpoController controller,
  String storyId,
) async {
  final String id = storyId.trim();
  controller.selectTab(0);
  if (id.isEmpty) return;
  PulseStory? story;
  for (final PulseStory s in controller.stories) {
    if (s.id == id) {
      story = s;
      break;
    }
  }
  if (story == null) return;
  await openStoryViewer(context, controller, story);
}

/// v1.1: 1-tap story viewer used by Activity rows and notification payloads.
Future<void> openStoryViewer(
  BuildContext context,
  PimpoController controller,
  PulseStory story,
) async {
  controller.viewStory(story.id);
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext sheetContext) {
      return SafeArea(
        top: false,
        child: Container(
          height: MediaQuery.sizeOf(sheetContext).height * 0.72,
          margin: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: sheetContext.pCard,
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: sheetContext.pLine),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Expanded(child: StoryArt(story: story)),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      story.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: sheetContext.pStyle(size: 14.5, weight: FontWeight.w800),
                    ),
                    if (story.text.trim().isNotEmpty) ...<Widget>[
                      const SizedBox(height: 5),
                      Text(
                        story.text,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: sheetContext.pStyle(size: 13, color: sheetContext.pInk, height: 1.4),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> _openChill(
  BuildContext context,
  PimpoController controller, {
  String roomId = '',
  String trackId = '',
}) async {
  controller.selectTab(4);
  final V1ChillService svc = V1ChillService.instance;
  final String rid = roomId.trim();
  if (rid.isNotEmpty) {
    V1ChillRoom? room;
    for (final V1ChillRoom r in svc.rooms) {
      if (r.id == rid) {
        room = r;
        break;
      }
    }
    if (room == null) {
      try {
        await svc.fetchRooms();
      } catch (_) {}
      for (final V1ChillRoom r in svc.rooms) {
        if (r.id == rid) {
          room = r;
          break;
        }
      }
    }
    if (room != null) {
      await svc.joinRoom(room);
      return;
    }
  }
  final String tid = trackId.trim();
  if (tid.isNotEmpty) {
    for (final MusicTrack track in controller.musicTracks) {
      if (track.id == tid) {
        unawaited(MusicPlayerService.instance.playTrack(track));
        return;
      }
    }
  }
}

Future<void> _openHangout(
  BuildContext context,
  PimpoController controller,
  String hangoutId,
) async {
  final String id = hangoutId.trim();
  HangoutDrop? drop;
  if (id.isNotEmpty) {
    for (final HangoutDrop d in controller.hangoutDrops) {
      if (d.id == id) {
        drop = d;
        break;
      }
    }
  }
  if (drop == null) {
    controller.selectTab(0);
    return;
  }
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => HangoutChatScreen(controller: controller, drop: drop!),
    ),
  );
}

CircleThread? _directThreadFor(PimpoController controller, String userId) {
  final String target = userId.trim().toLowerCase();
  if (target.isEmpty) return null;
  for (final CircleThread thread in controller.threads) {
    if (thread.kind == CircleKind.direct && (thread.peerId ?? '').trim().toLowerCase() == target) {
      return thread;
    }
  }
  return null;
}

void _openProfile(BuildContext context, PimpoController controller, String userId) {
  final UserProfile? profile = controller.profiles[userId];
  if (profile == null) {
    controller.selectTab(0);
    return;
  }
  showUserProfileSheet(
    context,
    controller,
    profile,
    onOpenChat: (CircleThread thread) => openChatDetail(context, controller, thread),
  );
}

Future<void> _openCall(
  BuildContext context,
  PimpoController controller, {
  String callId = '',
  String profileId = '',
}) async {
  final CallService calls = CallService.instance;
  final IncomingCall? pending = calls.pendingIncoming;
  if (pending != null && (callId.isEmpty || pending.callId == callId)) {
    final bool? accept = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text('Incoming ${pending.video ? 'video' : 'audio'} call'),
        content: Text('${pending.displayName} is calling…'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Decline'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Accept'),
          ),
        ],
      ),
    );
    if (accept == true) {
      final bool ok = await calls.acceptCall(pending);
      if (!ok) {
        if (context.mounted) {
          showPimpoToast(context, calls.lastError ?? 'Could not accept the call.', coral: true);
        }
        return;
      }
      if (!context.mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => CallScreen(controller: controller)),
      );
    } else if (accept == false) {
      await calls.declineCall(pending);
    }
    return;
  }
  String peerId = profileId.trim();
  if (peerId.isEmpty && callId.isNotEmpty) {
    for (final ActivityItem item in controller.activityFeed) {
      if (item.type == 'call' && item.targetId == callId && item.profileId.isNotEmpty) {
        peerId = item.profileId;
        break;
      }
    }
  }
  if (peerId.isNotEmpty) {
    final UserProfile profile = controller.profiles[peerId] ??
        UserProfile(id: peerId, handle: '', displayName: 'Pimpo user');
    await _showCallBackDialog(context, controller, profile);
    return;
  }
  controller.selectTab(1);
}

Future<void> _showCallBackDialog(
  BuildContext context,
  PimpoController controller,
  UserProfile peer,
) async {
  final String? mode = await showDialog<String>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      title: const Text('Call back'),
      content: Text('Call ${peer.displayName} on Pimpo?'),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.of(dialogContext).pop('audio'), child: const Text('Audio')),
        FilledButton(onPressed: () => Navigator.of(dialogContext).pop('video'), child: const Text('Video')),
      ],
    ),
  );
  if (mode == null || !context.mounted) return;
  final CallService calls = CallService.instance;
  calls.startListening(
    userId: controller.selfId,
    displayName: controller.identity.name,
    handle: controller.handle,
  );
  final bool ok = await calls.startCall(
    peerId: peer.id,
    peerName: peer.displayName.trim().isEmpty ? (peer.handle.isEmpty ? 'Pimpo user' : '@${peer.handle}') : peer.displayName.trim(),
    video: mode == 'video',
    selfName: controller.identity.name,
    selfHandle: controller.handle,
  );
  if (!context.mounted) return;
  if (!ok) {
    showPimpoToast(context, calls.lastError ?? 'Could not start the call.', coral: true);
    return;
  }
  await Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => CallScreen(controller: controller)),
  );
}

Future<void> _showRadarRequestDialog(
  BuildContext context,
  PimpoController controller,
) async {
  final bool? allow = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      title: Row(
        children: <Widget>[
          const Icon(Icons.my_location_rounded, size: 20, color: PimpoColors.cobalt),
          const SizedBox(width: 8),
          const Expanded(child: Text('Enable Visible on Radar?')),
        ],
      ),
      content: const Text('Allow Pimpo to show your live location on Radar? You can turn this off anytime.'),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Not Now'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Allow'),
        ),
      ],
    ),
  );
  if (allow != true || !context.mounted) return;
  await controller.setShowOnRadar(true);
  if (!context.mounted) return;
  final String? err = controller.radarSyncError;
  showPimpoToast(
    context,
    err == null || err.isEmpty ? 'Visible on Radar enabled.' : err,
    coral: err != null && err.isNotEmpty,
  );
}

Future<void> _showAdminNotice(
  BuildContext context,
  PimpoController controller,
  String title,
  String body, {
  String targetId = '',
}) async {
  await showDialog<void>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      title: Row(
        children: <Widget>[
          const Icon(Icons.campaign_rounded, size: 20, color: PimpoColors.violet),
          const SizedBox(width: 8),
          Expanded(child: Text(title.isEmpty ? 'Admin notice' : title)),
        ],
      ),
      content: Text(body.trim().isEmpty ? 'Admin notice from Pimpo.' : body.trim()),
      actions: <Widget>[
        if (controller.isAdmin)
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              unawaited(Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => AdminConsole(controller: controller)),
              ));
            },
            child: const Text('Admin Console'),
          ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('OK'),
        ),
      ],
    ),
  );
}

Future<void> _showUpdateDialog(BuildContext context, PimpoController controller) async {
  await controller.checkForUpdates(silent: false);
  if (!context.mounted) return;
  final UpdateInfo? info = controller.availableUpdate;
  if (info == null) {
    showPimpoToast(context, "You're on the latest version (v$appVersion).");
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      title: Text('Update ${info.tagName} ready'),
      content: Text(
        (info.notes.trim().isEmpty ? 'A newer Pimpo build is available.' : info.notes.trim()),
        maxLines: 6,
        overflow: TextOverflow.ellipsis,
      ),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('Later')),
        FilledButton(
          onPressed: () {
            Navigator.of(dialogContext).pop();
            unawaited(controller.performOneClickUpdate());
          },
          child: const Text('Install'),
        ),
      ],
    ),
  );
}
