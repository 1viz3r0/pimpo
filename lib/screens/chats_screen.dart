import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/theme.dart';
import '../core/user_profile_sheet.dart';
import '../core/v8_widgets.dart';
import '../core/widgets.dart';
import 'contacts_screen.dart';

/// Opens the keyboard-safe full-screen chat. No bottom nav, no stacked tabs.
void openChatDetail(BuildContext context, PimpoController controller, CircleThread thread) {
  controller.selectCircleThread(thread.id);
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ChatDetailScreen(controller: controller, threadId: thread.id),
    ),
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

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (BuildContext context, Widget? _) {
        final PimpoController c = widget.controller;
        final List<CircleThread> threads = c.threadsForTab(_tab)
          ..sort((CircleThread a, CircleThread b) {
            final DateTime at = a.lastMessage?.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
            final DateTime bt = b.lastMessage?.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
            return bt.compareTo(at);
          });
        final List<FriendRequest> requests = c.incomingRequests;
        return ListView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 22),
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text('Chats', style: context.pStyle(size: 22, weight: FontWeight.w800, letterSpacing: -0.5)),
                      const SizedBox(height: 2),
                      Text(
                        '${c.threadsForTab(0).length} direct · ${c.threadsForTab(1).length} rooms',
                        style: context.pMono(size: 9.5, color: context.pMuted),
                      ),
                    ],
                  ),
                ),
                PimpoIconButton(
                  icon: Icons.contacts_rounded,
                  tooltip: 'Contacts',
                  size: 38,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ContactsScreen(controller: c),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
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
                title: _tab == 0 ? 'No direct chats yet' : 'No rooms yet',
                message: _tab == 0
                    ? 'Add a neighbour as a friend, then start a private chat.'
                    : 'Join or create a room from the Radar tab.',
              )
            else
              for (final CircleThread thread in threads)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _ThreadTile(
                    controller: c,
                    thread: thread,
                    onTap: () => openChatDetail(context, c, thread),
                  ),
                ),
          ],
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
          AvatarCircle(name: name, size: 32),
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

class _ThreadTile extends StatelessWidget {
  const _ThreadTile({required this.controller, required this.thread, required this.onTap});

  final PimpoController controller;
  final CircleThread thread;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final UserProfile? peer = thread.peerId == null ? null : controller.profiles[thread.peerId!];
    final CircleMessage? last = thread.lastMessage;
    final bool direct = thread.kind == CircleKind.direct;
    final String title = direct ? (peer?.displayName ?? thread.title) : thread.title;
    final String preview = last == null
        ? (direct ? 'Say hello' : 'No messages yet')
        : '${last.mine ? 'You: ' : (direct ? '' : '${last.senderName}: ')}${last.text}';
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(11, 10, 11, 10),
        decoration: BoxDecoration(
          color: context.pCard,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: context.pLine),
        ),
        child: Row(
          children: <Widget>[
            Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                if (direct)
                  AvatarCircle(name: title, size: 42, imageBase64: peer?.avatarBase64 ?? '')
                else
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: PimpoColors.jade.withValues(alpha: 0.13),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: const Icon(Icons.groups_rounded, size: 21, color: PimpoColors.jade),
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
                          decoration: BoxDecoration(color: PimpoColors.persimmon, borderRadius: BorderRadius.circular(999)),
                          child: Text(
                            '${thread.unread}',
                            style: context.pMono(size: 8, weight: FontWeight.w800, color: Colors.white),
                          ),
                        )
                      else if (last != null && last.mine)
                        Padding(
                          padding: const EdgeInsets.only(left: 5),
                          child: Text(
                            last.seenAt != null ? '✓✓' : '✓',
                            style: context.pMono(
                              size: 9,
                              weight: FontWeight.w800,
                              color: last.seenAt != null ? PimpoColors.jade : context.pMuted,
                            ),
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
    );
  }
}

class ChatDetailScreen extends StatefulWidget {
  const ChatDetailScreen({super.key, required this.controller, required this.threadId});

  final PimpoController controller;
  final String threadId;

  @override
  State<ChatDetailScreen> createState() => _ChatDetailScreenState();
}

class _ChatDetailScreenState extends State<ChatDetailScreen> {
  final TextEditingController _input = TextEditingController();
  final FocusNode _focus = FocusNode();
  int _lastCount = 0;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onController);
    final CircleThread? thread = widget.controller.threadById(widget.threadId);
    _lastCount = thread?.messages.length ?? 0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.controller.markThreadSeen(widget.threadId);
    });
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onController);
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onController() {
    final CircleThread? thread = widget.controller.threadById(widget.threadId);
    final int count = thread?.messages.length ?? 0;
    if (count == _lastCount) return;
    _lastCount = count;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.controller.markThreadSeen(widget.threadId);
    });
  }

  Future<void> _send() async {
    final String text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    final CircleMessage? message = await widget.controller.sendCircleMessage(widget.threadId, text);
    if (!mounted) return;
    if (message != null) _input.clear();
    setState(() => _sending = false);
    _focus.requestFocus();
    if (message == null && mounted) showPimpoToast(context, 'Could not send this message.', coral: true);
  }

  void _openPeer() {
    final CircleThread? thread = widget.controller.threadById(widget.threadId);
    final String? peerId = thread?.peerId;
    if (peerId == null) return;
    final UserProfile? peer = widget.controller.profiles[peerId];
    if (peer == null) return;
    showUserProfileSheet(
      context,
      widget.controller,
      peer,
      onOpenChat: (CircleThread next) => openChatDetail(context, widget.controller, next),
    );
  }

  Future<void> _messageActions(CircleMessage message) async {
    final bool own = message.mine || message.senderId == widget.controller.selfId;
    if (!own && !widget.controller.adminMode) return;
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
          ),
        ),
      ),
    );
    if (!mounted || action == null) return;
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
                    AvatarCircle(name: title, size: 32, imageBase64: peer?.avatarBase64 ?? '')
                  else
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: PimpoColors.jade.withValues(alpha: 0.13),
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
                        if (direct)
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
                    ? const V8EmptyHint(
                        icon: Icons.waving_hand_rounded,
                        title: 'Start the conversation',
                        message: 'Messages sync through the mesh and cloud outbox.',
                      )
                    : ListView.builder(
                        reverse: true,
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                        itemCount: messages.length,
                        itemBuilder: (BuildContext context, int index) {
                          final CircleMessage message = messages[messages.length - 1 - index];
                          return _MessageBubble(
                            message: message,
                            showSender: !direct && !message.mine,
                            onLongPress: () => _messageActions(message),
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
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: <Widget>[
                        Expanded(
                          child: TextField(
                            controller: _input,
                            focusNode: _focus,
                            enabled: canSend,
                            minLines: 1,
                            maxLines: 5,
                            maxLength: 500,
                            textInputAction: TextInputAction.send,
                            onSubmitted: (_) => _send(),
                            decoration: InputDecoration(
                              hintText: canSend ? 'Message ${direct ? title : thread.title}…' : 'Chat locked',
                              counterText: '',
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        PimpoIconButton(
                          icon: _sending ? Icons.hourglass_top_rounded : Icons.send_rounded,
                          size: 40,
                          color: Colors.white,
                          background: canSend ? PimpoColors.persimmon : context.pMuted,
                          onTap: canSend && !_sending ? _send : null,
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
  const _MessageBubble({required this.message, required this.showSender, required this.onLongPress});

  final CircleMessage message;
  final bool showSender;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final bool mine = message.mine;
    final bool seen = message.seenAt != null;
    final String receipt = message.delivery == DeliveryState.queued
        ? '◷ Queued'
        : (seen ? '✓✓ Seen' : '✓ Sent');
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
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
              padding: const EdgeInsets.fromLTRB(11, 8, 11, 7),
              decoration: BoxDecoration(
                color: mine ? PimpoColors.persimmon : context.pCard,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(15),
                  topRight: const Radius.circular(15),
                  bottomLeft: Radius.circular(mine ? 15 : 4),
                  bottomRight: Radius.circular(mine ? 4 : 15),
                ),
                border: mine ? null : Border.all(color: context.pLine),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  Text(
                    message.text,
                    style: context.pStyle(
                      size: 12.5,
                      color: mine ? Colors.white : context.pInk,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (message.editedAt != null)
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: Text(
                            'edited',
                            style: context.pMono(
                              size: 7.5,
                              color: mine ? Colors.white70 : context.pMuted,
                            ),
                          ),
                        ),
                      Text(
                        pimpoClock(message.createdAt),
                        style: context.pMono(
                          size: 7.5,
                          color: mine ? Colors.white70 : context.pMuted,
                        ),
                      ),
                      if (mine) ...<Widget>[
                        const SizedBox(width: 5),
                        Text(
                          receipt,
                          style: context.pMono(
                            size: 7.5,
                            weight: FontWeight.w800,
                            color: seen ? PimpoColors.jade : Colors.white70,
                          ),
                        ),
                      ],
                    ],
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
