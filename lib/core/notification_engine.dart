import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'keep_alive_service.dart';
import 'notification_service.dart';
import 'supabase_service.dart';

/// Data shown in the in-app top banner while the app is open.
class NotificationBannerData {
  const NotificationBannerData({
    required this.title,
    required this.body,
    required this.payload,
    required this.kind,
    required this.at,
    this.broadcast = false,
  });

  final String title;
  final String body;
  final String payload;
  final String kind; // message | wave | call | admin
  final DateTime at;
  final bool broadcast;
}

/// Dual-engine notification listener for Pimpo (v0.9.11).
///
/// 1) Realtime INSERT subscriptions on `circle_messages`, `waves`,
///    `call_signals` and `admin_notifications` WITHOUT server-side `eq`
///    filters. Every row is filtered client-side using normalized
///    `.trim().toLowerCase()` IDs.
/// 2) A lightweight delta poller every 5s in foreground / 15s in background
///    querying rows where `created_at > watermark` across all 4 tables.
///
/// Both engines share a `_notifiedIds` dedupe set so every incoming DM, Admin
/// direct/broadcast, Wave and Incoming Call fires exactly one loud heads-up
/// notification (plus an in-app top banner while foregrounded).
class NotificationEngine {
  NotificationEngine._();

  static final NotificationEngine instance = NotificationEngine._();

  static final ValueNotifier<NotificationBannerData?> banner =
      ValueNotifier<NotificationBannerData?>(null);

  static void dismissBanner() {
    banner.value = null;
  }

  /// Optional profile lookups wired by PimpoController.
  String Function(String userId)? resolveHandle;
  String Function(String userId)? resolveName;
  bool Function(String userId)? isBlockedUser;
  bool Function(String peerId, String roomId)? isHiddenThread;
  bool Function()? isBroadcastsUnsubscribed;
  bool Function(String hangoutId)? isHangoutMember;

  String _userId = '';
  String _me = '';
  bool _started = false;
  bool _foreground = true;
  bool _polling = false;
  Timer? _pollTimer;
  final Set<String> _notifiedIds = <String>{};
  final List<RealtimeChannel> _channels = <RealtimeChannel>[];
  DateTime _sessionStartUtc = DateTime.now().toUtc();
  DateTime _lastMsgUtc = DateTime.now().toUtc();
  DateTime _lastWaveUtc = DateTime.now().toUtc();
  DateTime _lastCallUtc = DateTime.now().toUtc();
  DateTime _lastAdminUtc = DateTime.now().toUtc();
  DateTime _lastStoryUtc = DateTime.now().toUtc();
  DateTime _lastChillUtc = DateTime.now().toUtc();
  DateTime _lastHangoutUtc = DateTime.now().toUtc();
  DateTime _lastHangoutMsgUtc = DateTime.now().toUtc();
  DateTime _lastWalkUtc = DateTime.now().toUtc();
  final Map<String, Set<String>> _seenStoryViewers = <String, Set<String>>{};
  final Map<String, Map<String, int>> _seenStoryReactions = <String, Map<String, int>>{};
  final Set<String> _knownHangoutIds = <String>{};
  final Map<String, Set<String>> _seenHangoutAttendees = <String, Set<String>>{};
  final Map<String, String> _seenWalkStatus = <String, String>{};

  SupabaseClient? get _client => SupabaseService.client;

  String _norm(Object? value) => (value ?? '').toString().trim().toLowerCase();

  bool _bool(Object? value) {
    if (value is bool) return value;
    final String text = (value ?? '').toString().trim().toLowerCase();
    return text == 'true' || text == '1' || text == 'yes';
  }

  String _firstNonEmpty(List<Object?> values) {
    for (final Object? value in values) {
      final String text = (value ?? '').toString().trim();
      if (text.isNotEmpty) return text;
    }
    return '';
  }

  Map<String, dynamic> _decodePayload(Object? raw) {
    if (raw is Map) return Map<String, dynamic>.from(raw);
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(raw);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    return <String, dynamic>{};
  }

  String _cleanHandle(String raw) {
    String value = raw.trim();
    while (value.startsWith('@')) {
      value = value.substring(1).trim();
    }
    if (value.isEmpty) return 'neighbour';
    return value.replaceAll(RegExp(r'\s+'), '');
  }

  String _handleFor(String userId, String fallbackName) {
    try {
      final String resolved = (resolveHandle?.call(userId) ?? '').trim();
      if (resolved.isNotEmpty) return _cleanHandle(resolved);
    } catch (_) {}
    final String fallback = fallbackName.trim();
    if (fallback.isNotEmpty) return _cleanHandle(fallback);
    return 'neighbour';
  }

  bool _isBlocked(String userId) {
    try {
      return isBlockedUser?.call(userId) ?? false;
    } catch (_) {
      return false;
    }
  }

  bool _isHidden(String peerId, String roomId) {
    try {
      return isHiddenThread?.call(peerId, roomId) ?? false;
    } catch (_) {
      return false;
    }
  }

  bool _broadcastsOff() {
    try {
      return isBroadcastsUnsubscribed?.call() ?? false;
    } catch (_) {
      return false;
    }
  }

  bool _isHangoutMember(String hangoutId) {
    if (hangoutId.trim().isEmpty) return false;
    try {
      return isHangoutMember?.call(hangoutId) ?? true;
    } catch (_) {
      return true;
    }
  }

  DateTime? _parseDate(Object? value) {
    if (value == null) return null;
    if (value is num) return DateTime.fromMillisecondsSinceEpoch(value.toInt()).toUtc();
    return DateTime.tryParse(value.toString())?.toUtc();
  }

  List<String> _stringList(Object? raw) {
    final List<String> out = <String>[];
    void addList(List<dynamic> list) {
      for (final dynamic item in list) {
        final String clean = (item ?? '').toString().trim();
        if (clean.isNotEmpty) out.add(clean);
      }
    }
    if (raw is List) {
      addList(raw);
    } else if (raw is String && raw.trim().startsWith('[')) {
      try {
        final Object? decoded = jsonDecode(raw);
        if (decoded is List) addList(decoded);
      } catch (_) {}
    } else if (raw != null) {
      for (final String part in raw.toString().split(RegExp(r'[,\n;]'))) {
        final String clean = part.trim();
        if (clean.isNotEmpty) out.add(clean);
      }
    }
    return out;
  }

  List<Map<String, dynamic>> _attendeeRows(Object? raw) {
    final List<Map<String, dynamic>> out = <Map<String, dynamic>>[];
    void addList(List<dynamic> list) {
      for (final dynamic item in list) {
        if (item is Map) {
          out.add(Map<String, dynamic>.from(item));
        } else if (item != null) {
          out.add(<String, dynamic>{'id': item.toString()});
        }
      }
    }
    if (raw is List) {
      addList(raw);
    } else if (raw is String && raw.trim().startsWith('[')) {
      try {
        final Object? decoded = jsonDecode(raw);
        if (decoded is List) addList(decoded);
      } catch (_) {}
    }
    return out;
  }

  bool _claim(String key) {
    if (!_notifiedIds.add(key)) return false;
    if (_notifiedIds.length > 1200) {
      final List<String> oldest = _notifiedIds.take(600).toList();
      _notifiedIds.removeAll(oldest);
    }
    return true;
  }

  void _emit({
    required String key,
    required String kind,
    required String title,
    required String body,
    required String payload,
    bool broadcast = false,
  }) {
    if (!_claim(key)) return;
    switch (kind) {
      case 'call':
        unawaited(NotificationService.showCall(title: title, body: body, payload: payload));
      case 'admin':
        unawaited(NotificationService.showAdmin(title: title, body: body, payload: payload));
      default:
        unawaited(NotificationService.showAlert(title: title, body: body, payload: payload));
    }
    if (_foreground) {
      banner.value = NotificationBannerData(
        title: title,
        body: body,
        payload: payload,
        kind: kind,
        at: DateTime.now(),
        broadcast: broadcast,
      );
    }
  }

  void _onMessageRow(Map<String, dynamic> row) {
    final String me = _me;
    if (me.isEmpty) return;
    final String id = (row['id'] ?? '').toString().trim();
    if (id.isEmpty) return;
    final String senderId = _norm(row['sender_id']);
    final String recipientId = _norm(row['recipient_id']);
    if (recipientId.isEmpty || recipientId != me) return;
    if (senderId.isEmpty || senderId == me) return;
    if (_isBlocked(senderId)) return;
    final String roomId = _firstNonEmpty(<Object?>[
      row['room_id'],
      row['roomId'],
      row['thread_id'],
      row['threadId'],
    ]);
    final bool hidden = _isHidden(senderId, roomId);
    final String senderName = (row['sender_name'] ?? '').toString().trim();
    final String senderHandle = _handleFor(senderId, senderName);
    final String rawText = (row['content'] ?? '').toString().trim();
    final String media = (row['media_url'] ?? '').toString().trim();
    final String audio = (row['audio_url'] ?? '').toString().trim();
    final String text = rawText.isNotEmpty
        ? rawText
        : (audio.isNotEmpty ? 'Voice note' : (media.isNotEmpty ? 'Photo' : 'New message'));
    final String preview = text.length > 140 ? '${text.substring(0, 140)}…' : text;
    final String title = hidden
        ? 'Pimpo'
        : (senderName.isNotEmpty ? senderName : '@$senderHandle');
    final String body = hidden ? 'New private message' : '@$senderHandle: $preview';
    final String msgType = _norm(row['msg_type'] ?? row['msgType']);
    if (msgType == 'dedication') {
      final Map<String, dynamic> meta =
          _decodePayload(row['meta_json'] ?? row['metaJson']);
      final String track = _firstNonEmpty(<Object?>[
        meta['title'],
        meta['track_title'],
        meta['trackTitle'],
        rawText,
        'a song',
      ]);
      final String artist = _firstNonEmpty(<Object?>[
        meta['artist'],
        meta['track_artist'],
        meta['trackArtist'],
      ]);
      _emit(
        key: 'msg:$id',
        kind: 'music',
        title: '🎵 Song dedicated to you',
        body: hidden
            ? 'A song was dedicated to you'
            : '@$senderHandle dedicated "$track"${artist.isEmpty ? '' : ' · $artist'}',
        payload: 'activity:dedication_$id',
      );
      return;
    }
    _emit(
      key: 'msg:$id',
      kind: 'message',
      title: title,
      body: body,
      payload: 'messages',
    );
  }

  void _onWaveRow(Map<String, dynamic> row) {
    final String me = _me;
    if (me.isEmpty) return;
    final String id = (row['id'] ?? '').toString().trim();
    if (id.isEmpty) return;
    final String from = _norm(row['from_user_id']);
    final String to = _norm(row['to_user_id']);
    if (to != me || from.isEmpty || from == me) return;
    if (_isBlocked(from)) return;
    final String rawHandle = (row['from_handle'] ?? '').toString().trim();
    final String rawName = (row['from_name'] ?? '').toString().trim();
    final String handle = _cleanHandle(rawHandle.isNotEmpty ? rawHandle : _handleFor(from, rawName));
    _emit(
      key: 'wave:$id',
      kind: 'wave',
      title: 'New wave',
      body: '👋 @$handle waved at you',
      payload: 'activity:wave_$id',
    );
  }

  void _onCallRow(Map<String, dynamic> row) {
    final String me = _me;
    if (me.isEmpty) return;
    final String id = (row['id'] ?? '').toString().trim();
    if (id.isEmpty) return;
    final String type = _norm(row['type'] ?? row['signal_type'] ?? row['kind']);
    if (type != 'offer') return;
    final String caller = _norm(row['caller_id']);
    final String callee = _norm(row['callee_id']);
    if (callee != me || caller.isEmpty || caller == me) return;
    if (_isBlocked(caller)) return;
    final Map<String, dynamic> payload = _decodePayload(row['payload'] ?? row['data']);
    final bool video = _bool(payload['video']) ||
        _norm(payload['media']) == 'video' ||
        _norm(payload['kind']) == 'video';
    final String rawName =
        _firstNonEmpty(<Object?>[payload['caller_name'], payload['callerName'], payload['name']]);
    final String rawHandle =
        _firstNonEmpty(<Object?>[payload['caller_handle'], payload['callerHandle'], payload['handle']]);
    final String handle = _cleanHandle(rawHandle.isNotEmpty ? rawHandle : _handleFor(caller, rawName));
    final String callId = (row['call_id'] ?? row['callId'] ?? '').toString().trim();
    final String media = video ? 'Video' : 'Audio';
    _emit(
      key: 'call:$id',
      kind: 'call',
      title: 'Incoming $media Call',
      body: '📞 Incoming $media Call from @$handle',
      payload: 'call:$callId',
    );
  }

  void _onAdminRow(Map<String, dynamic> row) {
    final String me = _me;
    if (me.isEmpty) return;
    final String id = (row['id'] ?? '').toString().trim();
    if (id.isEmpty) return;
    final String sender = _norm(row['sender_id']);
    if (sender.isNotEmpty && sender == me) return;
    final String target = _norm(
      row['target_user_id'] ?? row['user_id'] ?? row['recipient_id'] ?? row['target_id'],
    );
    if (target.isNotEmpty && target != me) return;
    final String targetType = _norm(row['target_type'] ?? row['targetType']);
    final bool broadcast = target.isEmpty && targetType != 'radar_request';
    if (broadcast && _broadcastsOff()) {
      _claim('admin:$id');
      return;
    }
    final String titleRaw = (row['title'] ?? '').toString().trim();
    final String title = titleRaw.isEmpty ? 'Admin notice' : titleRaw;
    final String body = _firstNonEmpty(<Object?>[
      row['body'],
      row['message'],
      row['content'],
      row['text'],
    ]);
    _emit(
      key: 'admin:$id',
      kind: 'admin',
      title: '📢 $title',
      body: body.isEmpty ? 'Tap to open Pimpo.' : body,
      payload: 'admin:$id',
      broadcast: broadcast,
    );
  }

  /// v1.1: Stories — new posts from friends, plus viewer/reaction changes on
  /// your own stories. Works from both Realtime INSERT/UPDATE and the poller.
  void _onStoryRow(Map<String, dynamic> row) {
    final String me = _me;
    if (me.isEmpty) return;
    final String id = (row['id'] ?? '').toString().trim();
    if (id.isEmpty) return;
    final String authorId = _norm(row['author_id'] ?? row['authorId']);
    final String authorName = _firstNonEmpty(<Object?>[
      row['author_name'],
      row['authorName'],
      row['name'],
    ]);
    final String handle = _handleFor(authorId, authorName);
    if (authorId.isNotEmpty && authorId != me && !_isBlocked(authorId)) {
      final String caption = _firstNonEmpty(<Object?>[
        row['caption'],
        row['text'],
        'Photo story',
      ]);
      final String preview =
          caption.length > 100 ? '${caption.substring(0, 100)}…' : caption;
      _emit(
        key: 'story:$id',
        kind: 'story',
        title: '✨ New story from @$handle',
        body: preview,
        payload: 'story:$id',
      );
    }
    if (authorId != me) return;
    final Set<String> seen = _seenStoryViewers.putIfAbsent(id, () => <String>{});
    final List<Object?> viewers = <Object?>[];
    final Object? rawViewers = row['viewers'];
    if (rawViewers is List) {
      viewers.addAll(rawViewers);
    } else if (rawViewers is String && rawViewers.trim().startsWith('[')) {
      try {
        final Object? decoded = jsonDecode(rawViewers);
        if (decoded is List) viewers.addAll(decoded);
      } catch (_) {}
    }
    for (final Object? item in viewers) {
      String vid = '';
      String vName = '';
      String vHandle = '';
      DateTime? viewedAt;
      if (item is Map) {
        vid = _norm(item['id'] ?? item['user_id']);
        vName = _firstNonEmpty(<Object?>[item['name'], item['display_name']]);
        vHandle = _firstNonEmpty(<Object?>[item['handle']]);
        viewedAt = _parseDate(item['viewed_at'] ?? item['viewedAt']);
      } else if (item != null) {
        vid = _norm(item);
      }
      if (vid.isEmpty || vid == me) continue;
      final bool isNew = seen.add(vid);
      if (!isNew) continue;
      if (viewedAt != null &&
          viewedAt.isBefore(_sessionStartUtc.subtract(const Duration(seconds: 3)))) {
        continue;
      }
      final String who = vName.isNotEmpty
          ? vName
          : (vHandle.isNotEmpty ? '@${_cleanHandle(vHandle)}' : '@${_handleFor(vid, '')}');
      _emit(
        key: 'story_view:${id}:$vid',
        kind: 'story',
        title: '👀 Story viewed',
        body: '$who viewed your story',
        payload: 'story:$id',
      );
    }
    final Map<String, dynamic> reactions =
        _decodePayload(row['reactions'] ?? row['story_reactions']);
    if (reactions.isNotEmpty) {
      final Map<String, int> counts = <String, int>{};
      reactions.forEach((String key, dynamic value) {
        if (key.trim().isEmpty) return;
        int count = 0;
        if (value is num) {
          count = value.toInt();
        } else if (value is List) {
          count = value.length;
        } else if (value is Map) {
          count = value.length;
        } else if (value == true) {
          count = 1;
        } else {
          count = int.tryParse(value?.toString() ?? '') ?? 0;
        }
        counts[key.trim()] = count;
      });
      final Map<String, int> prev =
          _seenStoryReactions.putIfAbsent(id, () => <String, int>{});
      final bool firstObservation = prev.isEmpty && counts.isNotEmpty;
      counts.forEach((String reaction, int count) {
        final int before = prev[reaction] ?? 0;
        if (count > before) {
          prev[reaction] = count;
          if (!firstObservation) {
            _emit(
              key: 'story_react:$id:$reaction:$count',
              kind: 'story',
              title: '💬 Story reaction',
              body: '$reaction on your story',
              payload: 'story:$id',
            );
          }
        }
      });
    }
  }

  /// v1.1: Live Chill Room started notifications.
  void _onChillRoomRow(Map<String, dynamic> row) {
    final String me = _me;
    if (me.isEmpty) return;
    final String id = _firstNonEmpty(<Object?>[row['id']]);
    if (id.isEmpty) return;
    final String hostId = _norm(row['host_id'] ?? row['hostId']);
    if (hostId.isEmpty || hostId == me || _isBlocked(hostId)) return;
    final DateTime? updated =
        _parseDate(row['updated_at'] ?? row['updatedAt'] ?? row['created_at']);
    if (updated != null &&
        updated.isBefore(_sessionStartUtc.subtract(const Duration(seconds: 5)))) {
      return;
    }
    final String hostName = _firstNonEmpty(<Object?>[row['host_name'], row['hostName']]);
    final String handle = _handleFor(hostId, hostName);
    final String trackTitle = _firstNonEmpty(<Object?>[
      row['track_title'],
      row['trackTitle'],
    ]);
    final String trackArtist = _firstNonEmpty(<Object?>[
      row['track_artist'],
      row['trackArtist'],
    ]);
    final String extra = trackTitle.isEmpty
        ? ''
        : ' · $trackTitle${trackArtist.isEmpty ? '' : ' by $trackArtist'}';
    _emit(
      key: 'chill:$id',
      kind: 'chill',
      title: '🎧 Live Chill Room started',
      body: '@$handle is hosting$extra',
      payload: 'chill:$id',
    );
  }

  /// v1.1: Hangout Drop created + "I'm In" attendee changes.
  void _onHangoutRow(
    Map<String, dynamic> row, {
    bool created = false,
    bool seedOnly = false,
  }) {
    final String me = _me;
    if (me.isEmpty) return;
    final String id = (row['id'] ?? '').toString().trim();
    if (id.isEmpty) return;
    final String authorId = _norm(row['author_id'] ?? row['authorId']);
    final String authorName = _firstNonEmpty(<Object?>[
      row['author_name'],
      row['authorName'],
    ]);
    final String authorHandle = _firstNonEmpty(<Object?>[
      row['author_handle'],
      row['authorHandle'],
    ]);
    final String handle =
        _handleFor(authorId, authorHandle.isNotEmpty ? authorHandle : authorName);
    final String title = _firstNonEmpty(<Object?>[row['title'], 'Hangout']);
    final String place = _firstNonEmpty(<Object?>[row['place'], 'Nearby']);
    final String note = _firstNonEmpty(<Object?>[row['note']]);
    final List<Map<String, dynamic>> attendees = _attendeeRows(row['attendees']);
    final Set<String> ids = <String>{};
    for (final Map<String, dynamic> a in attendees) {
      final String aid = _norm(a['id'] ?? a['user_id'] ?? a['handle'] ?? a['name']);
      if (aid.isNotEmpty) ids.add(aid);
    }
    final bool isNew = !_knownHangoutIds.contains(id);
    _knownHangoutIds.add(id);
    if (isNew) {
      _seenHangoutAttendees[id] = Set<String>.from(ids);
      if (!seedOnly && created && authorId.isNotEmpty && authorId != me && !_isBlocked(authorId)) {
        _emit(
          key: 'hangout:create:$id',
          kind: 'hangout',
          title: '📍 New Hangout Drop',
          body: '$title · $place${note.isEmpty ? '' : ' · $note'}',
          payload: 'hangout:$id',
        );
      }
      return;
    }
    final Set<String> seen =
        _seenHangoutAttendees.putIfAbsent(id, () => <String>{});
    if (seedOnly) {
      seen.addAll(ids);
      return;
    }
    final bool member =
        authorId == me || seen.contains(me) || ids.contains(me) || _isHangoutMember(id);
    for (final Map<String, dynamic> a in attendees) {
      final String aid = _norm(a['id'] ?? a['user_id'] ?? a['handle'] ?? a['name']);
      if (aid.isEmpty || aid == me) continue;
      if (!seen.add(aid)) continue;
      if (!member) continue;
      final String aName = _firstNonEmpty(<Object?>[
        a['name'],
        a['display_name'],
        a['handle'],
      ]);
      final String aHandle = _cleanHandle(
        _firstNonEmpty(<Object?>[a['handle'], aName]),
      );
      _emit(
        key: 'hangout_in:${id}:$aid',
        kind: 'hangout',
        title: "🙋 I'm In",
        body: '@$aHandle is in for $title',
        payload: 'hangout:$id',
      );
    }
  }

  /// v1.1: Hangout chat messages.
  void _onHangoutMessageRow(Map<String, dynamic> row) {
    final String me = _me;
    if (me.isEmpty) return;
    final String id = (row['id'] ?? '').toString().trim();
    if (id.isEmpty) return;
    final String hangoutId = _firstNonEmpty(<Object?>[
      row['hangout_id'],
      row['drop_id'],
      row['hangoutId'],
      row['dropId'],
    ]);
    if (hangoutId.isEmpty) return;
    final String senderId = _norm(row['sender_id'] ?? row['senderId']);
    if (senderId.isEmpty || senderId == me || _isBlocked(senderId)) return;
    if (!_isHangoutMember(hangoutId)) return;
    final String senderName = _firstNonEmpty(<Object?>[
      row['sender_name'],
      row['senderName'],
    ]);
    final String handle = _handleFor(senderId, senderName);
    final String text = _firstNonEmpty(<Object?>[
      row['content'],
      row['text'],
      'New message',
    ]);
    final String preview = text.length > 120 ? '${text.substring(0, 120)}…' : text;
    _emit(
      key: 'hangout_msg:$id',
      kind: 'hangout',
      title: '💬 Hangout chat',
      body: '@$handle: $preview',
      payload: 'hangout:$hangoutId',
    );
  }

  /// v1.1: Walk Me Home alerts for watchers.
  void _onWalkRow(Map<String, dynamic> row, {bool realtime = false}) {
    final String me = _me;
    if (me.isEmpty) return;
    final String id = (row['id'] ?? '').toString().trim();
    if (id.isEmpty) return;
    final List<String> watchers = _stringList(
      row['watcher_ids'] ?? row['watchers'] ?? row['watcherIds'],
    );
    if (!watchers.map(_norm).contains(me)) return;
    final String userId = _norm(row['user_id'] ?? row['userId']);
    if (userId.isEmpty || userId == me) return;
    final String status = _norm(row['status']);
    final String prev = _seenWalkStatus[id] ?? '';
    _seenWalkStatus[id] = status;
    if (status != 'alert' && status != 'overdue' && status != 'sos') return;
    if (!realtime && prev == status) return;
    final String userName = _firstNonEmpty(<Object?>[
      row['user_name'],
      row['userName'],
    ]);
    final String handle = _handleFor(userId, userName);
    final String destination = _firstNonEmpty(<Object?>[
      row['destination'],
      'Home',
    ]);
    _emit(
      key: 'walk:$id:$status',
      kind: 'walk',
      title: '🚨 Walk Me Home alert',
      body: '@$handle did not mark I\'m Safe at $destination.',
      payload: 'radar',
    );
  }

  /// Starts the dual engine for [userId] and asks for Android 13-16
  /// notification permission + fresh v4 channels, then starts the native
  /// keep-alive foreground service once permission is granted.
  Future<void> start({
    required String userId,
    String? displayName,
    String? handle,
    bool foreground = true,
  }) async {
    final String clean = userId.trim();
    if (clean.isEmpty) return;
    final String norm = clean.toLowerCase();
    if (_started && _me == norm) {
      setForeground(foreground);
      return;
    }
    await stop();
    final DateTime now = DateTime.now().toUtc().subtract(const Duration(seconds: 3));
    _userId = clean;
    _me = norm;
    _foreground = foreground;
    _started = true;
    _sessionStartUtc = DateTime.now().toUtc();
    _lastMsgUtc = now;
    _lastWaveUtc = now;
    _lastCallUtc = now;
    _lastAdminUtc = now;
    _lastStoryUtc = now;
    _lastChillUtc = now;
    _lastHangoutUtc = now;
    _lastHangoutMsgUtc = now;
    _lastWalkUtc = now;
    _seenStoryViewers.clear();
    _seenStoryReactions.clear();
    _knownHangoutIds.clear();
    _seenHangoutAttendees.clear();
    _seenWalkStatus.clear();
    try {
      await NotificationService.ensureChannels();
    } catch (_) {}
    bool granted = false;
    try {
      granted = await NotificationService.requestPermission();
    } catch (_) {}
    if (!granted) {
      try {
        granted = await NotificationService.hasPermission();
      } catch (_) {}
    }
    if (granted) {
      try {
        await PimpoKeepAliveService.start();
      } catch (_) {}
    }
    if (!_started || _me != norm) return;
    _subscribeRealtime();
    _startPollTimer();
    unawaited(pollNow());
  }

  Future<void> stop() async {
    _started = false;
    _pollTimer?.cancel();
    _pollTimer = null;
    _polling = false;
    _userId = '';
    _me = '';
    _notifiedIds.clear();
    _seenStoryViewers.clear();
    _seenStoryReactions.clear();
    _knownHangoutIds.clear();
    _seenHangoutAttendees.clear();
    _seenWalkStatus.clear();
    banner.value = null;
    final SupabaseClient? client = _client;
    final List<RealtimeChannel> old = List<RealtimeChannel>.from(_channels);
    _channels.clear();
    for (final RealtimeChannel channel in old) {
      try {
        if (client != null) {
          await client.removeChannel(channel).timeout(const Duration(seconds: 2));
        }
      } catch (_) {}
    }
  }

  void setForeground(bool value) {
    if (_foreground == value) return;
    _foreground = value;
    if (!_started) return;
    _startPollTimer();
    if (value) {
      try {
        SupabaseService.ensureRealtimeConnected();
      } catch (_) {}
      if (_channels.isEmpty) _subscribeRealtime();
      unawaited(pollNow());
    }
  }

  void _startPollTimer() {
    _pollTimer?.cancel();
    final Duration interval = Duration(seconds: _foreground ? 10 : 15);
    _pollTimer = Timer.periodic(interval, (_) {
      unawaited(pollNow());
    });
  }

  void _subscribeRealtime() {
    final SupabaseClient? client = _client;
    final String me = _me;
    if (client == null || me.isEmpty) return;
    _removeChannels();
    final Map<String, void Function(PostgresChangeEvent, Map<String, dynamic>)> handlers =
        <String, void Function(PostgresChangeEvent, Map<String, dynamic>)>{
      'circle_messages': (PostgresChangeEvent event, Map<String, dynamic> row) {
        if (event == PostgresChangeEvent.insert) _onMessageRow(row);
      },
      'waves': (PostgresChangeEvent event, Map<String, dynamic> row) {
        if (event == PostgresChangeEvent.insert) _onWaveRow(row);
      },
      'call_signals': (PostgresChangeEvent event, Map<String, dynamic> row) {
        if (event == PostgresChangeEvent.insert) _onCallRow(row);
      },
      'admin_notifications': (PostgresChangeEvent event, Map<String, dynamic> row) {
        if (event == PostgresChangeEvent.insert) _onAdminRow(row);
      },
      'stories': (PostgresChangeEvent event, Map<String, dynamic> row) {
        if (event != PostgresChangeEvent.delete) _onStoryRow(row);
      },
      'chill_rooms': (PostgresChangeEvent event, Map<String, dynamic> row) {
        if (event == PostgresChangeEvent.insert || event == PostgresChangeEvent.update) {
          _onChillRoomRow(row);
        }
      },
      'hangout_drops': (PostgresChangeEvent event, Map<String, dynamic> row) {
        if (event == PostgresChangeEvent.insert) {
          _onHangoutRow(row, created: true);
        } else if (event == PostgresChangeEvent.update) {
          _onHangoutRow(row);
        }
      },
      'hangout_messages': (PostgresChangeEvent event, Map<String, dynamic> row) {
        if (event == PostgresChangeEvent.insert) _onHangoutMessageRow(row);
      },
      'walk_sessions': (PostgresChangeEvent event, Map<String, dynamic> row) {
        if (event != PostgresChangeEvent.delete) _onWalkRow(row, realtime: true);
      },
    };
    for (final MapEntry<String, void Function(PostgresChangeEvent, Map<String, dynamic>)> entry
        in handlers.entries) {
      try {
        final RealtimeChannel channel = client.channel('pimpo-engine-${entry.key}-$me');
        channel.onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: entry.key,
          callback: (PostgresChangePayload payload) {
            if (payload.eventType == PostgresChangeEvent.delete) return;
            if (payload.newRecord.isEmpty) return;
            try {
              entry.value(payload.eventType, Map<String, dynamic>.from(payload.newRecord));
            } catch (_) {}
          },
        );
        channel.subscribe();
        _channels.add(channel);
      } catch (_) {}
    }
  }

  /// v1.1: re-opens Realtime channels and runs an immediate delta sync.
  Future<void> resyncNow() async {
    if (!_started) return;
    try {
      SupabaseService.ensureRealtimeConnected();
    } catch (_) {}
    _subscribeRealtime();
    await pollNow();
  }

  void _removeChannels() {
    final List<RealtimeChannel> old = List<RealtimeChannel>.from(_channels);
    _channels.clear();
    final SupabaseClient? client = _client;
    for (final RealtimeChannel channel in old) {
      try {
        if (client != null) unawaited(client.removeChannel(channel));
      } catch (_) {}
    }
  }

  Future<List<Map<String, dynamic>>?> _fetchSince(
    SupabaseClient client,
    String table,
    DateTime since, {
    String? filterColumn,
    String? filterValue,
    int limit = 60,
    String timeColumn = 'created_at',
  }) async {
    try {
      var query = client
          .from(table)
          .select()
          .gt(timeColumn, since.toUtc().toIso8601String());
      if (filterColumn != null && filterValue != null && filterValue.isNotEmpty) {
        query = query.eq(filterColumn, filterValue);
      }
      final List<dynamic> rows = await query
          .order(timeColumn, ascending: false)
          .limit(limit)
          .timeout(const Duration(seconds: 6));
      return rows
          .whereType<Map>()
          .map((Map row) => Map<String, dynamic>.from(row))
          .toList(growable: false);
    } catch (_) {
      return null;
    }
  }

  Future<List<Map<String, dynamic>>?> _fetchOwnStories(SupabaseClient client) async {
    if (_userId.isEmpty) return null;
    try {
      final List<dynamic> rows = await client
          .from('stories')
          .select()
          .eq('author_id', _userId)
          .order('created_at', ascending: false)
          .limit(20)
          .timeout(const Duration(seconds: 6));
      return rows
          .whereType<Map>()
          .map((Map row) => Map<String, dynamic>.from(row))
          .toList(growable: false);
    } catch (_) {
      return null;
    }
  }

  Future<List<Map<String, dynamic>>?> _fetchActiveHangouts(SupabaseClient client) async {
    try {
      final List<dynamic> rows = await client
          .from('hangout_drops')
          .select()
          .gt('expires_at', DateTime.now().toUtc().toIso8601String())
          .order('created_at', ascending: false)
          .limit(100)
          .timeout(const Duration(seconds: 6));
      return rows
          .whereType<Map>()
          .map((Map row) => Map<String, dynamic>.from(row))
          .toList(growable: false);
    } catch (_) {
      return null;
    }
  }

  /// Delta poll: queries rows where `created_at > watermark` (or custom
  /// update column) across every activity source and feeds them through the
  /// same dedupe handlers as Realtime.
  Future<void> pollNow() async {
    if (!_started || _polling) return;
    final String me = _me;
    if (me.isEmpty || _userId.isEmpty) return;
    final SupabaseClient? client = _client;
    if (client == null) return;
    _polling = true;
    try {
      final DateTime msgSince = _lastMsgUtc;
      final DateTime waveSince = _lastWaveUtc;
      final DateTime callSince = _lastCallUtc;
      final DateTime adminSince = _lastAdminUtc;
      final DateTime storySince = _lastStoryUtc;
      final DateTime chillSince = _lastChillUtc;
      final DateTime hangoutSince = _lastHangoutUtc;
      final DateTime hangoutMsgSince = _lastHangoutMsgUtc;
      final DateTime walkSince = _lastWalkUtc;
      final DateTime pollStart = DateTime.now().toUtc();
      final List<List<Map<String, dynamic>>?> results =
          await Future.wait<List<Map<String, dynamic>>?>(<Future<List<Map<String, dynamic>>?>>[
        _fetchSince(client, 'circle_messages', msgSince),
        _fetchSince(client, 'waves', waveSince),
        _fetchSince(client, 'call_signals', callSince),
        _fetchSince(client, 'admin_notifications', adminSince),
        _fetchSince(client, 'stories', storySince),
        _fetchSince(client, 'chill_rooms', chillSince, timeColumn: 'updated_at'),
        _fetchSince(client, 'hangout_drops', hangoutSince),
        _fetchSince(client, 'hangout_messages', hangoutMsgSince),
        _fetchSince(client, 'walk_sessions', walkSince, timeColumn: 'updated_at'),
        _fetchOwnStories(client),
        _fetchActiveHangouts(client),
      ]);
      if (!_started || _me != me) return;
      final DateTime next = pollStart.subtract(const Duration(seconds: 2));
      final List<Map<String, dynamic>>? messages = results[0];
      if (messages != null) {
        for (final Map<String, dynamic> row in messages.reversed) {
          _onMessageRow(row);
        }
        _lastMsgUtc = next;
      }
      final List<Map<String, dynamic>>? waves = results[1];
      if (waves != null) {
        for (final Map<String, dynamic> row in waves.reversed) {
          _onWaveRow(row);
        }
        _lastWaveUtc = next;
      }
      final List<Map<String, dynamic>>? calls = results[2];
      if (calls != null) {
        for (final Map<String, dynamic> row in calls.reversed) {
          _onCallRow(row);
        }
        _lastCallUtc = next;
      }
      final List<Map<String, dynamic>>? admins = results[3];
      if (admins != null) {
        for (final Map<String, dynamic> row in admins.reversed) {
          _onAdminRow(row);
        }
        _lastAdminUtc = next;
      }
      final List<Map<String, dynamic>>? stories = results[4];
      if (stories != null) {
        for (final Map<String, dynamic> row in stories.reversed) {
          _onStoryRow(row);
        }
        _lastStoryUtc = next;
      }
      final List<Map<String, dynamic>>? chillRooms = results[5];
      if (chillRooms != null) {
        for (final Map<String, dynamic> row in chillRooms.reversed) {
          _onChillRoomRow(row);
        }
        _lastChillUtc = next;
      }
      final List<Map<String, dynamic>>? hangouts = results[6];
      if (hangouts != null) {
        for (final Map<String, dynamic> row in hangouts.reversed) {
          _onHangoutRow(row, created: true);
        }
        _lastHangoutUtc = next;
      }
      final List<Map<String, dynamic>>? hangoutMsgs = results[7];
      if (hangoutMsgs != null) {
        for (final Map<String, dynamic> row in hangoutMsgs.reversed) {
          _onHangoutMessageRow(row);
        }
        _lastHangoutMsgUtc = next;
      }
      final List<Map<String, dynamic>>? walks = results[8];
      if (walks != null) {
        for (final Map<String, dynamic> row in walks.reversed) {
          _onWalkRow(row);
        }
        _lastWalkUtc = next;
      }
      final List<Map<String, dynamic>>? ownStories = results[9];
      if (ownStories != null) {
        for (final Map<String, dynamic> row in ownStories.reversed) {
          _onStoryRow(row);
        }
      }
      final List<Map<String, dynamic>>? activeHangouts = results[10];
      if (activeHangouts != null) {
        for (final Map<String, dynamic> row in activeHangouts.reversed) {
          _onHangoutRow(row);
        }
      }
    } catch (_) {
      // Next tick retries; Realtime continues independently.
    } finally {
      _polling = false;
    }
  }
}
