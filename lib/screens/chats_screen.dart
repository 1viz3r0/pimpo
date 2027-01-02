import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/app_state.dart';
import '../core/call_service.dart';
import '../core/media_storage_service.dart';
import '../core/music_widgets.dart';
import '../core/photo_picker.dart';
import '../core/supabase_service.dart';
import '../core/theme.dart';
import '../core/user_profile_sheet.dart';
import '../core/v8_widgets.dart';
import '../core/widgets.dart';
import 'call_history_screen.dart';
import 'call_screen.dart';
import 'chill_screen.dart';
import 'contacts_screen.dart';
import '../features/v1_pack/comms_pack.dart';
import '../features/v1_pack/motion_kit.dart';
import '../features/v1_pack/safety_privacy_pack.dart';
import '../features/v1_pack/security_ux_pack.dart';
import 'social_sections.dart';

/// Opens the keyboard-safe full-screen chat. No bottom nav, no stacked tabs.
void openChatDetail(
  BuildContext context,
  PimpoController controller,
  CircleThread thread, {
  String? highlightMessageId,
}) {
  controller.selectCircleThread(thread.id);
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ChatDetailScreen(
        controller: controller,
        threadId: thread.id,
        highlightMessageId: highlightMessageId,
      ),
    ),
  );
}

class _GroupCallPick {
  const _GroupCallPick(this.picked, this.video);

  final List<UserProfile> picked;
  final bool video;
}

/// Multi-select friend picker used by ChatsScreen and ChatDetailScreen.
/// Requires 2+ friends and starts an Audio or Video group call on one call_id.
Future<void> openGroupCallPicker(
  BuildContext context,
  PimpoController controller, {
  String? preselectId,
}) async {
  final String me = controller.selfId;
  final List<UserProfile> friends = controller.friends
      .where((UserProfile p) => p.id.isNotEmpty && p.id != me)
      .toList();
  final String pre = (preselectId ?? '').trim();
  if (pre.isNotEmpty && !friends.any((UserProfile p) => p.id == pre)) {
    final UserProfile? peer = controller.profiles[pre];
    if (peer != null) friends.insert(0, peer);
  }
  if (friends.length < 2) {
    showPimpoToast(context, 'Add at least 2 friends to start a group call.', coral: true);
    return;
  }
  final Set<String> selected = <String>{};
  if (pre.isNotEmpty && friends.any((UserProfile p) => p.id == pre)) selected.add(pre);
  final _GroupCallPick? pick = await showModalBottomSheet<_GroupCallPick>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext sheetContext) {
      return StatefulBuilder(
        builder: (BuildContext sheetContext, StateSetter setSheetState) {
          final List<UserProfile> chosen = friends
              .where((UserProfile p) => selected.contains(p.id))
              .toList();
          final bool canStart = chosen.length >= 2;
          return SafeArea(
            top: false,
            child: Container(
              margin: const EdgeInsets.all(12),
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.78),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: sheetContext.pCard,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: sheetContext.pLine),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const SizedBox(height: 10),
                  Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: sheetContext.pLine,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
                    child: Row(
                      children: <Widget>[
                        const Icon(Icons.group_add_rounded, size: 20, color: PimpoColors.violet),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Group Call',
                            style: sheetContext.pStyle(size: 15, weight: FontWeight.w900),
                          ),
                        ),
                        Text(
                          '${selected.length} SELECTED',
                          style: sheetContext.pMono(size: 9, color: PimpoColors.violet, weight: FontWeight.w800),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
                    child: Text(
                      'Pick 2 or more friends to call together on one shared call.',
                      style: sheetContext.pStyle(size: 10.5, color: sheetContext.pMuted, height: 1.3),
                    ),
                  ),
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                      itemCount: friends.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 7),
                      itemBuilder: (BuildContext context, int index) {
                        final UserProfile friend = friends[index];
                        final bool checked = selected.contains(friend.id);
                        final String handle =
                            friend.handle.trim().isEmpty ? '' : '@${friend.handle.trim()}';
                        return Material(
                          color: checked
                              ? PimpoColors.violet.withValues(alpha: sheetContext.pDark ? 0.18 : 0.10)
                              : sheetContext.pField,
                          borderRadius: BorderRadius.circular(16),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: () {
                              setSheetState(() {
                                if (checked) {
                                  selected.remove(friend.id);
                                } else {
                                  selected.add(friend.id);
                                }
                              });
                            },
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(8, 8, 10, 8),
                              child: Row(
                                children: <Widget>[
                                  Checkbox(
                                    value: checked,
                                    activeColor: PimpoColors.violet,
                                    onChanged: (bool? value) {
                                      setSheetState(() {
                                        if (value == true) {
                                          selected.add(friend.id);
                                        } else {
                                          selected.remove(friend.id);
                                        }
                                      });
                                    },
                                  ),
                                  AvatarCircle(
                                    name: friend.displayName,
                                    size: 40,
                                    imageUrl: friend.avatarUrl,
                                    cacheKey: friend.id,
                                  ),
                                  const SizedBox(width: 9),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: <Widget>[
                                        Text(
                                          friend.displayName.trim().isEmpty
                                              ? 'Pimpo user'
                                              : friend.displayName.trim(),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: sheetContext.pStyle(size: 13, weight: FontWeight.w800),
                                        ),
                                        if (handle.isNotEmpty)
                                          Text(
                                            handle,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: sheetContext.pMono(size: 9.5, color: sheetContext.pMuted),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 14),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: V8PillButton(
                            label: 'Start Audio Call',
                            icon: Icons.call_rounded,
                            color: PimpoColors.mint,
                            filled: true,
                            height: 42,
                            fontSize: 10,
                            expand: true,
                            onTap: canStart
                                ? () => Navigator.of(sheetContext).pop(_GroupCallPick(chosen, false))
                                : null,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: V8PillButton(
                            label: 'Start Video Call',
                            icon: Icons.videocam_rounded,
                            color: PimpoColors.cobalt,
                            filled: true,
                            height: 42,
                            fontSize: 10,
                            expand: true,
                            onTap: canStart
                                ? () => Navigator.of(sheetContext).pop(_GroupCallPick(chosen, true))
                                : null,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
  if (pick == null || pick.picked.length < 2 || !context.mounted) return;
  final CallService calls = CallService.instance;
  calls.startListening(
    userId: controller.selfId,
    displayName: controller.identity.name,
    handle: controller.handle,
  );
  final List<CallTarget> targets = pick.picked
      .map((UserProfile p) => CallTarget(
            id: p.id,
            name: p.displayName.trim().isEmpty ? 'Pimpo user' : p.displayName.trim(),
          ))
      .toList();
  final bool ok = await calls.startGroupCall(
    peers: targets,
    video: pick.video,
    selfName: controller.identity.name,
    selfHandle: controller.handle,
  );
  if (!context.mounted) return;
  if (!ok) {
    showPimpoToast(context, calls.lastError ?? 'Could not start the group call.', coral: true);
    return;
  }
  await Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => CallScreen(controller: controller)),
  );
}

class ChatsScreen extends StatefulWidget {
  const ChatsScreen({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<ChatsScreen> createState() => _ChatsScreenState();
}

class _ChatsScreenState extends State<ChatsScreen> {
  int _tab = 0;

  void _openProfile(BuildContext context, UserProfile? profile) {
    if (profile == null) return;
    showTopUserCard(
      context,
      widget.controller,
      profile,
      onOpenChat: (CircleThread thread) => openChatDetail(context, widget.controller, thread),
    );
  }

  Future<void> _openHiddenChats(BuildContext context) async {
    if (!await requireV1Auth(context)) return;
    if (!context.mounted) return;
    await showHiddenChatsSheet(
      context,
      widget.controller,
      onOpen: (CircleThread thread) => openChatDetail(context, widget.controller, thread),
    );
  }

  Future<void> _threadActions(BuildContext context, CircleThread thread) async {
    final V1SafetyService svc = V1SafetyService.instance;
    final bool hidden = svc.isChatHidden(thread.id);
    final String? action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) => SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.all(12),
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
          decoration: BoxDecoration(
            color: sheetContext.pCard,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: sheetContext.pLine),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ListTile(
                leading: Icon(
                  hidden ? Icons.visibility_rounded : Icons.visibility_off_rounded,
                  size: 20,
                  color: PimpoColors.violet,
                ),
                title: Text(
                  hidden ? 'Unhide Chat' : 'Hide Chat',
                  style: sheetContext.pStyle(size: 13, weight: FontWeight.w700),
                ),
                subtitle: Text(
                  hidden ? 'Show it in the main chat list.' : 'Hide behind the lock icon.',
                  style: sheetContext.pStyle(size: 10.5, color: sheetContext.pMuted),
                ),
                onTap: () => Navigator.of(sheetContext).pop('toggle'),
              ),
            ],
          ),
        ),
      ),
    );
    if (action != 'toggle' || !context.mounted) return;
    await svc.toggleHiddenChat(thread.id);
    if (!context.mounted) return;
    showPimpoToast(context, hidden ? 'Chat unhidden.' : 'Chat hidden behind the lock icon.');
  }

  Future<void> _addVibeNote() async {
    final String? text = await showV8TextSheet(
      context,
      title: 'Set a Vibe Note',
      hint: 'Write a vibe note',
      maxLength: 60,
      maxLines: 2,
      saveLabel: 'Post note',
    );
    if (text == null || text.trim().isEmpty || !mounted) return;
    final VibeNote? note = await widget.controller.addVibeNote(text);
    if (!mounted) return;
    showPimpoToast(context, note == null ? 'Could not add note.' : 'Vibe Note posted.', coral: note == null);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[widget.controller, V1SafetyService.instance]),
      builder: (BuildContext context, Widget? _) {
        final PimpoController c = widget.controller;
        final V1SafetyService safety = V1SafetyService.instance;
        final List<CircleThread> threads = c.threadsForTab(_tab)
            .where((CircleThread t) => !safety.isChatHidden(t.id))
            .toList()
          ..sort((CircleThread a, CircleThread b) {
            final DateTime at = a.lastMessage?.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
            final DateTime bt = b.lastMessage?.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
            return bt.compareTo(at);
          });
        final List<FriendRequest> requests = c.incomingRequests;
        return RefreshIndicator(
          color: PimpoColors.cobalt,
          backgroundColor: context.pCard,
          onRefresh: c.refresh,
          child: ListView(
          physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 22),
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Container(width: 5, height: 20, color: PimpoColors.cobalt),
                          const SizedBox(width: 7),
                          Text(
                            'CHAT',
                            style: context.pMono(size: 13, weight: FontWeight.w900, color: context.pInk, letterSpacing: 1.1),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                GestureDetector(
                  onTap: () => unawaited(_openHiddenChats(context)),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(999), border: Border.all(color: context.pLine)),
                    child: Text('Hidden', style: context.pMono(size: 8.5, color: context.pMuted)),
                  ),
                ),
                const SizedBox(width: 4),
                GestureDetector(
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CallHistoryScreen(controller: c))),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(999), border: Border.all(color: context.pLine)),
                    child: Text('Call History', style: context.pMono(size: 8.5, color: context.pMuted)),
                  ),
                ),
                const SizedBox(width: 4),
                GestureDetector(
                  onTap: () => unawaited(openGroupCallPicker(context, c)),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(999), border: Border.all(color: context.pLine)),
                    child: Text('Group Call', style: context.pMono(size: 8.5, color: context.pMuted)),
                  ),
                ),
                const SizedBox(width: 4),
                GestureDetector(
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ContactsScreen(controller: c))),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(999), border: Border.all(color: context.pLine)),
                    child: Text('Contacts', style: context.pMono(size: 8.5, color: context.pMuted)),
                  ),
                ),
              ],
            ),
            if (_tab == 0) ...<Widget>[
              const SizedBox(height: 10),
              const V8SectionHeader(
                title: 'VIBES & LISTENING',
                accent: PimpoColors.vermilion,
                icon: Icons.auto_awesome_rounded,
              ),
              const SizedBox(height: 4),
              _FriendsVibeRail(controller: c, onOpenProfile: _openProfile),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                child: Row(
                  children: <Widget>[
                    V8PillButton(
                      label: 'Vibe Note',
                      icon: Icons.music_note_rounded,
                      color: PimpoColors.marigold,
                      height: 30,
                      fontSize: 9.5,
                      onTap: _addVibeNote,
                    ),
                    const SizedBox(width: 7),
                    V8PillButton(
                      label: 'Listening',
                      icon: Icons.headphones_rounded,
                      color: PimpoColors.violet,
                      height: 30,
                      fontSize: 9.5,
                      onTap: () => showNowPlayingSheet(context, c),
                    ),
                    const SizedBox(width: 7),
                    V8PillButton(
                      label: 'Chill Lounge',
                      icon: Icons.nightlife_rounded,
                      color: PimpoColors.cobalt,
                      filled: true,
                      height: 30,
                      fontSize: 9.5,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(builder: (_) => ChillScreen(controller: c)),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ] else
              const SizedBox(height: 12),
            V8SectionHeader(
              title: _tab == 0 ? 'DIRECT MESSAGES' : 'ROOMS',
              accent: PimpoColors.cobalt,
              icon: Icons.chat_bubble_rounded,
            ),
            const SizedBox(height: 4),
            PimpoSegmented(
              labels: const <String>['Direct', 'Rooms'],
              selectedIndex: _tab,
              expand: true,
              onChanged: (int index) => setState(() => _tab = index),
            ),
            if (requests.isNotEmpty && _tab == 0) ...<Widget>[
              const SizedBox(height: 12),
              for (final FriendRequest request in requests) ...<Widget>[
                _RequestCard(controller: c, request: request),
                const SizedBox(height: 7),
              ],
            ],
            const SizedBox(height: 12),
            if (threads.isEmpty)
              V8EmptyHint(
                icon: _tab == 0 ? Icons.chat_bubble_outline_rounded : Icons.groups_2_outlined,
                title: _tab == 0 ? 'No direct chats' : 'No rooms',
              )
            else
              for (final CircleThread thread in threads)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _ThreadTile(
                    key: ValueKey<String>('thread-${thread.id}'),
                    controller: c,
                    thread: thread,
                    onTap: () => openChatDetail(context, c, thread),
                    onLongPress: () => unawaited(_threadActions(context, thread)),
                    onHide: () => unawaited(V1SafetyService.instance.toggleHiddenChat(thread.id)),
                  ),
                ),
          ],
          ),
        );
      },
    );
  }
}

class _RequestCard extends StatelessWidget {
  const _RequestCard({required this.controller, required this.request});

  final PimpoController controller;
  final FriendRequest request;

  @override
  Widget build(BuildContext context) {
    final UserProfile? profile = controller.profiles[request.fromUserId];
    final String name = profile?.displayName ?? 'Neighbour';
    return Container(
      padding: const EdgeInsets.fromLTRB(11, 9, 9, 9),
      decoration: BoxDecoration(
        color: PimpoColors.persimmon.withValues(alpha: context.pDark ? 0.10 : 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: PimpoColors.persimmon.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: <Widget>[
          AvatarCircle(
            name: name,
            size: 32,
            imageUrl: profile?.avatarUrl ?? '',
            cacheKey: profile?.id ?? '',
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.pStyle(size: 12, weight: FontWeight.w800)),
                Text('wants to connect', style: context.pMono(size: 8.5, color: context.pMuted)),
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

class _ThreadTile extends StatefulWidget {
  const _ThreadTile({
    super.key,
    required this.controller,
    required this.thread,
    required this.onTap,
    this.onLongPress,
    this.onHide,
  });

  final PimpoController controller;
  final CircleThread thread;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onHide;

  @override
  State<_ThreadTile> createState() => _ThreadTileState();
}

class _ThreadTileState extends State<_ThreadTile> {
  bool _collapsing = false;

  @override
  Widget build(BuildContext context) {
    final PimpoController controller = widget.controller;
    final CircleThread thread = widget.thread;
    final UserProfile? peer = thread.peerId == null ? null : controller.profiles[thread.peerId!];
    final CircleMessage? last = thread.lastMessage;
    final bool direct = thread.kind == CircleKind.direct;
    final String title = direct ? (peer?.displayName ?? thread.title) : thread.title;
    final String preview = last == null
        ? 'No messages'
        : '${last.mine ? 'You: ' : (direct ? '' : '${last.senderName}: ')}${v1MessagePreview(last)}';
    final Widget tile = InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: Container(
        padding: const EdgeInsets.fromLTRB(11, 10, 11, 10),
        decoration: context.pZineCard(radius: 4),
        child: Row(
          children: <Widget>[
            Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                if (direct)
                  AvatarCircle(
                    name: title,
                    size: 42,
                    imageUrl: peer?.avatarUrl ?? '',
                    cacheKey: peer?.id ?? '',
                  )
                else
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: PimpoColors.mint.withValues(alpha: 0.13),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: const Icon(Icons.groups_rounded, size: 21, color: PimpoColors.mint),
                  ),
                if (direct)
                  Positioned(
                    right: -1,
                    bottom: -1,
                    child: Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(color: context.pCard, shape: BoxShape.circle),
                      child: PresenceDot(state: pimpoPresenceInfo(peer).state, size: 10),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.pStyle(size: 13, weight: FontWeight.w800),
                        ),
                      ),
                      if (last != null)
                        Text(pimpoAgo(last.createdAt), style: context.pMono(size: 8, color: context.pMuted)),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          preview,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.pStyle(size: 11, color: context.pMuted),
                        ),
                      ),
                      if (thread.unread > 0)
                        Container(
                          margin: const EdgeInsets.only(left: 6),
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(color: PimpoColors.vermilion, borderRadius: BorderRadius.circular(999)),
                          child: Text(
                            '${thread.unread}',
                            style: context.pMono(size: 8, weight: FontWeight.w800, color: Colors.white),
                          ),
                        )
                      else if (last != null && last.mine)
                        Padding(
                          padding: const EdgeInsets.only(left: 5),
                          child: Text(
                            last.seenAt != null
                                ? '✓✓'
                                : (last.delivery == DeliveryState.queued ? '…' : '✓'),
                            style: context.pMono(
                              size: 9,
                              weight: FontWeight.w800,
                              color: last.seenAt != null ? PimpoColors.cobalt : context.pMuted,
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (direct && (peer?.nowPlaying.trim() ?? '').isNotEmpty) ...<Widget>[
                    const SizedBox(height: 3),
                    Row(
                      children: <Widget>[
                        Icon(Icons.music_note_outlined, size: 11, color: context.pMuted),
                        const SizedBox(width: 3),
                        Expanded(
                          child: Text(
                            peer!.nowPlaying.trim(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.pMono(size: 8, color: context.pMuted),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return DeleteCollapseItem(
      collapsed: _collapsing,
      onCollapsed: () {
        final VoidCallback? hide = widget.onHide;
        if (hide != null) hide();
      },
      child: SwipeActionRow(
        actions: <SwipeAction>[
          SwipeAction(
            label: 'Reply',
            icon: Icons.reply_rounded,
            color: PimpoColors.cobalt,
            onTap: widget.onTap,
          ),
          SwipeAction(
            label: 'Hide',
            icon: Icons.visibility_off_rounded,
            color: PimpoColors.violet,
            onTap: () {
              if (!mounted) return;
              setState(() => _collapsing = true);
            },
          ),
        ],
        child: tile,
      ),
    );
  }
}

class ChatDetailScreen extends StatefulWidget {
  const ChatDetailScreen({
    super.key,
    required this.controller,
    required this.threadId,
    this.highlightMessageId,
  });

  final PimpoController controller;
  final String threadId;
  final String? highlightMessageId;

  @override
  State<ChatDetailScreen> createState() => _ChatDetailScreenState();
}

class _ChatDetailScreenState extends State<ChatDetailScreen> {
  final TextEditingController _input = TextEditingController();
  final FocusNode _focus = FocusNode();
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _highlightKey = GlobalKey();
  int _lastCount = 0;
  bool _sending = false;
  bool _viewOnce = false;
  String? _highlightedId;
  bool _highlightScheduled = false;
  Timer? _highlightTimer;

  int? _disappearSeconds;
  RealtimeChannel? _typingChannel;
  Timer? _typingHideTimer;
  DateTime? _lastTypingSentAt;
  bool _peerTyping = false;

  final AudioRecorder _audioRecorder = AudioRecorder();
  bool _recording = false;
  String? _recordPath;
  DateTime? _recordStartedAt;
  Timer? _recordLimitTimer;
  Timer? _recordUiTimer;
  final AudioPlayer _player = AudioPlayer();
  StreamSubscription<PlayerState>? _playerStateSub;
  StreamSubscription<void>? _playerCompleteSub;
  String? _playingMessageId;
  bool _playing = false;
  double _voiceSpeed = 1.0;
  CircleMessage? _replyingTo;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onController);
    final String? rawHighlight = widget.highlightMessageId?.trim();
    _highlightedId = rawHighlight == null || rawHighlight.isEmpty ? null : rawHighlight;
    final CircleThread? thread = widget.controller.threadById(widget.threadId);
    _lastCount = thread?.messages.length ?? 0;
    _playerStateSub = _player.onPlayerStateChanged.listen((PlayerState state) {
      if (!mounted) return;
      if (state == PlayerState.playing) {
        if (!_playing) setState(() => _playing = true);
      } else if (state == PlayerState.paused) {
        if (_playing) setState(() => _playing = false);
      } else if (state == PlayerState.completed || state == PlayerState.stopped) {
        if (_playingMessageId != null) {
          setState(() {
            _playingMessageId = null;
            _playing = false;
          });
        }
      }
    });
    _playerCompleteSub = _player.onPlayerComplete.listen((_) {
      if (!mounted) return;
      setState(() {
        _playingMessageId = null;
        _playing = false;
      });
    });
    if (thread?.kind == CircleKind.direct) {
      _typingChannel = SupabaseService.subscribeTyping(
        threadId: widget.threadId,
        onTyping: _onPeerTyping,
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.controller.markThreadSeen(widget.threadId);
    });
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onController);
    _typingHideTimer?.cancel();
    _recordLimitTimer?.cancel();
    _recordUiTimer?.cancel();
    _highlightTimer?.cancel();
    _scrollController.dispose();
    if (_recording) {
      _recording = false;
      unawaited(
        _audioRecorder.stop().then((String? path) async {
          try {
            await _audioRecorder.dispose();
          } catch (_) {}
          if (path != null && path.isNotEmpty) {
            try {
              final File file = File(path);
              if (await file.exists()) await file.delete();
            } catch (_) {}
          }
        }).catchError((_) {}),
      );
    }
    _playerStateSub?.cancel();
    _playerCompleteSub?.cancel();
    unawaited(_player.dispose());
    final RealtimeChannel? channel = _typingChannel;
    _typingChannel = null;
    unawaited(SupabaseService.unsubscribeTyping(widget.threadId, channel));
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onPeerTyping(String userId, String name) {
    if (!mounted || userId.isEmpty || userId == widget.controller.selfId) return;
    setState(() => _peerTyping = true);
    _typingHideTimer?.cancel();
    _typingHideTimer = Timer(const Duration(milliseconds: 2600), () {
      if (mounted) setState(() => _peerTyping = false);
    });
  }

  void _notifyTyping() {
    if (_typingChannel == null) return;
    final DateTime now = DateTime.now();
    if (_lastTypingSentAt != null &&
        now.difference(_lastTypingSentAt!) < const Duration(milliseconds: 1200)) {
      return;
    }
    _lastTypingSentAt = now;
    unawaited(
      SupabaseService.sendTyping(
        threadId: widget.threadId,
        userId: widget.controller.selfId,
        name: widget.controller.displayName,
      ),
    );
  }

  String _disappearLabel(int? seconds) {
    if (seconds == null) return 'Off';
    if (seconds == 10) return '10s';
    if (seconds == 60) return '1m';
    if (seconds == 3600) return '1h';
    if (seconds == 86400) return '24h';
    return '${seconds}s';
  }

  int get _recordSeconds {
    final DateTime? started = _recordStartedAt;
    if (started == null) return 0;
    return DateTime.now().difference(started).inSeconds;
  }

  void _onController() {
    final CircleThread? thread = widget.controller.threadById(widget.threadId);
    final int count = thread?.messages.length ?? 0;
    final bool unseenIncoming = thread?.messages.any((CircleMessage m) =>
            !m.mine && m.senderId != widget.controller.selfId && m.seenAt == null) ??
        false;
    if (count == _lastCount && !unseenIncoming) return;
    _lastCount = count;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.controller.markThreadSeen(widget.threadId);
    });
  }

  void _scheduleHighlight() {
    final String? target = _highlightedId;
    if (target == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _highlightedId != target) return;
      final CircleThread? thread = widget.controller.threadById(widget.threadId);
      final int index = thread?.messages.indexWhere((CircleMessage m) => m.id == target) ?? -1;
      if (index >= 0 && _scrollController.hasClients) {
        final int reverseIndex = thread!.messages.length - 1 - index;
        final double max = _scrollController.position.maxScrollExtent;
        final double offset = (reverseIndex * 76.0).clamp(0.0, max).toDouble();
        _scrollController.jumpTo(offset);
      }
      final BuildContext? keyContext = _highlightKey.currentContext;
      if (keyContext != null && keyContext.mounted) {
        unawaited(Scrollable.ensureVisible(
          keyContext,
          alignment: 0.35,
          duration: const Duration(milliseconds: 220),
        ));
      }
      _highlightTimer?.cancel();
      _highlightTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) setState(() => _highlightedId = null);
      });
    });
  }

  Future<void> _sendPhoto(BuildContext context) async {
    if (_sending) return;
    final Uint8List? bytes = await pickPimpoPhotoBytes(context);
    if (bytes == null || bytes.isEmpty || !mounted) return;
    final bool viewOnce = _viewOnce;
    setState(() => _sending = true);
    final CircleMessage? reply = _replyingTo;
    final CircleMessage? message = await widget.controller.sendCircleMessage(
      widget.threadId,
      '',
      photoBytes: bytes,
      selfDestructSeconds: _disappearSeconds,
      msgType: viewOnce ? 'view_once' : 'text',
      metaJson: viewOnce ? <String, dynamic>{'viewed': false} : null,
      replyToId: reply?.id,
      replyPreview: reply == null ? null : v1MessagePreview(reply),
    );
    if (!mounted || !context.mounted) return;
    setState(() {
      _sending = false;
      if (message != null) {
        _replyingTo = null;
        if (viewOnce) _viewOnce = false;
      }
    });
    if (message == null) {
      showPimpoToast(context, 'Could not send this photo.', coral: true);
    }
  }

  Future<void> _send() async {
    final String text = _input.text.trim();
    if (text.isEmpty || _sending || _recording) return;
    setState(() => _sending = true);
    final CircleMessage? reply = _replyingTo;
    final CircleMessage? message = await widget.controller.sendCircleMessage(
      widget.threadId,
      text,
      selfDestructSeconds: _disappearSeconds,
      replyToId: reply?.id,
      replyPreview: reply == null ? null : v1MessagePreview(reply),
    );
    if (!mounted) return;
    if (message != null) _input.clear();
    setState(() {
      _sending = false;
      if (message != null) _replyingTo = null;
    });
    _focus.requestFocus();
    if (message == null && mounted) showPimpoToast(context, 'Could not send this message.', coral: true);
  }

  Future<void> _startRecording() async {
    if (_recording || _sending) return;
    try {
      PermissionStatus mic = await Permission.microphone.status;
      if (!mic.isGranted) mic = await Permission.microphone.request();
      if (!mic.isGranted) {
        if (mounted) showPimpoToast(context, 'Microphone permission denied.', coral: true);
        return;
      }
      final bool permitted = await _audioRecorder.hasPermission();
      if (!permitted) {
        if (mounted) showPimpoToast(context, 'Microphone permission denied.', coral: true);
        return;
      }
      final String path = '${Directory.systemTemp.path}/pimpo_voice_${DateTime.now().microsecondsSinceEpoch}.m4a';
      await _audioRecorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: 32000,
          sampleRate: 44100,
          numChannels: 1,
        ),
        path: path,
      );
      if (!mounted) {
        try {
          await _audioRecorder.stop();
          await _audioRecorder.dispose();
        } catch (_) {}
        return;
      }
      setState(() {
        _recording = true;
        _recordPath = path;
        _recordStartedAt = DateTime.now();
      });
      _recordLimitTimer?.cancel();
      _recordLimitTimer = Timer(const Duration(seconds: 30), () {
        unawaited(_stopRecording(send: true));
      });
      _recordUiTimer?.cancel();
      _recordUiTimer = Timer.periodic(const Duration(milliseconds: 200), (_) {
        if (mounted && _recording) setState(() {});
      });
    } catch (_) {
      if (mounted) showPimpoToast(context, 'Could not start recording.', coral: true);
    }
  }

  Future<void> _stopRecording({bool send = true}) async {
    if (!_recording) return;
    _recordLimitTimer?.cancel();
    _recordLimitTimer = null;
    _recordUiTimer?.cancel();
    _recordUiTimer = null;
    final String? path = _recordPath;
    final DateTime? started = _recordStartedAt;
    _recordPath = null;
    _recordStartedAt = null;
    if (mounted) setState(() => _recording = false);
    String? returned;
    try {
      returned = await _audioRecorder.stop();
    } catch (_) {}
    try {
      await _audioRecorder.dispose();
    } catch (_) {}
    final String target = (returned != null && returned.isNotEmpty) ? returned : (path ?? '');
    if (target.isEmpty) return;
    try {
      final File file = File(target);
      if (!await file.exists()) return;
      if (!send) {
        await file.delete();
        return;
      }
      if (await file.length() < 64) {
        await file.delete();
        return;
      }
      final Uint8List bytes = await file.readAsBytes();
      try {
        await file.delete();
      } catch (_) {}
      if (!mounted) return;
      final int durationMs = (started == null
              ? 0
              : DateTime.now().difference(started).inMilliseconds)
          .clamp(300, 30000);
      setState(() => _sending = true);
      final CircleMessage? reply = _replyingTo;
      final CircleMessage? message = await widget.controller.sendCircleMessage(
        widget.threadId,
        '',
        audioBytes: bytes,
        audioExt: 'm4a',
        audioDurationMs: durationMs,
        selfDestructSeconds: _disappearSeconds,
        replyToId: reply?.id,
        replyPreview: reply == null ? null : v1MessagePreview(reply),
      );
      if (!mounted) return;
      setState(() {
        _sending = false;
        if (message != null) _replyingTo = null;
      });
      if (message == null) showPimpoToast(context, 'Could not send voice note.', coral: true);
    } catch (_) {
      if (mounted) {
        setState(() => _sending = false);
        showPimpoToast(context, 'Could not send voice note.', coral: true);
      }
    }
  }

  Future<void> _toggleVoice(CircleMessage message) async {
    final String url = (message.audioUrl ?? '').trim();
    final bool hasLocal = MediaStorageService.hasMedia(message.id, ext: 'm4a');
    if (!hasLocal && url.isEmpty) return;
    try {
      if (_playingMessageId == message.id) {
        if (_player.state == PlayerState.playing) {
          await _player.pause();
        } else {
          await _player.resume();
          try {
            await _player.setPlaybackRate(_voiceSpeed);
          } catch (_) {}
        }
        return;
      }
      await _player.stop();
      Uint8List? bytes = MediaStorageService.readMedia(message.id, ext: 'm4a');
      if (bytes == null && url.isNotEmpty) {
        await MediaStorageService.cacheRemoteMedia(message.id, url, ext: 'm4a');
        bytes = MediaStorageService.readMedia(message.id, ext: 'm4a');
      }
      if (mounted) {
        setState(() {
          _playingMessageId = message.id;
          _playing = true;
        });
      }
      if (bytes != null && bytes.isNotEmpty) {
        await _player.play(BytesSource(bytes, mimeType: 'audio/mp4'));
      } else if (url.isNotEmpty) {
        await _player.play(UrlSource(url));
      } else {
        throw StateError('missing audio');
      }
      try {
        await _player.setPlaybackRate(_voiceSpeed);
      } catch (_) {}
    } catch (_) {
      if (mounted) {
        setState(() {
          _playingMessageId = null;
          _playing = false;
        });
        showPimpoToast(context, 'Could not play voice note.', coral: true);
      }
    }
  }

  void _openPeer() {
    final CircleThread? thread = widget.controller.threadById(widget.threadId);
    final String? peerId = thread?.peerId;
    if (peerId == null) return;
    final UserProfile? peer = widget.controller.profiles[peerId];
    if (peer == null) return;
    showTopUserCard(
      context,
      widget.controller,
      peer,
      onOpenChat: (CircleThread next) => openChatDetail(context, widget.controller, next),
    );
  }

  Future<void> _startCall(UserProfile peer, bool video) async {
    final PimpoController c = widget.controller;
    final CallService calls = CallService.instance;
    calls.startListening(
      userId: c.selfId,
      displayName: c.identity.name,
      handle: c.handle,
    );
    final String label = peer.displayName.trim().isNotEmpty
        ? peer.displayName.trim()
        : (peer.handle.isNotEmpty ? '@${peer.handle}' : 'Pimpo user');
    final bool ok = await calls.startCall(
      peerId: peer.id,
      peerName: label,
      video: video,
      selfName: c.identity.name,
      selfHandle: c.handle,
    );
    if (!mounted) return;
    if (!ok) {
      showPimpoToast(context, calls.lastError ?? 'Could not start the call.', coral: true);
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => CallScreen(controller: c)),
    );
  }

  Future<void> _messageActions(CircleMessage message) async {
    final bool own = message.mine || message.senderId == widget.controller.selfId;
    final bool canManage = own || widget.controller.adminMode;
    final String? action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) => SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.all(12),
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
          decoration: BoxDecoration(
            color: sheetContext.pCard,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: sheetContext.pLine),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: <Widget>[
                  for (final String emoji in PimpoController.quickReactions)
                    InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => Navigator.of(sheetContext).pop('react:$emoji'),
                      child: Container(
                        width: 48,
                        height: 48,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: sheetContext.pField,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: message.myReactions.contains(emoji)
                                ? PimpoColors.vermilion
                                : sheetContext.pLine,
                          ),
                        ),
                        child: Text(emoji, style: const TextStyle(fontSize: 22)),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              ListTile(
                leading: const Icon(Icons.reply_rounded, size: 20, color: PimpoColors.cobalt),
                title: Text('Reply', style: sheetContext.pStyle(size: 13, weight: FontWeight.w700)),
                onTap: () => Navigator.of(sheetContext).pop('reply'),
              ),
              if (canManage) ...<Widget>[
                ListTile(
                  leading: const Icon(Icons.edit_rounded, size: 20, color: PimpoColors.violet),
                  title: Text('Edit message', style: sheetContext.pStyle(size: 13, weight: FontWeight.w700)),
                  onTap: () => Navigator.of(sheetContext).pop('edit'),
                ),
                ListTile(
                  leading: const Icon(Icons.delete_outline_rounded, size: 20, color: PimpoColors.persimmon),
                  title: Text('Delete message', style: sheetContext.pStyle(size: 13, weight: FontWeight.w700)),
                  onTap: () => Navigator.of(sheetContext).pop('delete'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action.startsWith('react:')) {
      await widget.controller.toggleMessageReaction(message.id, action.substring(6));
      return;
    }
    if (action == 'reply') {
      setState(() => _replyingTo = message);
      _focus.requestFocus();
      return;
    }
    if (action == 'edit') {
      final String? next = await showV8TextSheet(
        context,
        title: 'Edit message',
        initial: message.text,
        maxLength: 500,
        maxLines: 4,
      );
      if (next == null || !mounted) return;
      final bool ok = await widget.controller.editCircleMessage(message.id, next);
      if (mounted) showPimpoToast(context, ok ? 'Message updated.' : 'Could not update message.', coral: !ok);
    } else {
      final bool confirm = await showV8Confirm(
        context,
        title: 'Delete message?',
        message: 'This removes it for everyone in the chat.',
        confirmLabel: 'Delete',
      );
      if (!confirm || !mounted) return;
      final bool ok = await widget.controller.deleteCircleMessage(message.id);
      if (mounted) showPimpoToast(context, ok ? 'Message deleted.' : 'Could not delete message.', coral: !ok);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (BuildContext context, Widget? _) {
        final CircleThread? thread = widget.controller.threadById(widget.threadId);
        if (thread == null) {
          return Scaffold(
            backgroundColor: context.pBg,
            appBar: AppBar(backgroundColor: context.pBg, title: const Text('Chat')),
            body: const Center(child: Text('This chat no longer exists.')),
          );
        }
        final UserProfile? peer = thread.peerId == null ? null : widget.controller.profiles[thread.peerId!];
        final bool direct = thread.kind == CircleKind.direct;
        final String title = direct ? (peer?.displayName ?? thread.title) : thread.title;
        final bool canSend = widget.controller.canMessageThread(thread);
        final List<CircleMessage> messages = thread.messages;
        if (_highlightedId != null && messages.isNotEmpty && !_highlightScheduled) {
          _highlightScheduled = true;
          _scheduleHighlight();
        }
        return Scaffold(
          backgroundColor: context.pBg,
          resizeToAvoidBottomInset: true,
          appBar: AppBar(
            backgroundColor: context.pBg,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_rounded, size: 21),
              onPressed: () => Navigator.of(context).pop(),
            ),
            titleSpacing: 0,
            title: InkWell(
              onTap: direct ? _openPeer : null,
              borderRadius: BorderRadius.circular(10),
              child: Row(
                children: <Widget>[
                  if (direct)
                    AvatarCircle(
                      name: title,
                      size: 32,
                      imageUrl: peer?.avatarUrl ?? '',
                      cacheKey: peer?.id ?? '',
                    )
                  else
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: PimpoColors.mint.withValues(alpha: 0.13),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.groups_rounded, size: 17, color: PimpoColors.jade),
                    ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.pStyle(size: 13.5, weight: FontWeight.w800),
                        ),
                        const SizedBox(height: 1),
                        if (direct && _peerTyping)
                          Text(
                            'typing…',
                            style: context.pStyle(size: 10.5, weight: FontWeight.w600, color: PimpoColors.mint),
                          )
                        else if (direct)
                          PresenceBadge(profile: peer, compact: true)
                        else
                          Text(
                            '${thread.members} members',
                            style: context.pMono(size: 8.5, color: context.pMuted),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: <Widget>[
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Center(
                  child: V1VoiceSpeedPill(
                    speed: _voiceSpeed,
                    compact: true,
                    onChanged: (double value) async {
                      setState(() => _voiceSpeed = value);
                      try {
                        await _player.setPlaybackRate(value);
                      } catch (_) {}
                    },
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Group call',
                icon: const Icon(Icons.group_add_rounded, size: 20),
                color: PimpoColors.violet,
                onPressed: () => unawaited(
                  openGroupCallPicker(
                    context,
                    widget.controller,
                    preselectId: direct ? peer?.id : null,
                  ),
                ),
              ),
              if (direct && peer != null) ...<Widget>[
                IconButton(
                  tooltip: 'Audio call',
                  icon: const Icon(Icons.call_rounded, size: 19),
                  color: PimpoColors.mint,
                  onPressed: () => _startCall(peer, false),
                ),
                IconButton(
                  tooltip: 'Video call',
                  icon: const Icon(Icons.videocam_rounded, size: 20),
                  color: PimpoColors.cobalt,
                  onPressed: () => _startCall(peer, true),
                ),
              ],
              if (direct)
                PopupMenuButton<int>(
                  tooltip: 'Disappearing messages',
                  initialValue: _disappearSeconds ?? 0,
                  onSelected: (int value) => setState(() => _disappearSeconds = value == 0 ? null : value),
                  itemBuilder: (BuildContext menuContext) => const <PopupMenuEntry<int>>[
                    PopupMenuItem<int>(value: 0, child: Text('Timer: Off')),
                    PopupMenuItem<int>(value: 10, child: Text('Timer: 10s')),
                    PopupMenuItem<int>(value: 60, child: Text('Timer: 1m')),
                    PopupMenuItem<int>(value: 3600, child: Text('Timer: 1h')),
                    PopupMenuItem<int>(value: 86400, child: Text('Timer: 24h')),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          Icons.timer_outlined,
                          size: 18,
                          color: _disappearSeconds == null ? context.pMuted : PimpoColors.vermilion,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          _disappearLabel(_disappearSeconds),
                          style: context.pMono(
                            size: 8.5,
                            weight: FontWeight.w800,
                            color: _disappearSeconds == null ? context.pMuted : PimpoColors.vermilion,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (widget.controller.adminMode)
                const Padding(
                  padding: EdgeInsets.only(right: 10),
                  child: PimpoBadge(label: 'ADMIN', color: PimpoColors.violet, filled: true, fontSize: 8),
                ),
            ],
          ),
          body: Column(
            children: <Widget>[
              if (!canSend)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                  decoration: BoxDecoration(
                    color: PimpoColors.marigold.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: PimpoColors.marigold.withValues(alpha: 0.35)),
                  ),
                  child: Text(
                    'Add $title as a friend to send messages.',
                    style: context.pStyle(size: 10.5, color: context.pMuted),
                  ),
                ),
              Expanded(
                child: messages.isEmpty
                    ? const Center(
                        child: V8EmptyHint(
                          icon: Icons.waving_hand_rounded,
                          title: 'No messages',
                        ),
                      )
                    : ListView.builder(
                        controller: _scrollController,
                        reverse: true,
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                        itemCount: messages.length,
                        itemBuilder: (BuildContext context, int index) {
                          final CircleMessage message = messages[messages.length - 1 - index];
                          final bool highlighted = message.id == _highlightedId;
                          return KeyedSubtree(
                            key: highlighted ? _highlightKey : ValueKey<String>(message.id),
                            child: V1SwipeReply(
                              itemKey: message.id,
                              onReply: () {
                                setState(() => _replyingTo = message);
                                _focus.requestFocus();
                              },
                              child: _MessageBubble(
                                message: message,
                                showSender: !direct && !message.mine,
                                onLongPress: () => _messageActions(message),
                                onPlayVoice: () => _toggleVoice(message),
                                onOpenViewOnce: () => unawaited(
                                  showViewOncePhotoViewer(context, widget.controller, message),
                                ),
                                playing: _playingMessageId == message.id && _playing,
                                highlighted: highlighted,
                              ),
                            ),
                          );
                        },
                      ),
              ),
              Container(
                decoration: BoxDecoration(
                  color: context.pCard,
                  border: Border(top: BorderSide(color: context.pLine)),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        if (_replyingTo != null)
                          V1ReplyComposerStrip(
                            preview: v1MessagePreview(_replyingTo!),
                            onCancel: () => setState(() => _replyingTo = null),
                          ),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: <Widget>[
                        PimpoIconButton(
                          icon: Icons.add_a_photo_rounded,
                          tooltip: 'Send photo',
                          size: 38,
                          color: PimpoColors.cobalt,
                          background: context.pField,
                          onTap: canSend && !_sending && !_recording ? () => _sendPhoto(context) : null,
                        ),
                        const SizedBox(width: 4),
                        Tooltip(
                          message: 'View-once photo (1x)',
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: canSend && !_sending && !_recording
                                ? () => setState(() => _viewOnce = !_viewOnce)
                                : null,
                            child: Container(
                              width: 34,
                              height: 38,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: _viewOnce
                                    ? PimpoColors.vermilion.withValues(alpha: 0.16)
                                    : context.pField,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: _viewOnce ? PimpoColors.vermilion : context.pLine,
                                  width: _viewOnce ? 1.4 : context.pBorderWidth,
                                ),
                              ),
                              child: Text(
                                '1x',
                                style: context.pMono(
                                  size: 10,
                                  weight: FontWeight.w900,
                                  color: _viewOnce ? PimpoColors.vermilion : context.pMuted,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: TextField(
                            controller: _input,
                            focusNode: _focus,
                            enabled: canSend && !_recording,
                            minLines: 1,
                            maxLines: 5,
                            maxLength: 500,
                            textInputAction: TextInputAction.send,
                            onChanged: (_) => _notifyTyping(),
                            onSubmitted: (_) => _send(),
                            decoration: InputDecoration(
                              hintText: _recording
                                  ? 'Recording ${_recordSeconds}s… tap mic to send'
                                  : (canSend ? 'Message' : 'Chat locked'),
                              counterText: '',
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            ),
                          ),
                        ),
                        const SizedBox(width: 5),
                        PimpoIconButton(
                          icon: _recording ? Icons.stop_rounded : Icons.mic_rounded,
                          tooltip: _recording ? 'Stop & send voice note' : 'Record voice note',
                          size: 38,
                          color: _recording ? Colors.white : PimpoColors.vermilion,
                          background: _recording ? PimpoColors.vermilion : context.pField,
                          onTap: canSend && !_sending
                              ? () {
                                  if (_recording) {
                                    unawaited(_stopRecording(send: true));
                                  } else {
                                    unawaited(_startRecording());
                                  }
                                }
                              : null,
                        ),
                        const SizedBox(width: 5),
                        PimpoIconButton(
                          icon: _sending ? Icons.hourglass_top_rounded : Icons.send_rounded,
                          size: 40,
                          color: Colors.white,
                          background: canSend ? PimpoColors.cobalt : context.pMuted,
                          onTap: canSend && !_sending && !_recording ? _send : null,
                        ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    required this.message,
    required this.showSender,
    required this.onLongPress,
    required this.onPlayVoice,
    required this.playing,
    this.onOpenViewOnce,
    this.highlighted = false,
  });

  final CircleMessage message;
  final bool showSender;
  final VoidCallback onLongPress;
  final VoidCallback onPlayVoice;
  final VoidCallback? onOpenViewOnce;
  final bool playing;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final bool mine = message.mine;
    final bool seen = message.seenAt != null;
    final bool queued = message.delivery == DeliveryState.queued;
    final bool dedication = message.msgType == 'dedication';
    final bool viewOnce = message.msgType == 'view_once';
    final bool viewOnceViewed = viewOnce && isViewOnceViewed(message);
    final bool hasPhoto = !dedication && !viewOnce &&
        ((message.photoBase64 ?? '').isNotEmpty ||
            (message.imageUrl ?? '').isNotEmpty ||
            (message.mediaUrl ?? '').isNotEmpty ||
            MediaStorageService.hasMedia(message.id, ext: 'jpg'));
    final bool hasAudio = !dedication &&
        ((message.audioBase64 ?? '').isNotEmpty ||
            (message.audioUrl ?? '').isNotEmpty ||
            MediaStorageService.hasMedia(message.id, ext: 'm4a'));
    final bool hasText = !dedication && !viewOnce &&
        message.text.trim().isNotEmpty &&
        message.text.trim() != 'Photo' &&
        !(hasAudio && message.text.trim().startsWith('Voice note'));
    final String receipt = seen
        ? '✓✓ Seen ${pimpoClock((message.seenAt ?? message.createdAt).toLocal())}'
        : (queued ? '… Queued' : '✓ Sent');
    final Color onMineMuted = Colors.white.withValues(alpha: 0.78);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: <Widget>[
          if (showSender)
            Padding(
              padding: const EdgeInsets.only(left: 5, bottom: 2),
              child: Text(
                message.senderName,
                style: context.pMono(size: 8.5, weight: FontWeight.w700, color: context.pMuted),
              ),
            ),
          GestureDetector(
            onLongPress: onLongPress,
            child: Container(
              constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.78),
              padding: dedication
                  ? EdgeInsets.zero
                  : (hasPhoto && !hasText && !hasAudio
                      ? const EdgeInsets.all(4)
                      : const EdgeInsets.fromLTRB(11, 8, 11, 7)),
              decoration: BoxDecoration(
                color: dedication ? Colors.transparent : (mine ? PimpoColors.cobalt : context.pCard),
                borderRadius: BorderRadius.all(Radius.circular(context.pDark ? 16 : 6)),
                border: dedication
                    ? null
                    : Border.all(
                        color: highlighted ? PimpoColors.marigold : (mine ? PimpoColors.cobalt : context.pLine),
                        width: highlighted ? 2.4 : (mine ? 1.2 : context.pBorderWidth),
                      ),
                boxShadow: highlighted
                    ? <BoxShadow>[
                        BoxShadow(
                          color: PimpoColors.marigold.withValues(alpha: 0.45),
                          blurRadius: 14,
                          spreadRadius: 1,
                        ),
                      ]
                    : null,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  if ((message.replyPreview ?? '').trim().isNotEmpty)
                    V1QuotedStrip(
                      preview: message.replyPreview!.trim(),
                      mine: mine,
                    ),
                  if (dedication) V1DedicationCard(message: message),
                  if (viewOnce)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: viewOnceViewed ? null : onOpenViewOnce,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: mine
                                ? Colors.white.withValues(alpha: 0.14)
                                : context.pField,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: mine
                                  ? Colors.white.withValues(alpha: 0.35)
                                  : context.pLine,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Icon(
                                viewOnceViewed
                                    ? Icons.lock_outline_rounded
                                    : Icons.lock_rounded,
                                size: 16,
                                color: mine ? Colors.white : PimpoColors.vermilion,
                              ),
                              const SizedBox(width: 7),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Text(
                                    'View Once Photo',
                                    style: context.pStyle(
                                      size: 11.5,
                                      weight: FontWeight.w800,
                                      color: mine ? Colors.white : context.pInk,
                                    ),
                                  ),
                                  Text(
                                    viewOnceViewed ? 'Opened' : 'Tap to view once',
                                    style: context.pMono(
                                      size: 8,
                                      color: mine
                                          ? Colors.white.withValues(alpha: 0.72)
                                          : context.pMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  if (hasPhoto) ...<Widget>[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(context.pDark ? 12 : 3),
                      child: SizedBox(
                        width: 210,
                        height: 170,
                        child: buildPimpoPhoto(
                              photoBase64: message.photoBase64,
                              imageUrl: message.imageUrl,
                              mediaUrl: message.mediaUrl,
                              cacheId: message.id,
                            ) ??
                            const SizedBox.shrink(),
                      ),
                    ),
                    if (hasText) const SizedBox(height: 5),
                  ],
                  if (hasAudio)
                    Padding(
                      padding: EdgeInsets.only(bottom: hasText ? 5 : 0),
                      child: GestureDetector(
                        onTap: onPlayVoice,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: mine ? Colors.white.withValues(alpha: 0.2) : context.pField,
                                shape: BoxShape.circle,
                                border: Border.all(color: mine ? Colors.white54 : context.pLine),
                              ),
                              child: Icon(
                                playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                size: 19,
                                color: mine ? Colors.white : context.pInk,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Icon(
                              Icons.graphic_eq_rounded,
                              size: 18,
                              color: mine ? Colors.white : PimpoColors.cobalt,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              pimpoDuration(((message.audioDurationMs ?? 1000) / 1000).round().clamp(1, 30)),
                              style: context.pMono(
                                size: 9,
                                weight: FontWeight.w800,
                                color: mine ? Colors.white : context.pInk,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (hasText)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        message.text,
                        style: context.pStyle(
                          size: 12.5,
                          color: mine ? Colors.white : context.pInk,
                          height: 1.35,
                        ),
                      ),
                    ),
                  if (!dedication && !(hasPhoto && !hasText && !hasAudio)) ...<Widget>[
                    const SizedBox(height: 3),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        if (message.expiresAt != null)
                          Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: Icon(
                              Icons.timer_outlined,
                              size: 10,
                              color: mine ? onMineMuted : context.pMuted,
                            ),
                          ),
                        if (message.editedAt != null)
                          Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: Text(
                              'edited',
                              style: context.pMono(
                                size: 7.5,
                                color: mine ? onMineMuted : context.pMuted,
                              ),
                            ),
                          ),
                        Text(
                          pimpoClock(message.createdAt),
                          style: context.pMono(
                            size: 7.5,
                            color: mine ? onMineMuted : context.pMuted,
                          ),
                        ),
                        if (mine) ...<Widget>[
                          const SizedBox(width: 5),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.92),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              receipt,
                              style: context.pMono(
                                size: 7.2,
                                weight: FontWeight.w900,
                                color: seen ? PimpoColors.cobalt : context.pMuted,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (message.reactions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 3, left: 3, right: 3),
              child: Wrap(
                spacing: 4,
                runSpacing: 3,
                alignment: mine ? WrapAlignment.end : WrapAlignment.start,
                children: <Widget>[
                  for (final MapEntry<String, int> entry in message.reactions.entries)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: context.pCard,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: context.pLine),
                      ),
                      child: Text(
                        '${entry.key} ${entry.value}',
                        style: context.pMono(size: 8.5, color: context.pInk),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _RailFriend {
  const _RailFriend({
    required this.id,
    required this.name,
    required this.avatarUrl,
    required this.isSelf,
    this.story,
    this.vibe,
    this.nowPlaying = '',
  });

  final String id;
  final String name;
  final String avatarUrl;
  final bool isSelf;
  final PulseStory? story;
  final VibeNote? vibe;
  final String nowPlaying;
}

class _FriendsVibeRail extends StatelessWidget {
  const _FriendsVibeRail({required this.controller, required this.onOpenProfile});

  final PimpoController controller;
  final void Function(BuildContext, UserProfile?) onOpenProfile;

  static PulseStory? _latestStory(List<PulseStory> stories, String authorId) {
    PulseStory? best;
    for (final PulseStory story in stories) {
      if (story.authorId != authorId) continue;
      if (best == null) {
        best = story;
      } else {
        final DateTime a = story.expiresAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final DateTime b = best.expiresAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        if (a.isAfter(b)) best = story;
      }
    }
    return best;
  }

  static VibeNote? _latestNote(List<VibeNote> notes, String authorId) {
    VibeNote? best;
    for (final VibeNote note in notes) {
      if (note.authorId != authorId) continue;
      if (best == null || note.createdAt.isAfter(best.createdAt)) best = note;
    }
    return best;
  }

  Future<void> _composeStory(BuildContext context) async {
    final TextEditingController caption = TextEditingController();
    Uint8List? photoBytes;
    int ttl = 60;
    const List<(String, int)> options = <(String, int)>[
      ('1 min', 1),
      ('5 min', 5),
      ('15 min', 15),
      ('1 hour', 60),
      ('6 hours', 360),
      ('24 hours', 1440),
    ];
    final bool? save = await showModalBottomSheet<bool>(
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
                border: Border.all(color: sheetContext.pLine, width: sheetContext.pBorderWidth),
              ),
              child: StatefulBuilder(
                builder: (BuildContext context, StateSetter setSheetState) {
                  return SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            const Icon(Icons.auto_awesome_rounded, size: 18, color: PimpoColors.marigold),
                            const SizedBox(width: 7),
                            Text('Flash Story', style: context.pStyle(size: 16, weight: FontWeight.w800)),
                            const Spacer(),
                            Text('${caption.text.length}/180', style: context.pMono(size: 9.5, color: context.pMuted)),
                          ],
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: caption,
                          maxLength: 180,
                          maxLines: 3,
                          autofocus: true,
                          onChanged: (_) => setSheetState(() {}),
                          decoration: const InputDecoration(
                            hintText: 'What is happening right now?',
                            counterText: '',
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: <Widget>[
                            V8PillButton(
                              label: photoBytes == null ? 'ADD PHOTO' : 'CHANGE PHOTO',
                              icon: Icons.add_a_photo_rounded,
                              color: PimpoColors.cobalt,
                              height: 34,
                              fontSize: 10,
                              onTap: () async {
                                final Uint8List? picked = await pickPimpoPhotoBytes(sheetContext);
                                if (picked != null && sheetContext.mounted) {
                                  setSheetState(() => photoBytes = picked);
                                }
                              },
                            ),
                            if (photoBytes != null) ...<Widget>[
                              const SizedBox(width: 8),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(3),
                                child: SizedBox(
                                  width: 52,
                                  height: 40,
                                  child: Image.memory(
                                    photoBytes!,
                                    fit: BoxFit.cover,
                                    gaplessPlayback: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              InkWell(
                                onTap: () => setSheetState(() => photoBytes = null),
                                child: Icon(Icons.close_rounded, size: 18, color: sheetContext.pMuted),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text('Expires after', style: context.pMono(size: 9.5, weight: FontWeight.w700, color: context.pMuted)),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: <Widget>[
                            for (final (String label, int minutes) in options)
                              V8PillButton(
                                label: label,
                                color: PimpoColors.marigold,
                                filled: ttl == minutes,
                                height: 30,
                                fontSize: 10,
                                onTap: () => setSheetState(() => ttl = minutes),
                              ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        GradientButton(
                          label: 'POST STORY',
                          icon: Icons.bolt_rounded,
                          height: 44,
                          expand: true,
                          onPressed: () => Navigator.of(context).pop(true),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
    final String text = caption.text.trim();
    caption.dispose();
    if (save == true && (text.isNotEmpty || photoBytes != null)) {
      await controller.createStory(rawCaption: text, ttlMinutes: ttl, photoBytes: photoBytes);
      if (context.mounted) showPimpoToast(context, 'Story posted.');
    }
  }

  void _viewStory(BuildContext context, PulseStory story) {
    controller.viewStory(story.id);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) {
        return ListenableBuilder(
          listenable: controller,
          builder: (BuildContext context, Widget? _) {
            PulseStory live = story;
            for (final PulseStory s in controller.stories) {
              if (s.id == story.id) {
                live = s;
                break;
              }
            }
            return SafeArea(
              top: false,
              child: Container(
                height: MediaQuery.sizeOf(sheetContext).height * 0.68,
                margin: const EdgeInsets.all(12),
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: sheetContext.pCard,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: sheetContext.pLine, width: sheetContext.pBorderWidth),
                ),
                child: Column(
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 8, 8),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  live.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: sheetContext.pStyle(size: 13, weight: FontWeight.w800),
                                ),
                                Text(
                                  live.expiresAt == null
                                      ? '${live.timeLabel} · ${live.views} views'
                                      : 'ends ${pimpoClock(live.expiresAt!.toLocal())} · ${live.views} views',
                                  style: sheetContext.pMono(size: 8.5, color: sheetContext.pMuted),
                                ),
                              ],
                            ),
                          ),
                          InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: () => showStoryViewersSheet(sheetContext, controller, live.id),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  const Icon(Icons.visibility_rounded, size: 13, color: PimpoColors.cobalt),
                                  const SizedBox(width: 3),
                                  Text(
                                    'Viewed by',
                                    style: sheetContext.pMono(
                                      size: 8.5,
                                      weight: FontWeight.w800,
                                      color: PimpoColors.cobalt,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.of(sheetContext).pop(),
                            icon: Icon(Icons.close_rounded, size: 20, color: sheetContext.pMuted),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(18),
                          child: StoryArt(story: live),
                        ),
                      ),
                    ),
                    if (live.text.trim().isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                        child: Text(live.text, style: sheetContext.pStyle(size: 12.5, height: 1.35)),
                      )
                    else
                      const SizedBox(height: 12),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<PulseStory> stories = controller.friendStories;
    final List<VibeNote> notes = controller.friendVibeNotes;
    final UserProfile? own = controller.profiles[controller.selfId];
    final List<_RailFriend> entries = <_RailFriend>[
      _RailFriend(
        id: controller.selfId,
        name: own?.displayName ?? controller.displayName,
        avatarUrl: own?.avatarUrl ?? '',
        isSelf: true,
        story: _latestStory(stories, controller.selfId),
        vibe: _latestNote(notes, controller.selfId),
        nowPlaying: own?.nowPlaying ?? '',
      ),
      for (final UserProfile friend in controller.connectedFriends)
        _RailFriend(
          id: friend.id,
          name: friend.displayName,
          avatarUrl: friend.avatarUrl,
          isSelf: false,
          story: _latestStory(stories, friend.id),
          vibe: _latestNote(notes, friend.id),
          nowPlaying: friend.nowPlaying,
        ),
    ];
    return SizedBox(
      height: 200,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        clipBehavior: Clip.none,
        itemCount: entries.length + 1,
        separatorBuilder: (BuildContext context, int index) => const SizedBox(width: 10),
        itemBuilder: (BuildContext context, int index) {
          if (index == 0) {
            return _ChillRailTile(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => ChillScreen(controller: controller)),
              ),
            );
          }
          final _RailFriend entry = entries[index - 1];
          return _FriendVibeTile(
            entry: entry,
            onTapStory: () {
              if (entry.story != null) {
                _viewStory(context, entry.story!);
              } else if (entry.isSelf) {
                unawaited(_composeStory(context));
              } else {
                onOpenProfile(context, controller.profiles[entry.id]);
              }
            },
            onAddStory: entry.isSelf ? () => unawaited(_composeStory(context)) : null,
            onTapVibe: () => onOpenProfile(context, controller.profiles[entry.id]),
          );
        },
      ),
    );
  }
}

class _ChillRailTile extends StatelessWidget {
  const _ChillRailTile({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 102,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const SizedBox(height: 38),
          GestureDetector(
            onTap: onTap,
            child: Container(
              width: 102,
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 7),
              decoration: BoxDecoration(
                color: const Color(0xFF14161A),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: PimpoColors.cobalt.withValues(alpha: 0.75)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Container(
                    width: 50,
                    height: 50,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: PimpoColors.cobalt.withValues(alpha: 0.18),
                      border: Border.all(color: PimpoColors.cobalt, width: 1.5),
                    ),
                    child: const Icon(Icons.nightlife_rounded, size: 25, color: PimpoColors.cobalt),
                  ),
                  const SizedBox(height: 5),
                  const Text(
                    'Chill',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Color(0xFFF4F4F6), fontSize: 9.5, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0B0C0E),
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: const Color(0xFF23262D)),
                    ),
                    child: const Text(
                      'AD-FREE MP3',
                      style: TextStyle(color: Color(0xFF22C55E), fontSize: 6.5, fontWeight: FontWeight.w900),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FriendVibeTile extends StatelessWidget {
  const _FriendVibeTile({
    required this.entry,
    required this.onTapStory,
    required this.onTapVibe,
    this.onAddStory,
  });

  final _RailFriend entry;
  final VoidCallback onTapStory;
  final VoidCallback onTapVibe;
  final VoidCallback? onAddStory;

  @override
  Widget build(BuildContext context) {
    final bool hasStory = entry.story != null;
    final String song = entry.nowPlaying.replaceFirst('🎵', '').trim();
    return SizedBox(
      width: 102,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          SizedBox(
            height: 38,
            child: entry.vibe == null
                ? const SizedBox.shrink()
                : _VibeSpeechBubble(note: entry.vibe!, onTap: onTapVibe),
          ),
          GestureDetector(
            onTap: onTapStory,
            child: Container(
              width: 102,
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 7),
              decoration: context.pZineCard(radius: 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Container(
                    padding: EdgeInsets.all(hasStory ? 2.5 : 0),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: hasStory
                          ? const LinearGradient(
                              colors: <Color>[PimpoColors.cobalt, PimpoColors.highlighter, PimpoColors.vermilion],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            )
                          : null,
                    ),
                    child: Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: context.pCard,
                        shape: BoxShape.circle,
                      ),
                      child: AvatarCircle(
                        name: entry.name,
                        size: 42,
                        imageUrl: entry.avatarUrl,
                        cacheKey: entry.id,
                      ),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    entry.isSelf ? 'You' : entry.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: context.pStyle(size: 9.5, weight: FontWeight.w800),
                  ),
                  if (song.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                      decoration: BoxDecoration(
                        color: PimpoColors.violet.withValues(alpha: context.pDark ? 0.2 : 0.1),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: PimpoColors.violet.withValues(alpha: 0.5)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          const Icon(Icons.music_note_rounded, size: 10, color: PimpoColors.violet),
                          const SizedBox(width: 2),
                          Flexible(
                            child: Text(
                              song.isEmpty ? 'Song' : song,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.pMono(size: 7.2, weight: FontWeight.w800, color: PimpoColors.violet),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (entry.isSelf && onAddStory != null) ...<Widget>[
                    const SizedBox(height: 4),
                    GestureDetector(
                      onTap: onAddStory,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: PimpoColors.cobalt.withValues(alpha: context.pDark ? 0.22 : 0.12),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            const Icon(Icons.add_rounded, size: 11, color: PimpoColors.cobalt),
                            const SizedBox(width: 2),
                            Text(
                              'STORY',
                              style: context.pMono(size: 7, weight: FontWeight.w900, color: PimpoColors.cobalt),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _VibeSpeechBubble extends StatelessWidget {
  const _VibeSpeechBubble({required this.note, required this.onTap});

  final VibeNote note;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bool dark = context.pDark;
    final Color bubble = dark ? const Color(0xFF1B1E24) : Colors.white;
    final Color line = dark ? const Color(0xFF2563EB) : PimpoColors.inkShadow;
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
            decoration: BoxDecoration(
              color: bubble,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: line, width: dark ? 1.0 : 1.5),
              boxShadow: dark
                  ? const <BoxShadow>[]
                  : const <BoxShadow>[
                      BoxShadow(color: PimpoColors.inkShadow, offset: Offset(1.5, 1.5), blurRadius: 0),
                    ],
            ),
            child: Text(
              note.text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: context.pStyle(
                size: 8.4,
                weight: FontWeight.w700,
                color: dark ? const Color(0xFFF4F4F6) : PimpoColors.inkShadow,
                height: 1.15,
              ),
            ),
          ),
          Icon(Icons.arrow_drop_down_rounded, size: 18, color: line),
        ],
      ),
    );
  }
}
