import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/app_state.dart';
import '../../core/call_service.dart';
import '../../core/music_player_service.dart';
import '../../core/supabase_service.dart';
import '../../core/theme.dart';
import '../../core/track_cover_art.dart';
import '../../core/v8_widgets.dart';
import '../../core/widgets.dart';
import 'motion_kit.dart';
import 'safety_privacy_pack.dart';

String _v1Str(Object? raw, [String fallback = '']) {
  final String value = (raw ?? '').toString().trim();
  return value.isEmpty ? fallback : value;
}

DateTime _v1Date(Object? raw) {
  if (raw is num) return DateTime.fromMillisecondsSinceEpoch(raw.toInt()).toLocal();
  return DateTime.tryParse(raw?.toString() ?? '')?.toLocal() ?? DateTime.now();
}

class _HangoutMessage {
  _HangoutMessage({
    required this.id,
    required this.senderId,
    required this.senderName,
    required this.text,
    required this.createdAt,
  });

  final String id;
  final String senderId;
  final String senderName;
  final String text;
  final DateTime createdAt;

  static _HangoutMessage? fromRow(Map<String, dynamic> row) {
    final String id = _v1Str(row['id']);
    final String text = _v1Str(
      row['content'] ?? row['text'] ?? row['message'] ?? row['body'],
    );
    if (id.isEmpty || text.isEmpty) return null;
    return _HangoutMessage(
      id: id,
      senderId: _v1Str(row['sender_id'] ?? row['author_id'] ?? row['user_id']),
      senderName: _v1Str(row['sender_name'] ?? row['author_name'] ?? row['name'], 'Neighbour'),
      text: text,
      createdAt: _v1Date(row['created_at'] ?? row['createdAt']),
    );
  }
}

/// v1.0.0: ephemeral group chat attached to a hangout drop. Messages sync over
/// the `hangout_messages` table when available and always keep a local copy.
class HangoutChatScreen extends StatefulWidget {
  const HangoutChatScreen({
    super.key,
    required this.controller,
    required this.drop,
  });

  final PimpoController controller;
  final HangoutDrop drop;

  @override
  State<HangoutChatScreen> createState() => _HangoutChatScreenState();
}

class _HangoutChatScreenState extends State<HangoutChatScreen> {
  final List<_HangoutMessage> _messages = <_HangoutMessage>[];
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  RealtimeChannel? _channel;
  Timer? _clock;
  bool _loading = true;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    unawaited(_fetch());
    _subscribe();
    _clock = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    _input.dispose();
    _scroll.dispose();
    final RealtimeChannel? ch = _channel;
    _channel = null;
    final dynamic client = SupabaseService.client;
    if (ch != null && client != null) {
      try {
        unawaited(client.removeChannel(ch));
      } catch (_) {}
    }
    super.dispose();
  }

  HangoutDrop get _drop {
    for (final HangoutDrop d in widget.controller.activeHangoutDrops) {
      if (d.id == widget.drop.id) return d;
    }
    return widget.drop;
  }

  Future<void> _fetch() async {
    final dynamic client = SupabaseService.client;
    if (client == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final dynamic res = await client
          .from('hangout_messages')
          .select()
          .eq('hangout_id', widget.drop.id)
          .order('created_at', ascending: true)
          .limit(150);
      if (!mounted) return;
      final List<_HangoutMessage> parsed = <_HangoutMessage>[];
      if (res is List) {
        for (final dynamic row in res) {
          if (row is Map) {
            final _HangoutMessage? m = _HangoutMessage.fromRow(Map<String, dynamic>.from(row));
            if (m != null) parsed.add(m);
          }
        }
      }
      setState(() {
        for (final _HangoutMessage m in parsed) {
          if (!_messages.any((_HangoutMessage x) => x.id == m.id)) _messages.add(m);
        }
        _sortMessages();
        _loading = false;
      });
      _scrollToLatest();
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _subscribe() {
    final dynamic client = SupabaseService.client;
    if (client == null) return;
    try {
      final RealtimeChannel channel =
          client.channel('pimpo-v1-hangout-${widget.drop.id}') as RealtimeChannel;
      _channel = channel;
      channel.onPostgresChanges(
        event: PostgresChangeEvent.insert,
        schema: 'public',
        table: 'hangout_messages',
        callback: (PostgresChangePayload payload) {
          if (!mounted || payload.newRecord.isEmpty) return;
          final Map<String, dynamic> row = Map<String, dynamic>.from(payload.newRecord);
          if (_v1Str(row['hangout_id'] ?? row['drop_id']) != widget.drop.id) return;
          final _HangoutMessage? m = _HangoutMessage.fromRow(row);
          if (m != null) _addMessage(m);
        },
      );
      channel.subscribe();
    } catch (_) {}
  }

  void _addMessage(_HangoutMessage message) {
    if (!mounted) return;
    if (_messages.any((_HangoutMessage m) => m.id == message.id)) return;
    setState(() {
      _messages.add(message);
      _sortMessages();
    });
    _scrollToLatest();
  }

  void _sortMessages() {
    _messages.sort((_HangoutMessage a, _HangoutMessage b) => a.createdAt.compareTo(b.createdAt));
  }

  void _scrollToLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _send() async {
    final String text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    final String id = 'hm-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
    final DateTime now = DateTime.now();
    final _HangoutMessage local = _HangoutMessage(
      id: id,
      senderId: widget.controller.selfId,
      senderName: widget.controller.displayName,
      text: text,
      createdAt: now,
    );
    setState(() {
      _sending = true;
      _input.clear();
      _messages.add(local);
      _sortMessages();
    });
    _scrollToLatest();
    try {
      final dynamic client = SupabaseService.client;
      if (client != null) {
        await client.from('hangout_messages').insert(<String, dynamic>{
          'id': id,
          'hangout_id': _drop.id,
          'sender_id': widget.controller.selfId,
          'sender_name': widget.controller.displayName,
          'content': text,
          'created_at': now.toUtc().toIso8601String(),
        }).timeout(const Duration(seconds: 6));
      }
    } catch (_) {
      // Offline fallback: the message stays in the local room view.
    }
    widget.controller.recordHangoutChat(_drop, text);
    if (mounted) setState(() => _sending = false);
  }

  String _etaLine(UserProfile? profile) {
    if (profile == null) return 'ETA --';
    final V1SafetyService svc = V1SafetyService.instance;
    final bool hiddenChat = svc.hiddenChats.any((String threadId) {
      final CircleThread? t = widget.controller.threadById(threadId);
      return t?.peerId == profile.id;
    });
    if (svc.isGhosted(profile.id) ||
        profile.ghostedIds.contains(widget.controller.selfId) ||
        profile.locationPrecision == 'hidden' ||
        hiddenChat) {
      return 'Location private';
    }
    final double? meters = widget.controller.distanceMetersTo(profile);
    if (meters == null || !meters.isFinite) return 'ETA --';
    if (meters < 120) return 'Here now';
    final int mins = (meters / 1.35 / 60).ceil().clamp(1, 999);
    final String dist = meters >= 1000
        ? '${(meters / 1000).toStringAsFixed(1)} km'
        : '${meters.round()} m';
    return 'ETA ${mins}m · $dist';
  }

  String _endsLabel(HangoutDrop drop) {
    final Duration left = drop.expiresAt.difference(DateTime.now());
    if (left.isNegative) return 'ended';
    if (left.inHours >= 1) return 'ends in ${left.inHours}h ${left.inMinutes % 60}m';
    return 'ends in ${left.inMinutes + 1}m';
  }

  Widget _attendeeStrip(BuildContext context, HangoutDrop drop) {
    final List<HangoutAttendee> attendees = drop.attendees;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 9, 14, 10),
      decoration: BoxDecoration(
        color: context.pCard,
        border: Border(bottom: BorderSide(color: context.pLine)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(Icons.local_fire_department_rounded, size: 15, color: PimpoColors.vermilion),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  '${drop.place.toUpperCase()} · ${_endsLabel(drop)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.pMono(size: 8.5, weight: FontWeight.w900, color: context.pMuted),
                ),
              ),
              if (attendees.isNotEmpty)
                AvatarFanOut(
                  items: <AvatarFanItem>[
                    for (final HangoutAttendee a in attendees)
                      AvatarFanItem(
                        id: a.id,
                        name: a.id == widget.controller.selfId ? 'You' : a.name,
                        imageUrl: a.avatarUrl,
                      ),
                  ],
                  size: 26,
                  maxVisible: 4,
                  label: '${attendees.length} hangout attendees',
                )
              else
                PimpoBadge(label: '0 IN', color: PimpoColors.mint, fontSize: 8),
            ],
          ),
          const SizedBox(height: 8),
          if (attendees.isEmpty)
            Text(
              'No one has joined yet. Be the first to say where you are.',
              style: context.pStyle(size: 10.5, color: context.pMuted),
            )
          else
            SizedBox(
              height: 60,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: attendees.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (BuildContext context, int index) {
                  final HangoutAttendee a = attendees[index];
                  final UserProfile? p = widget.controller.profiles[a.id];
                  final bool self = a.id == widget.controller.selfId;
                  return SizedBox(
                    width: 116,
                    child: Row(
                      children: <Widget>[
                        AvatarCircle(
                          name: a.name,
                          size: 32,
                          imageUrl: a.avatarUrl,
                          cacheKey: a.id,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                self ? 'You' : a.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.pStyle(size: 10.5, weight: FontWeight.w800),
                              ),
                              Text(
                                _etaLine(p),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.pMono(size: 7.8, color: context.pMuted),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final PimpoController c = widget.controller;
    return ListenableBuilder(
      listenable: c,
      builder: (BuildContext context, Widget? _) {
        final HangoutDrop drop = _drop;
        final bool joined = drop.hasAttendee(c.selfId);
        final List<_HangoutMessage> ordered = _messages.reversed.toList(growable: false);
        return Scaffold(
          backgroundColor: context.pBg,
          appBar: AppBar(
            backgroundColor: context.pBg,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            titleSpacing: 0,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  drop.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.pStyle(size: 14, weight: FontWeight.w800),
                ),
                Text(
                  'HAPPENING NOW · GROUP CHAT',
                  style: context.pMono(size: 8, weight: FontWeight.w900, color: PimpoColors.vermilion),
                ),
              ],
            ),
          ),
          body: Column(
            children: <Widget>[
              _attendeeStrip(context, drop),
              if (!joined)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: V8PillButton(
                    label: "I'm In · Join Hangout",
                    icon: Icons.waving_hand_rounded,
                    color: PimpoColors.vermilion,
                    filled: true,
                    height: 34,
                    fontSize: 10.5,
                    expand: true,
                    onTap: () async {
                      final bool ok = await c.toggleHangoutJoin(drop.id);
                      if (!context.mounted) return;
                      if (ok) {
                        await showMotionCheckmark(
                          context,
                          label: "You're in",
                          message: drop.title,
                        );
                      } else {
                        showPimpoToast(context, 'Could not join this hangout.', coral: true);
                      }
                    },
                  ),
                ),
              Expanded(
                child: _loading && _messages.isEmpty
                    ? const Center(
                        child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2.2),
                        ),
                      )
                    : ordered.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(22),
                              child: Text(
                                'Group chat is quiet. Drop a live ETA or say where you are.',
                                textAlign: TextAlign.center,
                                style: context.pStyle(size: 11.5, color: context.pMuted),
                              ),
                            ),
                          )
                        : ListView.builder(
                            controller: _scroll,
                            reverse: true,
                            padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
                            itemCount: ordered.length,
                            itemBuilder: (BuildContext context, int index) {
                              final _HangoutMessage m = ordered[index];
                              final bool mine = m.senderId == c.selfId;
                              return _hangoutBubble(context, m, mine);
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
                            minLines: 1,
                            maxLines: 4,
                            maxLength: 400,
                            textInputAction: TextInputAction.send,
                            onSubmitted: (_) => unawaited(_send()),
                            decoration: const InputDecoration(
                              hintText: 'Message the hangout…',
                              counterText: '',
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            ),
                          ),
                        ),
                        const SizedBox(width: 5),
                        PimpoIconButton(
                          icon: _sending ? Icons.hourglass_top_rounded : Icons.send_rounded,
                          size: 40,
                          color: Colors.white,
                          background: PimpoColors.vermilion,
                          onTap: _sending ? null : () => unawaited(_send()),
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

  Widget _hangoutBubble(BuildContext context, _HangoutMessage m, bool mine) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: <Widget>[
          if (!mine)
            Padding(
              padding: const EdgeInsets.only(left: 5, bottom: 2),
              child: Text(
                m.senderName,
                style: context.pMono(size: 8.5, weight: FontWeight.w700, color: context.pMuted),
              ),
            ),
          Container(
            constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.78),
            padding: const EdgeInsets.fromLTRB(11, 8, 11, 6),
            decoration: BoxDecoration(
              color: mine ? PimpoColors.vermilion : context.pCard,
              borderRadius: BorderRadius.circular(context.pDark ? 16 : 6),
              border: Border.all(
                color: mine ? PimpoColors.vermilion : context.pLine,
                width: context.pBorderWidth,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    m.text,
                    style: context.pStyle(
                      size: 12.5,
                      color: mine ? Colors.white : context.pInk,
                      height: 1.35,
                    ),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  pimpoClock(m.createdAt),
                  style: context.pMono(
                    size: 7.5,
                    color: mine ? Colors.white70 : context.pMuted,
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

Future<void> openHangoutChat(
  BuildContext context,
  PimpoController controller,
  HangoutDrop drop,
) async {
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => HangoutChatScreen(controller: controller, drop: drop),
    ),
  );
}

const List<double> kV1VoiceSpeeds = <double>[1.0, 1.25, 1.5, 2.0];

double nextV1VoiceSpeed(double current) {
  final int index = kV1VoiceSpeeds.indexWhere((double s) => (s - current).abs() < 0.01);
  if (index < 0) return 1.0;
  return kV1VoiceSpeeds[(index + 1) % kV1VoiceSpeeds.length];
}

String v1VoiceSpeedLabel(double speed) {
  if ((speed - speed.roundToDouble()).abs() < 0.001) return '${speed.toStringAsFixed(1)}×';
  return '$speed×';
}

class V1VoiceSpeedPill extends StatelessWidget {
  const V1VoiceSpeedPill({
    super.key,
    required this.speed,
    required this.onChanged,
    this.compact = false,
  });

  final double speed;
  final ValueChanged<double> onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: () => onChanged(nextV1VoiceSpeed(speed)),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: compact ? 7 : 9, vertical: compact ? 4 : 5),
        decoration: BoxDecoration(
          color: speed != 1.0
              ? PimpoColors.cobalt.withValues(alpha: 0.14)
              : context.pField,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: speed != 1.0 ? PimpoColors.cobalt : context.pLine,
            width: context.pBorderWidth,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.speed_rounded, size: compact ? 12 : 14, color: PimpoColors.cobalt),
            const SizedBox(width: 3),
            Text(
              v1VoiceSpeedLabel(speed),
              style: context.pMono(size: compact ? 8 : 9, weight: FontWeight.w900, color: context.pInk),
            ),
          ],
        ),
      ),
    );
  }
}

String v1MessagePreview(CircleMessage message, {int maxLength = 90}) {
  String preview = '';
  if (message.msgType == 'dedication') {
    final Map<String, dynamic>? meta = message.metaJson;
    final String title = _v1Str(meta?['title'], message.text);
    final String artist = _v1Str(meta?['artist']);
    preview = artist.isEmpty ? '🎵 $title' : '🎵 $title · $artist';
  } else {
    final String text = message.text.trim();
    final bool voice = message.voiceSeconds != null ||
        (message.audioUrl ?? '').isNotEmpty ||
        (message.audioBase64 ?? '').isNotEmpty;
    final bool photo = (message.photoBase64 ?? '').isNotEmpty ||
        (message.imageUrl ?? '').isNotEmpty ||
        (message.mediaUrl ?? '').isNotEmpty;
    if (text.isNotEmpty &&
        text != 'Photo' &&
        !(voice && text.startsWith('Voice note'))) {
      preview = text;
    } else if (voice) {
      preview = '🎤 Voice note';
    } else if (photo) {
      preview = '📷 Photo';
    } else {
      preview = text.isEmpty ? 'Message' : text;
    }
  }
  if (preview.length > maxLength) {
    preview = '${preview.substring(0, maxLength)}…';
  }
  return preview;
}

class V1SwipeReply extends StatelessWidget {
  const V1SwipeReply({
    super.key,
    required this.itemKey,
    required this.child,
    required this.onReply,
    this.enabled = true,
  });

  final String itemKey;
  final Widget child;
  final VoidCallback onReply;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    return Dismissible(
      key: ValueKey<String>('v1-swipe-$itemKey'),
      direction: DismissDirection.endToStart,
      dismissThresholds: const <DismissDirection, double>{
        DismissDirection.endToStart: 0.22,
      },
      confirmDismiss: (DismissDirection direction) async {
        unawaited(HapticFeedback.lightImpact());
        onReply();
        return false;
      },
      onDismissed: (_) {},
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 16),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.reply_rounded, size: 18, color: PimpoColors.cobalt),
            const SizedBox(width: 4),
            Text(
              'Reply',
              style: context.pMono(size: 9, weight: FontWeight.w900, color: PimpoColors.cobalt),
            ),
          ],
        ),
      ),
      child: child,
    );
  }
}

class V1QuotedStrip extends StatelessWidget {
  const V1QuotedStrip({
    super.key,
    required this.preview,
    this.mine = false,
    this.onTap,
  });

  final String preview;
  final bool mine;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final String text = preview.trim().isEmpty ? 'Replied message' : preview.trim();
    final Widget content = Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(7, 5, 7, 5),
      decoration: BoxDecoration(
        color: mine ? Colors.white.withValues(alpha: 0.14) : context.pField,
        borderRadius: BorderRadius.circular(7),
        border: Border(
          left: BorderSide(
            color: mine ? Colors.white : PimpoColors.cobalt,
            width: 3,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                Icons.reply_rounded,
                size: 10,
                color: mine ? Colors.white70 : PimpoColors.cobalt,
              ),
              const SizedBox(width: 3),
              Text(
                'REPLY',
                style: context.pMono(
                  size: 7.5,
                  weight: FontWeight.w900,
                  color: mine ? Colors.white70 : PimpoColors.cobalt,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: context.pStyle(
              size: 10.5,
              color: mine ? Colors.white : context.pInk,
              height: 1.25,
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return content;
    return InkWell(borderRadius: BorderRadius.circular(7), onTap: onTap, child: content);
  }
}

class V1ReplyComposerStrip extends StatelessWidget {
  const V1ReplyComposerStrip({
    super.key,
    required this.preview,
    required this.onCancel,
  });

  final String preview;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(9, 5, 4, 5),
      decoration: BoxDecoration(
        color: context.pField,
        borderRadius: BorderRadius.circular(10),
        border: Border(
          left: BorderSide(color: PimpoColors.cobalt, width: 3),
        ),
      ),
      child: Row(
        children: <Widget>[
          const Icon(Icons.reply_rounded, size: 15, color: PimpoColors.cobalt),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  'REPLYING TO',
                  style: context.pMono(size: 7.5, weight: FontWeight.w900, color: PimpoColors.cobalt),
                ),
                Text(
                  preview,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.pStyle(size: 10.5, color: context.pInk),
                ),
              ],
            ),
          ),
          InkWell(
            borderRadius: BorderRadius.circular(99),
            onTap: onCancel,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Icon(Icons.close_rounded, size: 16, color: context.pMuted),
            ),
          ),
        ],
      ),
    );
  }
}

class V1DedicationCard extends StatelessWidget {
  const V1DedicationCard({
    super.key,
    required this.message,
    this.onPlay,
  });

  final CircleMessage message;
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context) {
    final Map<String, dynamic> meta = message.metaJson ?? const <String, dynamic>{};
    final String title = _v1Str(meta['title'], 'Dedicated track');
    final String artist = _v1Str(meta['artist'], 'Pimpo');
    final String url = _v1Str(meta['url']);
    final String cover = _v1Str(meta['cover'] ?? meta['artwork_url']);
    final bool mine = message.mine;
    final Color ink = mine ? Colors.white : context.pInk;
    final Color muted = mine ? Colors.white70 : context.pMuted;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onPlay ??
            () {
              if (url.isEmpty) {
                showPimpoToast(context, 'Dedication is not playable here.');
                return;
              }
              final MusicTrack track = MusicTrack(
                id: _v1Str(meta['id'], 'dedication-${message.id}'),
                title: title,
                artist: artist,
                audioUrl: url,
                artworkUrl: cover,
              );
              unawaited(MusicPlayerService.instance.playTrack(track));
              showPimpoToast(context, 'Playing $title');
            },
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 7, 9, 7),
          decoration: BoxDecoration(
            color: mine ? Colors.white.withValues(alpha: 0.14) : context.pField,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: mine ? Colors.white30 : PimpoColors.marigold.withValues(alpha: 0.7),
              width: context.pBorderWidth,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              TrackCoverArt(url: cover, title: title, size: 38, radius: 7),
              const SizedBox(width: 8),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      mine ? 'DEDICATION SENT' : 'DEDICATED TO YOU',
                      style: context.pMono(size: 7.5, weight: FontWeight.w900, color: PimpoColors.marigold),
                    ),
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.pStyle(size: 12, weight: FontWeight.w800, color: ink),
                    ),
                    Text(
                      artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.pMono(size: 8.5, color: muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.play_circle_fill_rounded, size: 28, color: PimpoColors.marigold),
            ],
          ),
        ),
      ),
    );
  }
}

/// Generates tiny mono 16-bit PCM WAV clips for the in-call soundboard.
class V1CallSfx {
  V1CallSfx._();

  static const int _rate = 22050;

  static Uint8List _encodeWav(List<double> samples) {
    final int count = samples.length;
    final ByteData data = ByteData(44 + count * 2);
    void ascii(int offset, String s) {
      for (int i = 0; i < s.length; i++) {
        data.setUint8(offset + i, s.codeUnitAt(i));
      }
    }

    ascii(0, 'RIFF');
    data.setUint32(4, 36 + count * 2, Endian.little);
    ascii(8, 'WAVE');
    ascii(12, 'fmt ');
    data.setUint32(16, 16, Endian.little);
    data.setUint16(20, 1, Endian.little);
    data.setUint16(22, 1, Endian.little);
    data.setUint32(24, _rate, Endian.little);
    data.setUint32(28, _rate * 2, Endian.little);
    data.setUint16(32, 2, Endian.little);
    data.setUint16(34, 16, Endian.little);
    ascii(36, 'data');
    data.setUint32(40, count * 2, Endian.little);
    for (int i = 0; i < count; i++) {
      final double clamped = samples[i].clamp(-1.0, 1.0);
      data.setInt16(44 + i * 2, (clamped * 32767).round(), Endian.little);
    }
    return data.buffer.asUint8List();
  }

  static double _noise(int i) {
    final double x = math.sin((i + 1) * 12.9898) * 43758.5453;
    return (x - x.floorToDouble()) * 2.0 - 1.0;
  }

  static Uint8List airhorn() {
    const double seconds = 0.62;
    final int total = (_rate * seconds).round();
    final List<double> out = List<double>.filled(total, 0);
    for (int i = 0; i < total; i++) {
      final double t = i / _rate;
      final double env = t < 0.02
          ? t / 0.02
          : (t > seconds - 0.09 ? (seconds - t) / 0.09 : 1.0);
      final double vib = 1.0 + 0.008 * math.sin(2 * math.pi * 6.5 * t);
      double v = 0;
      for (final double f in const <double>[392.0, 494.0, 587.3]) {
        final double phase = (f * vib * t) % 1.0;
        final double saw = 2.0 * phase - 1.0;
        final double sq = phase < 0.5 ? 1.0 : -1.0;
        v += saw * 0.55 + sq * 0.18;
      }
      out[i] = (v / 3.2) * env.clamp(0.0, 1.0) * 0.8;
    }
    return _encodeWav(out);
  }

  static Uint8List rimshot() {
    const double seconds = 0.32;
    final int total = (_rate * seconds).round();
    final List<double> out = List<double>.filled(total, 0);
    for (int i = 0; i < total; i++) {
      final double t = i / _rate;
      final double noise = _noise(i) * math.exp(-t * 26.0) * 0.55;
      final double body = math.sin(2 * math.pi * (190.0 - t * 110.0) * t) *
          math.exp(-t * 12.0) *
          0.65;
      final double snap = math.sin(2 * math.pi * 1450.0 * t) * math.exp(-t * 80.0) * 0.3;
      out[i] = (noise + body + snap) * 0.85;
    }
    return _encodeWav(out);
  }

  static Uint8List clap() {
    const double seconds = 0.28;
    final int total = (_rate * seconds).round();
    final List<double> out = List<double>.filled(total, 0);
    for (int i = 0; i < total; i++) {
      final double t = i / _rate;
      double env = 0;
      for (final double offset in const <double>[0.0, 0.045, 0.09]) {
        final double d = t - offset;
        if (d >= 0) {
          env += math.exp(-d * 55.0);
        }
      }
      if (t > 0.12) env += math.exp(-(t - 0.12) * 22.0) * 0.5;
      final double tone = math.sin(2 * math.pi * 1100.0 * t) * 0.25;
      out[i] = (_noise(i) * 0.7 + tone) * env.clamp(0.0, 1.0) * 0.5;
    }
    return _encodeWav(out);
  }

  static Uint8List pop() {
    const double seconds = 0.14;
    final int total = (_rate * seconds).round();
    final List<double> out = List<double>.filled(total, 0);
    double phase = 0;
    for (int i = 0; i < total; i++) {
      final double t = i / _rate;
      final double freq = 180.0 + 820.0 * math.exp(-t * 34.0);
      phase += freq / _rate;
      final double env = math.exp(-t * 24.0);
      out[i] = math.sin(2 * math.pi * phase) * env * 0.9;
    }
    return _encodeWav(out);
  }
}

class V1CallPackControls extends StatefulWidget {
  const V1CallPackControls({super.key, this.service});

  final CallService? service;

  @override
  State<V1CallPackControls> createState() => _V1CallPackControlsState();
}

class _V1CallPackControlsState extends State<V1CallPackControls> {
  static const List<String> _emojis = <String>['🔥', '😂', '❤️', '👏', '⚡', '💀'];
  static const List<(String, IconData)> _sounds = <(String, IconData)>[
    ('Airhorn', Icons.campaign_rounded),
    ('Rimshot', Icons.sports_score_rounded),
    ('Clap', Icons.sign_language_rounded),
    ('Pop', Icons.bubble_chart_rounded),
  ];
  bool _soundboardOpen = false;

  CallService get _service => widget.service ?? CallService.instance;

  void _sendEmoji(String emoji) {
    unawaited(_service.sendCallFx(CallFx.reaction(emoji)));
  }

  void _sendSound(String name) {
    Uint8List wav;
    switch (name) {
      case 'Airhorn':
        wav = V1CallSfx.airhorn();
      case 'Rimshot':
        wav = V1CallSfx.rimshot();
      case 'Clap':
        wav = V1CallSfx.clap();
      default:
        wav = V1CallSfx.pop();
    }
    unawaited(_service.sendCallFx(CallFx.sound(label: name, wav: wav)));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _service,
      builder: (BuildContext context, Widget? _) {
        final bool sharing = _service.screenSharing;
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (_soundboardOpen)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 7),
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
                  decoration: BoxDecoration(
                    color: PimpoColors.cardDark.withValues(alpha: 0.88),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: PimpoColors.borderDark),
                  ),
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 6,
                    runSpacing: 6,
                    children: <Widget>[
                      for (final (String name, IconData icon) in _sounds)
                        InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () => _sendSound(name),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: Colors.white24),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Icon(icon, size: 14, color: Colors.white),
                                const SizedBox(width: 4),
                                Text(
                                  name,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
                decoration: BoxDecoration(
                  color: PimpoColors.cardDark.withValues(alpha: 0.88),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: PimpoColors.borderDark),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: () async {
                              final bool ok = await _service.toggleScreenShare();
                              if (!ok && context.mounted) {
                                final String err = _service.lastError ?? 'Could not share screen.';
                                showPimpoToast(context, err, coral: true);
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 7),
                              decoration: BoxDecoration(
                                color: sharing
                                    ? PimpoColors.vermilion.withValues(alpha: 0.24)
                                    : Colors.white.withValues(alpha: 0.07),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: sharing ? PimpoColors.vermilion : Colors.white24,
                                ),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: <Widget>[
                                  Icon(
                                    sharing ? Icons.stop_screen_share_rounded : Icons.screen_share_rounded,
                                    size: 15,
                                    color: sharing ? PimpoColors.vermilion : Colors.white,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    sharing ? 'Stop Share' : 'Share Screen',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () => setState(() => _soundboardOpen = !_soundboardOpen),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                            decoration: BoxDecoration(
                              color: _soundboardOpen
                                  ? PimpoColors.cobalt.withValues(alpha: 0.28)
                                  : Colors.white.withValues(alpha: 0.07),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: _soundboardOpen ? PimpoColors.cobalt : Colors.white24,
                              ),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Icon(Icons.music_note_rounded, size: 15, color: Colors.white),
                                SizedBox(width: 4),
                                Text(
                                  'Soundboard',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 7),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          for (final String emoji in _emojis)
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 3),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(99),
                                onTap: () => _sendEmoji(emoji),
                                child: Container(
                                  width: 38,
                                  height: 34,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.07),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(color: Colors.white24),
                                  ),
                                  child: Text(emoji, style: const TextStyle(fontSize: 18)),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _V1FxBurst {
  const _V1FxBurst({required this.id, required this.fx});
  final int id;
  final CallFx fx;
}

class V1CallFxOverlay extends StatefulWidget {
  const V1CallFxOverlay({super.key, this.service});

  final CallService? service;

  @override
  State<V1CallFxOverlay> createState() => _V1CallFxOverlayState();
}

class _V1CallFxOverlayState extends State<V1CallFxOverlay> {
  late final CallService _service = widget.service ?? CallService.instance;
  StreamSubscription<CallFx>? _sub;
  final List<_V1FxBurst> _bursts = <_V1FxBurst>[];
  final List<Timer> _timers = <Timer>[];
  AudioPlayer? _player;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _sub = _service.fxStream.listen(_onFx);
  }

  @override
  void dispose() {
    _sub?.cancel();
    for (final Timer timer in _timers) {
      timer.cancel();
    }
    _timers.clear();
    final AudioPlayer? p = _player;
    _player = null;
    if (p != null) unawaited(p.dispose());
    super.dispose();
  }

  void _onFx(CallFx fx) {
    if (!mounted) return;
    final int id = ++_seq;
    setState(() => _bursts.add(_V1FxBurst(id: id, fx: fx)));
    final Uint8List? wav = fx.wav;
    if (wav != null && wav.isNotEmpty) {
      unawaited(_playWav(wav));
    }
    late final Timer timer;
    timer = Timer(const Duration(milliseconds: 1900), () {
      _timers.remove(timer);
      if (!mounted) return;
      setState(() => _bursts.removeWhere((_V1FxBurst b) => b.id == id));
    });
    _timers.add(timer);
  }

  Future<void> _playWav(Uint8List wav) async {
    try {
      final AudioPlayer player = _player ??= AudioPlayer();
      await player.stop();
      await player.play(BytesSource(wav, mimeType: 'audio/wav'));
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (_bursts.isEmpty) return const SizedBox.shrink();
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final double w = constraints.maxWidth;
          final double h = constraints.maxHeight;
          return Stack(
            children: <Widget>[
              for (final _V1FxBurst burst in _bursts)
                Positioned(
                  left: w * (0.16 + ((burst.id * 37) % 62) / 100.0) - 44,
                  top: h * 0.44,
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey<int>(burst.id),
                    tween: Tween<double>(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 1850),
                    curve: Curves.easeOut,
                    builder: (BuildContext context, double t, Widget? _) {
                      final double opacity = t < 0.72 ? 1.0 : ((1.0 - t) / 0.28).clamp(0.0, 1.0);
                      final double rise = -h * 0.20 * t;
                      final double scale = 1.0 + 0.22 * t;
                      final String? from = burst.fx.from.trim().isEmpty ? null : burst.fx.from.trim();
                      return Opacity(
                        opacity: opacity,
                        child: Transform.translate(
                          offset: Offset(0, rise),
                          child: Transform.scale(
                            scale: scale,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                if (burst.fx.isReaction)
                                  Text(
                                    burst.fx.emoji,
                                    style: const TextStyle(
                                      fontSize: 58,
                                      shadows: <Shadow>[
                                        Shadow(color: Colors.black54, blurRadius: 12),
                                      ],
                                    ),
                                  )
                                else
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(alpha: 0.72),
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(color: Colors.white38),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: <Widget>[
                                        const Icon(Icons.graphic_eq_rounded, size: 16, color: Colors.white),
                                        const SizedBox(width: 5),
                                        Text(
                                          burst.fx.label.isEmpty ? 'Sound' : burst.fx.label,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                if (from != null && from.toLowerCase() != 'you') ...<Widget>[
                                  const SizedBox(height: 3),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(alpha: 0.55),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      from,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
