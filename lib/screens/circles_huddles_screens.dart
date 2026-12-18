import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/theme.dart';
import '../core/user_profile_sheet.dart';
import '../core/widgets.dart';
import 'auth_screens.dart' show pimpoFieldDecoration;

// -----------------------------------------------------------------------------
// CIRCLES — rooms, direct chats and broadcasts with DTN delivery receipts.
// -----------------------------------------------------------------------------

class CirclesScreen extends StatefulWidget {
  const CirclesScreen({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<CirclesScreen> createState() => _CirclesScreenState();
}

class _CirclesScreenState extends State<CirclesScreen> {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  int _selfDestruct = 0;
  bool _showSummary = false;
  bool _mobileChatOpen = false;

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    });
  }

  void _onTabChanged(int index) {
    if (widget.controller.circleTab == index) return;
    widget.controller.setCircleTab(index);
    setState(() {
      _mobileChatOpen = false;
      _showSummary = false;
    });
    _input.clear();
    _scrollToEnd();
  }

  void _selectThread(String id) {
    widget.controller.selectCircleThread(id);
    setState(() {
      _mobileChatOpen = true;
      _showSummary = false;
    });
    _input.clear();
    _scrollToEnd();
  }

  Future<void> _sendText() async {
    final CircleThread? thread = widget.controller.activeThreadForTab(widget.controller.circleTab);
    if (thread == null) return;
    final String text = _input.text.trim();
    if (text.isEmpty) return;
    _input.clear();
    setState(() {});
    await widget.controller.sendCircleMessage(
      thread.id,
      text,
      selfDestructSeconds: _selfDestruct == 0 ? null : _selfDestruct,
    );
    _scrollToEnd();
  }

  Future<void> _recordVoice() async {
    final CircleThread? thread = widget.controller.activeThreadForTab(widget.controller.circleTab);
    if (thread == null) return;
    final int? seconds = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) => _CircleVoiceSheet(threadTitle: thread.title),
    );
    if (!mounted || seconds == null) return;
    await widget.controller.sendCircleMessage(
      thread.id,
      '',
      voiceSeconds: seconds,
      selfDestructSeconds: _selfDestruct == 0 ? null : _selfDestruct,
    );
    if (!mounted) return;
    _scrollToEnd();
    showPimpoToast(context, 'Voice note sent to ${thread.title} • ${seconds}s');
  }

  @override
  Widget build(BuildContext context) {
    final PimpoController c = widget.controller;
    final CircleThread? active = c.activeThreadForTab(c.circleTab);
    final List<CircleThread> list = c.threadsForTab(c.circleTab);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool wide = constraints.maxWidth >= 980;
        final bool showChat = wide || _mobileChatOpen;
        return Padding(
          padding: EdgeInsets.fromLTRB(wide ? 28 : 14, 22, wide ? 28 : 14, wide ? 24 : 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Wrap(
                spacing: 16,
                runSpacing: 12,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: PimpoColors.coral.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(11),
                            ),
                            child: const Icon(Icons.groups_rounded, size: 19, color: PimpoColors.coral),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            'Chats',
                            style: context.pStyle(size: 24, weight: FontWeight.w800, letterSpacing: -0.4),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Friends and rooms, all in one place.',
                        style: context.pStyle(size: 12.5, color: context.pMuted),
                      ),
                    ],
                  ),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: math.min(420.0, constraints.maxWidth - 28)),
                    child: PimpoSegmented(
                      labels: const <String>['Friends', 'Rooms'],
                      icons: const <IconData>[
                        Icons.people_alt_rounded,
                        Icons.forum_rounded,
                      ],
                      selectedIndex: c.circleTab == 0 ? 0 : 1,
                      onChanged: _onTabChanged,
                      expand: true,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Expanded(
                child: wide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          SizedBox(
                            width: 328,
                            child: _ThreadList(
                              controller: c,
                              threads: list,
                              activeId: active?.id,
                              onSelect: _selectThread,
                            ),
                          ),
                          const SizedBox(width: 18),
                          Expanded(
                            child: active == null
                                ? const PimpoEmptyState(
                                    title: 'No conversations here',
                                    message: 'Pick another circle tab to see rooms, direct chats or broadcasts.',
                                    icon: Icons.groups_rounded,
                                  )
                                : _ChatPane(
                                    controller: c,
                                    thread: active,
                                    compact: false,
                                    input: _input,
                                    scroll: _scroll,
                                    selfDestruct: _selfDestruct,
                                    showSummary: _showSummary,
                                    onBack: null,
                                    onSend: _sendText,
                                    onVoice: _recordVoice,
                                    onSelfDestruct: (int value) => setState(() => _selfDestruct = value),
                                    onToggleSummary: () => setState(() => _showSummary = !_showSummary),
                                  ),
                          ),
                        ],
                      )
                    : showChat && active != null
                        ? _ChatPane(
                            controller: c,
                            thread: active,
                            compact: true,
                            input: _input,
                            scroll: _scroll,
                            selfDestruct: _selfDestruct,
                            showSummary: _showSummary,
                            onBack: () => setState(() => _mobileChatOpen = false),
                            onSend: _sendText,
                            onVoice: _recordVoice,
                            onSelfDestruct: (int value) => setState(() => _selfDestruct = value),
                            onToggleSummary: () => setState(() => _showSummary = !_showSummary),
                          )
                        : _ThreadList(
                            controller: c,
                            threads: list,
                            activeId: active?.id,
                            onSelect: _selectThread,
                          ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ThreadList extends StatelessWidget {
  const _ThreadList({
    required this.controller,
    required this.threads,
    required this.activeId,
    required this.onSelect,
  });

  final PimpoController controller;
  final List<CircleThread> threads;
  final String? activeId;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final String label = switch (controller.circleTab) {
      0 => 'Friends',
      _ => 'Rooms',
    };
    final bool isRooms = controller.circleTab == 1;
    return Container(
      decoration: BoxDecoration(
        color: context.pCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.pLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 14, 10),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(label, style: context.pStyle(size: 13, weight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      Text(
                        '${threads.length} active • ${controller.cloudSyncOnline ? 'live sync on' : 'queued sync'}',
                        style: context.pStyle(size: 11, color: context.pMuted),
                      ),
                    ],
                  ),
                ),
                if (isRooms)
                  MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      onTap: () => _openNewRoomSheet(context),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                        decoration: BoxDecoration(
                          color: PimpoColors.teal.withValues(alpha: context.pDark ? 0.2 : 0.12),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: PimpoColors.teal.withValues(alpha: 0.4)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            const Icon(Icons.add_rounded, size: 13, color: PimpoColors.mint),
                            const SizedBox(width: 4),
                            Text(
                              'New Room',
                              style: context.pStyle(
                                size: 10.5,
                                weight: FontWeight.w800,
                                color: context.pAccent,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else
                  const Icon(Icons.lock_rounded, size: 15, color: PimpoColors.mint),
              ],
            ),
          ),
          if (isRooms)
            _JoinRoomBar(
              controller: controller,
              onJoined: onSelect,
            ),
          Container(height: 1, color: context.pLine),
          Expanded(
            child: threads.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(14),
                    child: PimpoEmptyState(
                      title: controller.circleTab == 0 ? 'No friends yet' : 'No rooms yet',
                      message: controller.circleTab == 0
                          ? 'Accept a friend request in Discover to start a private chat.'
                          : 'Create a room or join the conversation — messages sync live.',
                      icon: controller.circleTab == 0 ? Icons.people_alt_rounded : Icons.forum_rounded,
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(10),
                    itemCount: threads.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 6),
                    itemBuilder: (BuildContext context, int index) {
                      final CircleThread thread = threads[index];
                      final bool online = thread.kind == CircleKind.direct &&
                          thread.peerId != null &&
                          controller.isUserOnline(thread.peerId!);
                      return _ThreadTile(
                        controller: controller,
                        thread: thread,
                        profile: thread.kind == CircleKind.direct && thread.peerId != null
                            ? controller.profiles[thread.peerId!]
                            : null,
                        selected: thread.id == activeId,
                        online: online,
                        onTap: () => onSelect(thread.id),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _openNewRoomSheet(BuildContext context) async {
    final _NewRoomDraft? draft = await showModalBottomSheet<_NewRoomDraft>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) => const _NewRoomSheet(),
    );
    if (draft == null || draft.name.trim().isEmpty) return;
    final CircleThread? thread = await controller.createRoom(draft.name, topic: draft.topic);
    if (thread == null || !context.mounted) return;
    onSelect(thread.id);
    showPimpoToast(context, 'Room “${thread.title}” created — live on Supabase.');
  }
}

class _JoinRoomBar extends StatefulWidget {
  const _JoinRoomBar({required this.controller, required this.onJoined});

  final PimpoController controller;
  final ValueChanged<String> onJoined;

  @override
  State<_JoinRoomBar> createState() => _JoinRoomBarState();
}

class _JoinRoomBarState extends State<_JoinRoomBar> {
  final TextEditingController _link = TextEditingController();
  bool _joining = false;

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  Future<void> _join() async {
    if (_joining) return;
    final String raw = _link.text.trim();
    if (raw.isEmpty) {
      showPimpoToast(context, 'Paste a room link or code first.', coral: true);
      return;
    }
    setState(() => _joining = true);
    try {
      final CircleThread? thread = await widget.controller.joinRoomByLink(raw);
      if (!mounted) return;
      if (thread == null) {
        showPimpoToast(context, 'Room not found. Check the link or code.', coral: true);
        return;
      }
      _link.clear();
      widget.onJoined(thread.id);
      showPimpoToast(context, 'Joined room “${thread.title}”.');
    } catch (_) {
      if (mounted) {
        showPimpoToast(context, 'Could not join that room. Try again.', coral: true);
      }
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  InputDecoration _decoration(BuildContext context) {
    final OutlineInputBorder border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(11),
      borderSide: BorderSide(color: context.pLine),
    );
    return InputDecoration(
      isDense: true,
      hintText: 'Join by link: pimpo://room/… or code',
      hintStyle: context.pStyle(size: 11.5, color: context.pMuted),
      prefixIcon: const Icon(Icons.link_rounded, size: 16, color: PimpoColors.mint),
      prefixIconConstraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      filled: true,
      fillColor: context.pField,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      border: border,
      enabledBorder: border,
      disabledBorder: border,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(11),
        borderSide: const BorderSide(color: PimpoColors.mint, width: 1.3),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
      child: Row(
        children: <Widget>[
          Expanded(
            child: TextField(
              controller: _link,
              enabled: !_joining,
              textInputAction: TextInputAction.go,
              onSubmitted: (_) => _join(),
              style: context.pStyle(size: 12, weight: FontWeight.w600),
              decoration: _decoration(context),
            ),
          ),
          const SizedBox(width: 6),
          GradientButton(
            label: _joining ? 'Joining…' : 'Join',
            height: 38,
            fontSize: 11.5,
            radius: 11,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            onPressed: _joining ? null : _join,
          ),
        ],
      ),
    );
  }
}

class _NewRoomDraft {
  const _NewRoomDraft(this.name, this.topic);

  final String name;
  final String topic;
}

class _NewRoomSheet extends StatefulWidget {
  const _NewRoomSheet();

  @override
  State<_NewRoomSheet> createState() => _NewRoomSheetState();
}

class _NewRoomSheetState extends State<_NewRoomSheet> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _topic = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _topic.dispose();
    super.dispose();
  }

  void _submit() {
    final String room = _name.text.trim();
    if (room.isEmpty) {
      showPimpoToast(context, 'Give the room a short name.', coral: true);
      return;
    }
    Navigator.of(context).pop(_NewRoomDraft(room, _topic.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: PimpoCard(
          radius: 24,
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Text('New Room', style: context.pStyle(size: 17, weight: FontWeight.w800)),
                  const Spacer(),
                  PimpoIconButton(
                    icon: Icons.close_rounded,
                    size: 30,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _name,
                autofocus: true,
                style: context.pStyle(size: 13.5),
                decoration: InputDecoration(
                  hintText: 'Room name (e.g. Terrace Garden)',
                  hintStyle: context.pStyle(size: 13.5, color: context.pMuted),
                  filled: true,
                  fillColor: context.pField,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: context.pLine),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: context.pLine),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: PimpoColors.mint, width: 1.4),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _topic,
                style: context.pStyle(size: 13.5),
                decoration: InputDecoration(
                  hintText: 'Topic (optional)',
                  hintStyle: context.pStyle(size: 13.5, color: context.pMuted),
                  filled: true,
                  fillColor: context.pField,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: context.pLine),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: context.pLine),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: PimpoColors.mint, width: 1.4),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              GradientButton(
                label: 'Create Room',
                icon: Icons.add_comment_rounded,
                height: 44,
                expand: true,
                onPressed: _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ThreadTile extends StatelessWidget {
  const _ThreadTile({
    required this.controller,
    required this.thread,
    required this.selected,
    required this.onTap,
    this.profile,
    this.online = false,
  });

  final PimpoController controller;
  final CircleThread thread;
  final UserProfile? profile;
  final bool selected;
  final bool online;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final CircleMessage? last = thread.lastMessage;
    final IconData kindIcon = switch (thread.kind) {
      CircleKind.room => Icons.forum_rounded,
      CircleKind.direct => Icons.person_rounded,
      CircleKind.broadcast => Icons.campaign_rounded,
    };
    final Color accent = switch (thread.kind) {
      CircleKind.room => PimpoColors.mint,
      CircleKind.direct => PimpoColors.sky,
      CircleKind.broadcast => PimpoColors.warmCoral,
    };
    final String preview = last == null
        ? (thread.kind == CircleKind.direct ? 'Start a private chat' : 'No messages yet')
        : '${last.mine ? 'You' : last.senderName}: ${last.voiceSeconds != null ? '🎙 Voice note' : last.text}';
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: selected
                ? PimpoColors.teal.withValues(alpha: context.pDark ? 0.14 : 0.12)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? PimpoColors.teal.withValues(alpha: 0.45) : Colors.transparent,
            ),
          ),
          child: Row(
            children: <Widget>[
              Stack(
                clipBehavior: Clip.none,
                children: <Widget>[
                  if (profile == null)
                    AvatarCircle(name: thread.title, size: 42)
                  else
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => showUserProfileSheet(context, controller, profile!),
                      child: AvatarCircle(
                        name: thread.title,
                        size: 42,
                        imageBase64: profile!.avatarBase64,
                      ),
                    ),
                  Positioned(
                    right: -2,
                    bottom: -2,
                    child: Container(
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        color: context.pCard,
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: Icon(kindIcon, size: 12, color: accent),
                    ),
                  ),
                  if (online)
                    Positioned(
                      right: -1,
                      top: -1,
                      child: Container(
                        width: 11,
                        height: 11,
                        decoration: BoxDecoration(
                          color: PimpoColors.mint,
                          shape: BoxShape.circle,
                          border: Border.all(color: context.pCard, width: 2),
                        ),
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
                          child: profile == null
                              ? Text(
                                  thread.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.pStyle(size: 13, weight: FontWeight.w800),
                                )
                              : GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => showUserProfileSheet(context, controller, profile!),
                                  child: Text(
                                    thread.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.pStyle(size: 13, weight: FontWeight.w800),
                                  ),
                                ),
                        ),
                        if (last != null)
                          Text(
                            pimpoClock(last.createdAt),
                            style: context.pStyle(size: 10.5, color: context.pMuted),
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      preview,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.pStyle(size: 11.5, color: context.pMuted),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: <Widget>[
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(shape: BoxShape.circle, color: accent),
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            thread.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.pStyle(size: 10.5, color: context.pMuted),
                          ),
                        ),
                        if (thread.unread > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                            decoration: BoxDecoration(
                              gradient: PimpoColors.coralGradient,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '${thread.unread}',
                              style: context.pStyle(size: 9.5, weight: FontWeight.w800, color: Colors.white),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChatPane extends StatelessWidget {
  const _ChatPane({
    required this.controller,
    required this.thread,
    required this.compact,
    required this.input,
    required this.scroll,
    required this.selfDestruct,
    required this.showSummary,
    required this.onBack,
    required this.onSend,
    required this.onVoice,
    required this.onSelfDestruct,
    required this.onToggleSummary,
  });

  final PimpoController controller;
  final CircleThread thread;
  final bool compact;
  final TextEditingController input;
  final ScrollController scroll;
  final int selfDestruct;
  final bool showSummary;
  final VoidCallback? onBack;
  final Future<void> Function() onSend;
  final Future<void> Function() onVoice;
  final ValueChanged<int> onSelfDestruct;
  final VoidCallback onToggleSummary;

  Future<void> _openInviteSheet(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) => _RoomInviteSheet(
        controller: controller,
        thread: thread,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final IconData kindIcon = switch (thread.kind) {
      CircleKind.room => Icons.forum_rounded,
      CircleKind.direct => Icons.person_rounded,
      CircleKind.broadcast => Icons.campaign_rounded,
    };
    final String peerId = thread.kind == CircleKind.direct ? (thread.peerId ?? '').trim() : '';
    UserProfile? peerProfile = peerId.isEmpty ? null : controller.profiles[peerId];
    if (peerProfile == null && peerId.isNotEmpty) {
      peerProfile = UserProfile(
        id: peerId,
        handle: '',
        displayName: thread.title.trim().isEmpty ? 'Neighbour' : thread.title.trim(),
        presenceMode: 'online',
      );
    }
    final UserProfile? openProfile = peerProfile;
    Widget avatar = AvatarCircle(
      name: thread.title,
      size: 40,
      imageBase64: openProfile?.avatarBase64 ?? '',
    );
    if (openProfile != null) {
      avatar = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => showUserProfileSheet(context, controller, openProfile),
        child: avatar,
      );
    }
    final Widget titleText = Text(
      thread.title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: context.pStyle(size: 14.5, weight: FontWeight.w800),
    );
    return Container(
      decoration: BoxDecoration(
        color: context.pCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.pLine),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            child: Row(
              children: <Widget>[
                if (compact)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: PimpoIconButton(
                      icon: Icons.arrow_back_rounded,
                      size: 36,
                      onTap: onBack,
                    ),
                  ),
                avatar,
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Flexible(
                            child: openProfile == null
                                ? titleText
                                : GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => showUserProfileSheet(context, controller, openProfile),
                                    child: titleText,
                                  ),
                          ),
                          const SizedBox(width: 6),
                          Icon(kindIcon, size: 15, color: context.pMuted),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        thread.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.pStyle(size: 11.5, color: context.pMuted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (thread.kind == CircleKind.room) ...<Widget>[
                  PimpoIconButton(
                    icon: Icons.ios_share_rounded,
                    tooltip: 'Invite / Share room',
                    size: compact ? 34 : 36,
                    background: context.pField,
                    borderColor: context.pLine,
                    color: PimpoColors.mint,
                    onTap: () => _openInviteSheet(context),
                  ),
                  const SizedBox(width: 6),
                ],
                GradientButton(
                  label: compact ? '' : (showSummary ? 'Hide' : 'Summarize'),
                  icon: Icons.auto_awesome_rounded,
                  height: 38,
                  padding: EdgeInsets.symmetric(horizontal: compact ? 11 : 13),
                  gradient: showSummary
                      ? LinearGradient(colors: <Color>[context.pField, context.pField])
                      : PimpoColors.tealGradient,
                  foreground: showSummary ? context.pInk : PimpoColors.ink,
                  onPressed: onToggleSummary,
                ),
              ],
            ),
          ),
          if (showSummary)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: <Color>[
                    PimpoColors.teal.withValues(alpha: context.pDark ? 0.18 : 0.16),
                    PimpoColors.mint.withValues(alpha: 0.06),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(15),
                border: Border.all(color: PimpoColors.teal.withValues(alpha: 0.4)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const Icon(Icons.auto_awesome_rounded, size: 15, color: PimpoColors.mint),
                      const SizedBox(width: 6),
                      Text(
                        '✨ ON-DEVICE SUMMARY',
                        style: context.pStyle(
                          size: 10.5,
                          weight: FontWeight.w800,
                          letterSpacing: 0.8,
                          color: context.pAccent,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        'local only',
                        style: context.pStyle(size: 10, color: context.pMuted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    controller.summarizeThread(thread),
                    style: context.pStyle(size: 12.5, height: 1.48),
                  ),
                ],
              ),
            ),
          Container(height: 1, color: context.pLine),
          Expanded(
            child: thread.messages.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: PimpoEmptyState(
                        title: 'Quiet channel',
                        message: thread.kind == CircleKind.direct
                            ? 'Send a message or voice note — it will be delivered when you are online.'
                            : 'Start the conversation. Messages sync live with everyone in the room.',
                        icon: Icons.forum_rounded,
                      ),
                    ),
                  )
                : LayoutBuilder(
                    builder: (BuildContext context, BoxConstraints constraints) {
                      final double bubbleMax = math.min(520.0, math.max(220.0, constraints.maxWidth * 0.78));
                      return ListView.builder(
                        controller: scroll,
                        padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
                        itemCount: thread.messages.length,
                        itemBuilder: (BuildContext context, int index) {
                          final CircleMessage message = thread.messages[index];
                          return _MessageBubble(
                            controller: controller,
                            message: message,
                            maxWidth: bubbleMax,
                          );
                        },
                      );
                    },
                  ),
          ),
          if (!controller.canMessageThread(thread))
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
              decoration: BoxDecoration(
                color: context.pDark ? const Color(0xFF0F1A23) : const Color(0xFFF9FCFC),
                border: Border(top: BorderSide(color: context.pLine)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Icon(Icons.lock_rounded, size: 17, color: PimpoColors.amber),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      'Direct messages unlock after a friend request is accepted. Open Discover → Requests to accept.',
                      style: context.pStyle(size: 12, weight: FontWeight.w600, color: context.pMuted, height: 1.4),
                    ),
                  ),
                ],
              ),
            )
          else
          Container(
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 11),
            decoration: BoxDecoration(
              color: context.pDark ? const Color(0xFF0F1A23) : const Color(0xFFF9FCFC),
              border: Border(top: BorderSide(color: context.pLine)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(Icons.timer_rounded, size: 14, color: context.pMuted),
                        const SizedBox(width: 4),
                        Text(
                          'Self-destruct',
                          style: context.pStyle(size: 10.5, weight: FontWeight.w700, color: context.pMuted),
                        ),
                      ],
                    ),
                    PimpoChoiceChip(
                      label: 'Off',
                      selected: selfDestruct == 0,
                      onTap: () => onSelfDestruct(0),
                      dark: context.pDark,
                    ),
                    PimpoChoiceChip(
                      label: '10s',
                      selected: selfDestruct == 10,
                      onTap: () => onSelfDestruct(10),
                      dark: context.pDark,
                    ),
                    PimpoChoiceChip(
                      label: '30s',
                      selected: selfDestruct == 30,
                      onTap: () => onSelfDestruct(30),
                      dark: context.pDark,
                    ),
                    if (selfDestruct > 0)
                      PimpoBadge(
                        label: 'burns after ${selfDestruct}s',
                        color: PimpoColors.coral,
                        icon: Icons.local_fire_department_rounded,
                        fontSize: 9.5,
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    PimpoIconButton(
                      icon: Icons.mic_rounded,
                      tooltip: 'Voice note',
                      background: PimpoColors.teal.withValues(alpha: 0.14),
                      color: PimpoColors.mint,
                      onTap: onVoice,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: input,
                        minLines: 1,
                        maxLines: 4,
                        style: context.pStyle(size: 13),
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => onSend(),
                        decoration: InputDecoration(
                          hintText: thread.kind == CircleKind.broadcast
                              ? 'Message the broadcast desk…'
                              : 'Message ${thread.title}…',
                          hintStyle: context.pStyle(size: 13, color: context.pMuted),
                          isDense: true,
                          filled: true,
                          fillColor: context.pField,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(color: context.pLine),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(color: context.pLine),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: const BorderSide(color: PimpoColors.mint, width: 1.4),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    GradientButton(
                      label: 'Send',
                      icon: Icons.send_rounded,
                      height: 42,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      onPressed: onSend,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RoomInviteSheet extends StatefulWidget {
  const _RoomInviteSheet({required this.controller, required this.thread});

  final PimpoController controller;
  final CircleThread thread;

  @override
  State<_RoomInviteSheet> createState() => _RoomInviteSheetState();
}

class _RoomInviteSheetState extends State<_RoomInviteSheet> {
  final Set<String> _inviting = <String>{};
  final Set<String> _invited = <String>{};

  String get _link => pimpoRoomInviteLink(widget.thread.id);

  Future<void> _copy(String value, String toast) async {
    await widget.controller.copyToClipboard(value);
    if (!mounted) return;
    showPimpoToast(context, toast);
  }

  Future<void> _invite(UserProfile friend) async {
    if (_inviting.contains(friend.id) || _invited.contains(friend.id)) return;
    setState(() => _inviting.add(friend.id));
    bool ok = false;
    try {
      ok = await widget.controller.inviteFriendToRoom(widget.thread.id, friend.id);
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    setState(() {
      _inviting.remove(friend.id);
      if (ok) _invited.add(friend.id);
    });
    showPimpoToast(
      context,
      ok
          ? 'Invite sent to ${friend.displayName} in a direct message.'
          : 'Could not send invite to ${friend.displayName}.',
      coral: !ok,
    );
  }

  @override
  Widget build(BuildContext context) {
    final String roomTitle = widget.thread.title.trim().isEmpty ? 'Room' : widget.thread.title.trim();
    final List<UserProfile> friends = widget.controller.friends;
    final double maxHeight = MediaQuery.sizeOf(context).height * 0.78;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          14,
          14,
          14,
          14 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: PimpoCard(
            radius: 24,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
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
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'Invite to room',
                            style: context.pStyle(size: 16, weight: FontWeight.w800),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            roomTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.pStyle(size: 12, weight: FontWeight.w600, color: PimpoColors.mint),
                          ),
                        ],
                      ),
                    ),
                    PimpoIconButton(
                      icon: Icons.close_rounded,
                      tooltip: 'Close invite sheet',
                      size: 32,
                      onTap: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: context.pField,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(color: context.pLine),
                  ),
                  child: SelectableText(
                    _link,
                    style: context.pMono(size: 11, weight: FontWeight.w700, color: context.pInk),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: GradientButton(
                        label: 'Copy Link',
                        icon: Icons.link_rounded,
                        height: 40,
                        fontSize: 11.5,
                        radius: 12,
                        expand: true,
                        onPressed: () => _copy(_link, 'Room link copied.'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: PimpoOutlineButton(
                        label: 'Copy Code',
                        icon: Icons.tag_rounded,
                        color: PimpoColors.mint,
                        height: 40,
                        fontSize: 11.5,
                        radius: 12,
                        expand: true,
                        onPressed: () => _copy(widget.thread.id, 'Room code copied.'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: <Widget>[
                    Text(
                      'INVITE A FRIEND',
                      style: context.pMono(
                        size: 9.5,
                        weight: FontWeight.w800,
                        letterSpacing: 0.7,
                        color: context.pMuted,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        friends.isEmpty ? '' : '${friends.length} accepted',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.pStyle(size: 10.5, color: context.pMuted),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (friends.isEmpty)
                  Text(
                    'No accepted friends yet. Copy the link and share it anywhere — anyone who pastes it into Rooms can join.',
                    style: context.pStyle(size: 12, color: context.pMuted, height: 1.45),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      padding: EdgeInsets.zero,
                      itemCount: friends.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 6),
                      itemBuilder: (BuildContext context, int index) {
                        final UserProfile friend = friends[index];
                        final bool invited = _invited.contains(friend.id);
                        final bool inviting = _inviting.contains(friend.id);
                        final String handle = friend.handle.trim();
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: context.pField,
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(color: context.pLine),
                          ),
                          child: Row(
                            children: <Widget>[
                              AvatarCircle(
                                name: friend.displayName,
                                size: 34,
                                imageBase64: friend.avatarBase64,
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      friend.displayName.trim().isEmpty ? 'Neighbour' : friend.displayName.trim(),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.pStyle(size: 12.5, weight: FontWeight.w700),
                                    ),
                                    if (handle.isNotEmpty) ...<Widget>[
                                      const SizedBox(height: 1),
                                      Text(
                                        '@$handle',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: context.pStyle(size: 10.5, color: context.pMuted),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              GradientButton(
                                label: invited ? 'INVITED' : (inviting ? 'SENDING…' : 'INVITE'),
                                icon: invited ? Icons.check_rounded : Icons.send_rounded,
                                height: 32,
                                fontSize: 10,
                                radius: 10,
                                padding: const EdgeInsets.symmetric(horizontal: 10),
                                onPressed: invited || inviting ? null : () => _invite(friend),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    required this.controller,
    required this.message,
    required this.maxWidth,
  });

  final PimpoController controller;
  final CircleMessage message;
  final double maxWidth;

  bool get _isOwn => message.mine || message.senderId == controller.selfId;

  bool get _canDelete => _isOwn || controller.isAdmin;

  String get _copyText {
    final String text = message.text.trim();
    if (text.isNotEmpty) return text;
    if (message.voiceSeconds != null) return 'Voice note (${message.voiceSeconds}s)';
    return '';
  }

  String? _expiryLabel() {
    if (message.expiresAt == null) return null;
    final int remaining = message.expiresAt!.difference(DateTime.now()).inSeconds;
    if (remaining <= 0) return 'Burning…';
    return 'Burns in ${remaining}s';
  }

  Widget _actionRow(
    BuildContext sheetContext, {
    required IconData icon,
    required String label,
    required String value,
    required Color color,
  }) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.of(sheetContext).pop(value),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          margin: const EdgeInsets.only(bottom: 6),
          decoration: BoxDecoration(
            color: sheetContext.pField,
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: sheetContext.pLine),
          ),
          child: Row(
            children: <Widget>[
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 10),
              Text(label, style: sheetContext.pStyle(size: 13, weight: FontWeight.w700)),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showActions(BuildContext context) async {
    final String? action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: PimpoCard(
            radius: 20,
            padding: const EdgeInsets.all(10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
                  child: Text(
                    'Message actions',
                    style: context.pStyle(size: 13.5, weight: FontWeight.w800),
                  ),
                ),
                _actionRow(
                  sheetContext,
                  icon: Icons.copy_rounded,
                  label: 'Copy',
                  value: 'copy',
                  color: context.pInk,
                ),
                if (_isOwn && message.text.trim().isNotEmpty)
                  _actionRow(
                    sheetContext,
                    icon: Icons.edit_rounded,
                    label: 'Edit',
                    value: 'edit',
                    color: PimpoColors.mint,
                  ),
                if (_canDelete)
                  _actionRow(
                    sheetContext,
                    icon: Icons.delete_outline_rounded,
                    label: 'Delete',
                    value: 'delete',
                    color: PimpoColors.coral,
                  ),
                _actionRow(
                  sheetContext,
                  icon: Icons.flag_rounded,
                  label: 'Report',
                  value: 'report',
                  color: PimpoColors.amber,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case 'copy':
        await controller.copyToClipboard(_copyText);
        if (!context.mounted) return;
        showPimpoToast(context, 'Message copied.');
      case 'edit':
        await _editMessage(context);
      case 'delete':
        await _deleteMessage(context);
      case 'report':
        await _reportMessage(context);
    }
  }

  Future<void> _editMessage(BuildContext context) async {
    final TextEditingController field = TextEditingController(text: message.text);
    final String? updated = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: context.pCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Edit message', style: context.pStyle(size: 16, weight: FontWeight.w800)),
        content: TextField(
          controller: field,
          autofocus: true,
          minLines: 1,
          maxLines: 4,
          style: context.pStyle(size: 13.5),
          decoration: pimpoFieldDecoration(dialogContext, 'Update your message', maxLines: 4),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text('Cancel', style: context.pStyle(size: 12.5, weight: FontWeight.w700, color: context.pMuted)),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(field.text.trim()),
            child: Text('Save', style: context.pStyle(size: 12.5, weight: FontWeight.w800, color: PimpoColors.mint)),
          ),
        ],
      ),
    );
    field.dispose();
    if (updated == null || updated.isEmpty || !context.mounted) return;
    final bool ok = await controller.editCircleMessage(message.id, updated);
    if (!context.mounted) return;
    showPimpoToast(context, ok ? 'Message updated.' : 'Could not update this message.', coral: !ok);
  }

  Future<void> _deleteMessage(BuildContext context) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: context.pCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Delete message?', style: context.pStyle(size: 16, weight: FontWeight.w800)),
        content: Text(
          'This removes the message for everyone and syncs the deletion live.',
          style: context.pStyle(size: 12.5, color: context.pMuted, height: 1.45),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text('Cancel', style: context.pStyle(size: 12.5, weight: FontWeight.w700, color: context.pMuted)),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text('Delete', style: context.pStyle(size: 12.5, weight: FontWeight.w800, color: PimpoColors.coral)),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final bool ok = await controller.deleteCircleMessage(message.id);
    if (!context.mounted) return;
    showPimpoToast(context, ok ? 'Message deleted.' : 'Could not delete this message.', coral: !ok);
  }

  Future<void> _reportMessage(BuildContext context) async {
    const List<String> reasons = <String>[
      'Spam or scam',
      'Harassment or bullying',
      'Misinformation',
      'Inappropriate content',
    ];
    final String? reason = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: PimpoCard(
            radius: 20,
            padding: const EdgeInsets.all(10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
                  child: Text('Report message', style: context.pStyle(size: 13.5, weight: FontWeight.w800)),
                ),
                for (final String r in reasons)
                  _actionRow(
                    sheetContext,
                    icon: Icons.flag_outlined,
                    label: r,
                    value: r,
                    color: PimpoColors.amber,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (reason == null || !context.mounted) return;
    await controller.reportMessage(message.id, reason);
    if (!context.mounted) return;
    showPimpoToast(context, 'Report sent to admins.');
  }

  @override
  Widget build(BuildContext context) {
    final bool mine = message.mine;
    final String? expiry = _expiryLabel();
    final Widget bubble = GestureDetector(
      behavior: HitTestBehavior.translucent,
      onLongPress: () => _showActions(context),
      child: Container(
        constraints: BoxConstraints(maxWidth: maxWidth),
        padding: const EdgeInsets.fromLTRB(13, 10, 13, 10),
        decoration: BoxDecoration(
          gradient: mine ? PimpoColors.tealGradient : null,
          color: mine ? null : context.pField,
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(mine ? 16 : 5),
            topRight: Radius.circular(mine ? 5 : 16),
            bottomLeft: const Radius.circular(16),
            bottomRight: const Radius.circular(16),
          ),
          border: mine ? null : Border.all(color: context.pLine),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (message.voiceSeconds != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      Icons.play_circle_fill_rounded,
                      size: 22,
                      color: mine ? PimpoColors.ink : PimpoColors.mint,
                    ),
                    const SizedBox(width: 7),
                    for (int i = 0; i < 11; i++)
                      Container(
                        width: 3,
                        height: 6 + ((i * 5 + message.id.length) % 14).toDouble(),
                        margin: const EdgeInsets.symmetric(horizontal: 1.4),
                        decoration: BoxDecoration(
                          color: (mine ? PimpoColors.ink : PimpoColors.mint).withValues(alpha: 0.78),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    const SizedBox(width: 7),
                    Text(
                      '${message.voiceSeconds}s',
                      style: context.pStyle(
                        size: 11.5,
                        weight: FontWeight.w800,
                        color: mine ? PimpoColors.ink : context.pInk,
                      ),
                    ),
                  ],
                ),
              ),
            if (message.text.isNotEmpty &&
                !(message.voiceSeconds != null && message.text.startsWith('Voice note')))
              Text(
                message.text,
                style: context.pStyle(
                  size: 13,
                  height: 1.42,
                  color: mine ? PimpoColors.ink : context.pInk,
                  weight: message.text.startsWith('🎙') ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
          ],
        ),
      ),
    );

    final Widget meta = Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(
        spacing: 7,
        runSpacing: 3,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: mine ? WrapAlignment.end : WrapAlignment.start,
        children: <Widget>[
          if (message.viaAgent)
            PimpoBadge(
              label: 'pimp.bot draft',
              color: PimpoColors.sky,
              icon: Icons.smart_toy_rounded,
              fontSize: 9,
            ),
          if (message.editedAt != null)
            Text(
              'Edited',
              style: context.pStyle(size: 10.5, weight: FontWeight.w600, color: context.pMuted),
            ),
          if (mine)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  message.delivery == DeliveryState.relayed
                      ? Icons.check_circle_rounded
                      : Icons.sensors_rounded,
                  size: 12,
                  color: message.delivery == DeliveryState.relayed ? PimpoColors.mint : PimpoColors.amber,
                ),
                const SizedBox(width: 3),
                Text(
                  message.delivery == DeliveryState.relayed
                      ? 'Sent • ${message.hops} hop${message.hops == 1 ? '' : 's'}'
                      : 'Sending…',
                  style: context.pStyle(
                    size: 10.5,
                    weight: FontWeight.w700,
                    color: message.delivery == DeliveryState.relayed ? context.pAccent : context.pMuted,
                  ),
                ),
              ],
            )
          else
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(Icons.sensors_rounded, size: 12, color: PimpoColors.mint),
                const SizedBox(width: 3),
                Text(
                  'Received • ${message.hops} hop${message.hops == 1 ? '' : 's'}',
                  style: context.pStyle(size: 10.5, weight: FontWeight.w600, color: context.pMuted),
                ),
              ],
            ),
          if (expiry != null)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(Icons.timer_rounded, size: 12, color: PimpoColors.coral),
                const SizedBox(width: 3),
                Text(
                  expiry,
                  style: context.pStyle(size: 10.5, weight: FontWeight.w700, color: PimpoColors.coral),
                ),
              ],
            ),
          Text(
            pimpoClock(message.createdAt),
            style: context.pStyle(size: 10.5, color: context.pMuted),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _showActions(context),
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: Icon(Icons.more_vert_rounded, size: 16, color: context.pMuted),
            ),
          ),
        ],
      ),
    );

    final String senderId = message.senderId.trim();
    UserProfile? senderProfile = senderId.isEmpty ? null : controller.profiles[senderId];
    if (senderProfile == null && senderId.isNotEmpty) {
      senderProfile = UserProfile(
        id: senderId,
        handle: '',
        displayName: message.senderName.trim().isEmpty ? 'Neighbour' : message.senderName.trim(),
        presenceMode: 'online',
      );
    }
    final Widget senderAvatar = AvatarCircle(
      name: message.senderName,
      size: 28,
      imageBase64: senderProfile?.avatarBase64 ?? '',
    );
    final Widget senderLabel = Text(
      '${message.senderName} • ${pimpoAgo(message.createdAt)}',
      style: context.pStyle(size: 10.5, weight: FontWeight.w700, color: context.pMuted),
    );
    if (mine) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: <Widget>[bubble, meta],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          senderProfile == null
              ? senderAvatar
              : GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => showUserProfileSheet(context, controller, senderProfile!),
                  child: senderAvatar,
                ),
          const SizedBox(width: 8),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                senderProfile == null
                    ? senderLabel
                    : GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => showUserProfileSheet(context, controller, senderProfile!),
                        child: senderLabel,
                      ),
                const SizedBox(height: 4),
                bubble,
                meta,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CircleVoiceSheet extends StatefulWidget {
  const _CircleVoiceSheet({required this.threadTitle});

  final String threadTitle;

  @override
  State<_CircleVoiceSheet> createState() => _CircleVoiceSheetState();
}

class _CircleVoiceSheetState extends State<_CircleVoiceSheet> {
  Timer? _timer;
  int _seconds = 0;
  bool _recording = true;

  @override
  void initState() {
    super.initState();
    _startTimer();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        if (_seconds < 60) {
          _seconds += 1;
        } else {
          _recording = false;
          _timer?.cancel();
        }
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final int seconds = _seconds == 0 ? 1 : _seconds;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: PimpoCard(
          radius: 24,
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(color: context.pLine, borderRadius: BorderRadius.circular(4)),
              ),
              const SizedBox(height: 18),
              Text('Voice note', style: context.pStyle(size: 18, weight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(
                'To ${widget.threadTitle} • recorded on-device',
                textAlign: TextAlign.center,
                style: context.pStyle(size: 12, color: context.pMuted),
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _recording ? PimpoColors.coral : context.pMuted,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _recording ? 'RECORDING' : 'PAUSED',
                    style: context.pStyle(
                      size: 11,
                      weight: FontWeight.w800,
                      letterSpacing: 1,
                      color: _recording ? PimpoColors.coral : context.pMuted,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    pimpoDuration(_seconds),
                    style: context.pStyle(size: 26, weight: FontWeight.w800, letterSpacing: -0.5),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Row(
                children: <Widget>[
                  Expanded(
                    child: GradientButton(
                      label: _recording ? 'Pause' : 'Resume',
                      icon: _recording ? Icons.pause_rounded : Icons.mic_rounded,
                      expand: true,
                      height: 46,
                      gradient: LinearGradient(colors: <Color>[context.pField, context.pField]),
                      foreground: context.pInk,
                      onPressed: () {
                        setState(() {
                          _recording = !_recording;
                          if (_recording) {
                            if (_seconds >= 60) _seconds = 0;
                            _startTimer();
                          } else {
                            _timer?.cancel();
                          }
                        });
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: GradientButton(
                      label: 'Send voice',
                      icon: Icons.send_rounded,
                      expand: true,
                      height: 46,
                      onPressed: () => Navigator.of(context).pop(seconds),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// HUDDLES — live voice rooms with push-to-talk, open mic and local transcript.
// -----------------------------------------------------------------------------

class HuddlesScreen extends StatefulWidget {
  const HuddlesScreen({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<HuddlesScreen> createState() => _HuddlesScreenState();
}

class _HuddlesScreenState extends State<HuddlesScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _ring;
  Timer? _rotateTimer;
  Timer? _pttTimer;
  bool _holding = false;
  int _holdSeconds = 0;

  @override
  void initState() {
    super.initState();
    _ring = AnimationController(vsync: this, duration: const Duration(milliseconds: 1700))..repeat();
    _rotateTimer = Timer.periodic(const Duration(seconds: 9), (_) {
      if (!mounted) return;
      if (_holding || widget.controller.openMic) return;
      widget.controller.rotateHuddleSpeaker(widget.controller.activeHuddle.id);
    });
  }

  @override
  void dispose() {
    _rotateTimer?.cancel();
    _pttTimer?.cancel();
    _ring.dispose();
    super.dispose();
  }

  void _selectRoom(int index) {
    if (index == widget.controller.selectedHuddleIndex) return;
    _pttTimer?.cancel();
    if (_holding) {
      setState(() {
        _holding = false;
        _holdSeconds = 0;
      });
    }
    widget.controller.selectHuddle(index);
  }

  void _startHold() {
    if (_holding) return;
    setState(() {
      _holding = true;
      _holdSeconds = 0;
    });
    _pttTimer?.cancel();
    _pttTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _holdSeconds += 1);
    });
  }

  void _endHold() {
    if (!_holding) return;
    _pttTimer?.cancel();
    final int seconds = math.max(1, _holdSeconds);
    setState(() {
      _holding = false;
      _holdSeconds = 0;
    });
    final HuddleRoom room = widget.controller.activeHuddle;
    widget.controller.addHuddleVoice(seconds);
    if (!mounted) return;
    showPimpoToast(context, 'Voice note relayed to ${room.name} • ${seconds}s');
  }

  Widget _header(BuildContext context, bool wide) {
    return Wrap(
      spacing: 16,
      runSpacing: 10,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: PimpoColors.sky.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: const Icon(Icons.graphic_eq_rounded, size: 19, color: PimpoColors.sky),
                ),
                const SizedBox(width: 10),
                Text('Huddles', style: context.pStyle(size: 24, weight: FontWeight.w800, letterSpacing: -0.4)),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Walkie-talkie voice rooms for the neighbourhood — push to talk, or open the floor.',
              style: context.pStyle(size: 12.5, color: context.pMuted),
            ),
          ],
        ),
        PimpoBadge(
          label: '${widget.controller.activeHuddle.listeners + 1} listening now',
          color: PimpoColors.coral,
          icon: Icons.headphones_rounded,
          filled: true,
        ),
      ],
    );
  }

  Widget _roomChips(BuildContext context) {
    final PimpoController c = widget.controller;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: <Widget>[
        for (int i = 0; i < c.huddleRooms.length; i++)
          PimpoChoiceChip(
            label: c.huddleRooms[i].name,
            selected: c.selectedHuddleIndex == i,
            icon: i == 0
                ? Icons.forum_rounded
                : i == 1
                    ? Icons.sports_cricket_rounded
                    : Icons.shield_rounded,
            accent: i == 1 ? PimpoColors.sky : (i == 2 ? PimpoColors.warmCoral : PimpoColors.teal),
            onTap: () => _selectRoom(i),
            dark: context.pDark,
          ),
      ],
    );
  }

  Widget _body(BuildContext context) {
    final PimpoController c = widget.controller;
    final HuddleRoom room = c.activeHuddle;
    final String liveSpeaker = _holding ? c.identity.name : c.activeHuddleSpeaker.name;
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: <Color>[Color(0xFF0B131A), Color(0xFF122633), Color(0xFF0E2A2A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: PimpoColors.darkBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: <Widget>[
          Positioned(
            right: -70,
            top: -70,
            child: Container(
              width: 260,
              height: 260,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: PimpoColors.teal.withValues(alpha: 0.07),
              ),
            ),
          ),
          Positioned(
            left: -80,
            bottom: -90,
            child: Container(
              width: 260,
              height: 260,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: PimpoColors.coral.withValues(alpha: 0.06),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                      decoration: BoxDecoration(
                        color: PimpoColors.coral.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: PimpoColors.coral.withValues(alpha: 0.5)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Container(
                            width: 7,
                            height: 7,
                            decoration: const BoxDecoration(shape: BoxShape.circle, color: PimpoColors.coral),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            c.openMic ? 'OPEN MIC LIVE' : 'LIVE HUDDLE',
                            style: context.pStyle(
                              size: 9.5,
                              weight: FontWeight.w800,
                              letterSpacing: 0.9,
                              color: PimpoColors.warmCoral,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          const Icon(Icons.headphones_rounded, size: 13, color: PimpoColors.darkMuted),
                          const SizedBox(width: 5),
                          Text(
                            '${room.listeners + 1} in room',
                            style: context.pStyle(size: 10.5, weight: FontWeight.w700, color: PimpoColors.darkMuted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  room.name,
                  style: context.pStyle(size: 21, weight: FontWeight.w800, color: Colors.white, letterSpacing: -0.3),
                ),
                const SizedBox(height: 3),
                Text(
                  room.topic,
                  style: context.pStyle(size: 12.5, color: PimpoColors.darkMuted),
                ),
                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: AnimatedBuilder(
                        animation: _ring,
                        builder: (BuildContext context, Widget? _) {
                          return Row(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              for (final HuddleSpeaker speaker in room.speakers)
                                _SpeakerOrb(
                                  speaker: speaker,
                                  active: speaker.name == liveSpeaker ||
                                      (speaker.name == 'You' && (c.openMic || _holding)),
                                  pulse: _ring.value,
                                  isYou: speaker.name == 'You',
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ),
                Center(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
                    decoration: BoxDecoration(
                      color: _holding
                          ? PimpoColors.coral.withValues(alpha: 0.22)
                          : Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: _holding
                            ? PimpoColors.coral.withValues(alpha: 0.65)
                            : Colors.white.withValues(alpha: 0.1),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          _holding
                              ? Icons.fiber_manual_record_rounded
                              : c.openMic
                                  ? Icons.mic_rounded
                                  : Icons.graphic_eq_rounded,
                          size: 14,
                          color: _holding
                              ? PimpoColors.warmCoral
                              : c.openMic
                                  ? PimpoColors.mint
                                  : PimpoColors.teal,
                        ),
                        const SizedBox(width: 7),
                        Text(
                          _holding
                              ? 'RECORDING • ${pimpoDuration(_holdSeconds)} — release to send'
                              : c.openMic
                                  ? 'Open mic is live — the floor is yours'
                                  : '${c.activeHuddleSpeaker.name} is speaking • ${c.activeHuddleSpeaker.role}',
                          style: context.pStyle(
                            size: 11,
                            weight: FontWeight.w700,
                            color: _holding ? PimpoColors.warmCoral : const Color(0xFFD9E6EC),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _controls(BuildContext context) {
    final PimpoController c = widget.controller;
    final HuddleRoom room = c.activeHuddle;
    return PimpoCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    PimpoToggle(
                      value: c.openMic,
                      onChanged: c.setOpenMic,
                      activeColor: PimpoColors.coral,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text('Open Mic', style: context.pStyle(size: 12.5, weight: FontWeight.w800)),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  c.openMic ? 'Floor open to all ${room.listeners} listeners.' : 'Listener mode • tap to open the floor.',
                  style: context.pStyle(size: 10.5, color: context.pMuted, height: 1.35),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTapDown: (_) => _startHold(),
                    onTapUp: (_) => _endHold(),
                    onTapCancel: _endHold,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      width: 88,
                      height: 88,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: _holding ? PimpoColors.coralGradient : PimpoColors.tealGradient,
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          Icon(
                            _holding ? Icons.graphic_eq_rounded : Icons.mic_rounded,
                            size: 26,
                            color: _holding ? Colors.white : PimpoColors.ink,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _holding ? pimpoDuration(_holdSeconds) : 'HOLD',
                            style: context.pStyle(
                              size: _holding ? 13 : 10.5,
                              weight: FontWeight.w800,
                              letterSpacing: _holding ? 0 : 0.8,
                              color: _holding ? Colors.white : PimpoColors.ink,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _holding ? 'Release to send' : 'Push to talk',
                  style: context.pStyle(size: 10, weight: FontWeight.w700, color: context.pMuted),
                ),
              ],
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                PimpoBadge(
                  label: 'P2P voice',
                  color: PimpoColors.sky,
                  icon: Icons.lock_rounded,
                  fontSize: 9.5,
                ),
                const SizedBox(height: 6),
                Text(
                  'Live floor: ${c.activeHuddleSpeaker.name}',
                  textAlign: TextAlign.end,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.pStyle(size: 11, weight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  'Shared with the community',
                  textAlign: TextAlign.end,
                  style: context.pStyle(size: 10, color: context.pMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _transcript(BuildContext context) {
    final PimpoController c = widget.controller;
    final List<HuddleLine> lines = c.activeTranscript;
    return Container(
      decoration: BoxDecoration(
        color: PimpoColors.darkCard,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: PimpoColors.darkBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 14, 12),
            child: Row(
              children: <Widget>[
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: PimpoColors.teal.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.graphic_eq_rounded, size: 16, color: PimpoColors.teal),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'LIVE TRANSCRIPT',
                        style: context.pStyle(
                          size: 11,
                          weight: FontWeight.w800,
                          letterSpacing: 0.9,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${c.activeHuddle.name} • on-device',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.pStyle(size: 10.5, color: PimpoColors.darkMuted),
                      ),
                    ],
                  ),
                ),
                PimpoBadge(label: 'Float', color: PimpoColors.teal, icon: Icons.auto_awesome_rounded, fontSize: 9),
              ],
            ),
          ),
          Container(height: 1, color: PimpoColors.darkBorder),
          Expanded(
            child: lines.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'Transcript will appear here as neighbours speak.',
                        textAlign: TextAlign.center,
                        style: context.pStyle(size: 12, color: PimpoColors.darkMuted),
                      ),
                    ),
                  )
                : ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                    itemCount: lines.length,
                    itemBuilder: (BuildContext context, int index) {
                      final HuddleLine line = lines[lines.length - 1 - index];
                      return _TranscriptLine(line: line);
                    },
                  ),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(14, 9, 14, 10),
            decoration: const BoxDecoration(
              color: Color(0xFF0F1A23),
              border: Border(top: BorderSide(color: PimpoColors.darkBorder)),
            ),
            child: Row(
              children: <Widget>[
                const Icon(Icons.lock_rounded, size: 12, color: PimpoColors.darkMuted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Nothing is uploaded. Transcript clears when you leave the room.',
                    style: context.pStyle(size: 10.5, color: PimpoColors.darkMuted),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool wide = constraints.maxWidth >= 1020;
        if (wide) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(28, 22, 28, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _header(context, true),
                const SizedBox(height: 12),
                _roomChips(context),
                const SizedBox(height: 14),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          children: <Widget>[
                            Expanded(child: _body(context)),
                            const SizedBox(height: 12),
                            _controls(context),
                          ],
                        ),
                      ),
                      const SizedBox(width: 16),
                      SizedBox(width: 344, child: _transcript(context)),
                    ],
                  ),
                ),
              ],
            ),
          );
        }
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 22, 14, 30),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _header(context, false),
              const SizedBox(height: 12),
              _roomChips(context),
              const SizedBox(height: 14),
              SizedBox(height: 390, child: _body(context)),
              const SizedBox(height: 12),
              _controls(context),
              const SizedBox(height: 14),
              SizedBox(height: 320, child: _transcript(context)),
            ],
          ),
        );
      },
    );
  }
}

class _SpeakerOrb extends StatelessWidget {
  const _SpeakerOrb({
    required this.speaker,
    required this.active,
    required this.pulse,
    required this.isYou,
  });

  final HuddleSpeaker speaker;
  final bool active;
  final double pulse;
  final bool isYou;

  @override
  Widget build(BuildContext context) {
    final List<Color> palette = isYou
        ? const <Color>[PimpoColors.coral, PimpoColors.warmCoral]
        : pimpoAvatarPalette(speaker.name);
    return SizedBox(
      width: 86,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            SizedBox(
              width: 84,
              height: 84,
              child: Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  if (active)
                    Transform.scale(
                      scale: 0.86 + pulse * 0.26,
                      child: Container(
                        width: 78,
                        height: 78,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: PimpoColors.teal.withValues(alpha: (1 - pulse) * 0.16),
                          border: Border.all(
                            color: PimpoColors.teal.withValues(alpha: (1 - pulse) * 0.75),
                            width: 2.4,
                          ),
                        ),
                      ),
                    ),
                  GradientRingAvatar(
                    name: speaker.name,
                    size: 58,
                    ringWidth: 2.6,
                    palette: palette,
                    ringColors: active
                        ? const <Color>[PimpoColors.teal, PimpoColors.mint]
                        : const <Color>[Color(0xFF2A4254), Color(0xFF203442)],
                    showRing: true,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Text(
              isYou ? 'You' : speaker.name.split(' ').first,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.pStyle(
                size: 12,
                weight: FontWeight.w800,
                color: active ? PimpoColors.teal : Colors.white,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              active ? (isYou ? 'ON AIR' : 'SPEAKING') : speaker.role,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.pStyle(
                size: 9,
                weight: FontWeight.w800,
                letterSpacing: active ? 0.6 : 0,
                color: active ? PimpoColors.mint : PimpoColors.darkMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TranscriptLine extends StatelessWidget {
  const _TranscriptLine({required this.line});

  final HuddleLine line;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          AvatarCircle(name: line.speaker, size: 24),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        line.mine ? 'You' : line.speaker,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.pStyle(
                          size: 11.5,
                          weight: FontWeight.w800,
                          color: line.mine ? PimpoColors.teal : Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      pimpoClock(line.time),
                      style: context.pStyle(size: 10, color: PimpoColors.darkMuted),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: line.mine
                        ? PimpoColors.teal.withValues(alpha: 0.14)
                        : PimpoColors.darkCardAlt,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: line.mine
                          ? PimpoColors.teal.withValues(alpha: 0.35)
                          : PimpoColors.darkBorder,
                    ),
                  ),
                  child: Text(
                    line.text,
                    style: context.pStyle(
                      size: 12.5,
                      height: 1.42,
                      color: line.mine ? const Color(0xFFD9FFF7) : const Color(0xFFE6EFF3),
                    ),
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
