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

  String _userId = '';
  String _me = '';
  bool _started = false;
  bool _foreground = true;
  bool _polling = false;
  Timer? _pollTimer;
  final Set<String> _notifiedIds = <String>{};
  final List<RealtimeChannel> _channels = <RealtimeChannel>[];
  DateTime _lastMsgUtc = DateTime.now().toUtc();
  DateTime _lastWaveUtc = DateTime.now().toUtc();
  DateTime _lastCallUtc = DateTime.now().toUtc();
  DateTime _lastAdminUtc = DateTime.now().toUtc();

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
    _lastMsgUtc = now;
    _lastWaveUtc = now;
    _lastCallUtc = now;
    _lastAdminUtc = now;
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
    final Duration interval = Duration(seconds: _foreground ? 5 : 15);
    _pollTimer = Timer.periodic(interval, (_) {
      unawaited(pollNow());
    });
  }

  void _subscribeRealtime() {
    final SupabaseClient? client = _client;
    final String me = _me;
    if (client == null || me.isEmpty) return;
    _removeChannels();
    final Map<String, void Function(Map<String, dynamic>)> handlers =
        <String, void Function(Map<String, dynamic>)>{
      'circle_messages': _onMessageRow,
      'waves': _onWaveRow,
      'call_signals': _onCallRow,
      'admin_notifications': _onAdminRow,
    };
    for (final MapEntry<String, void Function(Map<String, dynamic>)> entry in handlers.entries) {
      try {
        final RealtimeChannel channel = client.channel('pimpo-engine-${entry.key}-$me');
        channel.onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: entry.key,
          callback: (PostgresChangePayload payload) {
            if (payload.newRecord.isEmpty) return;
            try {
              entry.value(Map<String, dynamic>.from(payload.newRecord));
            } catch (_) {}
          },
        );
        channel.subscribe();
        _channels.add(channel);
      } catch (_) {}
    }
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
  }) async {
    try {
      var query = client.from(table).select().gt('created_at', since.toUtc().toIso8601String());
      if (filterColumn != null && filterValue != null && filterValue.isNotEmpty) {
        query = query.eq(filterColumn, filterValue);
      }
      final List<dynamic> rows = await query
          .order('created_at', ascending: false)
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

  /// Delta poll: queries rows where `created_at > watermark` across all 4
  /// tables and feeds them through the same dedupe handlers as Realtime.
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
      final DateTime pollStart = DateTime.now().toUtc();
      final List<List<Map<String, dynamic>>?> results =
          await Future.wait<List<Map<String, dynamic>>?>(<Future<List<Map<String, dynamic>>?>>[
        _fetchSince(client, 'circle_messages', msgSince),
        _fetchSince(client, 'waves', waveSince),
        _fetchSince(client, 'call_signals', callSince),
        _fetchSince(client, 'admin_notifications', adminSince),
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
    } catch (_) {
      // Next tick retries; Realtime continues independently.
    } finally {
      _polling = false;
    }
  }
}
