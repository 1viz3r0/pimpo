import 'dart:async';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

typedef SupabaseRowHandler = void Function(String table, Map<String, dynamic> row);

/// Thin, fail-safe wrapper around Supabase REST + Realtime + Storage.
/// Every network path catches errors so the app boots and works offline.
class SupabaseService {
  SupabaseService._();

  static const String url = 'https://hitgjxfmqatrqwvtgpmb.supabase.co';
  static const String anonKey = 'sb_publishable_eDYu4CFCKo8DxSVvVGAtuQ_d6mYK3fv';
  static const String mediaBucket = 'pulse-media';

  static const List<String> tables = <String>[
    'profiles',
    'pulse_posts',
    'pulse_comments',
    'circle_messages',
    'swaps',
    'sos_alerts',
  ];

  static SupabaseClient? _client;
  static bool _initialized = false;
  static bool _online = false;
  static bool _realtimeStarted = false;
  static final List<RealtimeChannel> _channels = <RealtimeChannel>[];
  static SupabaseRowHandler? onRow;

  static bool get isInitialized => _initialized;
  static bool get online => _initialized && _online;
  static SupabaseClient? get client => _client;

  static Future<void> init() async {
    if (_initialized) return;
    try {
      await Supabase.initialize(url: url, anonKey: anonKey);
      _client = Supabase.instance.client;
      _initialized = true;
      _online = true;
    } catch (_) {
      _client = null;
      _initialized = false;
      _online = false;
    }
  }

  static bool get _ready => _initialized && _client != null;

  static Future<Map<String, List<Map<String, dynamic>>>> fetchInitialData() async {
    if (!_ready) return <String, List<Map<String, dynamic>>>{};
    try {
      final List<List<Map<String, dynamic>>> results = await Future.wait<List<Map<String, dynamic>>>(
        <Future<List<Map<String, dynamic>>>>[
          _select('profiles', order: 'last_seen'),
          _select('pulse_posts', order: 'created_at'),
          _select('pulse_comments', order: 'created_at'),
          _select('circle_messages', order: 'created_at'),
          _select('swaps', order: 'created_at'),
          _select('sos_alerts', order: 'created_at'),
        ],
      ).timeout(const Duration(seconds: 6));
      _online = true;
      return <String, List<Map<String, dynamic>>>{
        'profiles': results[0],
        'pulse_posts': results[1],
        'pulse_comments': results[2],
        'circle_messages': results[3],
        'swaps': results[4],
        'sos_alerts': results[5],
      };
    } catch (_) {
      _online = false;
      return <String, List<Map<String, dynamic>>>{};
    }
  }

  static Future<List<Map<String, dynamic>>> _select(String table, {required String order}) async {
    final List<dynamic> rows = await _client!
        .from(table)
        .select()
        .order(order, ascending: false)
        .limit(500)
        .timeout(const Duration(seconds: 5));
    return rows
        .whereType<Map>()
        .map((Map row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  static void subscribeRealtime({required SupabaseRowHandler handler}) {
    onRow = handler;
    final SupabaseClient? client = _client;
    if (client == null || _realtimeStarted) return;
    _realtimeStarted = true;
    for (final String table in tables) {
      try {
        final RealtimeChannel channel = client.channel('pimpo-$table');
        channel.onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: table,
          callback: (PostgresChangePayload payload) {
            if (payload.newRecord.isEmpty) return;
            onRow?.call(table, Map<String, dynamic>.from(payload.newRecord));
          },
        );
        channel.subscribe();
        _channels.add(channel);
      } catch (_) {
        // Realtime is best-effort; REST + offline mesh still work.
      }
    }
  }

  static Future<void> unsubscribeRealtime() async {
    for (final RealtimeChannel channel in _channels) {
      try {
        await _client?.removeChannel(channel);
      } catch (_) {}
    }
    _channels.clear();
    _realtimeStarted = false;
  }

  static Future<String?> uploadPulsePhoto(Uint8List bytes) async {
    if (!_ready || bytes.isEmpty) return null;
    try {
      final String path = 'pulse-${DateTime.now().microsecondsSinceEpoch}.jpg';
      await _client!.storage.from(mediaBucket).uploadBinary(
            path,
            bytes,
            fileOptions: const FileOptions(contentType: 'image/jpeg', upsert: true),
          );
      final String publicUrl = _client!.storage.from(mediaBucket).getPublicUrl(path);
      _online = true;
      return publicUrl;
    } catch (_) {
      _online = false;
      return null;
    }
  }

  static Future<void> upsertProfile({
    required String id,
    required String handle,
    required String displayName,
    String bio = '',
    String publicKey = '',
  }) async {
    if (!_ready) return;
    try {
      await _client!.from('profiles').upsert(<String, dynamic>{
        'id': id,
        'handle': handle,
        'display_name': displayName,
        'bio': bio,
        'public_key': publicKey,
        'last_seen': DateTime.now().toUtc().toIso8601String(),
      }).timeout(const Duration(seconds: 5));
      _online = true;
    } catch (_) {
      _online = false;
    }
  }

  static Future<void> insertPost({
    required String id,
    required String authorId,
    required String authorName,
    required String authorHandle,
    required String content,
    String? imageUrl,
    String location = 'Nearby',
    int likesCount = 0,
    int relaysCount = 0,
    DateTime? createdAt,
  }) async {
    if (!_ready) return;
    try {
      await _client!.from('pulse_posts').upsert(<String, dynamic>{
        'id': id,
        'author_id': authorId,
        'author_name': authorName,
        'author_handle': authorHandle,
        'content': content,
        'image_url': imageUrl,
        'location': location,
        'likes_count': likesCount,
        'relays_count': relaysCount,
        'created_at': (createdAt ?? DateTime.now()).toUtc().toIso8601String(),
      }).timeout(const Duration(seconds: 5));
      _online = true;
    } catch (_) {
      _online = false;
    }
  }

  static Future<void> updatePostCounters(String id, {required int likesCount, required int relaysCount}) async {
    if (!_ready) return;
    try {
      await _client!.from('pulse_posts').update(<String, dynamic>{
        'likes_count': likesCount,
        'relays_count': relaysCount,
      }).eq('id', id).timeout(const Duration(seconds: 5));
      _online = true;
    } catch (_) {
      _online = false;
    }
  }

  static Future<void> insertComment({
    required String id,
    required String postId,
    required String authorId,
    required String authorName,
    required String content,
    DateTime? createdAt,
  }) async {
    if (!_ready) return;
    try {
      await _client!.from('pulse_comments').upsert(<String, dynamic>{
        'id': id,
        'post_id': postId,
        'author_id': authorId,
        'author_name': authorName,
        'content': content,
        'created_at': (createdAt ?? DateTime.now()).toUtc().toIso8601String(),
      }).timeout(const Duration(seconds: 5));
      _online = true;
    } catch (_) {
      _online = false;
    }
  }

  static Future<void> insertMessage({
    required String id,
    required String roomId,
    required String kind,
    required String senderId,
    required String senderName,
    String? recipientId,
    required String content,
    DateTime? createdAt,
  }) async {
    if (!_ready) return;
    try {
      await _client!.from('circle_messages').upsert(<String, dynamic>{
        'id': id,
        'room_id': roomId,
        'kind': kind,
        'sender_id': senderId,
        'sender_name': senderName,
        'recipient_id': recipientId,
        'content': content,
        'created_at': (createdAt ?? DateTime.now()).toUtc().toIso8601String(),
      }).timeout(const Duration(seconds: 5));
      _online = true;
    } catch (_) {
      _online = false;
    }
  }

  static Future<void> insertSwap({
    required String id,
    required String ownerId,
    required String ownerName,
    required String category,
    required String title,
    String description = '',
    String lookingFor = '',
    String location = 'Nearby',
    String status = 'open',
    DateTime? createdAt,
  }) async {
    if (!_ready) return;
    try {
      await _client!.from('swaps').upsert(<String, dynamic>{
        'id': id,
        'owner_id': ownerId,
        'owner_name': ownerName,
        'category': category,
        'title': title,
        'description': description,
        'looking_for': lookingFor,
        'location': location,
        'status': status,
        'created_at': (createdAt ?? DateTime.now()).toUtc().toIso8601String(),
      }).timeout(const Duration(seconds: 5));
      _online = true;
    } catch (_) {
      _online = false;
    }
  }

  static Future<void> updateSwapStatus(String id, String status) async {
    if (!_ready) return;
    try {
      await _client!.from('swaps').update(<String, dynamic>{'status': status}).eq('id', id).timeout(
            const Duration(seconds: 5),
          );
      _online = true;
    } catch (_) {
      _online = false;
    }
  }

  static Future<void> insertSos({
    required String id,
    required String senderId,
    required String senderName,
    required String category,
    String note = '',
    bool active = true,
    DateTime? createdAt,
  }) async {
    if (!_ready) return;
    try {
      await _client!.from('sos_alerts').upsert(<String, dynamic>{
        'id': id,
        'sender_id': senderId,
        'sender_name': senderName,
        'category': category,
        'note': note,
        'active': active,
        'created_at': (createdAt ?? DateTime.now()).toUtc().toIso8601String(),
      }).timeout(const Duration(seconds: 5));
      _online = true;
    } catch (_) {
      _online = false;
    }
  }

  static Future<void> standDownSos(String id) async {
    if (!_ready || id.isEmpty) return;
    try {
      await _client!.from('sos_alerts').update(<String, dynamic>{'active': false}).eq('id', id).timeout(
            const Duration(seconds: 5),
          );
      _online = true;
    } catch (_) {
      _online = false;
    }
  }
}
