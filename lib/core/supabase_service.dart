import 'dart:async';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

typedef SupabaseRowHandler = void Function(String table, Map<String, dynamic> row);

class AuthOutcome {
  const AuthOutcome.ok([this.userId]) : ok = true, error = null;
  const AuthOutcome.failure(this.error) : ok = false, userId = null;

  final bool ok;
  final String? error;
  final String? userId;
}

/// Thin, fail-safe wrapper around Supabase REST + Auth + Realtime + Storage.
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
    'stories',
    'rooms',
  ];

  static SupabaseClient? _client;
  static bool _initialized = false;
  static bool _online = false;
  static bool _realtimeStarted = false;
  static final List<RealtimeChannel> _channels = <RealtimeChannel>[];
  static SupabaseRowHandler? onRow;
  static void Function(bool online)? onStatusChanged;

  static bool get isInitialized => _initialized;
  static bool get online => _initialized && _online;
  static SupabaseClient? get client => _client;
  static User? get currentUser => _ready ? _client!.auth.currentUser : null;
  static String? get currentUserId => currentUser?.id;
  static bool get isSignedIn => currentUserId != null;

  static void _setOnline(bool value) {
    if (_online == value) return;
    _online = value;
    try {
      onStatusChanged?.call(value);
    } catch (_) {
      // Status listeners are best-effort.
    }
  }

  static Future<void> init() async {
    if (_initialized) return;
    try {
      await Supabase.initialize(url: url, anonKey: anonKey);
      _client = Supabase.instance.client;
      _initialized = true;
      _setOnline(true);
    } catch (_) {
      _client = null;
      _initialized = false;
      _online = false;
    }
  }

  static bool get _ready => _initialized && _client != null;

  static String _friendlyAuthError(Object error) {
    final String raw = error.toString().toLowerCase();
    if (raw.contains('invalid login credentials')) return 'Incorrect email or password.';
    if (raw.contains('already registered') || raw.contains('already been registered')) {
      return 'That email is already registered. Try logging in.';
    }
    if (raw.contains('duplicate key') || raw.contains('profiles_handle') || raw.contains('handle')) {
      return 'That @handle is already taken. Try another.';
    }
    if (raw.contains('password') && raw.contains('at least')) return 'Password must be at least 6 characters.';
    if (raw.contains('invalid email') || raw.contains('email address')) return 'Enter a valid email address.';
    if (raw.contains('rate limit') || raw.contains('too many')) return 'Too many attempts. Please wait a moment.';
    if (raw.contains('network') || raw.contains('socket') || raw.contains('failed host lookup')) {
      return 'No internet connection. Check your network and try again.';
    }
    return 'Something went wrong. Please try again.';
  }

  static Future<AuthOutcome> signUpWithEmail({
    required String email,
    required String password,
    required String handle,
    required String displayName,
    String bio = '',
    String statusText = '',
    String accentColor = '#02C39A',
    String interests = '',
    String area = '',
    String publicKey = '',
  }) async {
    if (!_ready) return const AuthOutcome.failure('Service unavailable. Please check your internet and restart.');
    try {
      final AuthResponse response = await _client!.auth
          .signUp(email: email.trim(), password: password)
          .timeout(const Duration(seconds: 12));
      final User? user = response.user ?? _client!.auth.currentUser;
      if (user == null) {
        return const AuthOutcome.failure('Check your email to confirm your account, then log in.');
      }
      final Map<String, dynamic> row = <String, dynamic>{
        'id': user.id,
        'handle': handle,
        'display_name': displayName,
        'bio': bio,
        'status': 'pending',
        'status_text': statusText,
        'accent_color': accentColor,
        'interests': interests,
        'area': area,
        'public_key': publicKey,
        'last_seen': DateTime.now().toUtc().toIso8601String(),
      };
      await _client!.from('profiles').upsert(row).timeout(const Duration(seconds: 8));
      _setOnline(true);
      return AuthOutcome.ok(user.id);
    } catch (error) {
      _setOnline(false);
      return AuthOutcome.failure(_friendlyAuthError(error));
    }
  }

  static Future<AuthOutcome> signInWithPassword({required String email, required String password}) async {
    if (!_ready) return const AuthOutcome.failure('Service unavailable. Please check your internet and restart.');
    try {
      final AuthResponse response = await _client!.auth
          .signInWithPassword(email: email.trim(), password: password)
          .timeout(const Duration(seconds: 12));
      _setOnline(true);
      final String? userId = response.user?.id ?? _client!.auth.currentUser?.id;
      if (userId == null) return const AuthOutcome.failure('Could not sign in. Please try again.');
      return AuthOutcome.ok(userId);
    } catch (error) {
      return AuthOutcome.failure(_friendlyAuthError(error));
    }
  }

  static Future<void> signOut() async {
    if (!_ready) return;
    try {
      await _client!.auth.signOut().timeout(const Duration(seconds: 8));
    } catch (_) {
      // Local state is cleared by the controller even if network sign-out fails.
    }
  }

  static Future<Map<String, dynamic>?> fetchProfile(String id) async {
    if (!_ready || id.isEmpty) return null;
    try {
      final List<dynamic> rows = await _client!
          .from('profiles')
          .select()
          .eq('id', id)
          .limit(1)
          .timeout(const Duration(seconds: 6));
      _setOnline(true);
      for (final dynamic row in rows) {
        if (row is Map) return Map<String, dynamic>.from(row);
      }
      return null;
    } catch (_) {
      _setOnline(false);
      return null;
    }
  }

  static Future<List<Map<String, dynamic>>> fetchProfiles() async {
    if (!_ready) return const <Map<String, dynamic>>[];
    try {
      final List<dynamic> rows = await _client!
          .from('profiles')
          .select()
          .order('last_seen', ascending: false)
          .limit(500)
          .timeout(const Duration(seconds: 8));
      _setOnline(true);
      return rows
          .whereType<Map>()
          .map((Map row) => Map<String, dynamic>.from(row))
          .toList(growable: false);
    } catch (_) {
      _setOnline(false);
      return const <Map<String, dynamic>>[];
    }
  }

  static Future<bool> updateProfileFields(String id, Map<String, dynamic> fields) async {
    if (!_ready || id.isEmpty) return false;
    try {
      await _client!.from('profiles').update(fields).eq('id', id).timeout(const Duration(seconds: 6));
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static Future<bool> updateProfileStatus(String id, String status) async {
    if (id.isEmpty) return false;
    return updateProfileFields(id, <String, dynamic>{'status': status});
  }

  static Future<bool> pingHealth() async {
    if (!_ready) return false;
    try {
      await _client!
          .from('profiles')
          .select('id')
          .limit(1)
          .timeout(const Duration(seconds: 5));
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static Future<Map<String, List<Map<String, dynamic>>>> fetchInitialData() async {
    if (!_ready) return <String, List<Map<String, dynamic>>>{};
    final Map<String, List<Map<String, dynamic>>> out = <String, List<Map<String, dynamic>>>{};
    bool anySuccess = false;
    await Future.wait<void>(
      tables.map((String table) async {
        try {
          final List<Map<String, dynamic>> rows = await _select(
            table,
            order: table == 'profiles' ? 'last_seen' : 'created_at',
            expiresAfterNow: table == 'stories',
          ).timeout(const Duration(seconds: 6));
          out[table] = rows;
          anySuccess = true;
        } catch (_) {
          out[table] = const <Map<String, dynamic>>[];
        }
      }),
    ).timeout(const Duration(seconds: 8), onTimeout: () => <void>[]);
    _setOnline(anySuccess);
    return out;
  }

  static Future<List<Map<String, dynamic>>> _select(
    String table, {
    required String order,
    bool expiresAfterNow = false,
  }) async {
    var query = _client!.from(table).select();
    if (expiresAfterNow) {
      query = query.gt('expires_at', DateTime.now().toUtc().toIso8601String());
    }
    final List<dynamic> rows = await query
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
      _setOnline(true);
      return publicUrl;
    } catch (_) {
      _setOnline(false);
      return null;
    }
  }

  static Future<bool> upsertProfile({
    required String id,
    required String handle,
    required String displayName,
    String bio = '',
    String publicKey = '',
    double? lat,
    double? lng,
    String area = '',
    String? status,
    String? statusText,
    String? accentColor,
    String? interests,
    String? avatarBase64,
  }) async {
    if (!_ready) return false;
    try {
      final Map<String, dynamic> row = <String, dynamic>{
        'id': id,
        'handle': handle,
        'display_name': displayName,
        'bio': bio,
        'public_key': publicKey,
        'last_seen': DateTime.now().toUtc().toIso8601String(),
        if (status != null) 'status': status,
        if (statusText != null) 'status_text': statusText,
        if (accentColor != null) 'accent_color': accentColor,
        if (interests != null) 'interests': interests,
        if (avatarBase64 != null) 'avatar_base64': avatarBase64,
      };
      if (lat != null && lng != null) {
        row['lat'] = lat;
        row['lng'] = lng;
        row['area'] = area;
      } else if (area.isNotEmpty) {
        row['area'] = area;
      }
      await _client!.from('profiles').upsert(row).timeout(const Duration(seconds: 6));
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static Future<void> updateProfileLocation(String id, double lat, double lng, String area) async {
    if (!_ready || id.isEmpty) return;
    try {
      await _client!.from('profiles').update(<String, dynamic>{
        'lat': lat,
        'lng': lng,
        'area': area,
        'last_seen': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', id).timeout(const Duration(seconds: 5));
      _setOnline(true);
    } catch (_) {
      _setOnline(false);
    }
  }

  static Future<bool> insertPost({
    required String id,
    required String authorId,
    required String authorName,
    required String authorHandle,
    required String content,
    String? imageUrl,
    String location = 'Nearby',
    int likesCount = 0,
    int relaysCount = 0,
    Map<String, dynamic>? reactions,
    Map<String, dynamic>? poll,
    DateTime? createdAt,
  }) async {
    if (!_ready) return false;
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
        if (reactions != null) 'reactions': reactions,
        if (poll != null) 'poll': poll,
        'created_at': (createdAt ?? DateTime.now()).toUtc().toIso8601String(),
      }).timeout(const Duration(seconds: 5));
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static Future<void> updatePostCounters(String id, {required int likesCount, required int relaysCount}) async {
    if (!_ready) return;
    try {
      await _client!.from('pulse_posts').update(<String, dynamic>{
        'likes_count': likesCount,
        'relays_count': relaysCount,
      }).eq('id', id).timeout(const Duration(seconds: 5));
      _setOnline(true);
    } catch (_) {
      _setOnline(false);
    }
  }

  static Future<void> updatePostReactions(String id, Map<String, dynamic> reactions) async {
    if (!_ready || id.isEmpty) return;
    try {
      await _client!.from('pulse_posts').update(<String, dynamic>{
        'reactions': reactions,
      }).eq('id', id).timeout(const Duration(seconds: 5));
      _setOnline(true);
    } catch (_) {
      _setOnline(false);
    }
  }

  static Future<void> updatePostPoll(String id, Map<String, dynamic> poll) async {
    if (!_ready || id.isEmpty) return;
    try {
      await _client!.from('pulse_posts').update(<String, dynamic>{
        'poll': poll,
      }).eq('id', id).timeout(const Duration(seconds: 5));
      _setOnline(true);
    } catch (_) {
      _setOnline(false);
    }
  }

  static Future<bool> insertComment({
    required String id,
    required String postId,
    required String authorId,
    required String authorName,
    required String content,
    DateTime? createdAt,
  }) async {
    if (!_ready) return false;
    try {
      await _client!.from('pulse_comments').upsert(<String, dynamic>{
        'id': id,
        'post_id': postId,
        'author_id': authorId,
        'author_name': authorName,
        'content': content,
        'created_at': (createdAt ?? DateTime.now()).toUtc().toIso8601String(),
      }).timeout(const Duration(seconds: 5));
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static Future<bool> insertStory({
    required String id,
    required String authorId,
    required String authorName,
    required String authorHandle,
    String caption = '',
    String mood = '',
    String? imageUrl,
    String? photoBase64,
    int viewsCount = 0,
    DateTime? createdAt,
    DateTime? expiresAt,
  }) async {
    if (!_ready) return false;
    try {
      final DateTime created = createdAt ?? DateTime.now();
      await _client!.from('stories').upsert(<String, dynamic>{
        'id': id,
        'author_id': authorId,
        'author_name': authorName,
        'author_handle': authorHandle,
        'caption': caption,
        'mood': mood,
        'image_url': imageUrl,
        if (photoBase64 != null && photoBase64.isNotEmpty) 'photo_base64': photoBase64,
        'views_count': viewsCount,
        'created_at': created.toUtc().toIso8601String(),
        'expires_at': (expiresAt ?? created.add(const Duration(hours: 24))).toUtc().toIso8601String(),
      }).timeout(const Duration(seconds: 5));
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static Future<void> incrementStoryViews(String id) async {
    if (!_ready || id.isEmpty) return;
    try {
      final List<Map<String, dynamic>> rows = (await _client!
              .from('stories')
              .select('views_count')
              .eq('id', id)
              .limit(1)
              .timeout(const Duration(seconds: 5)))
          .whereType<Map>()
          .map((Map row) => Map<String, dynamic>.from(row))
          .toList();
      final int current = rows.isEmpty ? 0 : ((rows.first['views_count'] as num?)?.toInt() ?? 0);
      await _client!.from('stories').update(<String, dynamic>{
        'views_count': current + 1,
      }).eq('id', id).timeout(const Duration(seconds: 5));
      _setOnline(true);
    } catch (_) {
      _setOnline(false);
    }
  }

  static Future<bool> upsertRoom({
    required String id,
    required String name,
    String topic = '',
    required String createdBy,
    String kind = 'room',
    int members = 1,
    DateTime? createdAt,
  }) async {
    if (!_ready || id.isEmpty) return false;
    try {
      await _client!.from('rooms').upsert(<String, dynamic>{
        'id': id,
        'name': name,
        'topic': topic,
        'created_by': createdBy,
        'kind': kind,
        'members': members,
        'created_at': (createdAt ?? DateTime.now()).toUtc().toIso8601String(),
      }).timeout(const Duration(seconds: 5));
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static Future<bool> insertMessage({
    required String id,
    required String roomId,
    required String kind,
    required String senderId,
    required String senderName,
    String? recipientId,
    required String content,
    DateTime? createdAt,
  }) async {
    if (!_ready) return false;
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
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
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
      _setOnline(true);
    } catch (_) {
      _setOnline(false);
    }
  }

  static Future<void> updateSwapStatus(String id, String status) async {
    if (!_ready) return;
    try {
      await _client!.from('swaps').update(<String, dynamic>{'status': status}).eq('id', id).timeout(
            const Duration(seconds: 5),
          );
      _setOnline(true);
    } catch (_) {
      _setOnline(false);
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
      _setOnline(true);
    } catch (_) {
      _setOnline(false);
    }
  }

  static Future<void> standDownSos(String id) async {
    if (!_ready || id.isEmpty) return;
    try {
      await _client!.from('sos_alerts').update(<String, dynamic>{'active': false}).eq('id', id).timeout(
            const Duration(seconds: 5),
          );
      _setOnline(true);
    } catch (_) {
      _setOnline(false);
    }
  }
}
