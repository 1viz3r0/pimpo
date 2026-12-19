import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/app_state.dart';
import '../core/photo_picker.dart';
import '../core/supabase_service.dart';
import '../core/theme.dart';
import '../core/user_profile_sheet.dart';
import '../core/v8_widgets.dart';
import '../core/widgets.dart';
import 'contacts_screen.dart';
import 'social_sections.dart';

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

  void _openProfile(BuildContext context, UserProfile? profile) {
    if (profile == null) return;
    showUserProfileSheet(
      context,
      widget.controller,
      profile,
      onOpenChat: (CircleThread thread) => openChatDetail(context, widget.controller, thread),
    );
  }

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
        return RefreshIndicator(
          color: PimpoColors.cobalt,
          backgroundColor: context.pCard,
          onRefresh: c.refresh,
          child: ListView(
          physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 22),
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
                            'PIMPO // CHAT',
                            style: context.pMono(size: 13, weight: FontWeight.w900, color: context.pInk, letterSpacing: 1.1),
                          ),
                        ],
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
            if (_tab == 0) ...<Widget>[
              const SizedBox(height: 12),
              StoriesRail(controller: c, onOpenProfile: _openProfile),
              const SizedBox(height: 16),
              VibeNotesSection(controller: c, onOpenProfile: _openProfile),
              const SizedBox(height: 16),
            ] else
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
                title: _tab == 0 ? 'No direct chats' : 'No rooms',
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
        ? 'No messages'
        : '${last.mine ? 'You: ' : (direct ? '' : '${last.senderName}: ')}${last.text}';
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(11, 10, 11, 10),
        decoration: context.pZineCard(radius: 4),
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
                          decoration: BoxDecoration(color: PimpoColors.vermilion, borderRadius: BorderRadius.circular(2)),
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
                              color: last.seenAt != null ? PimpoColors.mint : context.pMuted,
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

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onController);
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

  Future<void> _sendPhoto(BuildContext context) async {
    if (_sending) return;
    final String? photo = await pickPimpoPhotoBase64(context);
    if (photo == null || !mounted) return;
    setState(() => _sending = true);
    final CircleMessage? message = await widget.controller.sendCircleMessage(
      widget.threadId,
      '',
      photoBase64: photo,
      selfDestructSeconds: _disappearSeconds,
    );
    if (!mounted) return;
    setState(() => _sending = false);
    if (message == null) {
      showPimpoToast(context, 'Could not send this photo.', coral: true);
    }
  }

  Future<void> _send() async {
    final String text = _input.text.trim();
    if (text.isEmpty || _sending || _recording) return;
    setState(() => _sending = true);
    final CircleMessage? message = await widget.controller.sendCircleMessage(
      widget.threadId,
      text,
      selfDestructSeconds: _disappearSeconds,
    );
    if (!mounted) return;
    if (message != null) _input.clear();
    setState(() => _sending = false);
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
      final String encoded = base64Encode(bytes);
      setState(() => _sending = true);
      final CircleMessage? message = await widget.controller.sendCircleMessage(
        widget.threadId,
        '',
        audioBase64: encoded,
        audioDurationMs: durationMs,
        selfDestructSeconds: _disappearSeconds,
      );
      if (!mounted) return;
      setState(() => _sending = false);
      if (message == null) showPimpoToast(context, 'Could not send voice note.', coral: true);
    } catch (_) {
      if (mounted) {
        setState(() => _sending = false);
        showPimpoToast(context, 'Could not send voice note.', coral: true);
      }
    }
  }

  Future<void> _toggleVoice(CircleMessage message) async {
    final String encoded = (message.audioBase64 ?? '').trim();
    if (encoded.isEmpty) return;
    try {
      if (_playingMessageId == message.id) {
        if (_player.state == PlayerState.playing) {
          await _player.pause();
        } else {
          await _player.resume();
        }
        return;
      }
      await _player.stop();
      final Uint8List bytes = base64Decode(encoded);
      if (mounted) {
        setState(() {
          _playingMessageId = message.id;
          _playing = true;
        });
      }
      await _player.play(BytesSource(bytes, mimeType: 'audio/mp4'));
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
    showUserProfileSheet(
      context,
      widget.controller,
      peer,
      onOpenChat: (CircleThread next) => openChatDetail(context, widget.controller, next),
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
              if (canManage) ...<Widget>[
                const SizedBox(height: 6),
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
                        reverse: true,
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                        itemCount: messages.length,
                        itemBuilder: (BuildContext context, int index) {
                          final CircleMessage message = messages[messages.length - 1 - index];
                          return _MessageBubble(
                            message: message,
                            showSender: !direct && !message.mine,
                            onLongPress: () => _messageActions(message),
                            onPlayVoice: () => _toggleVoice(message),
                            playing: _playingMessageId == message.id && _playing,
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
                        PimpoIconButton(
                          icon: Icons.add_a_photo_rounded,
                          tooltip: 'Send photo',
                          size: 38,
                          color: PimpoColors.cobalt,
                          background: context.pField,
                          onTap: canSend && !_sending && !_recording ? () => _sendPhoto(context) : null,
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
  });

  final CircleMessage message;
  final bool showSender;
  final VoidCallback onLongPress;
  final VoidCallback onPlayVoice;
  final bool playing;

  @override
  Widget build(BuildContext context) {
    final bool mine = message.mine;
    final bool seen = message.seenAt != null;
    final bool queued = message.delivery == DeliveryState.queued;
    final bool hasPhoto = (message.photoBase64 ?? '').isNotEmpty || (message.imageUrl ?? '').isNotEmpty;
    final bool hasAudio = (message.audioBase64 ?? '').isNotEmpty;
    final bool hasText = message.text.trim().isNotEmpty &&
        message.text.trim() != 'Photo' &&
        !(hasAudio && message.text.trim().startsWith('Voice note'));
    final String receipt = seen ? '✓✓ Seen' : (queued ? '… Queued' : '✓ Sent');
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
              padding: hasPhoto && !hasText && !hasAudio
                  ? const EdgeInsets.all(4)
                  : const EdgeInsets.fromLTRB(11, 8, 11, 7),
              decoration: BoxDecoration(
                color: mine ? PimpoColors.cobalt : context.pCard,
                borderRadius: BorderRadius.all(Radius.circular(context.pDark ? 16 : 6)),
                border: Border.all(
                  color: mine ? PimpoColors.cobalt : context.pLine,
                  width: mine ? 1.2 : context.pBorderWidth,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  if (hasPhoto) ...<Widget>[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(context.pDark ? 12 : 3),
                      child: SizedBox(
                        width: 210,
                        height: 170,
                        child: buildPimpoPhoto(
                              photoBase64: message.photoBase64,
                              imageUrl: message.imageUrl,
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
                  if (!(hasPhoto && !hasText && !hasAudio)) ...<Widget>[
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
                          Text(
                            receipt,
                            style: context.pMono(
                              size: 7.5,
                              weight: FontWeight.w800,
                              color: seen ? PimpoColors.mint : onMineMuted,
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
