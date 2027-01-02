import 'package:flutter/material.dart' show AppLifecycleState, ThemeMode;
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData, HapticFeedback;
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'backup_service.dart';
import 'call_service.dart';
import 'crypto_bridge.dart';
import 'mesh_engine.dart';
import 'media_storage_service.dart';
import 'mesh_models.dart';
import 'keep_alive_service.dart';
import 'notification_engine.dart';
import 'notification_service.dart';
import 'profile_cache_service.dart';
import 'supabase_service.dart';
import 'update_checker.dart';
import '../features/v1_pack/safety_privacy_pack.dart';

String pimpoNormalizePresenceMode(Object? raw, {String fallback = 'online'}) {
  final String value = (raw ?? '').toString().trim().toLowerCase();
  if (value == 'dnd' || value == 'do_not_disturb' || value == 'do not disturb') return 'dnd';
  if (value == 'offline' || value == 'inactive') return 'offline';
  if (value == 'online' || value == 'active') return 'online';
  return fallback;
}

Map<String, dynamic>? _v1MapOrNull(Object? raw) {
  Map<String, dynamic>? convert(Object? value) {
    if (value is! Map) return null;
    final Map<String, dynamic> out = <String, dynamic>{};
    value.forEach((Object? key, Object? item) {
      final String k = (key ?? '').toString();
      if (k.isNotEmpty) out[k] = item;
    });
    return out;
  }
  final Map<String, dynamic>? direct = convert(raw);
  if (direct != null) return direct;
  if (raw is String && raw.trim().startsWith('{')) {
    try {
      return convert(jsonDecode(raw));
    } catch (_) {}
  }
  return null;
}

String _normalizeV1Precision(Object? raw) {
  final String value = (raw ?? '').toString().trim().toLowerCase();
  if (value == 'fuzzy' || value == 'hidden') return value;
  return 'exact';
}

List<String> _v1StringList(Object? raw) {
  final List<String> items = <String>[];
  void add(String value) {
    final String clean = value.trim();
    if (clean.isEmpty) return;
    if (!items.contains(clean)) items.add(clean);
  }
  if (raw is List) {
    for (final Object? item in raw) {
      add(item?.toString() ?? '');
    }
  } else if (raw is String && raw.trim().startsWith('[')) {
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is List) {
        for (final Object? item in decoded) {
          add(item?.toString() ?? '');
        }
      }
    } catch (_) {}
  } else if (raw != null) {
    for (final String part in raw.toString().split(RegExp(r'[,\n;]'))) {
      add(part);
    }
  }
  return items.take(300).toList();
}

/// Canonical share link for a room. Join accepts this link or the raw room id.
String pimpoRoomInviteLink(String roomId) => 'pimpo://room/${Uri.encodeComponent(roomId.trim())}';

/// Extracts a room id from a pasted `pimpo://room/<id>` link or compact code.
String pimpoRoomCodeFromInput(String raw) {
  String value = raw.trim();
  if (value.isEmpty) return '';
  final Uri? uri = Uri.tryParse(value);
  if (uri != null && uri.scheme.toLowerCase() == 'pimpo' && uri.host.toLowerCase() == 'room') {
    if (uri.pathSegments.isNotEmpty) {
      try {
        final String seg = Uri.decodeComponent(uri.pathSegments.first).trim();
        if (seg.isNotEmpty) return seg;
      } catch (_) {
        return '';
      }
    }
  }
  final String lower = value.toLowerCase();
  if (lower.startsWith('pimpo://room/')) {
    value = value.substring('pimpo://room/'.length);
  } else if (lower.startsWith('pimpo:room/')) {
    value = value.substring('pimpo:room/'.length);
  }
  value = value.split('?').first.split('#').first;
  value = value.replaceAll(RegExp(r'^/+|/+$'), '').trim();
  if (value.isEmpty) return '';
  try {
    value = Uri.decodeComponent(value);
  } catch (_) {
    // Keep the raw token when percent escapes are malformed.
  }
  value = value.trim();
  if (value.isEmpty || value.contains(RegExp(r'\s'))) return '';
  return value;
}

Uint8List? _pimpoDecodeBase64(String? raw) {
  final String value = (raw ?? '').trim();
  if (value.isEmpty) return null;
  try {
    final List<int> bytes = base64Decode(value);
    return bytes.isEmpty ? null : Uint8List.fromList(bytes);
  } catch (_) {
    return null;
  }
}

String _pimpoCleanMediaUrl(Object? raw) {
  final String value = (raw ?? '').toString().trim();
  if (value.isEmpty) return '';
  if (value.startsWith('http://') || value.startsWith('https://')) return value;
  return '';
}

class UserProfile {
  UserProfile({
    required this.id,
    required this.handle,
    required this.displayName,
    this.bio = '',
    this.publicKey = '',
    this.lastSeen,
    this.lat,
    this.lng,
    this.area = '',
    this.status = 'approved',
    this.isAdmin = false,
    this.statusText = '',
    this.accentColor = '',
    this.interests = const <String>[],
    this.avatarBase64 = '',
    this.avatarUrl = '',
    this.deviceName = '',
    this.deviceOs = '',
    this.appVersion = '',
    this.showOnRadar = false,
    this.emailConfirmed = true,
    this.presenceMode = 'online',
    this.realOnline = true,
    this.realLastSeen,
    this.email = '',
    this.nowPlaying = '',
    this.nowPlayingUrl = '',
    this.locationUpdatedAt,
    this.dailyActiveSec = 0,
    this.dailyListenSec = 0,
    this.streakDays = 0,
    this.anthemJson,
    this.badges = const <String>[],
    this.ghostedIds = const <String>[],
    this.hiddenChatIds = const <String>[],
    this.blockedIds = const <String>[],
    this.locationPrecision = 'exact',
    this.broadcastsUnsubscribed = false,
    this.consentPrefs = const <String, dynamic>{},
  });

  final String id;
  String handle;
  String displayName;
  String bio;
  String publicKey;
  DateTime? lastSeen;
  double? lat;
  double? lng;
  String area;
  String status;
  bool isAdmin;
  String statusText;
  String accentColor;
  List<String> interests;
  String avatarBase64;
  String avatarUrl;
  String deviceName;
  String deviceOs;
  String appVersion;
  bool showOnRadar;
  bool emailConfirmed;
  String presenceMode;
  bool realOnline;
  DateTime? realLastSeen;
  String email;
  String nowPlaying;
  String nowPlayingUrl;
  DateTime? locationUpdatedAt;
  int dailyActiveSec;
  int dailyListenSec;
  int streakDays;
  Map<String, dynamic>? anthemJson;
  List<String> badges;
  List<String> ghostedIds;
  List<String> hiddenChatIds;
  List<String> blockedIds;
  String locationPrecision;
  bool broadcastsUnsubscribed;
  Map<String, dynamic> consentPrefs;

  static UserProfile? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final Map<String, dynamic> m = _v1MapOrNull(raw) ?? <String, dynamic>{};
    final String id = m['id']?.toString().trim() ?? '';
    if (id.isEmpty) return null;
    DateTime? parseDate(Object? value) {
      if (value == null) return null;
      if (value is num) return DateTime.fromMillisecondsSinceEpoch(value.toInt());
      return DateTime.tryParse(value.toString())?.toLocal();
    }
    double? parseDouble(Object? value) {
      if (value is num) return value.toDouble();
      return double.tryParse(value?.toString() ?? '');
    }
    bool parseBool(Object? value, [bool fallback = false]) {
      if (value is bool) return value;
      final String rawValue = value?.toString().trim().toLowerCase() ?? '';
      if (rawValue == 'true' || rawValue == '1') return true;
      if (rawValue == 'false' || rawValue == '0') return false;
      return fallback;
    }
    List<String> parseList(Object? value) {
      final List<String> out = <String>[];
      if (value is List) {
        for (final Object? item in value) {
          final String clean = (item ?? '').toString().trim();
          if (clean.isNotEmpty) out.add(clean);
        }
      } else if (value != null) {
        for (final String part in value.toString().split(RegExp(r'[,\n;]'))) {
          final String clean = part.trim();
          if (clean.isNotEmpty) out.add(clean);
        }
      }
      return out;
    }
    int parseInt(Object? value) {
      if (value is num) return value.toInt();
      return int.tryParse(value?.toString() ?? '') ?? 0;
    }
    final String rawStatus = (m['status'] ?? '').toString().trim().toLowerCase();
    final String displayName = (m['display_name'] ?? m['displayName'] ?? 'Neighbour').toString().trim();
    final String presence = pimpoNormalizePresenceMode(m['presence_mode'] ?? m['presenceMode']);
    return UserProfile(
      id: id,
      handle: (m['handle'] ?? '').toString().trim(),
      displayName: displayName.isEmpty ? 'Neighbour' : displayName,
      bio: (m['bio'] ?? '').toString(),
      publicKey: (m['public_key'] ?? m['publicKey'] ?? '').toString(),
      lastSeen: parseDate(m['last_seen'] ?? m['lastSeen']),
      lat: parseDouble(m['lat']),
      lng: parseDouble(m['lng']),
      area: (m['area'] ?? '').toString().trim(),
      status: rawStatus.isEmpty ? 'approved' : rawStatus,
      isAdmin: parseBool(m['is_admin'] ?? m['isAdmin']),
      statusText: (m['status_text'] ?? m['statusText'] ?? '').toString(),
      accentColor: (m['accent_color'] ?? m['accentColor'] ?? '').toString().trim(),
      interests: parseList(m['interests']),
      avatarBase64: (m['avatar_base64'] ?? m['avatarBase64'] ?? '').toString(),
      avatarUrl: _pimpoCleanMediaUrl(m['avatar_url'] ?? m['avatarUrl']),
      deviceName: (m['device_name'] ?? m['deviceName'] ?? '').toString().trim(),
      deviceOs: (m['device_os'] ?? m['deviceOs'] ?? '').toString().trim(),
      appVersion: (m['app_version'] ?? m['appVersion'] ?? '').toString().trim(),
      showOnRadar: parseBool(m['show_on_radar'] ?? m['showOnRadar'] ?? m['radar_visible']),
      emailConfirmed: parseBool(m['email_confirmed'] ?? m['emailConfirmed'], true),
      presenceMode: presence,
      realOnline: parseBool(m['real_online'] ?? m['realOnline']),
      realLastSeen: parseDate(m['real_last_seen'] ?? m['realLastSeen']),
      email: (m['email'] ?? '').toString().trim(),
      nowPlaying: (m['now_playing'] ?? m['nowPlaying'] ?? '').toString().trim(),
      nowPlayingUrl: _pimpoCleanMediaUrl(m['now_playing_url'] ?? m['nowPlayingUrl']),
      locationUpdatedAt: parseDate(m['location_updated_at'] ?? m['locationUpdatedAt']),
      dailyActiveSec: parseInt(m['daily_active_sec'] ?? m['dailyActiveSec']),
      dailyListenSec: parseInt(m['daily_listen_sec'] ?? m['dailyListenSec']),
      streakDays: parseInt(m['streak_days'] ?? m['streakDays']),
      anthemJson: _v1MapOrNull(m['anthem_json'] ?? m['anthemJson']),
      badges: _v1StringList(m['badges']),
      ghostedIds: _v1StringList(m['ghosted_ids'] ?? m['ghostedIds']),
      hiddenChatIds: _v1StringList(m['hidden_chat_ids'] ?? m['hiddenChatIds']),
      blockedIds: _v1StringList(m['blocked_ids'] ?? m['blockedIds']),
      locationPrecision: _normalizeV1Precision(m['location_precision'] ?? m['locationPrecision']),
      broadcastsUnsubscribed: parseBool(m['broadcasts_unsubscribed'] ?? m['broadcastsUnsubscribed']),
      consentPrefs: _v1MapOrNull(m['consent_prefs'] ?? m['consentPrefs']) ?? <String, dynamic>{},
    );
  }

  bool get isApproved => status.isEmpty || status == 'approved' || status == 'active';
  bool get isPending => status == 'pending';
  bool get isRejected => status == 'rejected' || status == 'blocked';
  bool get isDnd => presenceMode == 'dnd';
  bool get isPresenceOffline => presenceMode == 'offline';
  bool get isOnlinePresence => !isDnd && !isPresenceOffline;
}

/// True when the last real heartbeat is recent enough (admins only).
bool pimpoProfileRealOnline(UserProfile profile, [DateTime? now]) {
  if (!profile.realOnline) return false;
  final DateTime? seen = profile.realLastSeen;
  if (seen == null) return true;
  return (now ?? DateTime.now()).difference(seen) <= const Duration(minutes: 3);
}

/// Ephemeral in-app activity feed entry with inline actions.
class ActivityItem {
  ActivityItem({
    required this.id,
    required this.type,
    required this.category,
    required this.title,
    required this.body,
    required this.createdAt,
    this.handle = '',
    this.profileId = '',
    this.threadId = '',
    this.postId = '',
    this.friendRequestId = '',
    this.targetId = '',
    this.incomingWave = false,
    this.resolved = false,
  });

  final String id;
  final String type;
  final String category;
  final String title;
  final String body;
  final DateTime createdAt;
  final String handle;
  final String profileId;
  final String threadId;
  final String postId;
  final String friendRequestId;
  final String targetId;
  final bool incomingWave;
  bool resolved;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'type': type,
        'category': category,
        'title': title,
        'body': body,
        'createdAt': createdAt.millisecondsSinceEpoch,
        'handle': handle,
        'profileId': profileId,
        'threadId': threadId,
        'postId': postId,
        'friendRequestId': friendRequestId,
        'targetId': targetId,
        'incomingWave': incomingWave,
        'resolved': resolved,
      };

  static ActivityItem? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final Map<String, dynamic> m = Map<String, dynamic>.from(raw);
    final String id = m['id']?.toString().trim() ?? '';
    final String type = m['type']?.toString().trim() ?? '';
    if (id.isEmpty || type.isEmpty) return null;
    final Object? when = m['createdAt'] ?? m['created_at'];
    final DateTime createdAt = when is num
        ? DateTime.fromMillisecondsSinceEpoch(when.toInt())
        : (DateTime.tryParse(when?.toString() ?? '') ?? DateTime.now());
    return ActivityItem(
      id: id,
      type: type,
      category: m['category']?.toString() ?? 'social',
      title: m['title']?.toString() ?? '',
      body: m['body']?.toString() ?? '',
      createdAt: createdAt,
      handle: m['handle']?.toString() ?? '',
      profileId: m['profileId']?.toString() ?? '',
      threadId: m['threadId']?.toString() ?? '',
      postId: m['postId']?.toString() ?? '',
      friendRequestId: m['friendRequestId']?.toString() ?? '',
      targetId: m['targetId']?.toString() ?? '',
      incomingWave: m['incomingWave'] == true,
      resolved: m['resolved'] == true,
    );
  }
}

/// v1.1: hardened cloud `waves` row parser shared across app versions.
class Wave {
  const Wave({
    required this.id,
    required this.fromUserId,
    required this.fromName,
    required this.fromHandle,
    required this.toUserId,
    required this.createdAt,
  });

  final String id;
  final String fromUserId;
  final String fromName;
  final String fromHandle;
  final String toUserId;
  final DateTime createdAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'from_user_id': fromUserId,
        'from_name': fromName,
        'from_handle': fromHandle,
        'to_user_id': toUserId,
        'created_at': createdAt.millisecondsSinceEpoch,
      };

  static Wave? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final Map<String, dynamic> m = Map<String, dynamic>.from(raw);
    final String id = m['id']?.toString().trim() ?? '';
    final String from =
        (m['from_user_id'] ?? m['fromUserId'] ?? m['from'] ?? '').toString().trim();
    final String to =
        (m['to_user_id'] ?? m['toUserId'] ?? m['to'] ?? '').toString().trim();
    if (id.isEmpty || from.isEmpty || to.isEmpty) return null;
    final Object? created = m['created_at'] ?? m['createdAt'];
    DateTime createdAt = DateTime.now();
    if (created is num) {
      createdAt = DateTime.fromMillisecondsSinceEpoch(created.toInt());
    } else if (created != null) {
      createdAt = DateTime.tryParse(created.toString())?.toLocal() ?? createdAt;
    }
    return Wave(
      id: id,
      fromUserId: from,
      fromName: (m['from_name'] ?? m['fromName'] ?? '').toString(),
      fromHandle: (m['from_handle'] ?? m['fromHandle'] ?? '').toString(),
      toUserId: to,
      createdAt: createdAt,
    );
  }
}

/// Row from the admin-only public.activity_logs table.
class ActivityLogEntry {
  const ActivityLogEntry({
    required this.id,
    required this.userId,
    required this.handle,
    required this.eventType,
    required this.category,
    required this.summary,
    required this.realOnline,
    required this.presenceMode,
    required this.deviceName,
    required this.createdAt,
  });

  final String id;
  final String userId;
  final String handle;
  final String eventType;
  final String category;
  final String summary;
  final bool realOnline;
  final String presenceMode;
  final String deviceName;
  final DateTime createdAt;

  static ActivityLogEntry? fromRow(Map<String, dynamic> row) {
    final String id = (row['id'] ?? '').toString().trim();
    if (id.isEmpty) return null;
    final String rawOnline = (row['real_online'] ?? '').toString().toLowerCase();
    final Object? created = row['created_at'];
    DateTime when = DateTime.now();
    if (created is num) {
      when = DateTime.fromMillisecondsSinceEpoch(created.toInt());
    } else if (created != null) {
      when = DateTime.tryParse(created.toString())?.toLocal() ?? when;
    }
    final String rawCategory = (row['category'] ?? '').toString().trim().toLowerCase();
    return ActivityLogEntry(
      id: id,
      userId: (row['user_id'] ?? '').toString().trim(),
      handle: (row['handle'] ?? '').toString().trim(),
      eventType: (row['event_type'] ?? '').toString().trim(),
      category: rawCategory.isEmpty ? 'auth' : rawCategory,
      summary: (row['summary'] ?? '').toString().trim(),
      realOnline: row['real_online'] == true || rawOnline == 'true',
      presenceMode: pimpoNormalizePresenceMode(row['presence_mode']),
      deviceName: (row['device_name'] ?? '').toString().trim(),
      createdAt: when,
    );
  }
}

class FriendRequest {
  FriendRequest({
    required this.id,
    required this.fromUserId,
    required this.toUserId,
    required this.status,
    required this.createdAt,
  });

  final String id;
  final String fromUserId;
  final String toUserId;
  String status;
  final DateTime createdAt;

  bool get isPending => status == 'pending';
  bool get isAccepted => status == 'accepted';
  bool get isRejected => status == 'rejected';

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'fromUserId': fromUserId,
        'toUserId': toUserId,
        'status': status,
        'createdAt': createdAt.millisecondsSinceEpoch,
      };

  static FriendRequest? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final String id = (raw['id'] ?? '').toString().trim();
    final String from = (raw['fromUserId'] ?? raw['sender_id'] ?? '').toString().trim();
    final String to = (raw['toUserId'] ?? raw['receiver_id'] ?? '').toString().trim();
    if (id.isEmpty || from.isEmpty || to.isEmpty) return null;
    final Object? created = raw['createdAt'] ?? raw['created_at'];
    DateTime when = DateTime.now();
    if (created is num) {
      when = DateTime.fromMillisecondsSinceEpoch(created.toInt());
    } else if (created != null) {
      when = DateTime.tryParse(created.toString())?.toLocal() ?? when;
    }
    return FriendRequest(
      id: id,
      fromUserId: from,
      toUserId: to,
      status: (raw['status'] ?? 'pending').toString().toLowerCase(),
      createdAt: when,
    );
  }
}

class AppReport {
  AppReport({
    required this.id,
    required this.reporterId,
    required this.targetType,
    required this.targetId,
    required this.reason,
    required this.createdAt,
    this.resolved = false,
    this.resolvedAt,
  });

  final String id;
  final String reporterId;
  final String targetType;
  final String targetId;
  final String reason;
  final DateTime createdAt;
  bool resolved;
  DateTime? resolvedAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'reporterId': reporterId,
        'targetType': targetType,
        'targetId': targetId,
        'reason': reason,
        'createdAt': createdAt.millisecondsSinceEpoch,
        'resolved': resolved,
        'resolvedAt': resolvedAt?.millisecondsSinceEpoch,
      };

  static AppReport? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final String id = (raw['id'] ?? '').toString().trim();
    final String targetId = (raw['targetId'] ?? raw['target_id'] ?? '').toString().trim();
    if (id.isEmpty) return null;
    final Object? created = raw['createdAt'] ?? raw['created_at'];
    DateTime when = DateTime.now();
    if (created is num) {
      when = DateTime.fromMillisecondsSinceEpoch(created.toInt());
    } else if (created != null) {
      when = DateTime.tryParse(created.toString())?.toLocal() ?? when;
    }
    final Object? resolvedRaw = raw['resolved'];
    final bool resolved = resolvedRaw == true ||
        resolvedRaw?.toString().trim().toLowerCase() == 'true' ||
        resolvedRaw?.toString().trim() == '1';
    final Object? resolvedAtRaw = raw['resolvedAt'] ?? raw['resolved_at'];
    DateTime? resolvedAt;
    if (resolvedAtRaw is num) {
      resolvedAt = DateTime.fromMillisecondsSinceEpoch(resolvedAtRaw.toInt());
    } else if (resolvedAtRaw != null) {
      resolvedAt = DateTime.tryParse(resolvedAtRaw.toString())?.toLocal();
    }
    return AppReport(
      id: id,
      reporterId: (raw['reporterId'] ?? raw['reporter_id'] ?? '').toString(),
      targetType: (raw['targetType'] ?? raw['target_type'] ?? 'post').toString(),
      targetId: targetId,
      reason: (raw['reason'] ?? '').toString(),
      createdAt: when,
      resolved: resolved,
      resolvedAt: resolvedAt,
    );
  }
}

class Contact {
  Contact({
    required this.userId,
    required this.handle,
    required this.displayName,
    this.nickname = '',
    this.blocked = false,
    this.reported = false,
    this.addedAt,
  });

  final String userId;
  String handle;
  String displayName;
  String nickname;
  bool blocked;
  bool reported;
  DateTime? addedAt;

  String get label => nickname.trim().isNotEmpty ? nickname.trim() : displayName;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'userId': userId,
        'handle': handle,
        'displayName': displayName,
        'nickname': nickname,
        'blocked': blocked,
        'reported': reported,
        'addedAt': addedAt?.toIso8601String(),
      };

  static Contact? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final String id = (raw['userId'] ?? '').toString().trim();
    if (id.isEmpty) return null;
    return Contact(
      userId: id,
      handle: (raw['handle'] ?? '').toString(),
      displayName: (raw['displayName'] ?? '').toString(),
      nickname: (raw['nickname'] ?? '').toString(),
      blocked: raw['blocked'] == true,
      reported: raw['reported'] == true,
      addedAt: DateTime.tryParse((raw['addedAt'] ?? '').toString()),
    );
  }
}

enum DeliveryState { queued, sent, relayed }

/// v0.9.12: a single viewer recorded on a story (`stories.viewers`).
class StoryViewer {
  const StoryViewer({
    required this.id,
    this.handle = '',
    this.name = '',
    this.avatarUrl = '',
    this.viewedAt,
  });

  final String id;
  final String handle;
  final String name;
  final String avatarUrl;
  final DateTime? viewedAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'handle': handle,
        'name': name,
        'avatar_url': avatarUrl,
        'viewed_at': (viewedAt ?? DateTime.now()).toUtc().toIso8601String(),
      };

  static StoryViewer? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final Map<String, dynamic> m = _v1MapOrNull(raw) ?? <String, dynamic>{};
    final String id = (m['id'] ?? m['user_id'] ?? '').toString().trim();
    if (id.isEmpty) return null;
    final Object? viewed = m['viewed_at'] ?? m['viewedAt'];
    DateTime? at;
    if (viewed is num) {
      at = DateTime.fromMillisecondsSinceEpoch(viewed.toInt());
    } else if (viewed != null) {
      at = DateTime.tryParse(viewed.toString())?.toLocal();
    }
    return StoryViewer(
      id: id,
      handle: m['handle']?.toString().trim() ?? '',
      name: (m['name'] ?? m['display_name'])?.toString().trim() ?? '',
      avatarUrl: (m['avatar_url'] ?? m['avatarUrl'])?.toString().trim() ?? '',
      viewedAt: at,
    );
  }
}

class PulseStory {
  const PulseStory({
    required this.id,
    required this.name,
    required this.tag,
    required this.title,
    required this.text,
    required this.timeLabel,
    required this.accent,
    this.authorId = '',
    this.authorHandle = '',
    this.imageUrl,
    this.mediaUrl,
    this.photoBase64,
    this.views = 0,
    this.expiresAt,
    this.mood = '',
    this.demo = false,
    this.viewers = const <StoryViewer>[],
  });

  final String id;
  final String name;
  final String tag;
  final String title;
  final String text;
  final String timeLabel;
  final int accent;
  final String authorId;
  final String authorHandle;
  final String? imageUrl;
  final String? mediaUrl;
  final String? photoBase64;
  final int views;
  final DateTime? expiresAt;
  final String mood;
  final bool demo;
  final List<StoryViewer> viewers;

  static PulseStory? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final Map<String, dynamic> m = Map<String, dynamic>.from(raw);
    final String id = m['id']?.toString().trim() ?? '';
    if (id.isEmpty) return null;
    final Object? expiresRaw = m['expires_at'] ?? m['expiresAt'];
    DateTime? expiresAt;
    if (expiresRaw is num) {
      expiresAt = DateTime.fromMillisecondsSinceEpoch(expiresRaw.toInt());
    } else if (expiresRaw != null) {
      expiresAt = DateTime.tryParse(expiresRaw.toString())?.toLocal();
    }
    final List<StoryViewer> viewers = <StoryViewer>[];
    final Object? rawViewers = m['viewers'];
    if (rawViewers is List) {
      for (final Object? item in rawViewers) {
        final StoryViewer? v = StoryViewer.fromJson(item);
        if (v != null) viewers.add(v);
      }
    } else if (rawViewers is String && rawViewers.trim().startsWith('[')) {
      try {
        final Object? decoded = jsonDecode(rawViewers);
        if (decoded is List) {
          for (final Object? item in decoded) {
            final StoryViewer? v = StoryViewer.fromJson(item);
            if (v != null) viewers.add(v);
          }
        }
      } catch (_) {}
    }
    final String caption = (m['caption'] ?? m['text'] ?? '').toString();
    final Object? viewsRaw = m['views'] ?? m['views_count'];
    final int views = viewsRaw is num
        ? viewsRaw.toInt()
        : int.tryParse(viewsRaw?.toString() ?? '') ?? 0;
    final Object? accentRaw = m['accent'];
    final int accent = accentRaw is num
        ? accentRaw.toInt()
        : (accentRaw?.toString().hashCode.abs() ?? id.hashCode.abs()) % 5;
    return PulseStory(
      id: id,
      name: (m['name'] ?? m['author_name'] ?? 'Neighbour').toString(),
      tag: (m['tag'] ?? m['mood'] ?? 'Live story').toString(),
      title: (m['title'] ??
              (caption.length > 42 ? '${caption.substring(0, 42)}…' : caption))
          .toString(),
      text: caption,
      timeLabel: (m['timeLabel'] ?? m['time_label'] ?? 'just now').toString(),
      accent: accent.abs(),
      authorId: (m['author_id'] ?? m['authorId'] ?? '').toString(),
      authorHandle: (m['author_handle'] ?? m['authorHandle'] ?? '').toString(),
      imageUrl: (m['image_url'] ?? m['imageUrl'])?.toString(),
      mediaUrl: (m['media_url'] ?? m['mediaUrl'])?.toString(),
      photoBase64: (m['photo_base64'] ?? m['photoBase64'])?.toString(),
      views: views,
      expiresAt: expiresAt,
      mood: (m['mood'] ?? '').toString(),
      demo: m['demo'] == true || m['demo']?.toString() == 'true',
      viewers: viewers,
    );
  }
}

/// v0.8.0: 60-character expiring status note.
class VibeNote {
  VibeNote({
    required this.id,
    required this.authorId,
    required this.authorName,
    required this.authorHandle,
    required this.text,
    required this.createdAt,
    required this.expiresAt,
  });

  final String id;
  final String authorId;
  String authorName;
  String authorHandle;
  String text;
  final DateTime createdAt;
  DateTime expiresAt;

  bool get isExpired => !expiresAt.isAfter(DateTime.now());
}

/// v0.9.12: a hangout attendee stored as an object in `hangout_drops.attendees`.
class HangoutAttendee {
  const HangoutAttendee({
    required this.id,
    this.handle = '',
    this.name = '',
    this.avatarUrl = '',
  });

  final String id;
  final String handle;
  final String name;
  final String avatarUrl;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'handle': handle,
        'name': name,
        'avatar_url': avatarUrl,
      };

  static HangoutAttendee? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final Map<String, dynamic> m = _v1MapOrNull(raw) ?? <String, dynamic>{};
    final String id = (m['id'] ?? m['user_id'] ?? '').toString().trim();
    if (id.isEmpty) return null;
    return HangoutAttendee(
      id: id,
      handle: m['handle']?.toString().trim() ?? '',
      name: (m['name'] ?? m['display_name'])?.toString().trim() ?? '',
      avatarUrl: (m['avatar_url'] ?? m['avatarUrl'])?.toString().trim() ?? '',
    );
  }
}

/// v0.8.0: Mini-IRL hangout drop with a one-tap "I'm in" counter.
class HangoutDrop {
  HangoutDrop({
    required this.id,
    required this.authorId,
    required this.authorName,
    required this.authorHandle,
    required this.title,
    required this.place,
    this.note = '',
    required this.createdAt,
    required this.expiresAt,
    List<HangoutAttendee>? attendees,
  }) : attendees = attendees ?? <HangoutAttendee>[];

  final String id;
  final String authorId;
  String authorName;
  String authorHandle;
  String title;
  String place;
  String note;
  final DateTime createdAt;
  DateTime expiresAt;
  final List<HangoutAttendee> attendees;

  int get attendeeCount => attendees.length;
  bool hasAttendee(String userId) =>
      attendees.any((HangoutAttendee a) => a.id == userId);
  bool get isExpired => !expiresAt.isAfter(DateTime.now());

  static HangoutDrop? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final Map<String, dynamic> m = Map<String, dynamic>.from(raw);
    final String id = m['id']?.toString().trim() ?? '';
    if (id.isEmpty) return null;
    DateTime parseDate(Object? value, DateTime fallback) {
      if (value is num) return DateTime.fromMillisecondsSinceEpoch(value.toInt());
      return DateTime.tryParse(value?.toString() ?? '')?.toLocal() ?? fallback;
    }
    final DateTime now = DateTime.now();
    final DateTime createdAt = parseDate(m['created_at'] ?? m['createdAt'], now);
    final DateTime expiresAt = parseDate(
      m['expires_at'] ?? m['expiresAt'],
      createdAt.add(const Duration(hours: 6)),
    );
    final List<HangoutAttendee> attendees = <HangoutAttendee>[];
    final Object? rawAttendees = m['attendees'];
    if (rawAttendees is List) {
      for (final Object? item in rawAttendees) {
        final HangoutAttendee? a = HangoutAttendee.fromJson(item);
        if (a != null) attendees.add(a);
      }
    } else if (rawAttendees is String && rawAttendees.trim().startsWith('[')) {
      try {
        final Object? decoded = jsonDecode(rawAttendees);
        if (decoded is List) {
          for (final Object? item in decoded) {
            final HangoutAttendee? a = HangoutAttendee.fromJson(item);
            if (a != null) attendees.add(a);
          }
        }
      } catch (_) {}
    }
    return HangoutDrop(
      id: id,
      authorId: (m['author_id'] ?? m['authorId'] ?? '').toString(),
      authorName: (m['author_name'] ?? m['authorName'] ?? 'Neighbour').toString(),
      authorHandle: (m['author_handle'] ?? m['authorHandle'] ?? '').toString(),
      title: m['title']?.toString() ?? '',
      place: m['place']?.toString() ?? '',
      note: m['note']?.toString() ?? '',
      createdAt: createdAt,
      expiresAt: expiresAt,
      attendees: attendees,
    );
  }
}

/// v0.9.5: shared music track (Supabase `music_tracks` or local MP3).
class MusicTrack {
  MusicTrack({
    required this.id,
    required this.title,
    required this.artist,
    required this.audioUrl,
    this.uploadedBy = '',
    this.uploaderName = '',
    this.durationMs = 0,
    DateTime? createdAt,
    this.localPath = '',
    this.savedPath = '',
    this.isRadio = false,
    this.isFullTrack = false,
    this.isLive = false,
    this.artworkUrl = '',
    this.badge = '',
    this.downloadable = false,
    this.isEmbedFullSong = false,
    this.videoId = '',
    this.isVault = false,
  }) : createdAt = createdAt ?? DateTime.now();

  final String id;
  String title;
  String artist;
  String audioUrl;
  final String uploadedBy;
  String uploaderName;
  int durationMs;
  final DateTime createdAt;
  String localPath;
  String savedPath;
  bool isRadio;
  bool isFullTrack;
  bool isLive;
  String artworkUrl;
  String badge;
  bool downloadable;
  bool isEmbedFullSong;
  String videoId;
  bool isVault;

  bool get isLocal => localPath.trim().isNotEmpty;
  bool get isPlayable =>
      isLocal ||
      (isEmbedFullSong && videoId.trim().isNotEmpty) ||
      audioUrl.trim().isNotEmpty;
  bool get isLiveStream => isLive || isRadio;
  bool get isSaved => savedPath.trim().isNotEmpty;
  bool get isPreviewTrack =>
      badge.trim() == '30s Preview' ||
      badge.trim() == '30s' ||
      id.startsWith('preview_');

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'title': title,
        'artist': artist,
        'audio_url': audioUrl,
        'uploaded_by': uploadedBy,
        'uploader_name': uploaderName,
        'duration_ms': durationMs,
        'created_at': createdAt.millisecondsSinceEpoch,
        'local_path': localPath,
        'saved_path': savedPath,
        'is_radio': isRadio,
        'is_full_track': isFullTrack,
        'is_live': isLive,
        'artwork_url': artworkUrl,
        'badge': badge,
        'downloadable': downloadable,
        'is_embed_full_song': isEmbedFullSong,
        'video_id': videoId,
        'is_vault': isVault,
      };

  static MusicTrack? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final Map<String, dynamic> r = _v1MapOrNull(raw) ?? <String, dynamic>{};
    final String id = r['id']?.toString().trim() ?? '';
    if (id.isEmpty) return null;
    final Object? created = r['created_at'] ?? r['createdAt'];
    DateTime when = DateTime.now();
    if (created is num) {
      if (created.isFinite) {
        when = DateTime.fromMillisecondsSinceEpoch(created.toInt());
      }
    } else if (created != null) {
      when = DateTime.tryParse(created.toString())?.toLocal() ?? when;
    }
    final Object? rawDuration = r['duration_ms'] ?? r['durationMs'];
    int durationMs = 0;
    if (rawDuration is num) {
      if (rawDuration.isFinite) durationMs = rawDuration.toInt();
    } else {
      final double? parsed = double.tryParse(rawDuration?.toString().trim() ?? '');
      if (parsed != null && parsed.isFinite) durationMs = parsed.toInt();
    }
    bool flag(Object? value) => value == true || value?.toString().trim().toLowerCase() == 'true';
    final String audio = (r['audio_url'] ?? r['audioUrl'] ?? r['url'] ?? r['public_url'] ?? '').toString();
    return MusicTrack(
      id: id,
      title: r['title']?.toString() ?? 'Untitled',
      artist: r['artist']?.toString() ?? 'Unknown artist',
      audioUrl: audio,
      uploadedBy: (r['uploaded_by'] ?? r['uploadedBy'] ?? r['user_id'] ?? '').toString(),
      uploaderName: (r['uploader_name'] ?? r['uploaderName'] ?? '').toString(),
      durationMs: durationMs,
      createdAt: when,
      localPath: (r['local_path'] ?? r['localPath'] ?? '').toString(),
      savedPath: (r['saved_path'] ?? r['savedPath'] ?? '').toString(),
      isRadio: flag(r['is_radio'] ?? r['isRadio']),
      isFullTrack: flag(r['is_full_track'] ?? r['isFullTrack']),
      isLive: flag(r['is_live'] ?? r['isLive']) || flag(r['is_radio'] ?? r['isRadio']),
      artworkUrl: (r['artwork_url'] ?? r['artworkUrl'] ?? '').toString(),
      badge: r['badge']?.toString() ?? '',
      downloadable: flag(r['downloadable']),
      isEmbedFullSong: flag(r['is_embed_full_song'] ?? r['isEmbedFullSong']),
      videoId: (r['video_id'] ?? r['videoId'] ?? '').toString(),
      isVault: flag(r['is_vault'] ?? r['isVault']),
    );
  }
}

class PulsePoll {
  PulsePoll({
    required this.options,
    required this.votes,
    this.myVoteIndex,
  });

  final List<String> options;
  final List<int> votes;
  int? myVoteIndex;

  int get totalVotes => votes.fold<int>(0, (int sum, int v) => sum + v);

  Map<String, dynamic> toJson() => <String, dynamic>{
        'options': options,
        'votes': votes,
      };

  static PulsePoll? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final List<String> options = <String>[];
    final List<int> votes = <int>[];
    final Object? rawOptions = raw['options'];
    final Object? rawVotes = raw['votes'];
    if (rawOptions is List) {
      for (final Object? option in rawOptions) {
        options.add(option?.toString() ?? '');
      }
    }
    if (rawVotes is List) {
      for (final Object? vote in rawVotes) {
        votes.add(vote is num ? vote.toInt() : int.tryParse(vote?.toString() ?? '') ?? 0);
      }
    }
    if (options.length < 2) return null;
    while (votes.length < options.length) {
      votes.add(0);
    }
    if (votes.length > options.length) votes.removeRange(options.length, votes.length);
    return PulsePoll(options: options, votes: votes);
  }
}

class BriefingLine {
  const BriefingLine(this.title, this.detail, this.tone);
  final String title;
  final String detail;
  final int tone;
}

class PulseComment {
  PulseComment({required this.id, required this.author, required this.text, required this.createdAt});

  final String id;
  final String author;
  final String text;
  final DateTime createdAt;
}

class PulsePost {
  PulsePost({
    required this.id,
    required this.authorName,
    required this.authorId,
    required this.text,
    required this.createdAt,
    this.voiceSeconds,
    this.voiceSeed = 1,
    this.location = '',
    this.ttl = 5,
    this.humanPosted = true,
    this.likes = 0,
    this.likedByMe = false,
    this.relays = 0,
    this.boostedByMe = false,
    List<PulseComment>? comments,
    this.delivery = DeliveryState.relayed,
    this.hops = 1,
    this.photoBase64,
    this.imageUrl,
    this.mediaUrl,
    this.authorHandle = '',
    Map<String, int>? reactions,
    Set<String>? myReactions,
    this.poll,
    this.myVoteIndex,
    this.editedAt,
  })  : comments = comments ?? <PulseComment>[],
        reactions = reactions ?? <String, int>{},
        myReactions = myReactions ?? <String>{};

  final String id;
  final String authorName;
  final String authorId;
  String text;
  final DateTime createdAt;
  final int? voiceSeconds;
  final int voiceSeed;
  final String location;
  final int ttl;
  final bool humanPosted;
  String? photoBase64;
  String? imageUrl;
  String? mediaUrl;
  final String authorHandle;
  int likes;
  bool likedByMe;
  int relays;
  bool boostedByMe;
  final List<PulseComment> comments;
  DeliveryState delivery;
  int hops;
  final Map<String, int> reactions;
  final Set<String> myReactions;
  PulsePoll? poll;
  int? myVoteIndex;
  DateTime? editedAt;

  int get totalReactions => reactions.values.fold<int>(0, (int sum, int v) => sum + v);
}

class PulseDigest {
  const PulseDigest(this.title, this.detail, this.accent);
  final String title;
  final String detail;
  final int accent;
}

enum CircleKind { room, direct, broadcast }

class CircleMessage {
  CircleMessage({
    required this.id,
    required this.senderId,
    required this.senderName,
    required this.text,
    required this.createdAt,
    required this.mine,
    this.voiceSeconds,
    this.delivery = DeliveryState.queued,
    this.hops = 0,
    this.selfDestructSeconds,
    this.expiresAt,
    this.packetId,
    this.viaAgent = false,
    this.editedAt,
    this.seenAt,
    this.photoBase64,
    this.imageUrl,
    this.mediaUrl,
    this.audioBase64,
    this.audioUrl,
    this.audioDurationMs,
    this.msgType = 'text',
    this.metaJson,
    this.replyToId,
    this.replyPreview,
    Map<String, int>? reactions,
    Set<String>? myReactions,
  })  : reactions = reactions ?? <String, int>{},
        myReactions = myReactions ?? <String>{};

  final String id;
  final String senderId;
  final String senderName;
  String text;
  final DateTime createdAt;
  final bool mine;
  final int? voiceSeconds;
  final int? selfDestructSeconds;
  DateTime? expiresAt;
  final String? packetId;
  final bool viaAgent;
  DateTime? editedAt;

  /// Read receipt (`seen_at`): non-null emits the Mint ✓✓ Seen.
  DateTime? seenAt;
  String? photoBase64;
  String? imageUrl;
  String? mediaUrl;
  String? audioBase64;
  String? audioUrl;
  int? audioDurationMs;
  final String msgType;
  Map<String, dynamic>? metaJson;
  final String? replyToId;
  String? replyPreview;
  final Map<String, int> reactions;
  final Set<String> myReactions;
  DeliveryState delivery;
  int hops;

  static CircleMessage? fromJson(
    Object? raw, {
    bool mine = false,
    String selfId = '',
  }) {
    if (raw is! Map) return null;
    final Map<String, dynamic> m = Map<String, dynamic>.from(raw);
    final String id = m['id']?.toString().trim() ?? '';
    if (id.isEmpty) return null;
    final Object? created = m['created_at'] ?? m['createdAt'];
    DateTime createdAt = DateTime.now();
    if (created is num) {
      createdAt = DateTime.fromMillisecondsSinceEpoch(created.toInt());
    } else if (created != null) {
      createdAt = DateTime.tryParse(created.toString())?.toLocal() ?? createdAt;
    }
    DateTime? parseOpt(Object? value) {
      if (value is num) return DateTime.fromMillisecondsSinceEpoch(value.toInt());
      if (value == null) return null;
      return DateTime.tryParse(value.toString())?.toLocal();
    }
    final Map<String, int> reactions = <String, int>{};
    final Object? rawReactions = m['reactions'];
    if (rawReactions is Map) {
      rawReactions.forEach((Object? key, Object? value) {
        final String k = key?.toString() ?? '';
        if (k.isEmpty) return;
        reactions[k] = value is num
            ? value.toInt()
            : int.tryParse(value?.toString() ?? '') ?? 0;
      });
    } else if (rawReactions is String && rawReactions.trim().startsWith('{')) {
      try {
        final Object? decoded = jsonDecode(rawReactions);
        if (decoded is Map) {
          decoded.forEach((Object? key, Object? value) {
            final String k = key?.toString() ?? '';
            if (k.isEmpty) return;
            reactions[k] = value is num
                ? value.toInt()
                : int.tryParse(value?.toString() ?? '') ?? 0;
          });
        }
      } catch (_) {}
    }
    final Map<String, dynamic>? meta =
        _v1MapOrNull(m['meta_json'] ?? m['metaJson']);
    final String senderId = (m['sender_id'] ?? m['senderId'] ?? '').toString();
    final String msgTypeRaw = (m['msg_type'] ?? m['msgType'] ?? 'text').toString().trim();
    final Object? voice = m['voice_seconds'] ?? m['voiceSeconds'];
    final Object? selfDestruct = m['self_destruct_seconds'] ?? m['selfDestructSeconds'];
    final Object? audioMs = m['audio_duration_ms'] ?? m['audioDurationMs'];
    return CircleMessage(
      id: id,
      senderId: senderId,
      senderName: (m['sender_name'] ?? m['senderName'] ?? 'Neighbour').toString(),
      text: (m['content'] ?? m['text'] ?? '').toString(),
      createdAt: createdAt,
      mine: mine || (selfId.isNotEmpty && senderId == selfId),
      voiceSeconds: voice is num
          ? voice.toInt()
          : int.tryParse(voice?.toString() ?? ''),
      delivery: DeliveryState.relayed,
      hops: m['hops'] is num ? (m['hops'] as num).toInt() : 1,
      selfDestructSeconds: selfDestruct is num
          ? selfDestruct.toInt()
          : int.tryParse(selfDestruct?.toString() ?? ''),
      expiresAt: parseOpt(m['expires_at'] ?? m['expiresAt']),
      editedAt: parseOpt(m['edited_at'] ?? m['editedAt']),
      seenAt: parseOpt(m['seen_at'] ?? m['seenAt']),
      imageUrl: (m['image_url'] ?? m['imageUrl'])?.toString(),
      mediaUrl: (m['media_url'] ?? m['mediaUrl'])?.toString(),
      audioUrl: (m['audio_url'] ?? m['audioUrl'])?.toString(),
      audioDurationMs: audioMs is num
          ? audioMs.toInt()
          : int.tryParse(audioMs?.toString() ?? ''),
      msgType: msgTypeRaw.isEmpty ? 'text' : msgTypeRaw,
      metaJson: meta,
      replyToId: (m['reply_to_id'] ?? m['replyToId'])?.toString(),
      replyPreview: (m['reply_preview'] ?? m['replyPreview'])?.toString(),
      reactions: reactions,
    );
  }
}

class CircleThread {
  CircleThread({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.kind,
    required this.members,
    this.peerId,
    List<CircleMessage>? messages,
    this.unread = 0,
  }) : messages = messages ?? <CircleMessage>[];

  final String id;
  String title;
  String subtitle;
  final CircleKind kind;
  final int members;
  final String? peerId;
  final List<CircleMessage> messages;
  int unread;

  CircleMessage? get lastMessage => messages.isEmpty ? null : messages.last;
}

class HuddleSpeaker {
  const HuddleSpeaker(this.name, this.role);
  final String name;
  final String role;
}

class HuddleRoom {
  HuddleRoom({
    required this.id,
    required this.name,
    required this.topic,
    required this.listeners,
    required this.speakers,
    required this.ambientLines,
  });

  final String id;
  final String name;
  final String topic;
  final int listeners;
  final List<HuddleSpeaker> speakers;
  final List<String> ambientLines;
}

class HuddleLine {
  const HuddleLine({
    required this.id,
    required this.speaker,
    required this.text,
    required this.time,
    this.mine = false,
  });

  final String id;
  final String speaker;
  final String text;
  final DateTime time;
  final bool mine;
}

enum SwapCategory { tools, rides, produce }

extension SwapCategoryX on SwapCategory {
  String get label => switch (this) {
        SwapCategory.tools => 'Tools',
        SwapCategory.rides => 'Rides',
        SwapCategory.produce => 'Produce',
      };
}

class SwapListing {
  SwapListing({
    required this.id,
    required this.title,
    required this.description,
    required this.ownerName,
    required this.ownerId,
    required this.category,
    required this.distanceKm,
    required this.createdAt,
    required this.offer,
    this.lookingFor = '',
    this.location = 'Riverside',
    this.mine = false,
    this.delivery = DeliveryState.relayed,
    this.deliveryHops = 2,
    this.requestedByMe = false,
    this.requestState,
    this.requestHops = 0,
    this.packetId,
  });

  final String id;
  final String title;
  final String description;
  final String ownerName;
  final String ownerId;
  final SwapCategory category;
  final double distanceKm;
  final DateTime createdAt;
  final bool offer;
  final String lookingFor;
  final String location;
  final bool mine;
  DeliveryState delivery;
  int deliveryHops;
  bool requestedByMe;
  DeliveryState? requestState;
  int requestHops;
  String? packetId;
}

enum AgentDraftStatus { pending, sent, dismissed }

class AgentDraft {
  AgentDraft({
    required this.id,
    required this.channel,
    required this.threadId,
    required this.text,
    this.status = AgentDraftStatus.pending,
    this.messageId,
  });

  final String id;
  final String channel;
  final String threadId;
  final String text;
  AgentDraftStatus status;
  String? messageId;
}

class AgentMessage {
  const AgentMessage({
    required this.id,
    required this.text,
    required this.isUser,
    required this.time,
    this.draftId,
  });

  final String id;
  final String text;
  final bool isUser;
  final DateTime time;
  final String? draftId;
}

enum SosCategory { medical, power, lost, flood }

extension SosCategoryX on SosCategory {
  String get label => switch (this) {
        SosCategory.medical => 'Medical Aid',
        SosCategory.power => 'Power Outage',
        SosCategory.lost => 'Lost / Help',
        SosCategory.flood => 'Flash Flood',
      };
  String get description => switch (this) {
        SosCategory.medical => 'Injury or urgent care',
        SosCategory.power => 'Downed line or blackout',
        SosCategory.lost => 'Missing person or stranded',
        SosCategory.flood => 'Rising water or evacuation',
      };
  String get prompt => switch (this) {
        SosCategory.medical => 'Need medical help',
        SosCategory.power => 'Power line down',
        SosCategory.lost => 'Someone is missing',
        SosCategory.flood => 'Water is rising',
      };
}

class SosLogEntry {
  const SosLogEntry({
    required this.id,
    required this.time,
    required this.sender,
    required this.message,
    required this.transport,
    this.mine = false,
    this.demo = false,
  });

  final String id;
  final DateTime time;
  final String sender;
  final String message;
  final String transport;
  final bool mine;
  final bool demo;
}

class PimpoController extends ChangeNotifier {
  PimpoController(this.prefs);

  static const String _kProfile = 'pimpo_profile_v1';
  static const String _kPulse = 'pimpo_pulse_v1';
  static const String _kCircles = 'pimpo_circles_v1';
  static const String _kSwaps = 'pimpo_swaps_v1';
  static const String _kSos = 'pimpo_sos_v1';
  static const String _kStories = 'pimpo_stories_v1';
  static const String _kShowDemo = 'pimpo_show_demo';
  static const String _kOfflineMesh = 'pimpo_offline_mesh';
  static const String _kLocation = 'pimpo_location_v1';
  static const String _kWaveCooldowns = 'pimpo_wave_cooldowns_v1';
  static const String _kContacts = 'pimpo_contacts_v1';
  static const String _kOutbox = 'pimpo_outbox_v1';
  static const String _kShowOnRadar = 'pimpo_show_on_radar_v1';
  static const String _kRadarRadius = 'pimpo_radar_radius_v1';
  static const String _kAwaitingVerification = 'pimpo_awaiting_verification_v1';
  static const String _kPendingEmail = 'pimpo_pending_email_v1';
  static const String _kPendingSignup = 'pimpo_pending_signup_v1';
  static const String _kFriendRequests = 'pimpo_friend_requests_v1';
  static const String _kPresenceMode = 'pimpo_presence_mode_v1';
  static const String _kActivity = 'pimpo_activity_v1';
  static const String _kBackgroundScan = 'pimpo_background_scan_v1';
  static const String _kSignupLogPending = 'pimpo_signup_log_pending_v1';
  static const String _kVibeNotes = 'pimpo_vibe_notes_v1';
  static const String _kHangoutDrops = 'pimpo_hangout_drops_v1';
  static const String _kAdminMode = 'pimpo_admin_mode_v1';
  static const String _kPermissionsComplete = 'pimpo_permissions_complete_v1';
  static const String _kAutoSaveMedia = 'pimpo_auto_save_media_v1';
  static const String _kDailyDate = 'pimpo_daily_date_v1';
  static const String _kDailyActive = 'pimpo_daily_active_v1';
  static const String _kDailyListen = 'pimpo_daily_listen_v1';
  static const String _kStreakDays = 'pimpo_streak_days_v1';
  static const String _kBroadcastsUnsubscribed = 'v1_broadcasts_unsubscribed';

  final SharedPreferences prefs;
  late MeshIdentity identity;
  late MeshEngine engine;
  late PimpoCryptoBridge crypto;

  bool _disposed = false;
  Timer? _tickTimer;
  Timer? _agentTimer;
  Timer? _healthTimer;
  Timer? _updateTimer;
  Timer? _presenceTimer;
  Timer? _leaderboardTimer;
  Timer? _scanTimer;
  Timer? _bgPollTimer;
  Timer? _radarSyncTimer;
  bool _radarBgSyncInFlight = false;
  bool _bgPollRunning = false;
  int _tickCount = 0;
  final List<Timer> _sosTimers = <Timer>[];
  final Map<String, Timer> _deliveryTimers = <String, Timer>{};
  final Map<String, void Function(int hops, String transport)> _deliveryWaiters =
      <String, void Function(int hops, String transport)>{};
  final Map<String, int> _huddleSpeakerIndex = <String, int>{};
  final Map<String, int> _huddleTurns = <String, int>{};
  bool _engineStarted = false;
  int _agentSeq = 0;

  ThemeMode themeMode = ThemeMode.light;
  int tabIndex = 0;
  bool _adminMode = false;
  bool _permissionsComplete = false;
  String? _autoUpdateTagAttempted;

  static const Set<String> _demoPulseIds = <String>{
    'pulse-water',
    'pulse-road',
    'pulse-hall',
    'pulse-ride',
    'pulse-lora',
  };
  static const Set<String> _demoThreadIds = <String>{
    'room-relief',
    'room-market',
    'direct-meera',
    'direct-kabir',
    'direct-zoya',
    'bc-civic',
  };
  static const Set<String> _demoStoryIds = <String>{
    'story-water',
    'story-road',
    'story-hall',
    'story-ride',
    'story-lora',
  };
  static const Set<String> _demoSwapIds = <String>{
    'swap-drill',
    'swap-tomato',
    'swap-ride9',
    'swap-solder',
    'swap-auto',
    'swap-loaf',
    'swap-lantern',
  };

  // Profile
  String handle = '';
  bool showDemo = false;
  bool offlineMeshMode = false;
  double? myLat;
  double? myLng;
  String myArea = '';
  bool _ollamaChecked = false;
  bool ollamaAvailable = false;
  String? _ollamaModel;
  String accountEmail = '';
  String _cachedOwnStatus = 'approved';
  bool _accountSyncing = false;
  bool bootFailed = false;
  bool _bootRetrying = false;
  bool _fetchingProfiles = false;
  bool _flushingOutbox = false;
  bool _ensuringOwnProfile = false;
  bool _fetchingAdminProfiles = false;
  Future<void>? _adminFetchFuture;
  bool _initialCloudFetchDone = false;
  bool _ownCloudRowLoaded = false;

  /// User-facing error from the last attempt to create/sync the signed-in
  /// user's `public.profiles` row. Only real profile-row failures set this.
  String? profileSyncError;
  bool profileSyncing = false;

  /// Hide the banner during the initial startup fetch race and only surface
  /// genuine profile persistence failures afterwards.
  bool get showProfileSyncBanner =>
      profileSyncError != null && _initialCloudFetchDone && !_accountSyncing;

  /// Admin dashboard fetch state.
  bool adminLoading = false;
  String? adminError;
  String? adminActionError;

  // v0.7.0 presence, notifications, activity, background scan & approvals.
  String _presenceMode = 'online';
  bool _broadcastsUnsubscribed = false;
  String? deleteAccountError;
  bool deleteAccountBusy = false;
  bool backgroundScanEnabled = false;
  bool autoSaveMedia = false;
  DateTime? lastBackgroundScanAt;
  final List<ActivityItem> activityFeed = <ActivityItem>[];
  final List<ActivityLogEntry> activityLogs = <ActivityLogEntry>[];
  bool activityLogsLoading = false;
  String? activityLogsError;
  final List<String> _approvalQueue = <String>[];
  final Set<String> _reviewLaterIds = <String>{};
  final Set<String> _approvalNotifiedIds = <String>{};
  final Set<String> _radarPingSeen = <String>{};

  final Map<String, Contact> contacts = <String, Contact>{};
  final List<Map<String, dynamic>> _outbox = <Map<String, dynamic>>[];
  String? lastSyncError;
  double fontScale = 1.0;
  static const String _kFontScale = 'pimpo_font_scale_v1';
  String installedVersion = appVersion;
  UpdateInfo? availableUpdate;
  bool updateChecking = false;
  bool updateChecked = false;
  String? updateMessage;
  bool updateDialogPending = false;
  bool updateDownloading = false;
  double updateDownloadProgress = 0;
  String? updateDownloadMessage;
  DateTime? _updateSnoozeUntil;

  // Daily time-spent tracker (leaderboard).
  String _dailyDate = '';
  int dailyActiveSec = 0;
  int dailyListenSec = 0;
  int streakDays = 0;
  bool _chillAudioPlaying = false;
  bool _appForeground = true;

  // Radar
  bool showOnRadar = false;
  double radarRadiusKm = 0;
  String? radarSyncError;
  bool radarLocating = false;
  double? myAccuracy;
  DateTime? myLocationUpdatedAt;
  bool _radarTabActive = false;
  StreamSubscription<Position>? _positionStreamSub;
  DateTime? _lastRadarPushAt;
  double? _lastRadarPushLat;
  double? _lastRadarPushLng;
  bool _radarPushInFlight = false;

  // Auth verification
  bool awaitingVerification = false;
  String pendingVerificationEmail = '';

  // Backup
  BackupStatus? _backupStatus;
  BackupStatus? get backupStatus => _backupStatus;
  bool get backupWarningActive => _backupStatus?.warning ?? false;

  // Social graph
  final List<FriendRequest> friendRequests = <FriendRequest>[];
  final List<AppReport> reports = <AppReport>[];

  // Pulse
  bool pulseDigest = false;
  final List<PulseStory> stories = <PulseStory>[];
  final List<PulsePost> pulsePosts = <PulsePost>[];
  final List<VibeNote> vibeNotes = <VibeNote>[];
  final List<HangoutDrop> hangoutDrops = <HangoutDrop>[];
  final List<MusicTrack> musicTracks = <MusicTrack>[];
  final Map<String, DateTime> _waveCooldowns = <String, DateTime>{};
  final Set<String> _adminNotificationIds = <String>{};

  // Home deep-link focus (v0.9.5).
  String? homeFocusPostId;
  String? homeFocusDropId;
  int homeFocusTick = 0;
  String? lastMaintenanceMessage;

  // Circles
  int circleTab = 0;
  final Map<int, String> _activeThreadByTab = <int, String>{};
  final List<CircleThread> threads = <CircleThread>[];

  // Huddles
  int selectedHuddleIndex = 0;
  bool openMic = false;
  final List<HuddleRoom> huddleRooms = <HuddleRoom>[];
  final Map<String, List<HuddleLine>> huddleTranscripts = <String, List<HuddleLine>>{};

  // Swap
  int swapTab = 0;
  final List<SwapListing> swapListings = <SwapListing>[];
  bool instantMatchConnected = false;

  // Agent
  bool agentThinking = false;
  final List<AgentMessage> agentMessages = <AgentMessage>[];
  final Map<String, AgentDraft> agentDrafts = <String, AgentDraft>{};

  // Radar
  final List<MeshPeer> demoPeers = <MeshPeer>[];

  // Incoming swap requests keyed by listing id.
  final Map<String, String> incomingSwapRequests = <String, String>{};

  // SOS
  SosCategory? activeSosCategory;
  DateTime? sosActivatedAt;
  String? activeSosId;
  String sosNote = '';
  final List<SosLogEntry> sosLogs = <SosLogEntry>[];

  // Discovered real users loaded from Supabase profiles / mesh.
  final Map<String, UserProfile> profiles = <String, UserProfile>{};

  bool get isDarkMode => themeMode == ThemeMode.dark;
  bool get hasActiveSos => activeSosCategory != null;

  String get deviceName {
    try {
      final String host = Platform.localHostname.trim();
      if (host.isNotEmpty) return host.length > 80 ? host.substring(0, 80) : host;
    } catch (_) {}
    return '${Platform.operatingSystem} device';
  }

  String get deviceOs {
    try {
      final String full = '${Platform.operatingSystem} ${Platform.operatingSystemVersion}'.trim();
      return full.length > 120 ? full.substring(0, 120) : full;
    } catch (_) {
      return Platform.operatingSystem;
    }
  }

  bool get isEmailConfirmed => SupabaseService.emailConfirmed;

  String get authUserId => SupabaseService.currentUserId ?? '';
  bool get isLoggedIn => authUserId.isNotEmpty;
  String get selfId => isLoggedIn ? authUserId : identity.id;
  UserProfile? get myProfile => profiles[selfId];
  bool get isAdmin => myProfile?.isAdmin ?? false;

  bool isBlocked(String userId) {
    final String id = userId.trim();
    if (id.isEmpty) return false;
    return profiles[selfId]?.blockedIds.contains(id) ?? false;
  }

  List<UserProfile> get blockedProfiles {
    final List<String> ids = profiles[selfId]?.blockedIds ?? const <String>[];
    if (ids.isEmpty) return const <UserProfile>[];
    return ids.map((String id) {
      return profiles[id] ??
          UserProfile(
            id: id,
            handle: '',
            displayName: 'Blocked neighbour',
          );
    }).toList(growable: false);
  }

  /// @1vi Admin Switch — only effective while `is_admin == true`.
  bool get adminMode => isAdmin && _adminMode;
  bool get permissionsComplete => _permissionsComplete;
  List<PulseStory> get activeStories => stories
      .where((PulseStory s) =>
          !isBlocked(s.authorId) && (s.expiresAt == null || s.expiresAt!.isAfter(DateTime.now())))
      .toList(growable: false);
  List<VibeNote> get activeVibeNotes =>
      vibeNotes.where((VibeNote n) => !n.isExpired && !isBlocked(n.authorId)).toList(growable: false);
  Set<String> get connectedFriendIds {
    final String me = selfId.trim().toLowerCase();
    final Set<String> ids = <String>{me};
    for (final FriendRequest req in friendRequests) {
      if (req.status != 'accepted') continue;
      final String a = req.fromUserId.trim().toLowerCase();
      final String b = req.toUserId.trim().toLowerCase();
      if (a == me && b.isNotEmpty && b != a) ids.add(b);
      if (b == me && a.isNotEmpty && a != b) ids.add(a);
    }
    for (final CircleThread thread in threads) {
      if (thread.kind != CircleKind.direct) continue;
      final String peer = (thread.peerId ?? '').trim().toLowerCase();
      if (peer.isNotEmpty && peer != me) ids.add(peer);
      for (final CircleMessage message in thread.messages) {
        final String sender = message.senderId.trim().toLowerCase();
        if (sender.isNotEmpty && sender != me) ids.add(sender);
      }
    }
    ids.remove('');
    return ids;
  }

  List<UserProfile> get connectedFriends {
    final Set<String> ids = Set<String>.from(connectedFriendIds)..remove(selfId.trim().toLowerCase());
    final List<UserProfile> list = profiles.values
        .where((UserProfile p) => ids.contains(p.id.trim().toLowerCase()) && p.isApproved)
        .toList();
    list.sort((UserProfile a, UserProfile b) => a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()));
    return list;
  }

  bool _canSeeSocialAuthor(String authorId) {
    final String id = authorId.trim().toLowerCase();
    return id.isNotEmpty && connectedFriendIds.contains(id);
  }
  List<PulseStory> get friendStories =>
      activeStories.where((PulseStory s) => _canSeeSocialAuthor(s.authorId)).toList(growable: false);
  List<VibeNote> get friendVibeNotes =>
      activeVibeNotes.where((VibeNote n) => _canSeeSocialAuthor(n.authorId)).toList(growable: false);
  List<HangoutDrop> get activeHangoutDrops =>
      hangoutDrops.where((HangoutDrop d) => !d.isExpired).toList(growable: false);
  List<UserProfile> get reviewLaterProfiles =>
      pendingProfiles.where((UserProfile p) => _reviewLaterIds.contains(p.id)).toList(growable: false);
  bool isReviewLater(String userId) => _reviewLaterIds.contains(userId);
  bool isInHangout(String dropId) {
    for (final HangoutDrop drop in hangoutDrops) {
      if (drop.id == dropId) return drop.hasAttendee(selfId);
    }
    return false;
  }
  bool hasWaved(String userId) => waveCooldownRemaining(userId) > 0;

  int waveCooldownRemaining(String userId) {
    final DateTime? at = _waveCooldowns[userId];
    if (at == null) return 0;
    final int ms = 60000 - DateTime.now().difference(at).inMilliseconds;
    if (ms <= 0) return 0;
    return (ms / 1000).ceil();
  }

  bool get hasWaveCooldowns {
    final DateTime now = DateTime.now();
    return _waveCooldowns.values.any((DateTime at) => now.difference(at).inMilliseconds < 60000);
  }

  void setAdminMode(bool value) {
    if (!isAdmin || _adminMode == value) return;
    _adminMode = value;
    unawaited(prefs.setBool(_kAdminMode, value));
    _notify();
  }

  void completePermissions() {
    if (_permissionsComplete) return;
    _permissionsComplete = true;
    unawaited(prefs.setBool(_kPermissionsComplete, true));
    if (isLoggedIn && showOnRadar) {
      _startRadarSyncTimer(immediate: true);
      if (_radarTabActive) unawaited(_startRadarPositionStream());
    }
    _notify();
  }

  /// Continuous background outbox/presence hook driven by the app lifecycle:
  /// resuming reconnects presence + flushes queued writes; backgrounding marks
  /// the user as Away (hollow Jade ring) while keeping queued sync intact.
  void onAppLifecycleChanged(AppLifecycleState state) {
    if (_disposed) return;
    if (state == AppLifecycleState.resumed) {
      _appForeground = true;
      NotificationEngine.instance.setForeground(true);
      _rollDailyDateIfNeeded();
      _stopBackgroundPoll();
      unawaited(NotificationService.showSyncActive(false));
      unawaited(SupabaseService.refreshRealtimeAuth());
      SupabaseService.ensureRealtimeConnected();
      SupabaseService.resubscribeRealtime();
      unawaited(NotificationEngine.instance.resyncNow());
      final UserProfile? own = profiles[selfId];
      if (own != null) {
        own.realOnline = true;
        own.realLastSeen = DateTime.now();
        _persistOwnProfile();
      }
      if (isLoggedIn) {
        unawaited(_heartbeatPresence());
        unawaited(_syncFromCloud());
      }
      unawaited(_flushOutbox());
      unawaited(checkForUpdates(silent: true));
      if (isLoggedIn && showOnRadar) _startRadarSyncTimer(immediate: true);
      if (_radarTabActive && showOnRadar) unawaited(_startRadarPositionStream());
      _notify();
      return;
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _appForeground = false;
      NotificationEngine.instance.setForeground(false);
      _rollDailyDateIfNeeded();
      unawaited(_stopRadarPositionStream());
      unawaited(NotificationService.showSyncActive(true));
      final UserProfile? own = profiles[selfId];
      if (own != null) {
        own.realOnline = false;
        _persistOwnProfile();
      }
      if (isLoggedIn) {
        unawaited(_syncPresenceToCloud(online: false));
        _startBackgroundPoll();
      }
      unawaited(_flushOutbox());
      _notify();
    }
  }

  void _startBackgroundPoll() {
    if (_disposed || !isLoggedIn) return;
    _bgPollTimer?.cancel();
    _bgPollTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!_disposed) unawaited(_runBackgroundPoll());
    });
  }

  void _stopBackgroundPoll() {
    _bgPollTimer?.cancel();
    _bgPollTimer = null;
  }

  /// v0.9.5: 15s background fallback poll. Reconnects Realtime and pulls new
  /// messages, waves, call signals and admin notifications while minimized.
  Future<void> _runBackgroundPoll() async {
    if (_disposed || !isLoggedIn || _bgPollRunning) return;
    _bgPollRunning = true;
    try {
      SupabaseService.ensureRealtimeConnected();
      await CallService.instance.pollSignals();
      bool changed = false;
      final List<Map<String, dynamic>> messages =
          await SupabaseService.fetchRecentMessages(limit: 120);
      if (_disposed) return;
      for (final Map<String, dynamic> row in messages.reversed) {
        if (_ingestCloudMessage(row, live: true)) changed = true;
      }
      final List<Map<String, dynamic>> waves = await SupabaseService.fetchWavesForUser(selfId);
      if (_disposed) return;
      for (final Map<String, dynamic> row in waves) {
        if (_ingestCloudWave(row, live: true)) changed = true;
      }
      final List<Map<String, dynamic>> notices =
          await SupabaseService.fetchAdminNotifications(
        userId: selfId,
        since: DateTime.now().subtract(const Duration(minutes: 2)),
      );
      if (_disposed) return;
      for (final Map<String, dynamic> row in notices.reversed) {
        if (_ingestAdminNotification(row, live: true)) changed = true;
      }
      if (changed && !_disposed) {
        _persistAll();
        _notify();
      }
    } catch (_) {
      // Best-effort background fallback; the next tick retries.
    } finally {
      _bgPollRunning = false;
    }
  }

  String get presenceMode => _presenceMode;
  bool get notificationsMuted => _presenceMode == 'dnd';
  bool get broadcastsUnsubscribed => _broadcastsUnsubscribed;
  bool get myRealOnline => myProfile?.realOnline ?? false;
  List<ActivityItem> get visibleActivityItems =>
      activityFeed.where((ActivityItem item) => !item.resolved).toList(growable: false);
  bool get accountSyncing => _accountSyncing;
  int get outboxCount => _outbox.length;
  bool get hasUpdate => availableUpdate != null;

  bool isFriend(String userId) {
    if (userId.isEmpty || userId == selfId) return false;
    for (final FriendRequest req in friendRequests) {
      if (req.status != 'accepted') continue;
      if ((req.fromUserId == selfId && req.toUserId == userId) ||
          (req.toUserId == selfId && req.fromUserId == userId)) {
        return true;
      }
    }
    return false;
  }

  bool hasPendingOutgoingTo(String userId) {
    for (final FriendRequest req in friendRequests) {
      if (req.status == 'pending' && req.fromUserId == selfId && req.toUserId == userId) return true;
    }
    return false;
  }

  bool hasPendingIncomingFrom(String userId) {
    for (final FriendRequest req in friendRequests) {
      if (req.status == 'pending' && req.toUserId == selfId && req.fromUserId == userId) return true;
    }
    return false;
  }

  FriendRequest? latestRequestWith(String userId) {
    FriendRequest? best;
    for (final FriendRequest req in friendRequests) {
      final bool match = (req.fromUserId == selfId && req.toUserId == userId) ||
          (req.toUserId == selfId && req.fromUserId == userId);
      if (!match) continue;
      if (best == null || req.createdAt.isAfter(best.createdAt)) best = req;
    }
    return best;
  }

  List<FriendRequest> get incomingRequests {
    final List<FriendRequest> list = friendRequests
        .where((FriendRequest r) => r.status == 'pending' && r.toUserId == selfId)
        .toList();
    list.sort((FriendRequest a, FriendRequest b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  List<FriendRequest> get outgoingRequests {
    final List<FriendRequest> list = friendRequests
        .where((FriendRequest r) => r.status == 'pending' && r.fromUserId == selfId)
        .toList();
    list.sort((FriendRequest a, FriendRequest b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  List<UserProfile> get friends {
    final List<UserProfile> list = approvedProfiles.where((UserProfile p) => isFriend(p.id)).toList();
    list.sort((UserProfile a, UserProfile b) => a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()));
    return list;
  }

  bool canMessageThread(CircleThread thread) {
    if (thread.kind != CircleKind.direct) return true;
    final String peer = thread.peerId ?? '';
    return peer.isNotEmpty && isFriend(peer);
  }

  List<UserProfile> get adminUsers {
    final List<UserProfile> list = profiles.values
        .where((UserProfile p) => p.id != selfId && p.id != identity.id)
        .toList();
    list.sort((UserProfile a, UserProfile b) {
      final int rankA = a.isPending ? 0 : (a.isApproved ? 1 : 2);
      final int rankB = b.isPending ? 0 : (b.isApproved ? 1 : 2);
      if (rankA != rankB) return rankA.compareTo(rankB);
      final DateTime ad = a.lastSeen ?? DateTime.fromMillisecondsSinceEpoch(0);
      final DateTime bd = b.lastSeen ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bd.compareTo(ad);
    });
    return list;
  }

  static bool _validRadarCoord(double? lat, double? lng) {
    if (lat == null || lng == null) return false;
    if (!lat.isFinite || !lng.isFinite) return false;
    if (lat.abs() < 0.000001 && lng.abs() < 0.000001) return false;
    return lat.abs() <= 90 && lng.abs() <= 180;
  }

  /// Exact WGS-84 distance in meters via Geolocator.distanceBetween.
  double? distanceMetersTo(UserProfile p) {
    if (!_validRadarCoord(myLat, myLng) || !_validRadarCoord(p.lat, p.lng)) return null;
    return Geolocator.distanceBetween(myLat!, myLng!, p.lat!, p.lng!);
  }

  double? distanceKmTo(UserProfile p) {
    final double? meters = distanceMetersTo(p);
    return meters == null ? null : meters / 1000.0;
  }

  /// True WGS-84 bearing in degrees clockwise from north (0..360).
  double? bearingDegreesTo(UserProfile p) {
    if (!_validRadarCoord(myLat, myLng) || !_validRadarCoord(p.lat, p.lng)) return null;
    final double deg = Geolocator.bearingBetween(myLat!, myLng!, p.lat!, p.lng!);
    if (!deg.isFinite) return null;
    return (deg + 360.0) % 360.0;
  }

  /// v0.9.6: ALL GPS-active users (radar_visible != false, valid non-zero
  /// coordinates) sorted strictly closest -> farthest by exact meters.
  List<UserProfile> get radarProfiles {
    final List<String> myGhosted = profiles[selfId]?.ghostedIds ?? const <String>[];
    final List<UserProfile> list = profiles.values.where((UserProfile p) {
      if (p.id == selfId || p.id == identity.id) return false;
      if (isBlocked(p.id)) return false;
      if (p.locationPrecision == 'hidden') return false;
      if (myGhosted.contains(p.id) || p.ghostedIds.contains(selfId)) return false;
      if (!_validRadarCoord(p.lat, p.lng)) return false;
      return true;
    }).toList();
    list.sort((UserProfile a, UserProfile b) {
      final double? da = distanceMetersTo(a);
      final double? db = distanceMetersTo(b);
      if (da != null && db != null) return da.compareTo(db);
      if (da != null) return -1;
      if (db != null) return 1;
      return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
    });
    return list;
  }

  /// v0.9.6: every remaining user (location off / radar hidden / no GPS yet).
  List<UserProfile> get otherRadarProfiles {
    final Set<String> located = radarProfiles.map((UserProfile p) => p.id).toSet();
    final List<String> myGhosted = profiles[selfId]?.ghostedIds ?? const <String>[];
    final List<UserProfile> list = profiles.values.where((UserProfile p) {
      if (p.id == selfId || p.id == identity.id) return false;
      if (isBlocked(p.id)) return false;
      if (p.locationPrecision == 'hidden') return false;
      if (myGhosted.contains(p.id) || p.ghostedIds.contains(selfId)) return false;
      return !located.contains(p.id);
    }).toList();
    list.sort((UserProfile a, UserProfile b) =>
        a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()));
    return list;
  }

  double radarAngleFor(UserProfile profile) {
    final double? bearing = bearingDegreesTo(profile);
    if (bearing == null) return _seedAngle(profile.id);
    return bearing * math.pi / 180.0;
  }

  String get pendingSignupEmail => pendingVerificationEmail;

  String get accountStatus {
    if (!isLoggedIn) return 'signed_out';
    final UserProfile? own = profiles[selfId];
    if (own == null) {
      final String cached = _cachedOwnStatus.trim().toLowerCase();
      if (cached == 'pending' || cached == 'rejected' || cached == 'approved') return cached;
      return 'pending';
    }
    final String value = own.status.trim().toLowerCase();
    if (value == 'pending' || value == 'rejected' || value == 'approved') return value;
    return 'approved';
  }

  List<UserProfile> get pendingProfiles {
    final List<UserProfile> list = profiles.values
        .where((UserProfile p) => p.id != selfId && p.id != identity.id && p.isPending)
        .toList();
    list.sort((UserProfile a, UserProfile b) {
      final DateTime ad = a.lastSeen ?? DateTime.fromMillisecondsSinceEpoch(0);
      final DateTime bd = b.lastSeen ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bd.compareTo(ad);
    });
    return list;
  }

  List<UserProfile> get approvedProfiles {
    final List<UserProfile> list = profiles.values
        .where((UserProfile p) =>
            p.id != selfId &&
            p.id != identity.id &&
            p.isApproved &&
            p.handle.isNotEmpty &&
            (isAdmin || !p.isPresenceOffline))
        .toList();
    list.sort((UserProfile a, UserProfile b) => a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()));
    return list;
  }

  List<UserProfile> searchApprovedProfiles(String rawQuery) {
    final String query = rawQuery.trim().toLowerCase().replaceFirst(RegExp(r'^@+'), '');
    if (query.isEmpty) return const <UserProfile>[];
    return approvedProfiles.where((UserProfile p) {
      return p.handle.toLowerCase().contains(query) ||
          p.displayName.toLowerCase().contains(query) ||
          p.area.toLowerCase().contains(query);
    }).toList();
  }

  String get displayName => identity.name;
  String get handleLabel => handle.isEmpty ? '' : '@$handle';
  bool get hasCustomProfile => handle.isNotEmpty;
  bool get internetActive => engine.internetActive;
  bool get offlineMeshActive => offlineMeshMode && engine.meshActive;
  bool get cloudSyncOnline => SupabaseService.online;
  List<SosLogEntry> get visibleSosLogs =>
      showDemo ? List<SosLogEntry>.unmodifiable(sosLogs) : sosLogs.where((SosLogEntry e) => !e.demo).toList();

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  bool _isHiddenThreadFor(String peerId, String roomId) {
    final Set<String> hidden = <String>{
      ...V1SafetyService.instance.hiddenChats,
      ...?profiles[selfId]?.hiddenChatIds,
    };
    if (hidden.isEmpty) return false;
    final String peer = peerId.trim();
    final String room = roomId.trim();
    final List<String> keys = <String>[
      room,
      if (peer.isNotEmpty) 'direct-$peer',
      if (peer.isNotEmpty && peer != selfId) _directRoomId(selfId, peer),
    ];
    return keys.any((String key) => key.isNotEmpty && hidden.contains(key));
  }

  Future<void> _startNotificationEngine() async {
    if (!isLoggedIn) return;
    final NotificationEngine engine = NotificationEngine.instance;
    engine.resolveHandle = (String id) =>
        profiles[id]?.handle ?? (id == selfId ? handle : '');
    engine.resolveName = (String id) =>
        profiles[id]?.displayName ?? (id == selfId ? identity.name : '');
    engine.isBlockedUser = isBlocked;
    engine.isHiddenThread = _isHiddenThreadFor;
    engine.isBroadcastsUnsubscribed = () =>
        _broadcastsUnsubscribed || (profiles[selfId]?.broadcastsUnsubscribed ?? false);
    engine.isHangoutMember = (String hangoutId) {
      for (final HangoutDrop drop in hangoutDrops) {
        if (drop.id == hangoutId) {
          return drop.authorId == selfId || drop.hasAttendee(selfId);
        }
      }
      return true;
    };
    await engine.start(
      userId: selfId,
      displayName: identity.name,
      handle: handle,
      foreground: _appForeground,
    );
  }

  Future<void> init() async {
    await MediaStorageService.init(prefs);
    themeMode = prefs.getString('pimpo_theme_mode') == 'dark' ? ThemeMode.dark : ThemeMode.light;
    fontScale = (prefs.getDouble(_kFontScale) ?? 1.0).clamp(0.85, 1.25).toDouble();
    _adminMode = prefs.getBool(_kAdminMode) ?? false;
    _permissionsComplete = prefs.getBool(_kPermissionsComplete) ?? false;
    showDemo = false;
    offlineMeshMode = prefs.getBool(_kOfflineMesh) ?? false;
    showOnRadar = prefs.getBool(_kShowOnRadar) ?? true;
    radarRadiusKm = (prefs.getDouble(_kRadarRadius) ?? 0).clamp(0.0, 50.0).toDouble();
    awaitingVerification = prefs.getBool(_kAwaitingVerification) ?? false;
    pendingVerificationEmail = prefs.getString(_kPendingEmail) ?? '';
    _presenceMode = pimpoNormalizePresenceMode(prefs.getString(_kPresenceMode));
    _broadcastsUnsubscribed = prefs.getBool(_kBroadcastsUnsubscribed) ?? false;
    NotificationService.setDnd(notificationsMuted);
    backgroundScanEnabled = prefs.getBool(_kBackgroundScan) ?? false;
    autoSaveMedia = prefs.getBool(_kAutoSaveMedia) ?? false;
    _loadDailyStats();
    installedVersion = await UpdateChecker.installedVersion();
    _loadActivity();
    _loadWaveCooldowns();
    await BackupService.ensureFirstRun(prefs);
    _backupStatus = BackupService.statusFor(prefs);
    _loadStoredLocation();
    _loadContacts();
    _loadOutbox();
    _loadFriendRequests();
    identity = await MeshIdentity.loadOrCreate(prefs);
    crypto = await LocalSoftwareCryptoBridge.loadOrCreate(prefs, preferredNodeId: identity.id);
    if (crypto.nodeId != identity.id) {
      identity = MeshIdentity(
        id: crypto.nodeId,
        name: identity.name,
        device: identity.device,
        createdAt: identity.createdAt,
      );
      await prefs.setString(MeshIdentity.prefsKey, jsonEncode(identity.toJson()));
    }
    accountEmail = SupabaseService.currentUser?.email ?? '';
    if (accountEmail.isEmpty && pendingVerificationEmail.isNotEmpty) accountEmail = pendingVerificationEmail;
    if (isLoggedIn && !SupabaseService.emailConfirmed) {
      await SupabaseService.signOut();
      awaitingVerification = true;
      await prefs.setBool(_kAwaitingVerification, true);
    }
    _loadProfile();
    _accountSyncing = isLoggedIn;
    engine = MeshEngine(
      prefs: prefs,
      identity: identity,
      crypto: crypto,
      onPacket: _onMeshPacket,
      onDelivered: _onPacketDelivered,
      onChanged: _onEngineChanged,
    );
    _restoreStories();
    _restoreVibeNotes();
    _restoreHangoutDrops();
    _restorePulse();
    _restoreCircles();
    _restoreSwaps();
    _restoreSos();
    _applyDemoContent();
    _syncActiveThreadTabs();
    final UserProfile? loadedOwn = profiles[selfId];
    profiles[selfId] = UserProfile(
      id: selfId,
      handle: handle,
      displayName: identity.name,
      bio: loadedOwn?.bio ?? '',
      publicKey: crypto.publicKey,
      lastSeen: DateTime.now(),
      lat: myLat,
      lng: myLng,
      area: myArea,
      status: loadedOwn?.status ?? (accountStatus == 'signed_out' ? 'approved' : accountStatus),
      isAdmin: loadedOwn?.isAdmin ?? false,
      statusText: loadedOwn?.statusText ?? '',
      accentColor: loadedOwn?.accentColor ?? '',
      interests: loadedOwn?.interests ?? const <String>[],
      avatarBase64: '',
      avatarUrl: loadedOwn?.avatarUrl ?? '',
      deviceName: deviceName,
      deviceOs: deviceOs,
      appVersion: appVersion,
      showOnRadar: showOnRadar,
      emailConfirmed: loadedOwn?.emailConfirmed ?? true,
      presenceMode: _presenceMode,
      realOnline: true,
      realLastSeen: DateTime.now(),
      email: loadedOwn?.email ?? (isLoggedIn ? accountEmail : ''),
      nowPlaying: loadedOwn?.nowPlaying ?? '',
      nowPlayingUrl: loadedOwn?.nowPlayingUrl ?? '',
      dailyActiveSec: dailyActiveSec,
      dailyListenSec: dailyListenSec,
      streakDays: streakDays,
      anthemJson: loadedOwn?.anthemJson,
      badges: loadedOwn?.badges ?? const <String>[],
      ghostedIds: loadedOwn?.ghostedIds ?? const <String>[],
      hiddenChatIds: loadedOwn?.hiddenChatIds ?? const <String>[],
      blockedIds: loadedOwn?.blockedIds ?? const <String>[],
      locationPrecision: loadedOwn?.locationPrecision ?? 'exact',
      broadcastsUnsubscribed: loadedOwn?.broadcastsUnsubscribed ?? _broadcastsUnsubscribed,
      consentPrefs: loadedOwn?.consentPrefs ?? <String, dynamic>{},
    );
    if (selfId != identity.id) profiles.remove(identity.id);
    SupabaseService.onStatusChanged = (bool online) {
      if (_disposed) return;
      if (online) unawaited(_flushOutbox());
      _notify();
    };
    _tickTimer = Timer.periodic(const Duration(seconds: 1), _onTick);
    _healthTimer = Timer.periodic(const Duration(seconds: 30), (_) async {
      final bool online = await SupabaseService.pingHealth();
      if (online && !_disposed && _outbox.isNotEmpty) unawaited(_flushOutbox());
    });
    _updateTimer = Timer.periodic(const Duration(minutes: 2), (_) {
      if (!_disposed) unawaited(checkForUpdates(silent: true));
    });
    _startPresenceTimer();
    _startLeaderboardTimer();
    _startRadarSyncTimer();
    if (backgroundScanEnabled) _startBackgroundScan();
    unawaited(SupabaseService.pingHealth());

    // Cache-first instant boot: when a verified own profile is cached for the
    // signed-in account, enter the shell immediately and refresh silently.
    bool restoredFromCache = false;
    if (isLoggedIn) {
      final Map<String, dynamic>? cached = await ProfileCacheService.load();
      if (cached != null && _str(cached['id']).trim() == selfId) {
        restoredFromCache = _mergeProfileRow(cached);
        if (restoredFromCache) _ownCloudRowLoaded = true;
      }
    }
    if (restoredFromCache) {
      _initialCloudFetchDone = true;
      _accountSyncing = false;
      bootFailed = false;
      if (!_disposed) _notify();
      unawaited(_finishCloudBoot().catchError((Object _) {}));
    } else {
      try {
        await _finishCloudBoot().timeout(const Duration(seconds: 5));
      } catch (_) {
        if (isLoggedIn && !_ownCloudRowLoaded) bootFailed = true;
      } finally {
        _accountSyncing = false;
        if (!_disposed) _notify();
      }
    }
    if (isLoggedIn) unawaited(_startNotificationEngine());
  }

  /// Runs the cloud-dependent part of boot. Safe to retry from the error card.
  Future<void> _finishCloudBoot() async {
    if (_disposed) return;
    await _syncFromCloud();
    if (_disposed) return;
    if (isLoggedIn && !_ownCloudRowLoaded) {
      await _ensureOwnCloudProfile();
    }
    if (_disposed) return;
    _initialCloudFetchDone = true;
    _accountSyncing = false;
    bootFailed = false;
    _notify();
    unawaited(_flushOutbox());
    unawaited(checkForUpdates(silent: true));
    if (isLoggedIn && hasCustomProfile) {
      unawaited(_syncProfileToCloud());
    }
    if (isLoggedIn) unawaited(_updateDeviceInfoInCloud());
    if (showOnRadar) {
      Timer(const Duration(milliseconds: 800), () {
        if (!_disposed) unawaited(_requestLocationAndSync());
      });
    }
    unawaited(_flushPendingSignupLog());
    unawaited(_heartbeatPresence());
    _startRadarSyncTimer();
    _syncRadarPingSeen();
    _applyScanNotification();
    if (isAdmin) unawaited(refreshAdminUsers());
    if (isLoggedIn) unawaited(_startNotificationEngine());
  }

  /// Retry button on the boot error card: re-runs the cloud profile check with
  /// the same 5 second hard ceiling so it can never hang.
  Future<void> retryBoot() async {
    if (_disposed || _bootRetrying) return;
    _bootRetrying = true;
    bootFailed = false;
    _accountSyncing = isLoggedIn;
    _notify();
    try {
      await _finishCloudBoot().timeout(const Duration(seconds: 5));
    } catch (_) {
      if (isLoggedIn && !_ownCloudRowLoaded) bootFailed = true;
    } finally {
      _bootRetrying = false;
      _accountSyncing = false;
      if (!_disposed) _notify();
    }
  }

  void _syncActiveThreadTabs() {
    _activeThreadByTab.removeWhere((int _, String id) => threadById(id) == null);
    for (final int tab in <int>[0, 1]) {
      final List<CircleThread> list = threadsForTab(tab);
      final String? existingId = _activeThreadByTab[tab];
      if (existingId != null && list.any((CircleThread t) => t.id == existingId)) continue;
      if (list.isNotEmpty) {
        _activeThreadByTab[tab] = list.first.id;
      } else {
        _activeThreadByTab.remove(tab);
      }
    }
  }

  void _applyDemoContent() {
    pulsePosts.removeWhere((PulsePost p) => _demoPulseIds.contains(p.id));
    threads.removeWhere((CircleThread t) => _demoThreadIds.contains(t.id));
    swapListings.removeWhere((SwapListing l) => _demoSwapIds.contains(l.id));
    stories.removeWhere((PulseStory s) => s.demo || _demoStoryIds.contains(s.id));
    _seedCoreRooms();
    _activeThreadByTab.removeWhere((int _, String id) => threadById(id) == null);
    for (final int tab in <int>[0, 1]) {
      if (_activeThreadByTab[tab] != null) continue;
      final List<CircleThread> list = threadsForTab(tab);
      if (list.isNotEmpty) _activeThreadByTab[tab] = list.first.id;
    }
    _syncFriendThreads();
  }

  void _seedCoreRooms() {
    void ensure(String id, String title, String subtitle, CircleKind kind, int members) {
      final CircleThread? existing = threadById(id);
      if (existing != null) {
        if (existing.messages.isEmpty && existing.subtitle.contains('Cloud sync')) {
          existing.subtitle = subtitle;
        }
        return;
      }
      threads.add(
        CircleThread(
          id: id,
          title: title,
          subtitle: subtitle,
          kind: kind,
          members: members,
        ),
      );
    }

    ensure('room-community', 'Community Square', '', CircleKind.room, 1);
    ensure('room-campus', 'Campus Circle', '', CircleKind.room, 1);
    ensure('bc-alerts', 'Riverside Alerts', '', CircleKind.broadcast, 1);
  }

  // ---------------------------------------------------------------------------
  // Supabase cloud history + realtime sync (deduped by id, safe offline)
  // ---------------------------------------------------------------------------

  Future<void> _syncFromCloud() async {
    SupabaseService.onRow = _handleCloudRow;
    final Map<String, List<Map<String, dynamic>>> data = await SupabaseService.fetchInitialData();
    if (_disposed) return;
    bool changed = false;
    bool ownRowSeen = false;
    for (final Map<String, dynamic> row in data['profiles'] ?? const <Map<String, dynamic>>[]) {
      if (_str(row['id']).trim() == selfId) ownRowSeen = true;
      if (_mergeProfileRow(row)) changed = true;
    }
    for (final Map<String, dynamic> row in data['pulse_posts'] ?? const <Map<String, dynamic>>[]) {
      if (_upsertCloudPost(row)) changed = true;
    }
    for (final Map<String, dynamic> row in data['pulse_comments'] ?? const <Map<String, dynamic>>[]) {
      if (_upsertCloudComment(row)) changed = true;
    }
    for (final Map<String, dynamic> row in data['swaps'] ?? const <Map<String, dynamic>>[]) {
      if (_upsertCloudSwap(row)) changed = true;
    }
    for (final Map<String, dynamic> row in data['circle_messages'] ?? const <Map<String, dynamic>>[]) {
      if (_ingestCloudMessage(row)) changed = true;
    }
    for (final Map<String, dynamic> row in data['sos_alerts'] ?? const <Map<String, dynamic>>[]) {
      if (_ingestCloudSos(row)) changed = true;
    }
    for (final Map<String, dynamic> row in data['stories'] ?? const <Map<String, dynamic>>[]) {
      if (_upsertCloudStory(row)) changed = true;
    }
    for (final Map<String, dynamic> row in data['rooms'] ?? const <Map<String, dynamic>>[]) {
      if (_upsertCloudRoom(row)) changed = true;
    }
    for (final Map<String, dynamic> row in data['friend_requests'] ?? const <Map<String, dynamic>>[]) {
      if (_upsertCloudFriendRequest(row)) changed = true;
    }
    for (final Map<String, dynamic> row in data['reports'] ?? const <Map<String, dynamic>>[]) {
      if (_upsertCloudReport(row)) changed = true;
    }
    for (final Map<String, dynamic> row in data['activity_logs'] ?? const <Map<String, dynamic>>[]) {
      if (_upsertCloudActivityLog(row)) changed = true;
    }
    for (final Map<String, dynamic> row in data['vibe_notes'] ?? const <Map<String, dynamic>>[]) {
      if (_upsertCloudVibeNote(row)) changed = true;
    }
    for (final Map<String, dynamic> row in data['hangout_drops'] ?? const <Map<String, dynamic>>[]) {
      if (_upsertCloudHangoutDrop(row)) changed = true;
    }
    for (final Map<String, dynamic> row in data['music_tracks'] ?? const <Map<String, dynamic>>[]) {
      if (_upsertCloudMusicTrack(row)) changed = true;
    }
    if (isLoggedIn) {
      final List<Map<String, dynamic>> notices =
          await SupabaseService.fetchAdminNotifications(userId: selfId);
      if (_disposed) return;
      for (final Map<String, dynamic> row in notices.reversed) {
        if (_ingestAdminNotification(row, live: _isRecentAdminRow(row))) changed = true;
      }
      _subscribeAdminNotifications();
      final List<Map<String, dynamic>> waves = await SupabaseService.fetchWavesForUser(selfId);
      if (_disposed) return;
      for (final Map<String, dynamic> row in waves) {
        if (_ingestCloudWave(row, live: false)) changed = true;
      }
      SupabaseService.subscribeWaves(
        userId: selfId,
        onInsert: (Map<String, dynamic> row) => _handleCloudRow('waves', row),
      );
    }
    if (isLoggedIn && !ownRowSeen && SupabaseService.online) {
      final Map<String, dynamic>? ownRow = await SupabaseService.fetchProfile(selfId);
      if (ownRow != null) {
        _ownCloudRowLoaded = true;
        if (_mergeProfileRow(ownRow)) changed = true;
        profileSyncError = null;
      }
    }
    _initialCloudFetchDone = true;
    _syncFriendThreads();
    _ensureFriendRequestActivities();
    SupabaseService.subscribeRealtime(handler: _handleCloudRow);
    _subscribeAdminNotifications();
    if (changed) {
      _persistAll();
    }
    _notify();
  }

  void _subscribeAdminNotifications() {
    if (!isLoggedIn) return;
    SupabaseService.subscribeAdminNotifications(
      userId: selfId,
      onInsert: (Map<String, dynamic> row) => _ingestAdminNotification(row, live: true),
    );
  }

  bool _isRecentAdminRow(Map<String, dynamic> row) {
    final DateTime created = row['created_at'] == null ? DateTime.now() : _cloudDate(row['created_at']);
    return created.isAfter(DateTime.now().subtract(const Duration(minutes: 2)));
  }

  bool _ingestAdminNotification(Map<String, dynamic> row, {bool live = false}) {
    final String id = _str(row['id']).trim();
    if (id.isEmpty) return false;
    final String targetType = _str(row['target_type']).trim().toLowerCase();
    final String target = _str(
      row['target_user_id'],
      _str(row['user_id'], _str(row['recipient_id'], row['target_id'])),
    ).trim().toLowerCase();
    if (target.isNotEmpty && target != selfId.trim().toLowerCase()) return false;
    final bool broadcastTargeted =
        target.isEmpty && targetType != 'radar_request' && targetType != 'direct';
    if (broadcastTargeted &&
        (_broadcastsUnsubscribed || (profiles[selfId]?.broadcastsUnsubscribed ?? false))) {
      return false;
    }
    final String activityId = 'admin_$id';
    if (!_adminNotificationIds.add(activityId)) return false;
    if (activityFeed.any((ActivityItem a) => a.id == activityId)) return false;
    final String title = _str(row['title'], 'Admin notice').trim();
    final String body = _str(
      row['body'],
      _str(row['message'], _str(row['content'], row['text'])),
    ).trim();
    final DateTime created =
        row['created_at'] == null ? DateTime.now() : _cloudDate(row['created_at']);
    final bool radarRequest = targetType == 'radar_request';
    _pushActivity(
      id: activityId,
      type: radarRequest ? 'radar_request' : 'admin_notice',
      category: 'admin',
      title: title.isEmpty ? (radarRequest ? 'Radar location requested' : 'Admin notice') : title,
      body: body,
      createdAt: created,
      targetId: id,
      notify: live,
      highPriority: true,
    );
    return true;
  }

  Future<bool> sendAdminNotification({
    required String title,
    required String body,
    String? targetUserId,
    String? targetType,
  }) async {
    if (!isAdmin) {
      adminActionError = 'Admins only.';
      _notify();
      return false;
    }
    if (title.trim().isEmpty || body.trim().isEmpty) {
      adminActionError = 'Title and message are required.';
      _notify();
      return false;
    }
    final String? target = (targetUserId ?? '').trim().isEmpty ? null : targetUserId!.trim().toLowerCase();
    final String resolvedType = (targetType ?? '').trim().isNotEmpty
        ? targetType!.trim().toLowerCase()
        : (target == null ? 'broadcast' : 'direct');
    final String id = newMeshId('admin');
    final bool ok = await SupabaseService.insertAdminNotification(
      id: id,
      title: title.trim(),
      body: body.trim(),
      targetUserId: target,
      senderId: selfId,
      targetType: resolvedType,
      targetId: target,
    );
    if (!ok) {
      adminActionError = SupabaseService.lastAdminNotificationError ??
          'Could not send notification. Check connection and schema.';
      _notify();
      return false;
    }
    adminActionError = null;
    _ingestAdminNotification(<String, dynamic>{
      'id': id,
      'sender_id': selfId,
      'title': title.trim(),
      'body': body.trim(),
      'target_user_id': target,
      'target_type': resolvedType,
      'target_id': target,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    }, live: false);
    _logEvent(
      'admin_push',
      'admin',
      target == null
          ? 'Broadcast push: ${title.trim()}'
          : (resolvedType == 'radar_request'
              ? 'Requested Radar location from @${profiles[target]?.handle ?? target}'
              : 'Direct push to @${profiles[target]?.handle ?? target}'),
    );
    _notify();
    return true;
  }

  Future<bool> requestRadarLocation(String userId) async {
    final String target = userId.trim().toLowerCase();
    if (!isAdmin || target.isEmpty) return false;
    final String requester = handle.trim().isEmpty ? '1vi' : handle.trim();
    return sendAdminNotification(
      title: 'Radar location requested',
      body: '@$requester requested your Radar location — tap to enable',
      targetUserId: target,
      targetType: 'radar_request',
    );
  }

  /// Queries ALL profiles via `select('id, handle, display_name, is_admin')`
  /// so the Push Center picker always populates every user.
  Future<List<UserProfile>> fetchPushRecipients() async {
    final List<Map<String, dynamic>> rows = await SupabaseService.fetchPushProfiles();
    final List<UserProfile> out = <UserProfile>[];
    for (final Map<String, dynamic> row in rows) {
      final String id = _str(row['id']).trim();
      if (id.isEmpty) continue;
      final String handle = _sanitizeHandle(_str(row['handle']));
      final String displayName = _str(row['display_name'], 'Neighbour').trim();
      final bool admin = _bool(row['is_admin']) || _str(row['is_admin']).toLowerCase() == 'true';
      final UserProfile? existing = profiles[id];
      if (existing != null) {
        existing.handle = handle;
        existing.displayName = displayName.isEmpty ? existing.displayName : displayName;
        existing.isAdmin = admin;
        out.add(existing);
      } else {
        final UserProfile created = UserProfile(
          id: id,
          handle: handle,
          displayName: displayName.isEmpty ? 'Neighbour' : displayName,
          isAdmin: admin,
        );
        profiles[id] = created;
        out.add(created);
      }
    }
    out.sort((UserProfile a, UserProfile b) =>
        a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()));
    if (out.isNotEmpty && !_disposed) _notify();
    return out;
  }

  Future<void> _maybeAutoSaveIncomingPhoto(
    String messageId, {
    String? mediaUrl,
    Uint8List? bytes,
  }) async {
    if (!autoSaveMedia || messageId.trim().isEmpty) return;
    if (!await MediaStorageService.hasGalleryPermission()) return;
    Uint8List? data = bytes;
    if (data == null || data.isEmpty) {
      data = MediaStorageService.readMedia(messageId, ext: 'jpg');
    }
    final String url = (mediaUrl ?? '').trim();
    if ((data == null || data.isEmpty) && url.isNotEmpty) {
      await MediaStorageService.cacheRemoteMedia(messageId, url, ext: 'jpg');
      data = MediaStorageService.readMedia(messageId, ext: 'jpg');
    }
    if (data == null || data.isEmpty) return;
    if (!MediaStorageService.claimAutoSaveId(messageId)) return;
    await MediaStorageService.saveToGallery(
      data,
      fileName: 'pimpo_$messageId.jpg',
      mimeType: 'image/jpeg',
    );
  }

  void _handleCloudRow(String table, Map<String, dynamic> row) {
    if (_disposed) return;
    bool changed = false;
    switch (table) {
      case 'profiles':
        changed = _mergeProfileRow(row);
        unawaited(_refreshProfiles());
        if (isAdmin) _evaluatePendingApprovals();
        _syncRadarPingSeen(announce: true);
      case 'pulse_posts':
        changed = _upsertCloudPost(row, live: true);
      case 'pulse_comments':
        changed = _upsertCloudComment(row, live: true);
      case 'circle_messages':
        changed = _ingestCloudMessage(row, live: true);
      case 'swaps':
        changed = _upsertCloudSwap(row);
      case 'sos_alerts':
        changed = _ingestCloudSos(row);
      case 'stories':
        changed = _upsertCloudStory(row);
      case 'rooms':
        changed = _upsertCloudRoom(row);
      case 'friend_requests':
        changed = _upsertCloudFriendRequest(row, live: true);
        _syncFriendThreads();
      case 'reports':
        changed = _upsertCloudReport(row);
      case 'activity_logs':
        changed = _upsertCloudActivityLog(row);
      case 'vibe_notes':
        changed = _upsertCloudVibeNote(row);
      case 'hangout_drops':
        changed = _upsertCloudHangoutDrop(row, live: true);
      case 'music_tracks':
        changed = _upsertCloudMusicTrack(row);
      case 'waves':
        changed = _ingestCloudWave(row, live: true);
    }
    if (changed) {
      _persistAll();
      _notify();
    }
  }

  Future<void> _refreshProfiles() async {
    if (_disposed || _fetchingProfiles) return;
    _fetchingProfiles = true;
    try {
      final List<Map<String, dynamic>> rows = await SupabaseService.fetchProfiles();
      if (_disposed) return;
      bool changed = false;
      for (final Map<String, dynamic> row in rows) {
        if (_mergeProfileRow(row)) changed = true;
      }
      if (changed) {
        _persistAll();
        _notify();
      }
    } finally {
      _fetchingProfiles = false;
    }
  }

  DateTime _cloudDate(Object? value, [DateTime? fallback]) {
    if (value is num) return DateTime.fromMillisecondsSinceEpoch(value.toInt());
    final String raw = _str(value).trim();
    if (raw.isNotEmpty) {
      final DateTime? parsed = DateTime.tryParse(raw);
      if (parsed != null) return parsed.toLocal();
      final int? ms = int.tryParse(raw);
      if (ms != null) return DateTime.fromMillisecondsSinceEpoch(ms);
    }
    return fallback ?? DateTime.now();
  }

  bool _mergeProfileRow(Map<String, dynamic> row) {
    final String id = _str(row['id']).trim();
    if (id.isEmpty) return false;
    if (_bool(row['_deleted'], false)) {
      if (id == selfId) return false;
      return profiles.remove(id) != null;
    }
    final String displayName = _str(row['display_name'], 'Neighbour').trim();
    final double? lat = _doubleOrNull(row['lat']);
    final double? lng = _doubleOrNull(row['lng']);
    final String rawStatus = _str(row['status']).trim().toLowerCase();
    final String status = rawStatus.isEmpty ? 'approved' : rawStatus;
    final bool? rowRadar = row.containsKey('radar_visible')
        ? _radarVisibleFlag(row['radar_visible'], fallback: true)
        : (row.containsKey('show_on_radar')
            ? _radarVisibleFlag(row['show_on_radar'], fallback: false)
            : null);
    final String rowPresence = pimpoNormalizePresenceMode(row['presence_mode']);
    final UserProfile? existingProfile = profiles[id];
    final bool own = id == selfId;
    if (own && row.containsKey('presence_mode')) {
      _presenceMode = rowPresence;
      NotificationService.setDnd(notificationsMuted);
      unawaited(prefs.setString(_kPresenceMode, _presenceMode));
    }
    final bool realOnline = row.containsKey('real_online')
        ? (_bool(row['real_online']) || _str(row['real_online']).toLowerCase() == 'true')
        : (own ? true : false);
    final DateTime? realLastSeen = row['real_last_seen'] == null ? null : _cloudDate(row['real_last_seen']);
    int parseInt(Object? value) {
      if (value is num) return value.toInt();
      return int.tryParse(value?.toString() ?? '') ?? 0;
    }
    final String legacyAvatar = _str(row['avatar_base64']).trim();
    if (legacyAvatar.isNotEmpty) {
      final Uint8List? avatarBytes = _pimpoDecodeBase64(legacyAvatar);
      if (avatarBytes != null) MediaStorageService.saveAvatarBytes(id, avatarBytes);
    }
    final UserProfile profile = UserProfile(
      id: id,
      handle: _sanitizeHandle(_str(row['handle'])),
      displayName: displayName.isEmpty ? 'Neighbour' : displayName,
      bio: _str(row['bio']),
      publicKey: _str(row['public_key']),
      lastSeen: row['last_seen'] == null ? null : _cloudDate(row['last_seen']),
      lat: lat,
      lng: lng,
      area: _str(row['area']).trim(),
      status: status,
      isAdmin: _bool(row['is_admin']) || _str(row['is_admin']).toLowerCase() == 'true',
      statusText: _str(row['status_text']),
      accentColor: _str(row['accent_color']).trim(),
      interests: _parseInterestsList(row['interests']),
      avatarBase64: '',
      avatarUrl: _pimpoCleanMediaUrl(row['avatar_url']),
      deviceName: _str(row['device_name']).trim(),
      deviceOs: _str(row['device_os']).trim(),
      appVersion: _str(row['app_version']).trim(),
      showOnRadar: id == selfId ? showOnRadar : (rowRadar ?? true),
      emailConfirmed: row.containsKey('email_confirmed') ? _bool(row['email_confirmed'], true) : true,
      presenceMode: own ? _presenceMode : rowPresence,
      realOnline: realOnline,
      realLastSeen: realLastSeen,
      email: _str(row['email']).trim(),
      nowPlaying: _str(row['now_playing']).trim(),
      nowPlayingUrl: _pimpoCleanMediaUrl(row['now_playing_url']),
      locationUpdatedAt: row['location_updated_at'] == null ? null : _cloudDate(row['location_updated_at']),
      dailyActiveSec: own ? dailyActiveSec : parseInt(row['daily_active_sec'] ?? row['dailyActiveSec']),
      dailyListenSec: own ? dailyListenSec : parseInt(row['daily_listen_sec'] ?? row['dailyListenSec']),
      streakDays: own ? streakDays : parseInt(row['streak_days'] ?? row['streakDays']),
      anthemJson: row.containsKey('anthem_json')
          ? _v1MapOrNull(row['anthem_json'])
          : existingProfile?.anthemJson,
      badges: row.containsKey('badges')
          ? _v1StringList(row['badges'])
          : (existingProfile?.badges ?? const <String>[]),
      ghostedIds: row.containsKey('ghosted_ids')
          ? _v1StringList(row['ghosted_ids'])
          : (existingProfile?.ghostedIds ?? const <String>[]),
      hiddenChatIds: row.containsKey('hidden_chat_ids')
          ? _v1StringList(row['hidden_chat_ids'])
          : (existingProfile?.hiddenChatIds ?? const <String>[]),
      blockedIds: row.containsKey('blocked_ids')
          ? _v1StringList(row['blocked_ids'])
          : (existingProfile?.blockedIds ?? const <String>[]),
      locationPrecision: row.containsKey('location_precision')
          ? _normalizeV1Precision(row['location_precision'])
          : (existingProfile?.locationPrecision ?? 'exact'),
      broadcastsUnsubscribed: row.containsKey('broadcasts_unsubscribed')
          ? (_bool(row['broadcasts_unsubscribed']) ||
              _str(row['broadcasts_unsubscribed']).toLowerCase() == 'true')
          : (own
              ? (_broadcastsUnsubscribed || (existingProfile?.broadcastsUnsubscribed ?? false))
              : (existingProfile?.broadcastsUnsubscribed ?? false)),
      consentPrefs: row.containsKey('consent_prefs')
          ? (_v1MapOrNull(row['consent_prefs']) ?? <String, dynamic>{})
          : (existingProfile?.consentPrefs ?? <String, dynamic>{}),
    );
    profiles[id] = profile;
    if (id == selfId) {
      if (row.containsKey('broadcasts_unsubscribed')) {
        _broadcastsUnsubscribed = profile.broadcastsUnsubscribed;
        unawaited(prefs.setBool(_kBroadcastsUnsubscribed, _broadcastsUnsubscribed));
      }
      _ownCloudRowLoaded = true;
      profileSyncError = null;
      if (lat != null && lng != null) {
        myLat = lat;
        myLng = lng;
      }
      if (profile.area.isNotEmpty) myArea = profile.area;
      if (profile.handle.isNotEmpty) handle = profile.handle;
      _cachedOwnStatus = status;
      if (profile.displayName.trim().isNotEmpty && profile.displayName != identity.name) {
        identity = MeshIdentity(
          id: identity.id,
          name: profile.displayName.trim(),
          device: identity.device,
          createdAt: identity.createdAt,
        );
        engine.updateIdentity(identity);
        unawaited(prefs.setString(MeshIdentity.prefsKey, jsonEncode(identity.toJson())));
      }
      _persistOwnProfile();
      unawaited(ProfileCacheService.save(row));
      return true;
    }
    if (profile.isApproved && isFriend(id)) _ensureCloudDirectThread(profile);
    return true;
  }

  void _ensureCloudDirectThread(UserProfile profile) {
    final String title = profile.displayName;
    final String subtitle = profile.handle.isEmpty ? '' : '@${profile.handle}';
    for (final CircleThread thread in threads) {
      if (thread.kind == CircleKind.direct && thread.peerId == profile.id) {
        thread.title = title;
        thread.subtitle = subtitle;
        return;
      }
    }
    final CircleThread created = CircleThread(
      id: 'direct-${profile.id}',
      title: title,
      subtitle: subtitle,
      kind: CircleKind.direct,
      members: 2,
      peerId: profile.id,
    );
    threads.add(created);
    _activeThreadByTab.putIfAbsent(0, () => created.id);
  }

  void _ensureDirectThreadForFriend(String userId) {
    final UserProfile? profile = profiles[userId];
    if (profile != null) _ensureCloudDirectThread(profile);
  }

  void _syncFriendThreads() {
    for (final FriendRequest req in friendRequests) {
      if (req.status != 'accepted') continue;
      final String peer = req.fromUserId == selfId ? req.toUserId : req.fromUserId;
      if (peer.isEmpty || peer == selfId) continue;
      _ensureDirectThreadForFriend(peer);
    }
    _syncActiveThreadTabs();
  }

  Map<String, int> _parseReactions(Object? raw) {
    final Map<String, int> result = <String, int>{};
    if (raw is! Map) return result;
    raw.forEach((Object? key, Object? value) {
      final String emoji = key.toString();
      final int count = value is num ? value.toInt() : int.tryParse(value?.toString() ?? '') ?? 0;
      if (emoji.isNotEmpty && count > 0) result[emoji] = count;
    });
    return result;
  }

  bool _upsertCloudPost(Map<String, dynamic> row, {bool live = false}) {
    final String id = _str(row['id']).trim();
    if (id.isEmpty) return false;
    if (_bool(row['_deleted'], false)) {
      final int before = pulsePosts.length;
      pulsePosts.removeWhere((PulsePost p) => p.id == id);
      return pulsePosts.length != before;
    }
    final int likes = _intOrNull(row['likes_count']) ?? 0;
    final int relays = _intOrNull(row['relays_count']) ?? 0;
    final String storedMedia = _pimpoCleanMediaUrl(row['media_url']).isNotEmpty
        ? _pimpoCleanMediaUrl(row['media_url'])
        : _pimpoCleanMediaUrl(row['image_url']);
    final String legacyPhoto = _str(row['photo_base64']).trim();
    if (legacyPhoto.isNotEmpty) {
      final Uint8List? photoBytes = _pimpoDecodeBase64(legacyPhoto);
      if (photoBytes != null) MediaStorageService.saveMediaBytes(id, photoBytes, ext: 'jpg');
    }
    final String rowContent = _str(row['content']);
    final DateTime? rowEditedAt = row['edited_at'] == null ? null : _cloudDate(row['edited_at']);
    final Map<String, int> reactions = _parseReactions(row['reactions']);
    final PulsePoll? poll = PulsePoll.fromJson(row['poll']);
    final PulsePost? existing = postById(id);
    if (existing != null) {
      final Map<String, int> previousReactions = Map<String, int>.from(existing.reactions);
      bool changed = false;
      if (rowContent.isNotEmpty && existing.text != rowContent) {
        existing.text = rowContent;
        changed = true;
      }
      if (rowEditedAt != null && existing.editedAt != rowEditedAt) {
        existing.editedAt = rowEditedAt;
        changed = true;
      }
      if (existing.likes != likes) {
        existing.likes = likes;
        changed = true;
      }
      if (existing.relays != relays) {
        existing.relays = relays;
        changed = true;
      }
      if (storedMedia.isNotEmpty && existing.mediaUrl != storedMedia) {
        existing.mediaUrl = storedMedia;
        changed = true;
      }
      if (reactions.isNotEmpty) {
        for (final MapEntry<String, int> entry in reactions.entries) {
          final int local = existing.reactions[entry.key] ?? 0;
          final int adjusted = local > entry.value && existing.myReactions.contains(entry.key)
              ? local
              : entry.value;
          if (local != adjusted) {
            existing.reactions[entry.key] = adjusted;
            changed = true;
          }
        }
        existing.reactions.removeWhere((String key, int value) => value <= 0);
        if (live && existing.authorId == selfId) {
          for (final MapEntry<String, int> entry in reactions.entries) {
            final int before = previousReactions[entry.key] ?? 0;
            if (entry.value > before && !existing.myReactions.contains(entry.key)) {
              final String preview =
                  existing.text.length > 60 ? '${existing.text.substring(0, 60)}…' : existing.text;
              _pushActivity(
                type: 'reaction',
                category: 'social',
                title: 'New reaction on your pulse',
                body: '${entry.key} on "$preview"',
                handle: existing.authorHandle,
                postId: id,
              );
              break;
            }
          }
        }
      }
      if (poll != null) {
        final List<int> nextVotes = poll.votes;
        final List<String> nextOptions = poll.options;
        final List<int> currentVotes = existing.poll?.votes ?? const <int>[];
        final bool same = existing.poll != null &&
            existing.poll!.options.length == nextOptions.length &&
            existing.poll!.options.join('|') == nextOptions.join('|') &&
            currentVotes.length == nextVotes.length &&
            List<bool>.generate(currentVotes.length, (int i) => currentVotes[i] == nextVotes[i]).every((bool e) => e);
        if (!same) {
          existing.poll = PulsePoll(
            options: nextOptions,
            votes: nextVotes,
            myVoteIndex: existing.myVoteIndex,
          );
          changed = true;
        }
      }
      return changed;
    }
    final String content = _str(row['content']);
    final String authorId = _str(row['author_id'], 'unknown');
    final String authorName = _str(row['author_name'], 'Neighbour');
    final String authorHandle = _str(row['author_handle']);
    pulsePosts.insert(
      0,
      PulsePost(
        id: id,
        authorName: authorName,
        authorId: authorId,
        authorHandle: authorHandle,
        text: content.isEmpty ? 'Photo update' : content,
        createdAt: _cloudDate(row['created_at']),
        location: _str(row['location'], 'Nearby'),
        likes: likes,
        relays: relays,
        humanPosted: true,
        delivery: DeliveryState.relayed,
        hops: 1,
        mediaUrl: storedMedia.isEmpty ? null : storedMedia,
        reactions: reactions,
        poll: poll,
        editedAt: rowEditedAt,
      ),
    );
    if (live && authorId != selfId && authorId.isNotEmpty) {
      final String preview = content.isEmpty
          ? 'Shared a photo'
          : (content.length > 80 ? '${content.substring(0, 80)}…' : content);
      _pushActivity(
        type: 'post',
        category: 'social',
        title: 'New pulse from $authorName',
        body: preview,
        handle: authorHandle,
        profileId: authorId,
        postId: id,
        targetId: id,
      );
    }
    return true;
  }

  List<StoryViewer> _parseStoryViewers(Object? raw) {
    final List<StoryViewer> out = <StoryViewer>[];
    void add(Object? item) {
      final StoryViewer? viewer = StoryViewer.fromJson(item);
      if (viewer == null) return;
      final int existing = out.indexWhere((StoryViewer v) => v.id == viewer.id);
      if (existing >= 0) {
        out[existing] = viewer;
      } else {
        out.add(viewer);
      }
    }

    if (raw is List) {
      for (final Object? item in raw) {
        add(item);
      }
    } else if (raw is String && raw.trim().isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final Object? item in decoded) {
            add(item);
          }
        }
      } catch (_) {}
    }
    return out;
  }

  bool _upsertCloudStory(Map<String, dynamic> row) {
    final String id = _str(row['id']).trim();
    if (id.isEmpty) return false;
    if (_bool(row['_deleted'], false)) {
      final int before = stories.length;
      stories.removeWhere((PulseStory s) => s.id == id);
      return stories.length != before;
    }
    final DateTime now = DateTime.now();
    final DateTime? expiresAt = row['expires_at'] == null ? null : _cloudDate(row['expires_at']);
    if (expiresAt != null && !expiresAt.isAfter(now)) {
      final int before = stories.length;
      stories.removeWhere((PulseStory s) => s.id == id);
      return stories.length != before;
    }
    final String caption = _str(row['caption']).trim();
    final String mood = _str(row['mood']).trim();
    final String storedMedia = _pimpoCleanMediaUrl(row['media_url']).isNotEmpty
        ? _pimpoCleanMediaUrl(row['media_url'])
        : _pimpoCleanMediaUrl(row['image_url']);
    final String legacyPhoto = _str(row['photo_base64']).trim();
    if (legacyPhoto.isNotEmpty) {
      final Uint8List? photoBytes = _pimpoDecodeBase64(legacyPhoto);
      if (photoBytes != null) MediaStorageService.saveMediaBytes(id, photoBytes, ext: 'jpg');
    }
    final int views = _intOrNull(row['views_count']) ?? 0;
    final List<StoryViewer> parsedViewers = _parseStoryViewers(row['viewers']);
    final String authorName = _str(row['author_name'], 'Neighbour');
    final String authorHandle = _sanitizeHandle(_str(row['author_handle']));
    final DateTime createdAt = row['created_at'] == null ? now : _cloudDate(row['created_at']);
    final int index = stories.indexWhere((PulseStory s) => s.id == id);
    if (index >= 0) {
      final PulseStory old = stories[index];
      final String nextText = caption.isNotEmpty ? caption : old.text;
      final String nextTitle = nextText.isEmpty
          ? old.title
          : (nextText.length > 42 ? '${nextText.substring(0, 42)}…' : nextText);
      final String? nextMedia = storedMedia.isEmpty ? old.mediaUrl : storedMedia;
      final String nextTag = mood.isEmpty ? old.tag : mood;
      final List<StoryViewer> nextViewers =
          parsedViewers.isNotEmpty ? parsedViewers : old.viewers;
      final bool viewersChanged = nextViewers.length != old.viewers.length ||
          List<bool>.generate(
            nextViewers.length,
            (int i) =>
                nextViewers[i].id != old.viewers[i].id ||
                nextViewers[i].viewedAt != old.viewers[i].viewedAt,
          ).any((bool e) => e);
      if (old.views != views ||
          old.text != nextText ||
          old.title != nextTitle ||
          old.mediaUrl != nextMedia ||
          (expiresAt != null && old.expiresAt != expiresAt) ||
          old.tag != nextTag ||
          viewersChanged) {
        stories[index] = PulseStory(
          id: old.id,
          name: old.name,
          tag: nextTag,
          title: nextTitle,
          text: nextText,
          timeLabel: old.timeLabel,
          accent: old.accent,
          authorId: old.authorId,
          authorHandle: old.authorHandle,
          mediaUrl: nextMedia,
          views: views,
          expiresAt: expiresAt ?? old.expiresAt,
          mood: mood.isEmpty ? old.mood : mood,
          viewers: nextViewers,
        );
        if (old.authorId == selfId) {
          final Set<String> oldViewerIds =
              old.viewers.map((StoryViewer v) => v.id).toSet();
          for (final StoryViewer viewer in nextViewers) {
            if (viewer.id == selfId || oldViewerIds.contains(viewer.id)) continue;
            final String actId = 'story_view_${old.id}_${viewer.id}';
            if (activityFeed.any((ActivityItem a) => a.id == actId)) continue;
            final String who = viewer.name.trim().isNotEmpty
                ? viewer.name.trim()
                : (viewer.handle.trim().isNotEmpty
                    ? '@${viewer.handle.trim()}'
                    : 'Someone');
            _pushActivity(
              id: actId,
              type: 'story_view',
              category: 'stories',
              title: 'Story viewed',
              body: '$who viewed your story',
              handle: viewer.handle,
              profileId: viewer.id,
              targetId: old.id,
              notify: false,
            );
          }
        }
        return true;
      }
      return false;
    }
    final String title = caption.isEmpty
        ? ((storedMedia.isNotEmpty || MediaStorageService.hasMedia(id)) ? 'Photo story' : 'Story')
        : (caption.length > 42 ? '${caption.substring(0, 42)}…' : caption);
    stories.insert(
      0,
      PulseStory(
        id: id,
        name: authorName,
        tag: mood.isNotEmpty ? mood : 'Live story',
        title: title,
        text: caption,
        timeLabel: pimpoTimeAgo(createdAt),
        accent: id.hashCode.abs() % 5,
        authorId: _str(row['author_id']),
        authorHandle: authorHandle,
        mediaUrl: storedMedia.isEmpty ? null : storedMedia,
        views: views,
        expiresAt: expiresAt ?? createdAt.add(const Duration(hours: 24)),
        mood: mood,
        viewers: parsedViewers,
      ),
    );
    final String authorId = _str(row['author_id']);
    if (authorId.isNotEmpty && authorId != selfId) {
      _pushActivity(
        id: 'story_$id',
        type: 'story',
        category: 'stories',
        title: 'New story from $authorName',
        body: title,
        handle: authorHandle,
        profileId: authorId,
        targetId: id,
        createdAt: createdAt,
        notify: false,
      );
    }
    return true;
  }

  HangoutAttendee _attendeeFromId(
    String rawId, {
    String? handleFallback,
    String? nameFallback,
    String? avatarFallback,
  }) {
    final String id = rawId.trim();
    final UserProfile? p = profiles[id];
    final String handleValue = (p?.handle ?? handleFallback ?? '').trim();
    final String nameValue = (p?.displayName ?? nameFallback ?? '').trim();
    final String avatarValue = (p?.avatarUrl ?? avatarFallback ?? '').trim();
    return HangoutAttendee(
      id: id,
      handle: handleValue,
      name: nameValue,
      avatarUrl: avatarValue,
    );
  }

  List<HangoutAttendee> _parseAttendees(Object? raw) {
    final List<HangoutAttendee> out = <HangoutAttendee>[];
    void add(Object? item) {
      HangoutAttendee? attendee;
      if (item is Map) {
        final String id = _str(item['id'] ?? item['user_id']).trim();
        if (id.isEmpty) return;
        final HangoutAttendee? parsed = HangoutAttendee.fromJson(item);
        final UserProfile? p = profiles[id];
        attendee = HangoutAttendee(
          id: id,
          handle: (parsed?.handle.isNotEmpty == true ? parsed!.handle : (p?.handle ?? '')).trim(),
          name: (parsed?.name.isNotEmpty == true ? parsed!.name : (p?.displayName ?? '')).trim(),
          avatarUrl:
              (parsed?.avatarUrl.isNotEmpty == true ? parsed!.avatarUrl : (p?.avatarUrl ?? '')).trim(),
        );
      } else {
        final String id = _str(item).trim();
        if (id.isEmpty) return;
        attendee = _attendeeFromId(id);
      }
      final int existing = out.indexWhere((HangoutAttendee a) => a.id == attendee!.id);
      if (existing >= 0) {
        out[existing] = attendee;
      } else {
        out.add(attendee);
      }
    }

    if (raw is List) {
      for (final Object? item in raw) {
        add(item);
      }
    } else if (raw is String && raw.trim().isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final Object? item in decoded) {
            add(item);
          }
        }
      } catch (_) {}
    }
    return out;
  }

  List<Map<String, dynamic>> _attendeeMapsFromRaw(Object? raw) =>
      _parseAttendees(raw).map((HangoutAttendee a) => a.toJson()).toList(growable: false);

  bool _upsertCloudVibeNote(Map<String, dynamic> row) {
    final String id = _str(row['id']).trim();
    if (id.isEmpty) return false;
    if (_bool(row['_deleted'], false)) {
      final int before = vibeNotes.length;
      vibeNotes.removeWhere((VibeNote n) => n.id == id);
      return vibeNotes.length != before;
    }
    final DateTime now = DateTime.now();
    final DateTime createdAt = row['created_at'] == null ? now : _cloudDate(row['created_at']);
    final DateTime expiresAt = row['expires_at'] == null
        ? createdAt.add(const Duration(hours: 24))
        : _cloudDate(row['expires_at']);
    final String content = _str(row['content']).trim();
    if (content.isEmpty) return false;
    final int index = vibeNotes.indexWhere((VibeNote n) => n.id == id);
    if (expiresAt.isAfter(now)) {
      final String authorId = _str(row['author_id']);
      final String authorName = _str(row['author_name'], 'Neighbour');
      final String authorHandle = _sanitizeHandle(_str(row['author_handle']));
      if (index >= 0) {
        final VibeNote old = vibeNotes[index];
        final bool changed = old.text != content ||
            old.authorName != authorName ||
            old.authorHandle != authorHandle ||
            old.expiresAt != expiresAt;
        if (!changed) return false;
        old.text = content;
        old.authorName = authorName;
        old.authorHandle = authorHandle;
        old.expiresAt = expiresAt;
        return true;
      }
      vibeNotes.insert(
        0,
        VibeNote(
          id: id,
          authorId: authorId,
          authorName: authorName,
          authorHandle: authorHandle,
          text: content,
          createdAt: createdAt,
          expiresAt: expiresAt,
        ),
      );
      return true;
    }
    if (index >= 0) {
      vibeNotes.removeAt(index);
      return true;
    }
    return false;
  }

  bool _upsertCloudHangoutDrop(Map<String, dynamic> row, {bool live = false}) {
    final String id = _str(row['id']).trim();
    if (id.isEmpty) return false;
    if (_bool(row['_deleted'], false)) {
      final int before = hangoutDrops.length;
      hangoutDrops.removeWhere((HangoutDrop d) => d.id == id);
      return hangoutDrops.length != before;
    }
    final DateTime now = DateTime.now();
    final DateTime createdAt = row['created_at'] == null ? now : _cloudDate(row['created_at']);
    final DateTime expiresAt = row['expires_at'] == null
        ? createdAt.add(const Duration(hours: 6))
        : _cloudDate(row['expires_at']);
    final String title = _str(row['title']).trim();
    final String place = _str(row['place']).trim();
    if (title.isEmpty || place.isEmpty) return false;
    final List<HangoutAttendee> attendees = _parseAttendees(row['attendees']);
    final int index = hangoutDrops.indexWhere((HangoutDrop d) => d.id == id);
    if (expiresAt.isAfter(now)) {
      final String authorId = _str(row['author_id']);
      final String authorName = _str(row['author_name'], 'Neighbour');
      final String authorHandle = _sanitizeHandle(_str(row['author_handle']));
      final String note = _str(row['note']).trim();
      if (index >= 0) {
        final HangoutDrop old = hangoutDrops[index];
        final bool sameAttendees = old.attendees.length == attendees.length &&
            List<bool>.generate(
              attendees.length,
              (int i) =>
                  old.attendees[i].id == attendees[i].id &&
                  old.attendees[i].handle == attendees[i].handle &&
                  old.attendees[i].name == attendees[i].name &&
                  old.attendees[i].avatarUrl == attendees[i].avatarUrl,
            ).every((bool e) => e);
        final bool changed = old.title != title ||
            old.place != place ||
            old.note != note ||
            old.authorName != authorName ||
            old.authorHandle != authorHandle ||
            old.expiresAt != expiresAt ||
            !sameAttendees;
        if (!changed) return false;
        old.title = title;
        old.place = place;
        old.note = note;
        old.authorName = authorName;
        old.authorHandle = authorHandle;
        old.expiresAt = expiresAt;
        final Set<String> oldAttendeeIds =
            old.attendees.map((HangoutAttendee a) => a.id).toSet();
        old.attendees
          ..clear()
          ..addAll(attendees);
        for (final HangoutAttendee attendee in attendees) {
          if (attendee.id == selfId || oldAttendeeIds.contains(attendee.id)) continue;
          final String actId = 'hangout_join_${id}_${attendee.id}';
          if (activityFeed.any((ActivityItem a) => a.id == actId)) continue;
          final String who = attendee.name.trim().isNotEmpty
              ? attendee.name.trim()
              : (attendee.handle.trim().isNotEmpty
                  ? '@${attendee.handle.trim()}'
                  : 'Someone');
          _pushActivity(
            id: actId,
            type: 'hangout_join',
            category: 'hangouts',
            title: "I'm In",
            body: "$who joined ${old.title}",
            handle: attendee.handle,
            profileId: attendee.id,
            targetId: id,
            notify: false,
          );
        }
        return true;
      }
      hangoutDrops.insert(
        0,
        HangoutDrop(
          id: id,
          authorId: authorId,
          authorName: authorName,
          authorHandle: authorHandle,
          title: title,
          place: place,
          note: note,
          createdAt: createdAt,
          expiresAt: expiresAt,
          attendees: attendees,
        ),
      );
      if (authorId != selfId && authorId.isNotEmpty) {
        final String actId = 'hangout_$id';
        if (!activityFeed.any((ActivityItem a) => a.id == actId)) {
          _pushActivity(
            id: actId,
            type: 'hangout',
            category: 'hangouts',
            title: 'New Hangout Drop',
            body: '$title · $place${note.isEmpty ? '' : ' · $note'}',
            handle: authorHandle,
            profileId: authorId,
            postId: id,
            targetId: id,
            notify: false,
          );
        }
      }
      return true;
    }
    if (index >= 0) {
      hangoutDrops.removeAt(index);
      return true;
    }
    return false;
  }

  // ---------------------------------------------------------------------------
  // v0.9.5 music library
  // ---------------------------------------------------------------------------

  bool _upsertCloudMusicTrack(Map<String, dynamic> row) {
    final String id = _str(row['id']).trim();
    if (id.isEmpty) return false;
    if (_bool(row['_deleted'], false)) {
      final int before = musicTracks.length;
      musicTracks.removeWhere((MusicTrack t) => t.id == id);
      return musicTracks.length != before;
    }
    final String title = _str(row['title'], 'Untitled').trim();
    final String artist = _str(row['artist'], 'Unknown artist').trim();
    final String audioUrl = _pimpoCleanMediaUrl(row['audio_url']).isNotEmpty
        ? _pimpoCleanMediaUrl(row['audio_url'])
        : (_pimpoCleanMediaUrl(row['url']).isNotEmpty
            ? _pimpoCleanMediaUrl(row['url'])
            : _pimpoCleanMediaUrl(row['public_url']));
    final String uploadedBy = _str(row['uploaded_by'], _str(row['user_id'])).trim();
    final String uploaderName = _str(row['uploader_name'], _str(row['author_name'])).trim();
    final int durationMs = _intOrNull(row['duration_ms']) ?? 0;
    final DateTime created = row['created_at'] == null ? DateTime.now() : _cloudDate(row['created_at']);
    final int index = musicTracks.indexWhere((MusicTrack t) => t.id == id);
    if (index >= 0) {
      final MusicTrack old = musicTracks[index];
      final bool changed = old.title != title ||
          old.artist != artist ||
          (audioUrl.isNotEmpty && old.audioUrl != audioUrl) ||
          old.uploaderName != uploaderName ||
          old.durationMs != durationMs;
      if (!changed) return false;
      old.title = title;
      old.artist = artist;
      if (audioUrl.isNotEmpty) old.audioUrl = audioUrl;
      old.uploaderName = uploaderName;
      old.durationMs = durationMs;
      return true;
    }
    musicTracks.insert(
      0,
      MusicTrack(
        id: id,
        title: title.isEmpty ? 'Untitled' : title,
        artist: artist.isEmpty ? 'Unknown artist' : artist,
        audioUrl: audioUrl,
        uploadedBy: uploadedBy,
        uploaderName: uploaderName,
        durationMs: durationMs,
        createdAt: created,
      ),
    );
    return true;
  }

  Future<void> refreshMusicTracks() async {
    final List<Map<String, dynamic>> rows = await SupabaseService.fetchMusicTracks();
    if (_disposed) return;
    bool changed = false;
    for (final Map<String, dynamic> row in rows) {
      if (_upsertCloudMusicTrack(row)) changed = true;
    }
    if (changed) {
      _persistAll();
      _notify();
    }
  }

  Future<MusicTrack?> uploadMusicTrack({
    required String title,
    required String artist,
    required Uint8List bytes,
    int durationMs = 0,
  }) async {
    if (bytes.isEmpty) return null;
    final String id = newMeshId('track');
    final String? url = await MediaStorageService.uploadImage(
      path: 'audio/$id.mp3',
      bytes: bytes,
      contentType: 'audio/mpeg',
    );
    if (url == null || url.trim().isEmpty) return null;
    final MusicTrack track = MusicTrack(
      id: id,
      title: title.trim().isEmpty ? 'Untitled' : title.trim(),
      artist: artist.trim().isEmpty ? identity.name : artist.trim(),
      audioUrl: url.trim(),
      uploadedBy: selfId,
      uploaderName: identity.name,
      durationMs: durationMs,
    );
    final bool ok = await SupabaseService.upsertMusicTrack(
      id: id,
      title: track.title,
      artist: track.artist,
      audioUrl: track.audioUrl,
      uploadedBy: selfId,
      uploaderName: identity.name,
      durationMs: durationMs,
    );
    if (!ok) return null;
    musicTracks.insert(0, track);
    _persistAll();
    _notify();
    _logEvent('music_upload', 'social', 'Uploaded track ${track.title}');
    return track;
  }

  Future<bool> deleteMusicTrack(String trackId) async {
    final int index = musicTracks.indexWhere((MusicTrack t) => t.id == trackId);
    if (index < 0) return false;
    final MusicTrack track = musicTracks[index];
    if (track.uploadedBy != selfId && !isAdmin) return false;
    musicTracks.removeAt(index);
    _persistAll();
    _notify();
    final bool ok = await SupabaseService.deleteTableRow('music_tracks', trackId);
    if (!ok) {
      _enqueueOutbox('delete_music_track', <String, dynamic>{'id': trackId});
    }
    return true;
  }

  Future<void> updateNowPlaying(String value, {String url = ''}) async {
    final String clean = value.trim();
    final String cleanUrl = _pimpoCleanMediaUrl(url);
    final UserProfile? own = profiles[selfId];
    if (own != null) {
      if (own.nowPlaying == clean && own.nowPlayingUrl == cleanUrl) return;
      own.nowPlaying = clean;
      own.nowPlayingUrl = cleanUrl;
      _persistOwnProfile();
      _notify();
    }
    if (!isLoggedIn) return;
    final Map<String, dynamic> fields = <String, dynamic>{
      'now_playing': clean,
      'now_playing_url': cleanUrl,
    };
    final bool ok = await SupabaseService.updateProfileFields(selfId, fields);
    if (!ok) {
      _enqueueOutbox('profile_update', <String, dynamic>{
        'id': selfId,
        'fields': fields,
      });
    }
  }

  bool _upsertCloudRoom(Map<String, dynamic> row) {
    final String id = _str(row['id']).trim();
    if (id.isEmpty) return false;
    final String name = _str(row['name'], 'Room').trim();
    final String topic = _str(row['topic']).trim();
    final String kindRaw = _str(row['kind'], 'room');
    final CircleKind kind = kindRaw == 'broadcast' ? CircleKind.broadcast : CircleKind.room;
    final int members = _intOrNull(row['members']) ?? 1;
    final CircleThread? existing = threadById(id);
    if (existing != null) {
      bool changed = false;
      final String subtitle = topic.isEmpty ? existing.subtitle : topic;
      if (name.isNotEmpty && existing.title != name) {
        existing.title = name;
        changed = true;
      }
      if (subtitle.isNotEmpty && existing.subtitle != subtitle) {
        existing.subtitle = subtitle;
        changed = true;
      }
      return changed;
    }
    final CircleThread created = CircleThread(
      id: id,
      title: name.isEmpty ? _defaultRoomTitle(id, 'Room') : name,
      subtitle: topic.isEmpty ? 'Live room • cloud' : topic,
      kind: kind,
      members: members,
    );
    threads.add(created);
    _activeThreadByTab.putIfAbsent(1, () => created.id);
    return true;
  }

  bool _upsertCloudComment(Map<String, dynamic> row, {bool live = false}) {
    final String id = _str(row['id']).trim();
    final String postId = _str(row['post_id']).trim();
    final PulsePost? post = postById(postId);
    if (id.isEmpty || post == null) return false;
    if (post.comments.any((PulseComment c) => c.id == id)) return false;
    final String authorName = _str(row['author_name'], 'Neighbour');
    final String commentText = _str(row['content']);
    post.comments.add(
      PulseComment(
        id: id,
        author: authorName,
        text: commentText,
        createdAt: _cloudDate(row['created_at']),
      ),
    );
    final String authorId = _str(row['author_id']).trim();
    if (live && post.authorId == selfId && authorId != selfId && authorId.isNotEmpty) {
      final UserProfile? commenter = profiles[authorId];
      final String h = commenter?.handle ?? '';
      final String who = commenter?.displayName.trim().isNotEmpty == true ? commenter!.displayName.trim() : authorName;
      final String preview = commentText.length > 80 ? '${commentText.substring(0, 80)}…' : commentText;
      _pushActivity(
        type: 'comment',
        category: 'social',
        title: '$who commented on your pulse',
        body: preview,
        handle: h,
        profileId: authorId,
        postId: postId,
      );
    }
    return true;
  }

  bool _ingestCloudMessage(Map<String, dynamic> row, {bool live = false}) {
    final String id = _str(row['id']).trim();
    if (id.isEmpty) return false;
    if (_bool(row['_deleted'], false)) {
      for (final CircleThread thread in threads) {
        final int before = thread.messages.length;
        thread.messages.removeWhere((CircleMessage m) => m.id == id);
        if (thread.messages.length != before) return true;
      }
      return false;
    }
    final String existingContent = _str(row['content']);
    final DateTime? rowEditedAt = row['edited_at'] == null ? null : _cloudDate(row['edited_at']);
    final DateTime? rowSeenAt = row['seen_at'] == null ? null : _cloudDate(row['seen_at']);
    final String rowMedia = _pimpoCleanMediaUrl(row['media_url']).isNotEmpty
        ? _pimpoCleanMediaUrl(row['media_url'])
        : _pimpoCleanMediaUrl(row['image_url']);
    final String rowAudioUrl = _pimpoCleanMediaUrl(row['audio_url']);
    final String rowPhoto = _str(row['photo_base64']).trim();
    final String rowAudio = _str(row['audio_base64']).trim();
    final Uint8List? rowPhotoBytes = _pimpoDecodeBase64(rowPhoto);
    if (rowPhotoBytes != null) MediaStorageService.saveMediaBytes(id, rowPhotoBytes, ext: 'jpg');
    final Uint8List? rowAudioBytes = _pimpoDecodeBase64(rowAudio);
    if (rowAudioBytes != null) MediaStorageService.saveMediaBytes(id, rowAudioBytes, ext: 'm4a');
    final int? rowAudioMs = _intOrNull(row['audio_duration_ms']);
    final String rowMsgTypeRaw = _str(row['msg_type']).trim();
    final String rowMsgType = rowMsgTypeRaw.isEmpty ? 'text' : rowMsgTypeRaw;
    final Map<String, dynamic>? rowMeta = _v1MapOrNull(row['meta_json']);
    final String rowReplyTo = _str(row['reply_to_id']).trim();
    final String rowReplyPreview = _str(row['reply_preview']).trim();
    final DateTime? rowExpiresAt = row['expires_at'] == null ? null : _cloudDate(row['expires_at']);
    final Map<String, int> rowReactions = _parseReactions(row['reactions']);
    final CircleMessage? existing = circleMessageById(id);
    if (existing != null) {
      if (rowExpiresAt != null && !rowExpiresAt.isAfter(DateTime.now())) {
        for (final CircleThread thread in threads) {
          if (thread.messages.remove(existing)) return true;
        }
        return false;
      }
      bool changed = false;
      if (existingContent.isNotEmpty && existing.text != existingContent) {
        existing.text = existingContent;
        changed = true;
      }
      if (rowMedia.isNotEmpty && existing.mediaUrl != rowMedia) {
        existing.mediaUrl = rowMedia;
        changed = true;
      }
      if (rowAudioUrl.isNotEmpty && existing.audioUrl != rowAudioUrl) {
        existing.audioUrl = rowAudioUrl;
        changed = true;
      }
      if (rowAudioMs != null && existing.audioDurationMs != rowAudioMs) {
        existing.audioDurationMs = rowAudioMs;
        changed = true;
      }
      if (rowExpiresAt != null && existing.expiresAt != rowExpiresAt) {
        existing.expiresAt = rowExpiresAt;
        changed = true;
      }
      if (row.containsKey('reactions')) {
        final bool same = rowReactions.length == existing.reactions.length &&
            rowReactions.entries.every((MapEntry<String, int> e) => existing.reactions[e.key] == e.value);
        if (!same) {
          existing.reactions
            ..clear()
            ..addAll(rowReactions);
          changed = true;
        }
      }
      if (rowEditedAt != null && existing.editedAt != rowEditedAt) {
        existing.editedAt = rowEditedAt;
        changed = true;
      }
      if (rowSeenAt != null && existing.seenAt != rowSeenAt) {
        existing.seenAt = rowSeenAt;
        changed = true;
      }
      if (rowMeta != null && existing.metaJson != rowMeta) {
        existing.metaJson = rowMeta;
        changed = true;
      }
      if (rowReplyPreview.isNotEmpty && existing.replyPreview != rowReplyPreview) {
        existing.replyPreview = rowReplyPreview;
        changed = true;
      }
      if (live && !existing.mine && existing.senderId != selfId &&
          (rowMedia.isNotEmpty || rowPhotoBytes != null)) {
        unawaited(_maybeAutoSaveIncomingPhoto(
          id,
          mediaUrl: rowMedia.isNotEmpty ? rowMedia : existing.mediaUrl,
          bytes: rowPhotoBytes,
        ));
      }
      return changed;
    }
    final String contentRaw = _str(row['content']);
    if (contentRaw.isEmpty &&
        rowMedia.isEmpty &&
        rowAudioUrl.isEmpty &&
        rowPhotoBytes == null &&
        rowAudioBytes == null) {
      return false;
    }
    final String content = contentRaw.isNotEmpty
        ? contentRaw
        : ((rowAudioUrl.isNotEmpty || rowAudioBytes != null) ? 'Voice note' : 'Photo');
    final String kind = _str(row['kind'], 'room');
    final String senderId = _str(row['sender_id']);
    final String senderName = _str(row['sender_name'], 'Neighbour');
    final bool mine = senderId == selfId;
    CircleThread? thread;
    if (kind == 'direct') {
      final String recipientId = _str(row['recipient_id']);
      final String peerId = mine ? recipientId : senderId;
      if (peerId.isEmpty) return false;
      final UserProfile? profile = profiles[peerId];
      if (profile != null && isFriend(peerId)) _ensureCloudDirectThread(profile);
      for (final CircleThread t in threads) {
        if (t.kind == CircleKind.direct && t.peerId == peerId) {
          thread = t;
          break;
        }
      }
      thread ??= _ensureDirectThread(peerId, senderName, '', 0.0);
      if (profile != null) {
        thread.title = profile.displayName;
        thread.subtitle = profile.handle.isEmpty ? '' : '@${profile.handle}';
      }
    } else if (kind == 'broadcast') {
      final String roomId = _str(row['room_id']);
      thread = roomId.isEmpty ? null : threadById(roomId);
      thread ??= _firstThreadOfKind(CircleKind.broadcast);
      if (thread == null) {
        thread = CircleThread(
          id: roomId.isEmpty ? 'bc-cloud' : roomId,
          title: _defaultRoomTitle(roomId, 'Broadcast'),
          subtitle: '',
          kind: CircleKind.broadcast,
          members: 2,
        );
        threads.add(thread);
      }
    } else {
      final String roomId = _str(row['room_id']);
      thread = roomId.isEmpty ? null : threadById(roomId);
      if (thread == null) {
        thread = CircleThread(
          id: roomId.isEmpty ? 'room-cloud' : roomId,
          title: _defaultRoomTitle(roomId, 'Room'),
          subtitle: '',
          kind: CircleKind.room,
          members: 2,
        );
        threads.add(thread);
      }
    }
    thread.messages.add(
      CircleMessage(
        id: id,
        senderId: senderId,
        senderName: senderName,
        text: content,
        createdAt: _cloudDate(row['created_at']),
        mine: mine,
        delivery: mine ? DeliveryState.sent : DeliveryState.relayed,
        hops: 1,
        editedAt: rowEditedAt,
        seenAt: rowSeenAt,
        expiresAt: rowExpiresAt,
        mediaUrl: rowMedia.isEmpty ? null : rowMedia,
        audioUrl: rowAudioUrl.isEmpty ? null : rowAudioUrl,
        audioDurationMs: rowAudioMs,
        msgType: rowMsgType,
        metaJson: rowMeta,
        replyToId: rowReplyTo.isEmpty ? null : rowReplyTo,
        replyPreview: rowReplyPreview.isEmpty ? null : rowReplyPreview,
        reactions: rowReactions,
      ),
    );
    if (live && !mine && (rowMedia.isNotEmpty || rowPhotoBytes != null)) {
      unawaited(_maybeAutoSaveIncomingPhoto(
        id,
        mediaUrl: rowMedia.isEmpty ? null : rowMedia,
        bytes: rowPhotoBytes,
      ));
    }
    final CircleThread? active = activeThreadForTab(circleTab);
    if (!mine && (active == null || active.id != thread.id)) thread.unread += 1;
    if (live && !mine && senderId != selfId && senderId.isNotEmpty) {
      final UserProfile? sender = profiles[senderId];
      final String who = sender?.displayName.trim().isNotEmpty == true ? sender!.displayName.trim() : senderName;
      final String h = sender?.handle ?? '';
      final String preview = content.length > 80 ? '${content.substring(0, 80)}…' : content;
      if (rowMsgType == 'dedication') {
        final String trackTitle = _str(rowMeta?['title'], content).trim();
        final String trackArtist = _str(rowMeta?['artist']).trim();
        final String dedupeId = 'dedication_$id';
        if (!activityFeed.any((ActivityItem a) => a.id == dedupeId)) {
          _pushActivity(
            id: dedupeId,
            type: 'dedication',
            category: 'music',
            title: 'Song dedicated to you',
            body: '$who dedicated $trackTitle${trackArtist.isEmpty ? '' : ' · $trackArtist'}',
            handle: h,
            profileId: senderId,
            threadId: thread.id,
            targetId: id,
            notify: false,
          );
        }
      } else {
        _pushActivity(
          type: 'message',
          category: 'messages',
          title: 'New message from $who',
          body: preview,
          handle: h,
          profileId: senderId,
          threadId: thread.id,
          targetId: id,
        );
      }
    }
    return true;
  }

  bool _upsertCloudFriendRequest(Map<String, dynamic> row, {bool live = false}) {
    final String id = _str(row['id']).trim();
    if (id.isEmpty) return false;
    if (_bool(row['_deleted'], false)) {
      final int before = friendRequests.length;
      friendRequests.removeWhere((FriendRequest r) => r.id == id);
      return friendRequests.length != before;
    }
    final String from = _str(row['sender_id'], _str(row['from_user_id'])).trim().toLowerCase();
    final String to = _str(row['receiver_id'], _str(row['to_user_id'])).trim().toLowerCase();
    if (from.isEmpty || to.isEmpty) return false;
    final String status = _str(row['status'], 'pending').trim().toLowerCase();
    final DateTime created = row['created_at'] == null ? DateTime.now() : _cloudDate(row['created_at']);
    final int index = friendRequests.indexWhere((FriendRequest r) => r.id == id);
    if (index >= 0) {
      final FriendRequest old = friendRequests[index];
      if (old.status == status && old.fromUserId == from && old.toUserId == to) {
        if (status == 'accepted') _ensureDirectThreadForFriend(from == selfId ? to : from);
        return false;
      }
      final String oldStatus = old.status;
      old.status = status;
      if (status == 'accepted') _ensureDirectThreadForFriend(from == selfId ? to : from);
      if (live && oldStatus == 'pending' && status == 'accepted' && from == selfId && to != selfId) {
        final UserProfile? other = profiles[to];
        final String h = other?.handle ?? '';
        final String who = other?.displayName.trim().isNotEmpty == true
            ? other!.displayName.trim()
            : (h.isEmpty ? 'A neighbour' : '@$h');
        _pushActivity(
          type: 'friend_accepted',
          category: 'social',
          title: 'Friend request accepted',
          body: '$who accepted your friend request.',
          handle: h,
          profileId: to,
        );
      }
      return true;
    }
    friendRequests.add(
      FriendRequest(id: id, fromUserId: from, toUserId: to, status: status, createdAt: created),
    );
    if (status == 'accepted') _ensureDirectThreadForFriend(from == selfId ? to : from);
    if (live && status == 'pending' && to == selfId && from != selfId) {
      final UserProfile? sender = profiles[from];
      final String h = sender?.handle ?? '';
      final String who = sender?.displayName.trim().isNotEmpty == true ? sender!.displayName.trim() : 'A neighbour';
      _pushActivity(
        type: 'friend_request',
        category: 'social',
        title: 'New friend request',
        body: '$who${h.isEmpty ? '' : ' (@$h)'} wants to connect.',
        handle: h,
        profileId: from,
        friendRequestId: id,
      );
    }
    return true;
  }

  bool _upsertCloudReport(Map<String, dynamic> row) {
    final String id = _str(row['id']).trim();
    if (id.isEmpty) return false;
    if (_bool(row['_deleted'], false)) {
      final int before = reports.length;
      reports.removeWhere((AppReport r) => r.id == id);
      return reports.length != before;
    }
    final AppReport? parsed = AppReport.fromJson(row);
    if (parsed == null) return false;
    final int index = reports.indexWhere((AppReport r) => r.id == id);
    if (index >= 0) {
      final AppReport old = reports[index];
      if (old.reason == parsed.reason &&
          old.targetId == parsed.targetId &&
          old.resolved == parsed.resolved &&
          old.resolvedAt == parsed.resolvedAt) {
        return false;
      }
      reports[index] = parsed;
      return true;
    }
    reports.insert(0, parsed);
    return true;
  }

  CircleThread? _firstThreadOfKind(CircleKind kind) {
    for (final CircleThread thread in threads) {
      if (thread.kind == kind) return thread;
    }
    return null;
  }

  String _defaultRoomTitle(String id, String fallback) => switch (id) {
        'room-community' => 'Community Square',
        'room-relief' => 'Riverside Neighbors',
        'room-market' => 'Market Circle',
        'bc-alerts' => 'Riverside Alerts',
        'bc-civic' => 'Civic Bulletin',
        _ => fallback,
      };

  bool _upsertCloudSwap(Map<String, dynamic> row) {
    final String id = _str(row['id']).trim();
    if (id.isEmpty) return false;
    final String status = _str(row['status'], 'open');
    final SwapListing? existing = swapListingById(id);
    if (existing != null) {
      if (status == 'requested' && existing.ownerId == selfId) {
        incomingSwapRequests[id] = '${_str(row['owner_name'], 'A neighbour')} requested this swap.';
        return true;
      }
      return false;
    }
    final String ownerId = _str(row['owner_id']);
    swapListings.insert(
      0,
      SwapListing(
        id: id,
        title: _str(row['title'], 'Mesh swap'),
        description: _str(row['description']),
        ownerName: _str(row['owner_name'], 'Neighbour'),
        ownerId: ownerId,
        category: _swapCategoryOr(row['category'], SwapCategory.tools),
        distanceKm: 0.7,
        createdAt: _cloudDate(row['created_at']),
        offer: true,
        lookingFor: _str(row['looking_for']),
        location: _str(row['location'], 'Nearby'),
        mine: ownerId == selfId,
        delivery: DeliveryState.relayed,
        deliveryHops: 1,
      ),
    );
    return true;
  }

  bool _ingestCloudSos(Map<String, dynamic> row) {
    final String id = _str(row['id']).trim();
    if (id.isEmpty) return false;
    final String senderId = _str(row['sender_id']);
    if (senderId == selfId) return false;
    final bool active = _bool(row['active'], true);
    final String senderName = _str(row['sender_name'], 'Neighbour');
    if (active) {
      if (sosLogs.any((SosLogEntry e) => e.id == id)) return false;
      final String category = _str(row['category'], 'medical');
      final String note = _str(row['note']);
      sosLogs.insert(
        0,
        SosLogEntry(
          id: id,
          time: _cloudDate(row['created_at']),
          sender: senderName,
          message: '${category.toUpperCase()}${note.isEmpty ? '' : ' — $note'}',
          transport: 'Cloud Sync',
        ),
      );
      return true;
    }
    final String downId = '$id-down';
    if (sosLogs.any((SosLogEntry e) => e.id == downId)) return false;
    sosLogs.insert(
      0,
      SosLogEntry(
        id: downId,
        time: DateTime.now(),
        sender: senderName,
        message: 'Stood down their alert.',
        transport: 'Cloud Sync',
      ),
    );
    return true;
  }

  Future<bool> _syncProfileToCloud() async {
    if (!isLoggedIn || handle.isEmpty) return true;
    final UserProfile? own = profiles[selfId];
    final Map<String, dynamic> fields = <String, dynamic>{
      'handle': handle,
      'display_name': identity.name,
      'bio': own?.bio ?? '',
      'public_key': crypto.publicKey,
      'area': myArea,
      'status_text': own?.statusText ?? '',
      'accent_color': own?.accentColor ?? '',
      'interests': _interestsToDb(own?.interests ?? const <String>[]),
      if ((own?.avatarUrl ?? '').trim().isNotEmpty) 'avatar_url': own!.avatarUrl.trim(),
      'device_name': deviceName,
      'device_os': deviceOs,
      'app_version': appVersion,
      'daily_active_sec': dailyActiveSec,
      'daily_listen_sec': dailyListenSec,
      'streak_days': streakDays,
      'show_on_radar': showOnRadar && (own?.locationPrecision ?? 'exact') != 'hidden',
      'radar_visible': showOnRadar && (own?.locationPrecision ?? 'exact') != 'hidden',
      'last_seen': DateTime.now().toUtc().toIso8601String(),
      if (showOnRadar && v1ShareLat != null && v1ShareLng != null) 'lat': v1ShareLat,
      if (showOnRadar && v1ShareLat != null && v1ShareLng != null) 'lng': v1ShareLng,
      if (!showOnRadar || (own?.locationPrecision ?? 'exact') == 'hidden') 'lat': null,
      if (!showOnRadar || (own?.locationPrecision ?? 'exact') == 'hidden') 'lng': null,
      if (showOnRadar && myLocationUpdatedAt != null)
        'location_updated_at': myLocationUpdatedAt!.toUtc().toIso8601String(),
      if (own != null) ...<String, dynamic>{
        'anthem_json': own.anthemJson,
        'badges': own.badges,
        'ghosted_ids': own.ghostedIds,
        'hidden_chat_ids': own.hiddenChatIds,
        'blocked_ids': own.blockedIds,
        'location_precision': own.locationPrecision,
        'broadcasts_unsubscribed': _broadcastsUnsubscribed || own.broadcastsUnsubscribed,
        'consent_prefs': own.consentPrefs,
      },
    };
    final bool ok = await SupabaseService.updateProfileFields(selfId, fields);
    if (!ok) {
      _enqueueOutbox('profile_update', <String, dynamic>{'id': selfId, 'fields': fields});
    }
    if (!_disposed) _notify();
    return ok;
  }

  Future<void> _updateDeviceInfoInCloud() async {
    if (!isLoggedIn || selfId.isEmpty) return;
    final UserProfile? own = profiles[selfId];
    if (own != null) {
      own.deviceName = deviceName;
      own.deviceOs = deviceOs;
      own.appVersion = appVersion;
      own.showOnRadar = showOnRadar;
      own.lastSeen = DateTime.now();
    }
    final Map<String, dynamic> fields = <String, dynamic>{
      'device_name': deviceName,
      'device_os': deviceOs,
      'app_version': appVersion,
      'show_on_radar': showOnRadar,
      'radar_visible': showOnRadar,
      'last_seen': DateTime.now().toUtc().toIso8601String(),
    };
    final bool ok = await SupabaseService.updateProfileFields(selfId, fields);
    if (!ok) {
      _enqueueOutbox('profile_update', <String, dynamic>{'id': selfId, 'fields': fields});
    }
  }

  void _loadStoredLocation() {
    final String? raw = prefs.getString(_kLocation);
    if (raw == null) return;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      myLat = _doubleOrNull(decoded['lat']);
      myLng = _doubleOrNull(decoded['lng']);
      myArea = _str(decoded['area']).trim();
      myAccuracy = _doubleOrNull(decoded['accuracy']);
      final Object? updated = decoded['updated_at'];
      if (updated is num) {
        myLocationUpdatedAt = DateTime.fromMillisecondsSinceEpoch(updated.toInt());
      } else if (updated != null) {
        myLocationUpdatedAt = DateTime.tryParse(updated.toString());
      }
    } catch (_) {
      // Ignore corrupt saved location.
    }
  }

  Future<void> _saveStoredLocation() async {
    try {
      await prefs.setString(
        _kLocation,
        jsonEncode(<String, dynamic>{
          'lat': myLat,
          'lng': myLng,
          'area': myArea,
          'accuracy': myAccuracy,
          'updated_at': myLocationUpdatedAt?.millisecondsSinceEpoch,
        }),
      );
    } catch (_) {}
  }

  void _loadWaveCooldowns() {
    final String? raw = prefs.getString(_kWaveCooldowns);
    if (raw == null) return;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final DateTime now = DateTime.now();
      decoded.forEach((Object? key, Object? value) {
        final String id = (key ?? '').toString();
        DateTime? at;
        if (value is num) {
          at = DateTime.fromMillisecondsSinceEpoch(value.toInt());
        } else if (value != null) {
          at = DateTime.tryParse(value.toString());
        }
        if (id.isNotEmpty && at != null && now.difference(at).inMilliseconds < 60000) {
          _waveCooldowns[id] = at;
        }
      });
    } catch (_) {
      // Ignore corrupt wave cooldown cache.
    }
  }

  Future<void> _saveWaveCooldowns() async {
    try {
      await prefs.setString(
        _kWaveCooldowns,
        jsonEncode(_waveCooldowns.map((String k, DateTime v) => MapEntry<String, int>(k, v.millisecondsSinceEpoch))),
      );
    } catch (_) {}
  }

  Future<void> _clearRadarLocation() async {
    unawaited(_stopRadarPositionStream());
    final UserProfile? own = profiles[selfId];
    if (own != null) {
      own.showOnRadar = false;
      own.lat = null;
      own.lng = null;
    }
    myLat = null;
    myLng = null;
    myAccuracy = null;
    myLocationUpdatedAt = null;
    await prefs.remove(_kLocation);
    if (isLoggedIn) {
      final Map<String, dynamic> fields = <String, dynamic>{
        'show_on_radar': false,
        'radar_visible': false,
        'lat': null,
        'lng': null,
      };
      final bool ok = await SupabaseService.updateProfileFields(selfId, fields);
      if (!ok) {
        _enqueueOutbox('profile_update', <String, dynamic>{'id': selfId, 'fields': fields});
      }
    }
    if (!_disposed) _notify();
  }

  Future<bool> _ensureLocationReady() async {
    if (Platform.isLinux) return false;
    try {
      final bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return false;
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      return permission != LocationPermission.denied && permission != LocationPermission.deniedForever;
    } catch (_) {
      return false;
    }
  }

  AndroidSettings _radarLocationSettings() => AndroidSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 3,
        intervalDuration: const Duration(seconds: 5),
        forceLocationManager: false,
      );

  AndroidSettings _radarCurrentSettings() => AndroidSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: const Duration(seconds: 8),
        forceLocationManager: false,
      );

  Future<void> _applyRadarPosition(Position position) async {
    final String precision = profiles[selfId]?.locationPrecision ?? 'exact';
    if (precision == 'hidden') return;
    final double lat = double.parse(position.latitude.toStringAsFixed(6));
    final double lng = double.parse(position.longitude.toStringAsFixed(6));
    final double sharedLat = precision == 'fuzzy'
        ? double.parse(lat.toStringAsFixed(2))
        : lat;
    final double sharedLng = precision == 'fuzzy'
        ? double.parse(lng.toStringAsFixed(2))
        : lng;
    myLat = lat;
    myLng = lng;
    myAccuracy = position.accuracy.isFinite ? position.accuracy : null;
    myLocationUpdatedAt = DateTime.now();
    if (myArea.isEmpty) myArea = 'Local area';
    final UserProfile? own = profiles[selfId];
    if (own != null) {
      own.lat = sharedLat;
      own.lng = sharedLng;
      own.showOnRadar = true;
      own.lastSeen = DateTime.now();
      own.locationUpdatedAt = DateTime.now();
    } else {
      profiles[selfId] = UserProfile(
        id: selfId,
        handle: handle,
        displayName: identity.name,
        bio: '',
        publicKey: crypto.publicKey,
        lastSeen: DateTime.now(),
        lat: sharedLat,
        lng: sharedLng,
        area: myArea,
        status: 'approved',
        deviceName: deviceName,
        deviceOs: deviceOs,
        appVersion: appVersion,
        showOnRadar: true,
        presenceMode: _presenceMode,
        realOnline: true,
        realLastSeen: DateTime.now(),
        email: isLoggedIn ? accountEmail : '',
        nowPlaying: '',
      );
    }
    await _saveStoredLocation();
    if (!_disposed) _notify();
  }

  Future<void> _requestLocationAndSync() async {
    if (_disposed) return;
    if ((profiles[selfId]?.locationPrecision ?? 'exact') == 'hidden') return;
    if (!showOnRadar) {
      await _clearRadarLocation();
      return;
    }
    if (Platform.isLinux) return;
    radarLocating = true;
    _notify();
    try {
      if (!await _ensureLocationReady()) {
        radarSyncError = 'Location permission required for Radar.';
        return;
      }
      Position? position;
      try {
        position = await Geolocator.getCurrentPosition(
          locationSettings: _radarCurrentSettings(),
        ).timeout(const Duration(seconds: 9));
      } catch (_) {
        position = await Geolocator.getLastKnownPosition(forceAndroidLocationManager: true);
      }
      if (position == null || _disposed) {
        radarSyncError = 'No GPS fix yet. Move to open sky and tap Refresh GPS.';
        return;
      }
      await _applyRadarPosition(position);
      if (isLoggedIn) {
        final String stamp = DateTime.now().toUtc().toIso8601String();
        final Map<String, dynamic> fields = _v1LocationFields(stamp);
        final bool ok = await SupabaseService.updateProfileFields(selfId, fields);
        if (!ok) {
          _enqueueOutbox('profile_update', <String, dynamic>{'id': selfId, 'fields': fields});
        }
      }
      unawaited(V1SafetyService.instance.onLocationSynced(this));
      radarSyncError = null;
      if (_radarTabActive && showOnRadar) unawaited(_startRadarPositionStream());
    } catch (_) {
      radarSyncError = 'Radar GPS sync failed. Check permissions and try again.';
    } finally {
      radarLocating = false;
      if (!_disposed) _notify();
    }
  }

  Future<void> _startRadarPositionStream() async {
    if (_disposed || Platform.isLinux || !_radarTabActive || !showOnRadar) return;
    if ((profiles[selfId]?.locationPrecision ?? 'exact') == 'hidden') return;
    if (_positionStreamSub != null) return;
    if (!await _ensureLocationReady()) return;
    if (_disposed || !_radarTabActive || !showOnRadar || _positionStreamSub != null) return;
    if ((profiles[selfId]?.locationPrecision ?? 'exact') == 'hidden') return;
    try {
      final Stream<Position> stream = Geolocator.getPositionStream(
        locationSettings: _radarLocationSettings(),
      );
      _positionStreamSub = stream.listen(
        (Position position) => unawaited(_onLiveRadarPosition(position)),
        onError: (_) {},
        cancelOnError: false,
      );
    } catch (_) {
      // Stream is best-effort; manual Refresh GPS still works.
    }
  }

  Future<void> _stopRadarPositionStream() async {
    final StreamSubscription<Position>? sub = _positionStreamSub;
    _positionStreamSub = null;
    if (sub != null) {
      try {
        await sub.cancel();
      } catch (_) {}
    }
  }

  Future<void> _onLiveRadarPosition(Position position) async {
    if (_disposed || !_radarTabActive || !showOnRadar) return;
    if ((profiles[selfId]?.locationPrecision ?? 'exact') == 'hidden') return;
    await _applyRadarPosition(position);
    final double? lat = myLat;
    final double? lng = myLng;
    if (lat == null || lng == null) return;
    final DateTime now = DateTime.now();
    final DateTime? lastAt = _lastRadarPushAt;
    bool due = lastAt == null || now.difference(lastAt) >= const Duration(seconds: 5);
    if (!due && _lastRadarPushLat != null && _lastRadarPushLng != null) {
      if (haversineKm(_lastRadarPushLat!, _lastRadarPushLng!, lat, lng) * 1000 >= 5) due = true;
    }
    if (!due) return;
    await _pushLiveRadarLocation(lat, lng, now);
  }

  Future<void> _pushLiveRadarLocation(double lat, double lng, DateTime now) async {
    if (!isLoggedIn || _radarPushInFlight || _disposed) return;
    _radarPushInFlight = true;
    _lastRadarPushAt = now;
    _lastRadarPushLat = lat;
    _lastRadarPushLng = lng;
    try {
      final String stamp = now.toUtc().toIso8601String();
      await SupabaseService.updateProfileFields(selfId, _v1LocationFields(stamp));
    } catch (_) {
      // Live location pushes retry automatically on the next GPS update.
    } finally {
      _radarPushInFlight = false;
    }
  }

  void _startRadarSyncTimer({bool immediate = false}) {
    if (_disposed) return;
    _radarSyncTimer?.cancel();
    _radarSyncTimer = Timer.periodic(const Duration(minutes: 2), (_) {
      if (!_disposed) unawaited(_syncRadarInBackground());
    });
    if (immediate) unawaited(_syncRadarInBackground());
  }

  void _stopRadarSyncTimer() {
    _radarSyncTimer?.cancel();
    _radarSyncTimer = null;
  }

  /// v0.9.12: background Radar heartbeat. Runs on launch and every 2 minutes
  /// for any logged-in user who granted Location and has Visible on Radar ON.
  Future<void> _syncRadarInBackground() async {
    if (_disposed || Platform.isLinux || _radarBgSyncInFlight) return;
    if (!isLoggedIn || !showOnRadar) return;
    if ((profiles[selfId]?.locationPrecision ?? 'exact') == 'hidden') return;
    _radarBgSyncInFlight = true;
    try {
      final LocationPermission permission = await Geolocator.checkPermission();
      final bool granted = permission == LocationPermission.whileInUse ||
          permission == LocationPermission.always;
      if (!granted) return;
      final bool serviceOn = await Geolocator.isLocationServiceEnabled();
      if (!serviceOn) return;
      Position? position;
      try {
        position = await Geolocator.getCurrentPosition(
          locationSettings: _radarCurrentSettings(),
        ).timeout(const Duration(seconds: 8));
      } catch (_) {
        position = await Geolocator.getLastKnownPosition(forceAndroidLocationManager: true);
      }
      if (position == null || _disposed || !showOnRadar || !isLoggedIn) return;
      await _applyRadarPosition(position);
      final String stamp = DateTime.now().toUtc().toIso8601String();
      final Map<String, dynamic> fields = _v1LocationFields(stamp);
      final bool ok = await SupabaseService.updateProfileFields(selfId, fields);
      if (!ok) {
        _enqueueOutbox('profile_update', <String, dynamic>{'id': selfId, 'fields': fields});
      }
      unawaited(V1SafetyService.instance.onLocationSynced(this));
    } catch (_) {
      // Best-effort; next timer tick or manual refresh retries.
    } finally {
      _radarBgSyncInFlight = false;
    }
  }

  void setRadarTabActive(bool active) {
    if (_radarTabActive == active) return;
    _radarTabActive = active;
    if (active) {
      SupabaseService.subscribeRealtime(handler: _handleCloudRow);
      if (isLoggedIn) unawaited(_refreshProfiles());
      if (showOnRadar) {
        if (myLat == null) unawaited(_requestLocationAndSync());
        unawaited(_startRadarPositionStream());
      }
    } else {
      unawaited(_stopRadarPositionStream());
    }
  }

  double? get v1ShareLat {
    final double? lat = myLat;
    if (lat == null || !lat.isFinite) return null;
    final String precision = profiles[selfId]?.locationPrecision ?? 'exact';
    if (precision == 'hidden') return null;
    if (precision == 'fuzzy') return double.tryParse(lat.toStringAsFixed(2)) ?? lat;
    return lat;
  }

  double? get v1ShareLng {
    final double? lng = myLng;
    if (lng == null || !lng.isFinite) return null;
    final String precision = profiles[selfId]?.locationPrecision ?? 'exact';
    if (precision == 'hidden') return null;
    if (precision == 'fuzzy') return double.tryParse(lng.toStringAsFixed(2)) ?? lng;
    return lng;
  }

  Map<String, dynamic> _v1LocationFields(String stamp) {
    final double? lat = v1ShareLat;
    final double? lng = v1ShareLng;
    final bool hidden = (profiles[selfId]?.locationPrecision ?? 'exact') == 'hidden';
    return <String, dynamic>{
      'lat': lat,
      'lng': lng,
      'area': myArea,
      'location_updated_at': stamp,
      'last_seen': stamp,
      'radar_visible': !hidden,
      'show_on_radar': !hidden,
      'location_precision': profiles[selfId]?.locationPrecision ?? 'exact',
    };
  }

  Future<void> applyV1LocationPrecision() async {
    final UserProfile? own = profiles[selfId];
    if (own == null) return;
    final String precision = own.locationPrecision;
    if (precision == 'hidden') {
      own.lat = null;
      own.lng = null;
      myLat = null;
      myLng = null;
      myAccuracy = null;
      await _stopRadarPositionStream();
      await prefs.remove(_kLocation);
      if (isLoggedIn) {
        final Map<String, dynamic> fields = <String, dynamic>{
          'lat': null,
          'lng': null,
          'radar_visible': false,
          'show_on_radar': false,
          'location_precision': 'hidden',
        };
        final bool ok = await SupabaseService.updateProfileFields(selfId, fields);
        if (!ok) {
          _enqueueOutbox('profile_update', <String, dynamic>{'id': selfId, 'fields': fields});
        }
      }
      _persistOwnProfile();
      _notify();
      return;
    }
    if (showOnRadar) {
      await _requestLocationAndSync();
      final UserProfile? refreshed = profiles[selfId];
      if (refreshed != null) {
        refreshed.lat = v1ShareLat;
        refreshed.lng = v1ShareLng;
      }
      _persistOwnProfile();
      if (isLoggedIn) {
        final Map<String, dynamic> fields = <String, dynamic>{
          'lat': v1ShareLat,
          'lng': v1ShareLng,
          'location_precision': precision,
        };
        final bool ok = await SupabaseService.updateProfileFields(selfId, fields);
        if (!ok) {
          _enqueueOutbox('profile_update', <String, dynamic>{'id': selfId, 'fields': fields});
        }
      }
    } else if (isLoggedIn) {
      final Map<String, dynamic> fields = <String, dynamic>{
        'lat': null,
        'lng': null,
        'location_precision': precision,
      };
      final bool ok = await SupabaseService.updateProfileFields(selfId, fields);
      if (!ok) {
        _enqueueOutbox('profile_update', <String, dynamic>{'id': selfId, 'fields': fields});
      }
    }
    _notify();
  }

  Future<void> updateOwnV1ProfileFields(Map<String, dynamic> fields) async {
    final UserProfile? own = profiles[selfId];
    if (own == null || fields.isEmpty) return;
    if (fields.containsKey('anthem_json')) {
      own.anthemJson = _v1MapOrNull(fields['anthem_json']);
    }
    if (fields.containsKey('badges')) {
      own.badges = _v1StringList(fields['badges']);
    }
    if (fields.containsKey('ghosted_ids')) {
      own.ghostedIds = _v1StringList(fields['ghosted_ids']);
    }
    if (fields.containsKey('hidden_chat_ids')) {
      own.hiddenChatIds = _v1StringList(fields['hidden_chat_ids']);
    }
    if (fields.containsKey('blocked_ids')) {
      own.blockedIds = _v1StringList(fields['blocked_ids']);
    }
    if (fields.containsKey('location_precision')) {
      own.locationPrecision = _normalizeV1Precision(fields['location_precision']);
    }
    if (fields.containsKey('broadcasts_unsubscribed')) {
      final bool value = _bool(fields['broadcasts_unsubscribed']) ||
          _str(fields['broadcasts_unsubscribed']).toLowerCase() == 'true';
      own.broadcastsUnsubscribed = value;
      _broadcastsUnsubscribed = value;
      unawaited(prefs.setBool(_kBroadcastsUnsubscribed, value));
    }
    if (fields.containsKey('consent_prefs')) {
      own.consentPrefs = _v1MapOrNull(fields['consent_prefs']) ?? <String, dynamic>{};
    }
    _persistOwnProfile();
    _notify();
    if (!isLoggedIn) return;
    final bool ok = await SupabaseService.updateProfileFields(selfId, fields);
    if (!ok) {
      _enqueueOutbox('profile_update', <String, dynamic>{'id': selfId, 'fields': fields});
    }
  }

  Future<void> setBroadcastsUnsubscribed(bool value) async {
    _broadcastsUnsubscribed = value;
    unawaited(prefs.setBool(_kBroadcastsUnsubscribed, value));
    final UserProfile? own = profiles[selfId];
    if (own != null) {
      await updateOwnV1ProfileFields(<String, dynamic>{'broadcasts_unsubscribed': value});
    } else {
      _notify();
    }
  }

  Future<void> setConsentPrefs(Map<String, dynamic> values) async {
    final UserProfile? own = profiles[selfId];
    if (own == null) return;
    await updateOwnV1ProfileFields(<String, dynamic>{
      'consent_prefs': Map<String, dynamic>.from(values),
    });
  }

  Future<bool> toggleBlocked(String userId) async {
    final String id = userId.trim();
    final UserProfile? own = profiles[selfId];
    if (id.isEmpty || id == selfId || own == null) return false;
    final List<String> next = List<String>.from(own.blockedIds);
    if (next.contains(id)) {
      next.removeWhere((String value) => value == id);
    } else {
      next.add(id);
    }
    own.blockedIds = next;
    _persistOwnProfile();
    _notify();
    if (isLoggedIn) {
      final Map<String, dynamic> fields = <String, dynamic>{'blocked_ids': next};
      final bool ok = await SupabaseService.updateProfileFields(selfId, fields);
      if (!ok) {
        _enqueueOutbox('profile_update', <String, dynamic>{'id': selfId, 'fields': fields});
      }
    }
    return true;
  }

  CircleThread? ensureDirectThreadFor(String friendId) {
    final String peer = friendId.trim();
    if (peer.isEmpty) return null;
    final UserProfile? profile = profiles[peer];
    if (profile != null) {
      _ensureCloudDirectThread(profile);
    }
    for (final CircleThread thread in threads) {
      if (thread.kind == CircleKind.direct && thread.peerId == peer) {
        _persistCircles();
        _notify();
        return thread;
      }
    }
    return null;
  }

  Future<void> setShowOnRadar(bool value) async {
    if (showOnRadar == value) return;
    showOnRadar = value;
    await prefs.setBool(_kShowOnRadar, value);
    final UserProfile? own = profiles[selfId];
    if (own != null) own.showOnRadar = value;
    _notify();
    if (value) {
      await _requestLocationAndSync();
      _startRadarSyncTimer();
      if (_radarTabActive) unawaited(_startRadarPositionStream());
      if (isLoggedIn) await _updateDeviceInfoInCloud();
    } else {
      await _clearRadarLocation();
      if (isLoggedIn) unawaited(_updateDeviceInfoInCloud());
    }
    _logEvent('radar_toggle', 'radar', value ? 'Turned Show on Radar ON' : 'Turned Show on Radar OFF');
    _syncRadarPingSeen();
  }

  void setRadarRadiusKm(double km) {
    final double next = km <= 0 ? 0 : km.clamp(1.0, 50.0).toDouble();
    if ((radarRadiusKm - next).abs() < 0.01) return;
    radarRadiusKm = next;
    unawaited(prefs.setDouble(_kRadarRadius, next));
    _notify();
  }

  Future<void> refreshRadarLocation() {
    radarSyncError = null;
    return _requestLocationAndSync();
  }

  Future<void> refresh() async {
    await SupabaseService.pingHealth();
    await _syncFromCloud();
    if (isLoggedIn) {
      await _ensureOwnCloudProfile();
      await _flushOutbox();
      if (profileSyncError == null) await _updateDeviceInfoInCloud();
    } else {
      await _flushOutbox();
    }
    await _refreshProfiles();
    if (isAdmin) await refreshAdminUsers();
    _syncRadarPingSeen(announce: true);
    if (!_disposed) _notify();
  }

  Future<bool> pingCloudHealth() async {
    final bool online = await SupabaseService.pingHealth();
    if (!_disposed) _notify();
    return online;
  }

  void setOfflineMeshMode(bool value) {
    if (offlineMeshMode == value) return;
    offlineMeshMode = value;
    unawaited(prefs.setBool(_kOfflineMesh, value));
    if (value) {
      bleEnabled = true;
      wifiEnabled = true;
      startMesh();
    } else {
      bleEnabled = false;
      wifiEnabled = false;
      relayMode = false;
    }
    _notify();
  }

  String _directRoomId(String a, String b) {
    final List<String> ids = <String>[a, b]..sort();
    return 'dm-${ids[0]}-${ids[1]}';
  }

  // ---------------------------------------------------------------------------
  // Profile + persistence
  // ---------------------------------------------------------------------------

  void _loadProfile() {
    _presenceMode = pimpoNormalizePresenceMode(prefs.getString(_kPresenceMode), fallback: _presenceMode);
    NotificationService.setDnd(notificationsMuted);
    String name = identity.name;
    String loadedHandle = '';
    String bio = '';
    String statusText = '';
    String accentColor = '';
    String avatarBase64 = '';
    String avatarUrl = '';
    String area = '';
    List<String> interests = const <String>[];
    List<String> blockedIds = const <String>[];
    String storedStatus = 'approved';
    bool isAdmin = false;
    bool storedRadar = showOnRadar;
    bool storedBroadcasts = _broadcastsUnsubscribed;
    Map<String, dynamic> storedConsent = <String, dynamic>{};
    final String? raw = prefs.getString(_kProfile);
    if (raw != null) {
      try {
        final Object? decoded = jsonDecode(raw);
        if (decoded is Map) {
          final Map<String, dynamic> map = Map<String, dynamic>.from(decoded);
          final String storedId = _str(map['id']).trim();
          final bool sameAccount = isLoggedIn ? (storedId.isEmpty || storedId == authUserId) : true;
          if (sameAccount) {
            final String storedName = _str(map['displayName']).trim();
            if (storedName.isNotEmpty) name = storedName;
            loadedHandle = _sanitizeHandle(_str(map['handle']));
            bio = _str(map['bio']);
            statusText = _str(map['statusText']);
            accentColor = _str(map['accentColor']);
            avatarBase64 = _str(map['avatarBase64']);
            avatarUrl = _pimpoCleanMediaUrl(map['avatarUrl']);
            if (avatarBase64.trim().isNotEmpty) {
              final Uint8List? avatarBytes = _pimpoDecodeBase64(avatarBase64);
              if (avatarBytes != null) MediaStorageService.saveAvatarBytes(selfId, avatarBytes);
            }
            area = _str(map['area']).trim();
            interests = _parseInterestsList(map['interests']);
            blockedIds = _v1StringList(map['blockedIds'] ?? map['blocked_ids']);
            final String rawStatus = _str(map['status']).trim().toLowerCase();
            if (rawStatus == 'pending' || rawStatus == 'rejected' || rawStatus == 'approved') {
              storedStatus = rawStatus;
            }
            isAdmin = _bool(map['isAdmin']);
            if (map.containsKey('showOnRadar')) storedRadar = _bool(map['showOnRadar'], storedRadar);
            if (map.containsKey('broadcastsUnsubscribed')) {
              storedBroadcasts = _bool(map['broadcastsUnsubscribed'], storedBroadcasts);
            }
            storedConsent = _v1MapOrNull(map['consentPrefs']) ?? storedConsent;
          }
        }
      } catch (_) {
        // Corrupt profile falls back to the local identity.
      }
    }
    handle = loadedHandle;
    if (area.isNotEmpty) myArea = area;
    _cachedOwnStatus = storedStatus;
    _broadcastsUnsubscribed =
        prefs.getBool(_kBroadcastsUnsubscribed) ?? storedBroadcasts;
    profiles[selfId] = UserProfile(
      id: selfId,
      handle: loadedHandle,
      displayName: name,
      bio: bio,
      publicKey: '',
      lastSeen: DateTime.now(),
      lat: myLat,
      lng: myLng,
      area: myArea,
      status: storedStatus,
      isAdmin: isAdmin,
      statusText: statusText,
      accentColor: accentColor,
      interests: interests,
      avatarBase64: '',
      avatarUrl: avatarUrl,
      deviceName: deviceName,
      deviceOs: deviceOs,
      appVersion: appVersion,
      showOnRadar: storedRadar,
      presenceMode: _presenceMode,
      realOnline: true,
      realLastSeen: DateTime.now(),
      email: isLoggedIn ? accountEmail : '',
      blockedIds: blockedIds,
      broadcastsUnsubscribed: _broadcastsUnsubscribed,
      consentPrefs: storedConsent,
    );
    if (name != identity.name) {
      identity = MeshIdentity(
        id: identity.id,
        name: name,
        device: identity.device,
        createdAt: identity.createdAt,
      );
      unawaited(prefs.setString(MeshIdentity.prefsKey, jsonEncode(identity.toJson())));
    }
  }

  void _persistOwnProfile() {
    final UserProfile? own = profiles[selfId];
    if (own == null) return;
    unawaited(
      prefs.setString(
        _kProfile,
        jsonEncode(<String, dynamic>{
          'id': selfId,
          'displayName': own.displayName,
          'handle': own.handle,
          'bio': own.bio,
          'status': own.status,
          'isAdmin': own.isAdmin,
          'statusText': own.statusText,
          'accentColor': own.accentColor,
          'interests': own.interests,
          'avatarUrl': own.avatarUrl,
          'area': own.area,
          'showOnRadar': own.showOnRadar,
          'deviceName': own.deviceName,
          'deviceOs': own.deviceOs,
          'appVersion': own.appVersion,
          'presenceMode': own.presenceMode,
          'realOnline': own.realOnline,
          'realLastSeen': own.realLastSeen?.millisecondsSinceEpoch,
          'email': own.email,
          'anthemJson': own.anthemJson,
          'badges': own.badges,
          'ghostedIds': own.ghostedIds,
          'hiddenChatIds': own.hiddenChatIds,
          'blockedIds': own.blockedIds,
          'locationPrecision': own.locationPrecision,
          'broadcastsUnsubscribed': _broadcastsUnsubscribed || own.broadcastsUnsubscribed,
          'consentPrefs': own.consentPrefs,
        }),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // v0.7.0 presence, local notifications, activity feed, scan & approvals
  // ---------------------------------------------------------------------------

  void _startPresenceTimer() {
    _presenceTimer?.cancel();
    _presenceTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (!_disposed && isLoggedIn) unawaited(_heartbeatPresence());
    });
  }

  Future<void> setPresenceMode(String raw) async {
    final String next = pimpoNormalizePresenceMode(raw);
    if (next == _presenceMode) return;
    final String previous = _presenceMode;
    _presenceMode = next;
    NotificationService.setDnd(notificationsMuted);
    final UserProfile? own = profiles[selfId];
    if (own != null) own.presenceMode = next;
    await prefs.setString(_kPresenceMode, next);
    _persistOwnProfile();
    _applyScanNotification();
    _logEvent(
      'presence_change',
      'auth',
      'Changed presence from ${pimpoNormalizePresenceMode(previous).toUpperCase()} to ${next.toUpperCase()}',
    );
    if (isLoggedIn) unawaited(_syncPresenceToCloud());
    _notify();
  }

  Future<void> _heartbeatPresence() async {
    if (!isLoggedIn || _disposed) return;
    await _syncPresenceToCloud(online: true);
  }

  Future<void> _syncPresenceToCloud({bool online = true}) async {
    if (!isLoggedIn) return;
    final DateTime now = DateTime.now();
    final UserProfile? own = profiles[selfId];
    if (own != null) {
      own.presenceMode = _presenceMode;
      own.realOnline = online;
      own.realLastSeen = now;
      own.lastSeen = now;
    }
    _persistOwnProfile();
    await SupabaseService.syncPresence(
      id: selfId,
      presenceMode: _presenceMode,
      realOnline: online,
      realLastSeen: now,
      appVersionValue: appVersion,
    );
  }

  Future<void> _flushPendingSignupLog() async {
    if (!isLoggedIn) return;
    try {
      final bool pending = prefs.getBool(_kSignupLogPending) ?? false;
      if (!pending) return;
      await prefs.remove(_kSignupLogPending);
      _logEvent('signup', 'auth', 'Created account @${handle.isEmpty ? 'user' : handle}');
    } catch (_) {}
  }

  void _applyScanNotification() {
    if (backgroundScanEnabled && _presenceMode != 'dnd') {
      unawaited(NotificationService.showScanning(true));
    } else {
      unawaited(NotificationService.showScanning(false));
    }
  }

  void toggleBackgroundScan() {
    unawaited(setBackgroundScanEnabled(!backgroundScanEnabled));
  }

  void toggleAutoSaveMedia() {
    unawaited(setAutoSaveMedia(!autoSaveMedia));
  }

  Future<void> setAutoSaveMedia(bool value) async {
    if (autoSaveMedia == value) return;
    autoSaveMedia = value;
    await prefs.setBool(_kAutoSaveMedia, value);
    _notify();
  }

  Future<void> setBackgroundScanEnabled(bool value) async {
    if (backgroundScanEnabled == value) return;
    backgroundScanEnabled = value;
    await prefs.setBool(_kBackgroundScan, value);
    if (value) {
      _startBackgroundScan();
      _applyScanNotification();
      lastBackgroundScanAt = DateTime.now();
      _logEvent('radar_background_scan', 'radar', 'Turned background Radar scanning ON');
      unawaited(_runBackgroundScan());
    } else {
      _scanTimer?.cancel();
      _scanTimer = null;
      unawaited(NotificationService.showScanning(false));
      _logEvent('radar_background_scan', 'radar', 'Turned background Radar scanning OFF');
    }
    _notify();
  }

  void _startBackgroundScan() {
    _scanTimer?.cancel();
    _scanTimer = Timer.periodic(const Duration(minutes: 5), (_) {
      if (!_disposed && backgroundScanEnabled) unawaited(_runBackgroundScan());
    });
  }

  Future<void> _runBackgroundScan() async {
    if (_disposed || !backgroundScanEnabled || !isLoggedIn) return;
    lastBackgroundScanAt = DateTime.now();
    if (showOnRadar) {
      await refreshRadarLocation();
    }
    await _refreshProfiles();
    _syncRadarPingSeen(announce: true);
    if (!_disposed) _notify();
  }

  void _loadActivity() {
    activityFeed.clear();
    try {
      for (final Map<String, dynamic> entry in MediaStorageService.sectionList('activity')) {
        final ActivityItem? item = ActivityItem.fromJson(entry);
        if (item != null) activityFeed.add(item);
      }
    } catch (_) {
      activityFeed.clear();
    }
  }

  Future<void> _persistActivity() async {
    MediaStorageService.setFeedSection(
      'activity',
      activityFeed.map((ActivityItem item) => item.toJson()).toList(),
    );
  }

  ActivityItem _pushActivity({
    String? id,
    required String type,
    required String category,
    required String title,
    required String body,
    String handle = '',
    String profileId = '',
    String threadId = '',
    String postId = '',
    String friendRequestId = '',
    String targetId = '',
    bool incomingWave = false,
    DateTime? createdAt,
    bool notify = true,
    bool highPriority = false,
  }) {
    final ActivityItem item = ActivityItem(
      id: id ?? newMeshId('act'),
      type: type,
      category: category,
      title: title,
      body: body,
      createdAt: createdAt ?? DateTime.now(),
      handle: handle,
      profileId: profileId,
      threadId: threadId,
      postId: postId,
      friendRequestId: friendRequestId,
      targetId: targetId,
      incomingWave: incomingWave,
    );
    activityFeed.insert(0, item);
    if (activityFeed.length > 80) {
      activityFeed.removeRange(80, activityFeed.length);
    }
    unawaited(_persistActivity());
    // Cloud-ingested alert types are owned by NotificationEngine (dual engine
    // realtime + delta poller) so they never double-fire local notifications.
    const Set<String> engineOwnedTypes = <String>{
      'message',
      'wave',
      'admin_notice',
      'radar_request',
      'call',
      'story',
      'story_view',
      'story_react',
      'dedication',
      'hangout',
      'hangout_join',
      'hangout_chat',
      'chill_room',
      'music',
      'walk_alert',
    };
    if (notify && _presenceMode != 'dnd' && !engineOwnedTypes.contains(type)) {
      unawaited(NotificationService.showActivity(
        title: title,
        body: body,
        payload: 'activity:${item.id}',
        highPriority: highPriority,
      ));
    }
    if (!_disposed) _notify();
    return item;
  }

  /// v1.1: public local activity push used by feature packs and services.
  ActivityItem? pushLocalActivity({
    String? id,
    required String type,
    required String category,
    required String title,
    required String body,
    String handle = '',
    String profileId = '',
    String threadId = '',
    String postId = '',
    String targetId = '',
    bool notify = false,
  }) {
    if (_disposed) return null;
    return _pushActivity(
      id: id,
      type: type,
      category: category,
      title: title,
      body: body,
      handle: handle,
      profileId: profileId,
      threadId: threadId,
      postId: postId,
      targetId: targetId,
      notify: notify,
    );
  }

  /// v1.1: public activity-log helper for feature packs and services.
  void logUserActivity(String eventType, String category, String summary) {
    _logEvent(eventType, category, summary);
  }

  void recordMusicPlayed(MusicTrack track, {bool changed = false}) {
    if (_disposed) return;
    final String artist = track.artist.trim().isEmpty ? 'Pimpo' : track.artist.trim();
    _logEvent(
      changed ? 'music_change' : 'music_play',
      'music',
      '${changed ? 'Changed to' : 'Played'} ${track.title} — $artist',
    );
    _pushActivity(
      type: 'music',
      category: 'music',
      title: changed ? 'Track changed' : 'Now playing',
      body: '${track.title} · $artist',
      targetId: track.id,
      notify: false,
    );
  }

  void recordChillRoomStarted({required String roomId, required String title}) {
    if (_disposed) return;
    final String cleanTitle = title.trim().isEmpty ? 'Chill room' : title.trim();
    _logEvent('chill_room_start', 'music', 'Started live Chill Room: $cleanTitle');
    _pushActivity(
      id: 'chill_room_$roomId',
      type: 'chill_room',
      category: 'music',
      title: 'Live Chill Room started',
      body: cleanTitle,
      targetId: roomId,
      notify: false,
    );
  }

  void recordSongDedicated(MusicTrack track, String friendId) {
    if (_disposed) return;
    final UserProfile? friend = profiles[friendId];
    final String who = friend?.displayName.trim().isNotEmpty == true
        ? friend!.displayName.trim()
        : (friend?.handle.isNotEmpty == true ? '@${friend!.handle}' : 'a friend');
    final String artist = track.artist.trim().isEmpty ? 'Pimpo' : track.artist.trim();
    _logEvent('song_dedication', 'music', 'Dedicated ${track.title} to $who');
    _pushActivity(
      type: 'dedication',
      category: 'music',
      title: 'Song dedicated',
      body: '${track.title} · $artist → $who',
      handle: friend?.handle ?? '',
      profileId: friendId,
      targetId: track.id,
      notify: false,
    );
  }

  void recordPlaylistAdd(String playlistName, MusicTrack track) {
    if (_disposed) return;
    final String list = playlistName.trim().isEmpty ? 'Shared playlist' : playlistName.trim();
    _logEvent('playlist_add', 'music', 'Added ${track.title} to $list');
    _pushActivity(
      type: 'music',
      category: 'music',
      title: 'Added to shared playlist',
      body: '${track.title} → $list',
      targetId: track.id,
      notify: false,
    );
  }

  void recordHangoutCreated(HangoutDrop drop) {
    if (_disposed) return;
    _logEvent('hangout_drop', 'social', 'Dropped a hangout: ${drop.title} at ${drop.place}');
    _pushActivity(
      id: 'hangout_${drop.id}',
      type: 'hangout',
      category: 'hangouts',
      title: 'Hangout created',
      body: '${drop.title} · ${drop.place}',
      handle: drop.authorHandle,
      targetId: drop.id,
      notify: false,
    );
  }

  void recordHangoutJoined(HangoutDrop drop, {bool joined = true}) {
    if (_disposed) return;
    _logEvent(
      'hangout_join',
      'social',
      joined ? "I'm in: ${drop.title}" : 'Left hangout: ${drop.title}',
    );
    _pushActivity(
      id: 'hangout_join_${drop.id}_${selfId}_${joined ? 'in' : 'out'}_${DateTime.now().millisecondsSinceEpoch}',
      type: 'hangout_join',
      category: 'hangouts',
      title: joined ? "You're In" : 'Left hangout',
      body: drop.title,
      handle: drop.authorHandle,
      profileId: drop.authorId,
      targetId: drop.id,
      notify: false,
    );
  }

  void recordHangoutChat(HangoutDrop drop, String text) {
    if (_disposed) return;
    final String clean = text.trim();
    final String preview = clean.length > 80 ? '${clean.substring(0, 80)}…' : clean;
    _logEvent('hangout_chat', 'social', 'Hangout chat · ${drop.title}: $preview');
    _pushActivity(
      type: 'hangout_chat',
      category: 'hangouts',
      title: 'Hangout chat · ${drop.title}',
      body: preview,
      targetId: drop.id,
      notify: false,
    );
  }

  void recordCallActivity({
    required String callId,
    required String peerId,
    required String peerName,
    required bool video,
    required bool missed,
    bool logCloud = true,
  }) {
    if (_disposed) return;
    final String media = video ? 'Video' : 'Audio';
    final String who = peerName.trim().isEmpty ? 'neighbour' : peerName.trim();
    if (logCloud) {
      _logEvent(
        missed ? 'call_missed' : 'call_placed',
        'calls',
        missed ? 'Missed $media call from $who' : 'Placed $media call to $who',
      );
    }
    _pushActivity(
      type: 'call',
      category: 'calls',
      title: missed ? 'Missed $media call' : '$media call placed',
      body: who,
      profileId: peerId,
      targetId: callId,
      notify: false,
    );
  }

  void dismissActivity(String id) {
    bool changed = false;
    for (final ActivityItem item in activityFeed) {
      if (item.id == id && !item.resolved) {
        item.resolved = true;
        changed = true;
      }
    }
    if (!changed) return;
    unawaited(_persistActivity());
    _notify();
  }

  void _resolveFriendRequestActivities(String requestId) {
    bool changed = false;
    for (final ActivityItem item in activityFeed) {
      if (item.friendRequestId == requestId && !item.resolved) {
        item.resolved = true;
        changed = true;
      }
    }
    if (changed) {
      unawaited(_persistActivity());
      _notify();
    }
  }

  void _ensureFriendRequestActivities() {
    if (!isLoggedIn) return;
    for (final FriendRequest req in friendRequests) {
      if (req.status != 'pending' || req.toUserId != selfId || req.fromUserId == selfId) continue;
      if (activityFeed.any((ActivityItem item) => item.friendRequestId == req.id)) continue;
      final UserProfile? sender = profiles[req.fromUserId];
      final String h = sender?.handle ?? '';
      final String who = (sender?.displayName.trim().isNotEmpty ?? false) ? sender!.displayName.trim() : 'A neighbour';
      _pushActivity(
        type: 'friend_request',
        category: 'social',
        title: 'New friend request',
        body: '$who${h.isEmpty ? '' : ' (@$h)'} wants to connect.',
        handle: h,
        profileId: req.fromUserId,
        friendRequestId: req.id,
        notify: false,
      );
    }
  }

  void openActivity(ActivityItem item) {
    switch (item.type) {
      case 'message':
        if (item.threadId.isNotEmpty) {
          final CircleThread? thread = threadById(item.threadId);
          if (thread != null) {
            circleTab = thread.kind == CircleKind.direct ? 0 : 1;
            selectCircleThread(thread.id);
          }
        }
        selectTab(1);
      case 'radar_ping':
        selectTab(3);
      case 'friend_request':
      case 'friend_accepted':
        selectTab(2);
      case 'approval':
        selectTab(0);
      default:
        selectTab(0);
    }
  }

  void _logEvent(String eventType, String category, String summary) {
    if (!isLoggedIn) return;
    final UserProfile? own = profiles[selfId];
    unawaited(SupabaseService.logActivity(
      eventType: eventType,
      category: category,
      summary: summary,
      userId: selfId,
      handle: own?.handle.isNotEmpty == true ? own!.handle : handle,
      realOnline: own?.realOnline ?? false,
      presenceMode: _presenceMode,
      deviceName: deviceName,
    ));
  }

  void _syncRadarPingSeen({bool announce = false}) {
    final Set<String> current = <String>{};
    if (showOnRadar && myLat != null && myLng != null) {
      for (final UserProfile p in profiles.values) {
        if (p.id == selfId || p.id == identity.id) continue;
        if (!p.isApproved || p.isPresenceOffline || !p.showOnRadar) continue;
        if (p.lat == null || p.lng == null) continue;
        final double km = haversineKm(myLat!, myLng!, p.lat!, p.lng!);
        if (radarRadiusKm > 0 && km > radarRadiusKm) continue;
        current.add(p.id);
        if (!announce || _radarPingSeen.contains(p.id)) continue;
        final String h = p.handle;
        final String who = p.displayName.trim().isEmpty ? (h.isEmpty ? 'A neighbour' : '@$h') : p.displayName.trim();
        _pushActivity(
          type: 'radar_ping',
          category: 'radar',
          title: 'Radar ping',
          body: '$who${h.isEmpty ? '' : ' (@$h)'} is ${pimpoFormatDistanceKm(km)} away.',
          handle: h,
          profileId: p.id,
        );
      }
    }
    _radarPingSeen
      ..clear()
      ..addAll(current);
  }

  UserProfile? get pendingApprovalProfile {
    _approvalQueue.removeWhere(
      (String id) => _reviewLaterIds.contains(id) || profiles[id]?.isPending != true,
    );
    while (_approvalQueue.isNotEmpty) {
      final UserProfile? candidate = profiles[_approvalQueue.first];
      if (candidate != null && candidate.isPending) return candidate;
      _approvalQueue.removeAt(0);
    }
    return null;
  }

  void _evaluatePendingApprovals({bool manual = false}) {
    if (!isAdmin) {
      _approvalQueue.clear();
      _reviewLaterIds.clear();
      return;
    }
    if (manual) _reviewLaterIds.clear();
    final List<UserProfile> pending = profiles.values
        .where((UserProfile p) => p.id != selfId && p.isPending)
        .toList()
      ..sort((UserProfile a, UserProfile b) {
        final DateTime ad = a.lastSeen ?? DateTime.fromMillisecondsSinceEpoch(0);
        final DateTime bd = b.lastSeen ?? DateTime.fromMillisecondsSinceEpoch(0);
        return bd.compareTo(ad);
      });
    bool changed = false;
    for (final UserProfile p in pending) {
      if (_reviewLaterIds.contains(p.id)) continue;
      if (!_approvalQueue.contains(p.id)) {
        _approvalQueue.add(p.id);
        changed = true;
      }
      if (_approvalNotifiedIds.contains(p.id)) continue;
      _approvalNotifiedIds.add(p.id);
      changed = true;
      final String h = p.handle.isEmpty ? 'unknown' : p.handle;
      final String device = p.deviceName.trim().isEmpty ? 'Unknown device' : p.deviceName.trim();
      final String os = p.deviceOs.trim().isEmpty ? 'Unknown OS' : p.deviceOs.trim();
      final String emailLabel = p.email.isNotEmpty ? p.email : 'Email verified';
      if (_presenceMode != 'dnd') {
        unawaited(NotificationService.showApproval(
          handle: h,
          email: p.emailConfirmed ? emailLabel : 'Email unverified',
          device: '$device • $os',
        ));
      }
      _pushActivity(
        type: 'approval',
        category: 'admin',
        title: 'APPROVAL REQUIRED',
        body: '@$h • ${p.displayName} • $device • $os',
        handle: h,
        profileId: p.id,
        notify: false,
        highPriority: true,
      );
    }
    _approvalQueue.removeWhere(
      (String id) => _reviewLaterIds.contains(id) || profiles[id]?.isPending != true,
    );
    if (changed && !_disposed) _notify();
  }

  void reviewLaterApproval(String userId) {
    if (userId.isEmpty) return;
    _reviewLaterIds.add(userId);
    _approvalNotifiedIds.add(userId);
    _approvalQueue.remove(userId);
    _notify();
  }

  void _resolveApproval(String userId) {
    _approvalQueue.remove(userId);
    _reviewLaterIds.remove(userId);
    bool changed = false;
    for (final ActivityItem item in activityFeed) {
      if (item.type == 'approval' && item.profileId == userId && !item.resolved) {
        item.resolved = true;
        changed = true;
      }
    }
    if (changed) unawaited(_persistActivity());
  }

  Future<void> refreshActivityLogs() async {
    if (!isLoggedIn || !isAdmin) return;
    activityLogsLoading = true;
    activityLogsError = null;
    _notify();
    try {
      final ActivityLogFetchResult result = await SupabaseService.fetchActivityLogs(limit: 300);
      if (_disposed) return;
      if (!result.ok) {
        activityLogsError = result.error;
        return;
      }
      final Set<String> seen = <String>{};
      final List<ActivityLogEntry> parsed = <ActivityLogEntry>[];
      for (final Map<String, dynamic> row in result.rows) {
        final ActivityLogEntry? entry = ActivityLogEntry.fromRow(row);
        if (entry == null) continue;
        if (!seen.add(entry.id)) continue;
        parsed.add(entry);
      }
      activityLogs
        ..clear()
        ..addAll(parsed);
    } finally {
      activityLogsLoading = false;
      if (!_disposed) _notify();
    }
  }

  bool _upsertCloudActivityLog(Map<String, dynamic> row) {
    final String id = _str(row['id']).trim();
    if (id.isEmpty) return false;
    if (_bool(row['_deleted'], false)) {
      final int before = activityLogs.length;
      activityLogs.removeWhere((ActivityLogEntry e) => e.id == id);
      return activityLogs.length != before;
    }
    final ActivityLogEntry? entry = ActivityLogEntry.fromRow(row);
    if (entry == null) return false;
    final int index = activityLogs.indexWhere((ActivityLogEntry e) => e.id == id);
    if (index >= 0) return false;
    activityLogs.insert(0, entry);
    activityLogs.sort((ActivityLogEntry a, ActivityLogEntry b) => b.createdAt.compareTo(a.createdAt));
    if (activityLogs.length > 500) activityLogs.removeRange(500, activityLogs.length);
    return true;
  }

  static String _sanitizeHandle(String raw) {
    String clean = raw.trim().toLowerCase();
    while (clean.startsWith('@')) {
      clean = clean.substring(1);
    }
    clean = clean.replaceAll(RegExp(r'[^a-z0-9_.]'), '');
    if (clean.length > 24) clean = clean.substring(0, 24);
    return clean;
  }

  // ---------------------------------------------------------------------------
  // Account auth + owner approval
  // ---------------------------------------------------------------------------

  Future<AuthOutcome> signInWithEmail(String email, String password) async {
    final String cleanEmail = email.trim();
    final String? emailError = SupabaseService.validateEmail(cleanEmail);
    if (emailError != null) return AuthOutcome.failure(emailError);
    if (password.isEmpty) return const AuthOutcome.failure('Enter your password.');
    _accountSyncing = true;
    _notify();
    final AuthOutcome outcome = await SupabaseService.signInWithPassword(email: cleanEmail, password: password);
    if (!outcome.ok) {
      _accountSyncing = false;
      if (outcome.needsVerification) {
        awaitingVerification = true;
        pendingVerificationEmail = cleanEmail;
        accountEmail = cleanEmail;
        await prefs.setBool(_kAwaitingVerification, true);
        await prefs.setString(_kPendingEmail, cleanEmail);
      }
      _notify();
      return outcome;
    }
    awaitingVerification = false;
    pendingVerificationEmail = '';
    await prefs.setBool(_kAwaitingVerification, false);
    await prefs.remove(_kPendingEmail);
    accountEmail = cleanEmail;
    _cachedOwnStatus = 'pending';
    try {
      await _loadAccountAfterAuth();
    } catch (_) {
      profileSyncError = 'Profile sync failed. Retrying will try again.';
      _accountSyncing = false;
      _notify();
    }
    if (isLoggedIn) {
      try {
        await _updateDeviceInfoInCloud();
      } catch (_) {}
    }
    if (isLoggedIn) {
      _startPresenceTimer();
      unawaited(_heartbeatPresence());
      _logEvent('login', 'auth', 'Signed in${accountEmail.isEmpty ? '' : ' as $accountEmail'}');
    }
    return outcome;
  }

  Future<AuthOutcome> signUpWithEmail({
    required String email,
    required String password,
    required String handle,
    required String displayName,
    String bio = '',
    String statusText = '',
    String accentColor = '#02C39A',
    String interests = '',
    String area = '',
  }) async {
    final String cleanEmail = email.trim();
    final String cleanHandle = _sanitizeHandle(handle);
    final String cleanName = displayName.trim();
    final String? emailError = SupabaseService.validateEmail(cleanEmail);
    if (emailError != null) return AuthOutcome.failure(emailError);
    if (cleanName.isEmpty) return const AuthOutcome.failure('Enter a display name.');
    if (cleanHandle.isEmpty) return const AuthOutcome.failure('Choose an @handle with letters, numbers, _ or .');
    if (password.length < 6) return const AuthOutcome.failure('Password must be at least 6 characters.');
    _accountSyncing = true;
    _notify();
    final AuthOutcome outcome = await SupabaseService.signUpWithEmail(
      email: cleanEmail,
      password: password,
      handle: cleanHandle,
      displayName: cleanName,
      bio: bio.trim(),
      statusText: statusText.trim(),
      accentColor: accentColor,
      interests: interests,
      area: area.trim(),
      publicKey: crypto.publicKey,
      deviceName: deviceName,
      deviceOs: deviceOs,
      appVersion: appVersion,
    );
    if (!outcome.ok) {
      _accountSyncing = false;
      _notify();
      return outcome;
    }
    accountEmail = cleanEmail;
    _cachedOwnStatus = 'pending';
    await prefs.setBool(_kSignupLogPending, true);
    await prefs.setString(
      _kPendingSignup,
      jsonEncode(<String, dynamic>{
        'email': cleanEmail,
        'handle': cleanHandle,
        'displayName': cleanName,
        'bio': bio.trim(),
        'statusText': statusText.trim(),
        'accentColor': accentColor,
        'interests': interests,
        'area': area.trim(),
      }),
    );
    final bool needsVerify = outcome.needsVerification || !SupabaseService.emailConfirmed;
    if (needsVerify) {
      awaitingVerification = true;
      pendingVerificationEmail = cleanEmail;
      await prefs.setBool(_kAwaitingVerification, true);
      await prefs.setString(_kPendingEmail, cleanEmail);
      _accountSyncing = false;
      _notify();
      return const AuthOutcome.ok(null, true);
    }
    final UserProfile pending = UserProfile(
      id: selfId,
      handle: cleanHandle,
      displayName: cleanName,
      bio: bio.trim(),
      publicKey: crypto.publicKey,
      lastSeen: DateTime.now(),
      lat: myLat,
      lng: myLng,
      area: area.trim(),
      status: 'pending',
      isAdmin: false,
      statusText: statusText.trim(),
      accentColor: accentColor,
      interests: _parseInterestsList(interests),
      avatarBase64: '',
      deviceName: deviceName,
      deviceOs: deviceOs,
      appVersion: appVersion,
      showOnRadar: showOnRadar,
      presenceMode: _presenceMode,
      realOnline: true,
      realLastSeen: DateTime.now(),
      email: cleanEmail,
    );
    profiles[selfId] = pending;
    handle = cleanHandle;
    myArea = area.trim();
    identity = MeshIdentity(
      id: identity.id,
      name: cleanName,
      device: identity.device,
      createdAt: identity.createdAt,
    );
    engine.updateIdentity(identity);
    _persistOwnProfile();
    await _loadAccountAfterAuth(seed: pending);
    if (isLoggedIn) {
      _startPresenceTimer();
      unawaited(_heartbeatPresence());
    }
    return outcome;
  }

  Future<String?> resendVerificationLink() async {
    final String email = pendingVerificationEmail.isNotEmpty ? pendingVerificationEmail : accountEmail;
    final String? error = await SupabaseService.resendVerificationEmail(email);
    _notify();
    return error;
  }

  Future<void> cancelVerification() async {
    awaitingVerification = false;
    pendingVerificationEmail = '';
    accountEmail = '';
    await prefs.setBool(_kAwaitingVerification, false);
    await prefs.remove(_kPendingEmail);
    await prefs.remove(_kPendingSignup);
    _notify();
  }

  Future<void> _loadAccountAfterAuth({UserProfile? seed}) async {
    _accountSyncing = true;
    profileSyncError = null;
    _notify();
    try {
      Map<String, dynamic>? row;
      try {
        row = await SupabaseService.fetchProfile(selfId);
      } catch (_) {
        row = null;
      }
      if (row != null) {
        try {
          _mergeProfileRow(row);
        } catch (_) {
          final UserProfile? safe = UserProfile.fromJson(row);
          if (safe != null) profiles[selfId] = safe;
        }
        await prefs.remove(_kPendingSignup);
        profileSyncError = null;
      } else {
        // The row is missing in Supabase (new verified login, interrupted
        // signup, or a previous insert blocked by RLS). Always try to create a
        // safe default profile instead of throwing.
        if (seed != null) {
          final UserProfile? existing = profiles[selfId];
          if (existing != null) _cachedOwnStatus = existing.status;
        }
        await _ensureOwnCloudProfile();
      }
      awaitingVerification = false;
      pendingVerificationEmail = '';
      await prefs.setBool(_kAwaitingVerification, false);
      await prefs.remove(_kPendingEmail);
      try {
        await _syncFromCloud();
      } catch (_) {}
      try {
        await _flushOutbox();
      } catch (_) {}
    } catch (_) {
      profileSyncError = 'Profile sync failed. Retrying will try again.';
    } finally {
      _accountSyncing = false;
      _notify();
    }
    try {
      await _flushPendingSignupLog();
      _startPresenceTimer();
      _syncRadarPingSeen();
      if (isLoggedIn) {
        unawaited(_startNotificationEngine());
        unawaited(_heartbeatPresence());
        _startRadarSyncTimer(immediate: true);
        if (isAdmin) unawaited(refreshAdminUsers());
      }
    } catch (_) {}
  }

  /// Reliably creates the signed-in user's `public.profiles` row with
  /// `status = 'pending'` if it is missing, using insert-if-missing so an
  /// existing/approved row is never overwritten. Pending signup fields are
  /// kept on failure and retried on next init/login/refresh.
  Future<bool> _ensureOwnCloudProfile() async {
    if (!isLoggedIn || selfId.isEmpty) return false;
    if (_ensuringOwnProfile) return profileSyncError == null;
    _ensuringOwnProfile = true;
    profileSyncing = true;
    _notify();
    try {
      Map<String, dynamic> pending = <String, dynamic>{};
      try {
        final String? raw = prefs.getString(_kPendingSignup);
        if (raw != null) {
          final Object? decoded = jsonDecode(raw);
          if (decoded is Map) pending = Map<String, dynamic>.from(decoded);
        }
      } catch (_) {
        pending = <String, dynamic>{};
      }
      final String currentEmail = accountEmail.trim().isNotEmpty
          ? accountEmail.trim()
          : (SupabaseService.currentEmail.trim().isNotEmpty
              ? SupabaseService.currentEmail.trim()
              : _str(pending['email']).trim());
      final String pendingEmail = _str(pending['email']).trim();
      final bool pendingMatches = pending.isNotEmpty &&
          (pendingEmail.isEmpty ||
              currentEmail.isEmpty ||
              pendingEmail.toLowerCase() == currentEmail.toLowerCase());
      final UserProfile? local = profiles[selfId];
      final String prefix = _sanitizeHandle(currentEmail.split('@').first);
      final String baseHandle = prefix.isEmpty ? 'user' : prefix;
      final String suffix = selfId.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');
      final String unique = suffix.length >= 4
          ? suffix.substring(suffix.length - 4).toLowerCase()
          : '${DateTime.now().millisecondsSinceEpoch % 10000}';
      final String pendingHandle = pendingMatches ? _sanitizeHandle(_str(pending['handle'])) : '';
      final String localHandle = local != null && local.handle.trim().isNotEmpty
          ? _sanitizeHandle(local.handle)
          : _sanitizeHandle(handle);
      final String newHandle = pendingHandle.isNotEmpty
          ? pendingHandle
          : (localHandle.isNotEmpty ? localHandle : _sanitizeHandle('${baseHandle}_$unique'));
      final String pendingName = pendingMatches ? _str(pending['displayName']).trim() : '';
      final String localName = local?.displayName.trim() ?? '';
      final String identityName = identity.name.trim();
      final String name = pendingName.isNotEmpty
          ? pendingName
          : (localName.isNotEmpty && localName != 'Neighbour'
              ? localName
              : (identityName.isEmpty ? 'Neighbour' : identityName));
      final String bio = pendingMatches ? _str(pending['bio']) : (local?.bio ?? '');
      final String statusText = pendingMatches
          ? _str(pending['statusText'])
          : (local?.statusText ?? '');
      final String accentRaw = pendingMatches
          ? _str(pending['accentColor'], '#02C39A')
          : (local?.accentColor ?? '#02C39A');
      final String accent = accentRaw.trim().isEmpty ? '#02C39A' : accentRaw.trim();
      final List<String> interests = pendingMatches
          ? _parseInterestsList(_str(pending['interests']))
          : (local?.interests ?? const <String>[]);
      final String areaVal = pendingMatches
          ? _str(pending['area']).trim()
          : (local?.area ?? myArea);
      if (areaVal.isNotEmpty) myArea = areaVal;
      final UserProfile created = UserProfile(
        id: selfId,
        handle: newHandle,
        displayName: name,
        bio: bio,
        publicKey: crypto.publicKey,
        lastSeen: DateTime.now(),
        lat: showOnRadar ? myLat : local?.lat,
        lng: showOnRadar ? myLng : local?.lng,
        area: myArea,
        status: (local != null && !pendingMatches) ? local.status : 'pending',
        isAdmin: local?.isAdmin ?? false,
        statusText: statusText,
        accentColor: accent,
        interests: interests,
        avatarBase64: '',
        avatarUrl: local?.avatarUrl ?? '',
        deviceName: deviceName,
        deviceOs: deviceOs,
        appVersion: appVersion,
        showOnRadar: showOnRadar,
        emailConfirmed: local?.emailConfirmed ?? true,
        presenceMode: local?.presenceMode ?? _presenceMode,
        realOnline: local?.realOnline ?? true,
        realLastSeen: local?.realLastSeen ?? DateTime.now(),
        email: local?.email ?? (isLoggedIn ? accountEmail : ''),
        nowPlaying: local?.nowPlaying ?? '',
        nowPlayingUrl: local?.nowPlayingUrl ?? '',
        blockedIds: local?.blockedIds ?? const <String>[],
        broadcastsUnsubscribed: local?.broadcastsUnsubscribed ?? _broadcastsUnsubscribed,
        consentPrefs: local?.consentPrefs ?? <String, dynamic>{},
      );
      final bool replaceLocal = local == null || pendingMatches || local.handle.trim().isEmpty;
      if (replaceLocal) {
        profiles[selfId] = created;
        handle = newHandle;
        _cachedOwnStatus = created.status;
        if (name != identity.name) {
          identity = MeshIdentity(
            id: identity.id,
            name: name,
            device: identity.device,
            createdAt: identity.createdAt,
          );
          engine.updateIdentity(identity);
          unawaited(prefs.setString(MeshIdentity.prefsKey, jsonEncode(identity.toJson())));
        }
        _persistOwnProfile();
      }
      final String interestsDb = _interestsToDb(interests);
      final Map<String, dynamic> syncFields = <String, dynamic>{
        'id': selfId,
        'handle': newHandle,
        'display_name': name,
        'bio': bio,
        'public_key': crypto.publicKey,
        'area': myArea,
        'status': 'pending',
        'status_text': statusText,
        'accent_color': accent,
        'interests': interestsDb,
        'device_name': deviceName,
        'device_os': deviceOs,
        'app_version': appVersion,
        'show_on_radar': showOnRadar,
        'radar_visible': showOnRadar,
        'lat': showOnRadar ? myLat : null,
        'lng': showOnRadar ? myLng : null,
        'blocked_ids': local?.blockedIds ?? const <String>[],
      };
      final ProfileSyncResult result = await SupabaseService.ensureOwnProfile(
        id: selfId,
        handle: newHandle,
        displayName: name,
        bio: bio,
        publicKey: crypto.publicKey,
        lat: showOnRadar ? myLat : null,
        lng: showOnRadar ? myLng : null,
        area: myArea,
        status: 'pending',
        statusText: statusText,
        accentColor: accent,
        interests: interestsDb,
        deviceName: deviceName,
        deviceOs: deviceOs,
        appVersionValue: appVersion,
        showOnRadar: showOnRadar,
      );
      if (result.inserted) {
        await prefs.remove(_kPendingSignup);
        profileSyncError = null;
        _ownCloudRowLoaded = true;
        final UserProfile? ownNow = profiles[selfId];
        if (ownNow != null) ownNow.status = 'pending';
        _cachedOwnStatus = 'pending';
      } else if (result.ok) {
        // Row already exists — never overwrite it with pending; load the
        // authoritative cloud row (including admin status / is_admin).
        await prefs.remove(_kPendingSignup);
        profileSyncError = null;
        _ownCloudRowLoaded = true;
        final Map<String, dynamic>? row = await SupabaseService.fetchProfile(selfId);
        if (row != null) {
          _mergeProfileRow(row);
        } else {
          profileSyncError =
              'Profile exists but could not be loaded. Check your connection or apply the own-row SELECT RLS policy on public.profiles.';
        }
      } else {
        profileSyncError = result.error ?? 'Profile sync failed.';
        _enqueueOutbox('profile_upsert', syncFields);
      }
      _persistOwnProfile();
      return result.ok;
    } catch (_) {
      profileSyncError = 'Profile sync failed. Retrying will try again.';
      return false;
    } finally {
      profileSyncing = false;
      _ensuringOwnProfile = false;
      _notify();
    }
  }

  /// Retries creating/syncing the signed-in user's profile row.
  Future<bool> retryProfileSync() async {
    if (!isLoggedIn) return false;
    final bool ok = await _ensureOwnCloudProfile();
    if (ok) {
      await _updateDeviceInfoInCloud();
    }
    return ok;
  }

  Future<String> refreshAccountStatus() async {
    if (!isLoggedIn) return 'signed_out';
    final Map<String, dynamic>? row = await SupabaseService.fetchProfile(selfId);
    if (row != null) {
      _mergeProfileRow(row);
      profileSyncError = null;
    } else {
      await _ensureOwnCloudProfile();
    }
    await _refreshProfiles();
    _notify();
    return accountStatus;
  }

  Future<bool> setProfileStatus(String userId, String status) async {
    if (!isAdmin || userId.isEmpty) {
      adminActionError = 'Only admins can approve or reject users.';
      _notify();
      return false;
    }
    adminActionError = null;
    // updateProfileFields uses .select(), so a 0-row RLS-blocked update now
    // returns false instead of a fake success.
    final bool ok = await SupabaseService.updateProfileStatus(userId, status);
    if (!ok) {
      adminActionError = SupabaseService.lastProfileError ??
          'Could not update this user — check the admin UPDATE policy and your connection.';
      _notify();
      return false;
    }
    final UserProfile? profile = profiles[userId];
    if (profile != null) {
      profile.status = status;
    }
    adminActionError = null;
    final String label = profile?.handle.isNotEmpty == true ? '@${profile!.handle}' : userId;
    final String summary = status == 'approved'
        ? 'Approved $label'
        : (status == 'rejected' ? 'Rejected $label' : 'Set $label to $status');
    _logEvent(
      status == 'approved' ? 'user_approved' : (status == 'rejected' ? 'user_rejected' : 'user_status'),
      'admin',
      summary,
    );
    _resolveApproval(userId);
    _notify();
    return true;
  }

  Future<bool> sendFriendRequest(String userId) async {
    if (!isLoggedIn) return false;
    final String target = userId.trim();
    if (target.isEmpty || target == selfId) return false;
    if (isFriend(target) || hasPendingOutgoingTo(target)) return false;
    final String id = newMeshId('fr');
    final Map<String, dynamic>? inserted = await SupabaseService.insertFriendRequest(
      id: id,
      fromUserId: selfId,
      toUserId: target,
    );
    final Map<String, dynamic> row = inserted ??
        <String, dynamic>{
          'id': id,
          'sender_id': selfId,
          'receiver_id': target,
          'status': 'pending',
          'created_at': DateTime.now().toUtc().toIso8601String(),
        };
    if (inserted == null) {
      _enqueueOutbox('insert_friend_request', <String, dynamic>{
        'id': row['id'],
        'sender_id': selfId,
        'receiver_id': target,
        'status': 'pending',
        'created_at': row['created_at'],
      });
    }
    _upsertCloudFriendRequest(row);
    await _persistFriendRequests();
    final String targetHandle = profiles[target]?.handle ?? target;
    _logEvent('friend_request_sent', 'social', 'Sent a friend request to @$targetHandle');
    _notify();
    return true;
  }

  Future<bool> respondToFriendRequest(String requestId, bool accept) async {
    final int index = friendRequests.indexWhere((FriendRequest r) => r.id == requestId);
    if (index < 0) return false;
    final FriendRequest req = friendRequests[index];
    if (req.toUserId != selfId) return false;
    final String status = accept ? 'accepted' : 'rejected';
    final bool ok = await SupabaseService.updateFriendRequestStatus(requestId, status);
    if (!ok) {
      _enqueueOutbox('update_friend_request', <String, dynamic>{'id': requestId, 'status': status});
    }
    req.status = status;
    if (accept) _ensureDirectThreadForFriend(req.fromUserId);
    await _persistFriendRequests();
    _resolveFriendRequestActivities(requestId);
    final String fromHandle = profiles[req.fromUserId]?.handle ?? req.fromUserId;
    _logEvent(
      accept ? 'friend_request_accepted' : 'friend_request_rejected',
      'social',
      '${accept ? 'Accepted' : 'Rejected'} friend request from @$fromHandle',
    );
    _notify();
    return true;
  }

  Future<bool> acceptFriendRequest(String requestId) => respondToFriendRequest(requestId, true);

  Future<bool> rejectFriendRequest(String requestId) => respondToFriendRequest(requestId, false);

  Future<bool> deleteMyAccount() async {
    if (deleteAccountBusy) return false;
    if (!isLoggedIn) {
      deleteAccountError = 'Sign in to delete your account.';
      _notify();
      return false;
    }
    deleteAccountBusy = true;
    deleteAccountError = null;
    _notify();
    String? rpcError;
    try {
      rpcError = await SupabaseService.deleteMyAccount();
    } catch (_) {
      rpcError = 'Could not delete your account. Check your connection and try again.';
    }
    if (rpcError != null) {
      deleteAccountError = rpcError;
      deleteAccountBusy = false;
      _notify();
      return false;
    }
    try {
      await signOut();
    } catch (_) {}
    try {
      await prefs.clear();
    } catch (_) {}
    try {
      MediaStorageService.clearLocalCache();
    } catch (_) {}
    _broadcastsUnsubscribed = false;
    deleteAccountBusy = false;
    deleteAccountError = null;
    _notify();
    return true;
  }

  Future<void> signOut() async {
    final String oldId = selfId;
    _logEvent('signout', 'auth', 'Signed out');
    if (isLoggedIn) await _syncPresenceToCloud(online: false);
    try {
      await NotificationEngine.instance.stop();
    } catch (_) {}
    try {
      await PimpoKeepAliveService.stop();
    } catch (_) {}
    _stopRadarSyncTimer();
    await SupabaseService.signOut();
    _presenceTimer?.cancel();
    _presenceTimer = null;
    _stopBackgroundPoll();
    _scanTimer?.cancel();
    _scanTimer = null;
    await SupabaseService.unsubscribeAdminNotifications();
    backgroundScanEnabled = false;
    unawaited(prefs.setBool(_kBackgroundScan, false));
    unawaited(NotificationService.showScanning(false));
    _presenceMode = 'online';
    NotificationService.setDnd(false);
    unawaited(prefs.setString(_kPresenceMode, 'online'));
    _approvalQueue.clear();
    _reviewLaterIds.clear();
    _approvalNotifiedIds.clear();
    _radarPingSeen.clear();
    activityFeed.clear();
    MediaStorageService.removeFeedSection('activity');
    activityLogs.clear();
    activityLogsError = null;
    unawaited(prefs.remove(_kSignupLogPending));
    accountEmail = '';
    _cachedOwnStatus = 'approved';
    profiles.remove(oldId);
    handle = '';
    friendRequests.clear();
    awaitingVerification = false;
    pendingVerificationEmail = '';
    profileSyncError = null;
    profileSyncing = false;
    adminLoading = false;
    adminError = null;
    adminActionError = null;
    await prefs.remove(_kFriendRequests);
    await prefs.setBool(_kAwaitingVerification, false);
    await prefs.remove(_kPendingEmail);
    await prefs.remove(_kPendingSignup);
    _persistOwnProfileReset();
    bootFailed = false;
    unawaited(ProfileCacheService.clear());
    _notify();
  }

  void _persistOwnProfileReset() {
    unawaited(prefs.remove(_kProfile));
  }

  // ---------------------------------------------------------------------------
  // Profile editing
  // ---------------------------------------------------------------------------

  Future<bool> updateFullProfile({
    required String displayName,
    required String handle,
    String bio = '',
    String statusText = '',
    String accentColor = '',
    List<String> interests = const <String>[],
    String area = '',
    String avatarBase64 = '',
    String avatarUrl = '',
  }) async {
    final String cleanName = displayName.trim();
    final String finalName = cleanName.isEmpty ? identity.name : cleanName;
    final String cleanHandle = _sanitizeHandle(handle);
    if (cleanHandle.isEmpty) return false;
    final List<String> cleanInterests = interests
        .map((String item) => item.trim())
        .where((String item) => item.isNotEmpty)
        .toSet()
        .take(12)
        .toList();
    identity = MeshIdentity(
      id: identity.id,
      name: finalName,
      device: identity.device,
      createdAt: identity.createdAt,
    );
    this.handle = cleanHandle;
    myArea = area.trim();
    final UserProfile? old = profiles[selfId];
    final UserProfile updated = UserProfile(
      id: selfId,
      handle: cleanHandle,
      displayName: finalName,
      bio: bio.trim(),
      publicKey: old?.publicKey.isNotEmpty == true ? old!.publicKey : crypto.publicKey,
      lastSeen: DateTime.now(),
      lat: myLat,
      lng: myLng,
      area: myArea,
      status: old?.status.isNotEmpty == true ? old!.status : accountStatus,
      isAdmin: old?.isAdmin ?? false,
      statusText: statusText.trim(),
      accentColor: accentColor.trim(),
      interests: cleanInterests,
      avatarBase64: '',
      avatarUrl: avatarUrl.trim().isEmpty
          ? (old?.avatarUrl ?? '')
          : avatarUrl.trim(),
      deviceName: deviceName,
      deviceOs: deviceOs,
      appVersion: appVersion,
      showOnRadar: showOnRadar,
      emailConfirmed: old?.emailConfirmed ?? true,
      presenceMode: old?.presenceMode ?? _presenceMode,
      realOnline: old?.realOnline ?? true,
      realLastSeen: old?.realLastSeen ?? DateTime.now(),
      email: old?.email ?? (isLoggedIn ? accountEmail : ''),
      nowPlaying: old?.nowPlaying ?? '',
      nowPlayingUrl: old?.nowPlayingUrl ?? '',
      broadcastsUnsubscribed: old?.broadcastsUnsubscribed ?? _broadcastsUnsubscribed,
      consentPrefs: old?.consentPrefs ?? <String, dynamic>{},
    );
    profiles[selfId] = updated;
    await prefs.setString(MeshIdentity.prefsKey, jsonEncode(identity.toJson()));
    _persistOwnProfile();
    engine.updateIdentity(identity);
    bool synced = true;
    if (isLoggedIn) {
      synced = await _syncProfileToCloud();
    }
    final MeshPacket profilePacket = MeshPacket.create(
      type: PacketType.pulse,
      senderName: identity.name,
      senderId: identity.id,
      payload: <String, dynamic>{
        'kind': 'profile',
        'name': finalName,
        'handle': cleanHandle,
      },
    );
    unawaited(engine.sendPacket(profilePacket));
    _notify();
    return synced;
  }

  Future<void> updateProfile({required String name, required String handle}) async {
    await updateFullProfile(displayName: name, handle: handle);
  }

  /// Saves the avatar locally for instant rendering, uploads it to
  /// `pimpo-media/avatars/<userId>.jpg`, then updates local state + Supabase.
  Future<bool> updateAvatarBytes(Uint8List bytes) async {
    if (bytes.isEmpty || selfId.isEmpty) return false;
    MediaStorageService.saveAvatarBytes(selfId, bytes);
    final UserProfile? own = profiles[selfId];
    if (own != null) own.avatarBase64 = '';
    _persistOwnProfile();
    _notify();
    final String? uploaded = await MediaStorageService.uploadImage(
      path: 'avatars/$selfId.jpg',
      bytes: bytes,
      contentType: 'image/jpeg',
    );
    if (uploaded == null || uploaded.trim().isEmpty) return false;
    final String versioned = '$uploaded?v=${DateTime.now().millisecondsSinceEpoch}';
    final UserProfile? current = profiles[selfId];
    if (current != null) {
      current.avatarUrl = versioned;
      current.avatarBase64 = '';
    }
    _persistOwnProfile();
    _notify();
    final bool ok = await SupabaseService.updateProfileFields(
      selfId,
      <String, dynamic>{'avatar_url': versioned},
    );
    if (!ok && isLoggedIn) {
      _enqueueOutbox('profile_update', <String, dynamic>{
        'id': selfId,
        'fields': <String, dynamic>{'avatar_url': versioned},
      });
    }
    return true;
  }

  Future<bool> updateAvatar(String avatarBase64) async {
    final Uint8List? bytes = _pimpoDecodeBase64(avatarBase64);
    if (bytes == null) return false;
    return updateAvatarBytes(bytes);
  }

  void setShowDemo(bool value) {
    if (showDemo == value) return;
    showDemo = false;
    unawaited(prefs.setBool(_kShowDemo, false));
    _applyDemoContent();
    _persistAll();
    _notify();
  }

  // ---------------------------------------------------------------------------
  // Daily time-spent tracker + leaderboard
  // ---------------------------------------------------------------------------

  static String _localDateKey([DateTime? now]) {
    final DateTime d = now ?? DateTime.now();
    final String m = d.month.toString().padLeft(2, '0');
    final String day = d.day.toString().padLeft(2, '0');
    return '${d.year}-$m-$day';
  }

  static String _previousDateKey(String dateKey) {
    final DateTime? parsed = DateTime.tryParse(dateKey);
    if (parsed == null) return '';
    return _localDateKey(parsed.subtract(const Duration(days: 1)));
  }

  void _loadDailyStats() {
    final String today = _localDateKey();
    final String storedDate = prefs.getString(_kDailyDate) ?? '';
    final int storedStreak = prefs.getInt(_kStreakDays) ?? 0;
    if (storedDate == today) {
      _dailyDate = today;
      dailyActiveSec = prefs.getInt(_kDailyActive) ?? 0;
      dailyListenSec = prefs.getInt(_kDailyListen) ?? 0;
      streakDays = storedStreak > 0 ? storedStreak : 1;
    } else {
      final bool consecutive = storedDate.isNotEmpty && storedDate == _previousDateKey(today);
      _dailyDate = today;
      dailyActiveSec = 0;
      dailyListenSec = 0;
      streakDays = consecutive ? (storedStreak > 0 ? storedStreak + 1 : 2) : 1;
      _persistDailyStats();
    }
  }

  void _rollDailyDateIfNeeded() {
    final String today = _localDateKey();
    if (_dailyDate == today) return;
    final bool consecutive = _dailyDate.isNotEmpty && _dailyDate == _previousDateKey(today);
    _dailyDate = today;
    dailyActiveSec = 0;
    dailyListenSec = 0;
    streakDays = consecutive ? (streakDays > 0 ? streakDays + 1 : 2) : 1;
    _persistDailyStats();
    _applyOwnDailyStats();
    _notify();
  }

  void _persistDailyStats() {
    unawaited(prefs.setString(_kDailyDate, _dailyDate));
    unawaited(prefs.setInt(_kDailyActive, dailyActiveSec));
    unawaited(prefs.setInt(_kDailyListen, dailyListenSec));
    unawaited(prefs.setInt(_kStreakDays, streakDays));
  }

  void _applyOwnDailyStats() {
    final UserProfile? own = profiles[selfId];
    if (own == null) return;
    own.dailyActiveSec = dailyActiveSec;
    own.dailyListenSec = dailyListenSec;
    own.streakDays = streakDays;
  }

  void _startLeaderboardTimer() {
    _leaderboardTimer?.cancel();
    _leaderboardTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (!_disposed) unawaited(_leaderboardHeartbeat());
    });
  }

  void setChillAudioPlaying(bool playing) {
    _chillAudioPlaying = playing;
  }

  Future<void> _leaderboardHeartbeat() async {
    if (_disposed) return;
    _rollDailyDateIfNeeded();
    if (_appForeground) dailyActiveSec += 60;
    if (_chillAudioPlaying) dailyListenSec += 60;
    if (!_appForeground && !_chillAudioPlaying) return;
    _persistDailyStats();
    _applyOwnDailyStats();
    final UserProfile? own = profiles[selfId];
    if (own != null) own.lastSeen = DateTime.now();
    if (isLoggedIn && selfId.isNotEmpty) {
      await SupabaseService.syncDailyStats(
        id: selfId,
        dailyActiveSec: dailyActiveSec,
        dailyListenSec: dailyListenSec,
        streakDays: streakDays,
      );
    }
    if (!_disposed) _notify();
  }

  Future<void> refreshLeaderboard() async {
    if (!isLoggedIn) return;
    final List<Map<String, dynamic>> rows = await SupabaseService.fetchProfiles();
    if (_disposed) return;
    bool changed = false;
    for (final Map<String, dynamic> row in rows) {
      if (_mergeProfileRow(row)) changed = true;
    }
    if (changed && !_disposed) _notify();
  }

  int get todayActiveSec => dailyActiveSec;
  int get todayListenSec => dailyListenSec;
  int get todayStreakDays => streakDays;

  // ---------------------------------------------------------------------------
  // Update checker
  // ---------------------------------------------------------------------------

  Future<void> checkForUpdates({bool silent = false}) async {
    if (updateChecking) return;
    updateChecking = true;
    if (!silent) {
      updateMessage = null;
      _notify();
    }
    final String local = await UpdateChecker.installedVersion();
    if (_disposed) return;
    installedVersion = local;
    final UpdateInfo? info = await UpdateChecker.fetchLatest();
    if (_disposed) return;
    updateChecking = false;
    updateChecked = true;
    if (info == null) {
      if (!silent) updateMessage = 'Could not check for updates. Try again.';
    } else if (UpdateChecker.isRemoteNewer(info.tagName, local)) {
      final bool isSame = availableUpdate?.tagName == info.tagName;
      availableUpdate = info;
      updateMessage = 'Update ${info.tagName} is available.';
      if (!isSame) {
        _updateSnoozeUntil = null;
        updateDownloadMessage = null;
        updateDownloadProgress = 0;
        updateDialogPending = true;
        _notify();
        if (_presenceMode != 'dnd') {
          unawaited(NotificationService.showUpdate(
            title: 'Update ${info.tagName} available',
            body: 'Tap to install the new Pimpo build.',
          ));
        }
        // Silent 2-minute checks download the matching-ABI APK automatically
        // and hand it to Android's installer via open_filex.
        if (silent && _autoUpdateTagAttempted != info.tagName && !updateDownloading) {
          _autoUpdateTagAttempted = info.tagName;
          unawaited(performOneClickUpdate());
          return;
        }
      }
    } else {
      availableUpdate = null;
      updateDialogPending = false;
      updateMessage = 'Up to date (v$local)';
    }
    _notify();
  }

  bool get shouldPromptUpdate => availableUpdate != null && updateDialogPending;

  void dismissUpdatePrompt() {
    _updateSnoozeUntil = DateTime.now().add(const Duration(minutes: 30));
    updateDialogPending = false;
    _notify();
  }

  Future<UpdateInstallResult?> performOneClickUpdate() async {
    final UpdateInfo? info = availableUpdate;
    if (info == null || updateDownloading) return null;
    updateDownloading = true;
    updateDownloadProgress = 0;
    updateDownloadMessage = 'Downloading update…';
    _notify();
    final UpdateInstallResult result = await UpdateChecker.downloadAndInstall(
      info,
      onProgress: (double progress) {
        updateDownloadProgress = progress;
        if (!_disposed) _notify();
      },
    );
    if (_disposed) return result;
    updateDownloading = false;
    if (result.ok) updateDownloadProgress = 1;
    updateDownloadMessage = result.message;
    if (result.ok) {
      _updateSnoozeUntil = DateTime.now().add(const Duration(minutes: 30));
    }
    _notify();
    return result;
  }

  // ---------------------------------------------------------------------------
  // Post / message actions, reports, backup
  // ---------------------------------------------------------------------------

  Future<void> copyToClipboard(String text) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
    } catch (_) {}
  }

  Future<bool> editPulse(String postId, String rawText) async {
    final PulsePost? post = postById(postId);
    final String text = rawText.trim();
    if (post == null || text.isEmpty || (post.authorId != selfId && !isAdmin)) return false;
    final DateTime now = DateTime.now();
    post.text = text;
    post.editedAt = now;
    _persistPulse();
    _notify();
    _logEvent('post_edit', 'social', 'Edited a pulse${text.isEmpty ? '' : ': ${text.length > 60 ? '${text.substring(0, 60)}…' : text}'}');
    final bool ok = await SupabaseService.updatePostContent(postId, text, now);
    if (!ok) {
      _enqueueOutbox('update_post', <String, dynamic>{
        'id': postId,
        'content': text,
        'edited_at': now.toUtc().toIso8601String(),
      });
    }
    return true;
  }

  Future<bool> deletePulse(String postId) async {
    final PulsePost? post = postById(postId);
    if (post == null) return false;
    if (post.authorId != selfId && !isAdmin) return false;
    pulsePosts.removeWhere((PulsePost p) => p.id == postId);
    _persistPulse();
    _notify();
    _logEvent('post_delete', 'social', 'Deleted a pulse');
    final bool ok = await SupabaseService.deletePost(postId);
    if (!ok) _enqueueOutbox('delete_post', <String, dynamic>{'id': postId});
    return true;
  }

  Future<bool> reportPost(String postId, String reason) => _submitReport('post', postId, reason);

  Future<bool> editCircleMessage(String messageId, String rawText) async {
    final CircleMessage? message = circleMessageById(messageId);
    final String text = rawText.trim();
    if (message == null || text.isEmpty || !(message.mine || message.senderId == selfId || isAdmin)) return false;
    final DateTime now = DateTime.now();
    message.text = text;
    message.editedAt = now;
    _persistCircles();
    _notify();
    final bool ok = await SupabaseService.updateMessageContent(messageId, text, now);
    if (!ok) {
      _enqueueOutbox('update_message', <String, dynamic>{
        'id': messageId,
        'content': text,
        'edited_at': now.toUtc().toIso8601String(),
      });
    }
    return true;
  }

  Future<bool> markViewOnceViewed(String messageId) async {
    CircleMessage? message;
    for (final CircleThread thread in threads) {
      for (final CircleMessage m in thread.messages) {
        if (m.id == messageId) {
          message = m;
          break;
        }
      }
      if (message != null) break;
    }
    if (message == null) return false;
    await MediaStorageService.deleteMedia(messageId);
    final Map<String, dynamic> meta = Map<String, dynamic>.from(message.metaJson ?? const <String, dynamic>{});
    final bool alreadyViewed = meta['viewed'] == true || meta['viewed']?.toString().toLowerCase() == 'true';
    meta['viewed'] = true;
    message.metaJson = meta;
    _persistCircles();
    _notify();
    if (alreadyViewed) return true;
    final bool ok = await SupabaseService.updateMessageMetaJson(messageId, meta);
    if (!ok) {
      _enqueueOutbox('update_message_meta', <String, dynamic>{
        'id': messageId,
        'meta_json': meta,
      });
    }
    return true;
  }

  Future<bool> deleteCircleMessage(String messageId) async {
    CircleThread? owner;
    CircleMessage? message;
    for (final CircleThread thread in threads) {
      for (final CircleMessage m in thread.messages) {
        if (m.id == messageId) {
          owner = thread;
          message = m;
          break;
        }
      }
      if (message != null) break;
    }
    if (owner == null || message == null) return false;
    final bool own = message.mine || message.senderId == selfId;
    if (!own && !isAdmin) return false;
    owner.messages.removeWhere((CircleMessage m) => m.id == messageId);
    _persistCircles();
    _notify();
    final bool ok = await SupabaseService.deleteMessage(messageId);
    if (!ok) _enqueueOutbox('delete_message', <String, dynamic>{'id': messageId});
    return true;
  }

  Future<bool> reportMessage(String messageId, String reason) => _submitReport('message', messageId, reason);

  Future<bool> reportUser(String userId, [String reason = '']) =>
      _submitReport('user', userId, reason);

  Future<bool> _submitReport(String targetType, String targetId, String reason) async {
    final String clean = reason.trim().isEmpty ? 'Inappropriate content' : reason.trim();
    final String id = newMeshId('rep');
    final DateTime now = DateTime.now();
    final AppReport report = AppReport(
      id: id,
      reporterId: selfId,
      targetType: targetType,
      targetId: targetId,
      reason: clean,
      createdAt: now,
    );
    reports.insert(0, report);
    _notify();
    final bool ok = await SupabaseService.insertReport(
      id: id,
      reporterId: selfId,
      targetType: targetType,
      targetId: targetId,
      reason: clean,
      resolved: report.resolved,
      resolvedAt: report.resolvedAt,
    );
    if (!ok) {
      _enqueueOutbox('insert_report', <String, dynamic>{
        'id': id,
        'reporter_id': selfId,
        'target_type': targetType,
        'target_id': targetId,
        'reason': clean,
        'resolved': report.resolved,
        'resolved_at': report.resolvedAt?.toUtc().toIso8601String(),
      });
    }
    return true;
  }

  Future<bool> resolveReport(String id) async {
    if (!isAdmin || id.isEmpty) return false;
    final int index = reports.indexWhere((AppReport r) => r.id == id);
    if (index < 0) return false;
    final AppReport report = reports[index];
    if (report.resolved) return true;
    report.resolved = true;
    report.resolvedAt = DateTime.now();
    _notify();
    final bool ok = await SupabaseService.resolveReport(
      id,
      resolvedAt: report.resolvedAt,
    );
    if (!ok) {
      _enqueueOutbox('resolve_report', <String, dynamic>{
        'id': id,
        'resolved_at': report.resolvedAt!.toUtc().toIso8601String(),
      });
    }
    _logEvent('admin_report_resolve', 'admin', 'Resolved report $id');
    return true;
  }

  Future<void> refreshReports() async {
    if (!isLoggedIn || !isAdmin) return;
    final List<Map<String, dynamic>> rows = await SupabaseService.fetchReports();
    if (_disposed) return;
    bool changed = false;
    for (final Map<String, dynamic> row in rows) {
      if (_upsertCloudReport(row)) changed = true;
    }
    if (changed) _notify();
  }

  /// Fetches ALL profiles (paginated, including `status = 'pending'`) for the
  /// admin dashboard and merges them into local state. Errors are surfaced via
  /// [adminError] instead of looking like an empty user list.
  Future<void> refreshAdminUsers({bool manual = false}) async {
    if (!isLoggedIn || !isAdmin) return;
    if (_fetchingAdminProfiles) {
      if (!manual) return;
      final Future<void>? inFlight = _adminFetchFuture;
      if (inFlight == null) return;
      try {
        await inFlight;
      } catch (_) {}
      if (_disposed || !isLoggedIn || !isAdmin || _fetchingAdminProfiles) return;
    }
    final Completer<void> done = Completer<void>();
    _adminFetchFuture = done.future;
    _fetchingAdminProfiles = true;
    adminLoading = true;
    adminError = null;
    _notify();
    try {
      final ProfilesFetchResult result = await SupabaseService.fetchProfilesForAdmin();
      if (_disposed) return;
      bool changed = false;
      for (final Map<String, dynamic> row in result.rows) {
        if (_mergeProfileRow(row)) changed = true;
      }
      adminError = result.ok ? null : result.error;
      if (result.ok || result.rows.isNotEmpty) {
        _evaluatePendingApprovals(manual: manual);
      }
      if (changed) _persistAll();
    } catch (error) {
      if (!_disposed) adminError = 'Could not load users: $error';
    } finally {
      _fetchingAdminProfiles = false;
      adminLoading = false;
      _adminFetchFuture = null;
      if (!done.isCompleted) done.complete();
      if (!_disposed) _notify();
    }
  }

  Future<bool> adminUpdateUser(
    String userId, {
    String? displayName,
    String? handle,
    String? bio,
  }) async {
    if (!isAdmin || userId.isEmpty) return false;
    final UserProfile? profile = profiles[userId];
    if (profile == null) return false;
    final Map<String, dynamic> fields = <String, dynamic>{};
    if (displayName != null) {
      final String clean = displayName.trim();
      if (clean.isEmpty) return false;
      profile.displayName = clean;
      fields['display_name'] = clean;
    }
    if (handle != null) {
      final String clean = _sanitizeHandle(handle);
      if (clean.isEmpty) return false;
      profile.handle = clean;
      fields['handle'] = clean;
    }
    if (bio != null) {
      final String clean = bio.trim();
      profile.bio = clean;
      fields['bio'] = clean;
    }
    if (fields.isEmpty) return true;
    if (userId == selfId) _persistOwnProfile();
    _notify();
    final bool ok = await SupabaseService.updateProfileFields(userId, fields);
    if (!ok) _enqueueOutbox('profile_update', <String, dynamic>{'id': userId, 'fields': fields});
    _logEvent('admin_user_edit', 'admin', 'Admin edited @${profile.handle.isEmpty ? userId : profile.handle}');
    _notify();
    return true;
  }

  Future<bool> adminDeleteUser(String userId) async {
    if (!isAdmin || userId.isEmpty || userId == selfId) return false;
    final UserProfile? profile = profiles[userId];
    final bool ok = await SupabaseService.deleteProfile(userId);
    if (!ok) {
      adminActionError = 'Could not delete this user — check admin DELETE policy and connection.';
      _notify();
      return false;
    }
    profiles.remove(userId);
    adminActionError = null;
    _logEvent(
      'admin_user_delete',
      'admin',
      'Admin deleted @${profile?.handle.isNotEmpty == true ? profile!.handle : userId}',
    );
    _notify();
    return true;
  }

  Future<bool> deleteReport(String id) async {
    if (!isAdmin || id.isEmpty) return false;
    reports.removeWhere((AppReport r) => r.id == id);
    _notify();
    final bool ok = await SupabaseService.deleteReport(id);
    if (!ok) _enqueueOutbox('delete_report', <String, dynamic>{'id': id});
    return true;
  }

  // ---------------------------------------------------------------------------
  // v0.9.5 admin console helpers, call activity, home focus & music
  // ---------------------------------------------------------------------------

  DateTime? _lastSeenFor(UserProfile p) => p.lastSeen ?? p.realLastSeen;

  /// online (<2m) / active (<15m) / away (>=15m).
  String adminPresenceBand(UserProfile p) {
    final DateTime? seen = _lastSeenFor(p);
    if (seen == null) return 'away';
    final Duration diff = DateTime.now().difference(seen);
    if (diff <= const Duration(minutes: 2)) return 'online';
    if (diff < const Duration(minutes: 15)) return 'active';
    return 'away';
  }

  int get adminOnlineCount =>
      adminUsers.where((UserProfile p) => adminPresenceBand(p) == 'online').length;
  int get adminActiveCount =>
      adminUsers.where((UserProfile p) => adminPresenceBand(p) == 'active').length;
  int get adminAwayCount =>
      adminUsers.where((UserProfile p) => adminPresenceBand(p) == 'away').length;
  int get adminRadarLiveCount => adminUsers
      .where((UserProfile p) => p.showOnRadar && _validRadarCoord(p.lat, p.lng))
      .length;

  bool get realtimeConnected => SupabaseService.realtimeConnected;

  Future<bool> toggleRadarForUser(String userId) async {
    if (!isAdmin || userId.isEmpty) return false;
    final UserProfile? profile = profiles[userId];
    if (profile == null) return false;
    return setRadarVisibilityForUser(userId, !profile.showOnRadar);
  }

  /// v0.9.6: explicit admin control (`update profiles set radar_visible = ...`).
  Future<bool> setRadarVisibilityForUser(String userId, bool visible) async {
    if (!isAdmin || userId.isEmpty) return false;
    final UserProfile? profile = profiles[userId];
    if (profile == null) return false;
    final bool previous = profile.showOnRadar;
    profile.showOnRadar = visible;
    _notify();
    final bool ok = await SupabaseService.updateProfileFields(userId, <String, dynamic>{
      'radar_visible': visible,
      'show_on_radar': visible,
    });
    if (!ok) {
      profile.showOnRadar = previous;
      adminActionError = SupabaseService.lastProfileError ?? 'Could not update Radar visibility for this user.';
      _notify();
      return false;
    }
    adminActionError = null;
    _logEvent(
      'admin_radar_toggle',
      'admin',
      '${visible ? 'Enabled' : 'Disabled'} Radar for @${profile.handle.isEmpty ? userId : profile.handle}',
    );
    _notify();
    return true;
  }

  Future<bool> hideUserFromRadar(String userId) => setRadarVisibilityForUser(userId, false);

  Future<bool> toggleUserSuspended(String userId) async {
    final UserProfile? profile = profiles[userId];
    if (profile == null) return false;
    final String next = profile.isApproved ? 'rejected' : 'approved';
    return setProfileStatus(userId, next);
  }

  Future<bool> deleteAdminContent(String kind, String id) async {
    if (!isAdmin || id.isEmpty) return false;
    switch (kind) {
      case 'post':
        return deletePulse(id);
      case 'drop':
        return deleteHangoutDrop(id);
      case 'story':
        return deleteStory(id);
      case 'vibe':
        return deleteVibeNote(id);
      case 'track':
        return deleteMusicTrack(id);
      default:
        return false;
    }
  }

  Future<bool> flushStaleCallSignals() async {
    if (!isAdmin) return false;
    final bool ok = await SupabaseService.flushStaleCallSignals();
    lastMaintenanceMessage = ok ? 'Stale call signals flushed.' : 'Could not flush stale call signals.';
    if (ok) _logEvent('admin_flush_calls', 'admin', 'Flushed stale call_signals');
    _notify();
    return ok;
  }

  Future<void> forceSync() async {
    await SupabaseService.pingHealth();
    SupabaseService.ensureRealtimeConnected();
    await _syncFromCloud();
    await _flushOutbox();
    await _refreshProfiles();
    if (isAdmin) {
      await refreshAdminUsers(manual: true);
      await refreshActivityLogs();
    }
    await refreshMusicTracks();
    _syncRadarPingSeen();
    lastMaintenanceMessage = 'Force sync complete.';
    if (!_disposed) _notify();
  }

  /// One-tap self-heal: drops dead Realtime channels, reconnects immediately,
  /// re-subscribes every channel through the cloud sync, flushes queued outbox
  /// writes, refreshes profile data and re-runs the Radar location sync.
  Future<void> autoHealSync() async {
    try {
      await SupabaseService.unsubscribeRealtime();
    } catch (_) {}
    SupabaseService.ensureRealtimeConnected();
    await forceSync();
    try {
      await refreshRadarLocation();
    } catch (_) {}
  }

  void focusHomePost(String postId) {
    homeFocusPostId = postId.trim().isEmpty ? null : postId.trim();
    homeFocusDropId = null;
    homeFocusTick++;
    selectTab(0);
    _notify();
  }

  void focusHomeDrop(String dropId) {
    homeFocusDropId = dropId.trim().isEmpty ? null : dropId.trim();
    homeFocusPostId = null;
    homeFocusTick++;
    selectTab(0);
    _notify();
  }

  void clearHomeFocus() {
    homeFocusPostId = null;
    homeFocusDropId = null;
  }

  void recordIncomingCall({
    required String callId,
    required String callerId,
    required String callerName,
    String callerHandle = '',
    bool video = false,
  }) {
    if (isBlocked(callerId)) return;
    final String who = callerName.trim().isEmpty
        ? (callerHandle.isEmpty ? 'A neighbour' : '@$callerHandle')
        : callerName.trim();
    final String id = 'call_${callId.trim()}';
    if (activityFeed.any((ActivityItem a) => a.id == id)) return;
    _pushActivity(
      id: id,
      type: 'call',
      category: 'messages',
      title: 'Incoming ${video ? 'video' : 'audio'} call',
      body: '$who is calling…',
      handle: callerHandle,
      profileId: callerId,
      targetId: callId,
      notify: false,
    );
  }

  Map<String, dynamic> buildBackupData() {
    final List<Map<String, dynamic>> posts = pulsePosts.map((PulsePost p) {
      return <String, dynamic>{
        'id': p.id,
        'authorName': p.authorName,
        'authorId': p.authorId,
        'text': p.text,
        'createdAt': p.createdAt.millisecondsSinceEpoch,
        'voiceSeconds': p.voiceSeconds,
        'voiceSeed': p.voiceSeed,
        'location': p.location,
        'ttl': p.ttl,
        'humanPosted': p.humanPosted,
        'likes': p.likes,
        'likedByMe': p.likedByMe,
        'relays': p.relays,
        'boostedByMe': p.boostedByMe,
        'delivery': p.delivery.name,
        'hops': p.hops,
        'mediaUrl': p.mediaUrl,
        'authorHandle': p.authorHandle,
        'reactions': p.reactions,
        'myReactions': p.myReactions.toList(),
        'poll': p.poll?.toJson(),
        'myVoteIndex': p.myVoteIndex,
        'editedAt': p.editedAt?.millisecondsSinceEpoch,
        'comments': p.comments
            .map((PulseComment c) => <String, dynamic>{
                  'id': c.id,
                  'author': c.author,
                  'text': c.text,
                  'createdAt': c.createdAt.millisecondsSinceEpoch,
                })
            .toList(),
      };
    }).toList();
    final List<Map<String, dynamic>> chats = threads.map((CircleThread t) {
      return <String, dynamic>{
        'id': t.id,
        'title': t.title,
        'subtitle': t.subtitle,
        'kind': t.kind.name,
        'members': t.members,
        'peerId': t.peerId,
        'unread': t.unread,
        'messages': t.messages.map((CircleMessage m) {
          return <String, dynamic>{
            'id': m.id,
            'senderId': m.senderId,
            'senderName': m.senderName,
            'text': m.text,
            'createdAt': m.createdAt.millisecondsSinceEpoch,
            'mine': m.mine,
            'voiceSeconds': m.voiceSeconds,
            'delivery': m.delivery.name,
            'hops': m.hops,
            'selfDestructSeconds': m.selfDestructSeconds,
            'expiresAt': m.expiresAt?.millisecondsSinceEpoch,
            'packetId': m.packetId,
            'viaAgent': m.viaAgent,
            'editedAt': m.editedAt?.millisecondsSinceEpoch,
            'mediaUrl': m.mediaUrl,
            'audioUrl': m.audioUrl,
            'audioDurationMs': m.audioDurationMs,
          };
        }).toList(),
      };
    }).toList();
    return <String, dynamic>{
      'app': 'pimpo',
      'version': appVersion,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'profile': <String, dynamic>{
        'displayName': identity.name,
        'handle': handle,
        'bio': myProfile?.bio ?? '',
        'area': myArea,
      },
      'posts': posts,
      'chats': chats,
      'stories': stories
          .where((PulseStory s) => !s.demo)
          .map((PulseStory s) => <String, dynamic>{
                'id': s.id,
                'name': s.name,
                'tag': s.tag,
                'title': s.title,
                'text': s.text,
                'timeLabel': s.timeLabel,
                'accent': s.accent,
                'authorId': s.authorId,
                'authorHandle': s.authorHandle,
                'mediaUrl': s.mediaUrl,
                'views': s.views,
                'expiresAt': s.expiresAt?.millisecondsSinceEpoch,
                'mood': s.mood,
                'viewers': s.viewers.map((StoryViewer v) => v.toJson()).toList(growable: false),
              })
          .toList(),
      'swaps': swapListings.map((SwapListing l) {
        return <String, dynamic>{
          'id': l.id,
          'title': l.title,
          'description': l.description,
          'ownerName': l.ownerName,
          'ownerId': l.ownerId,
          'category': l.category.name,
          'distanceKm': l.distanceKm,
          'createdAt': l.createdAt.millisecondsSinceEpoch,
          'offer': l.offer,
          'lookingFor': l.lookingFor,
          'location': l.location,
        };
      }).toList(),
      'metadata': <String, dynamic>{
        'handle': handle,
        'displayName': identity.name,
        'email': accountEmail,
        'showOnRadar': showOnRadar,
        'radarRadiusKm': radarRadiusKm,
        'appVersion': appVersion,
      },
    };
  }

  Future<BackupExportResult> exportBackup() async {
    final BackupExportResult result = await BackupService.exportBackup(buildBackupData(), prefs);
    _backupStatus = BackupService.statusFor(prefs);
    if (!_disposed) _notify();
    return result;
  }

  Future<BackupImportResult> importBackup() async {
    final BackupImportResult result = await BackupService.importBackup(prefs);
    if (!result.ok || result.data == null) return result;
    final int restored = _mergeImportedBackup(result.data!);
    _persistAll();
    _notify();
    return BackupImportResult(
      ok: true,
      message: restored == 0
          ? 'Backup is up to date — no missing posts or messages.'
          : 'Restored $restored missing item${restored == 1 ? '' : 's'} from backup.',
      data: result.data,
    );
  }

  int _mergeImportedBackup(Map<String, dynamic> data) {
    int restored = 0;
    final Object? rawPosts = data['posts'];
    if (rawPosts is List) {
      for (final Object? entry in rawPosts) {
        if (entry is! Map) continue;
        final Map<String, dynamic> map = Map<String, dynamic>.from(entry);
        final String id = _str(map['id']).trim();
        if (id.isEmpty || postById(id) != null) continue;
        final List<PulseComment> comments = <PulseComment>[];
        final Object? rawComments = map['comments'];
        if (rawComments is List) {
          for (final Object? c in rawComments) {
            if (c is! Map) continue;
            final Map<String, dynamic> cm = Map<String, dynamic>.from(c);
            comments.add(
              PulseComment(
                id: _str(cm['id'], newMeshId('pc')),
                author: _str(cm['author'], 'Neighbour'),
                text: _str(cm['text']),
                createdAt: DateTime.fromMillisecondsSinceEpoch(_intOrNull(cm['createdAt']) ?? 0),
              ),
            );
          }
        }
        final String photoRaw = _str(map['photoBase64']).trim();
        if (photoRaw.isNotEmpty) {
          final Uint8List? photoBytes = _pimpoDecodeBase64(photoRaw);
          if (photoBytes != null) MediaStorageService.saveMediaBytes(id, photoBytes, ext: 'jpg');
        }
        final String storedMedia = _pimpoCleanMediaUrl(map['mediaUrl']).isNotEmpty
            ? _pimpoCleanMediaUrl(map['mediaUrl'])
            : _pimpoCleanMediaUrl(map['imageUrl']);
        final Set<String> myReactions = <String>{};
        final Object? rawMyReactions = map['myReactions'];
        if (rawMyReactions is List) {
          for (final Object? emoji in rawMyReactions) {
            if (emoji != null) myReactions.add(emoji.toString());
          }
        }
        final int? editedMs = _intOrNull(map['editedAt']);
        pulsePosts.add(
          PulsePost(
            id: id,
            authorName: _str(map['authorName'], identity.name),
            authorId: _str(map['authorId'], selfId),
            text: _str(map['text']),
            createdAt: DateTime.fromMillisecondsSinceEpoch(_intOrNull(map['createdAt']) ?? 0),
            voiceSeconds: _intOrNull(map['voiceSeconds']),
            voiceSeed: _intOrNull(map['voiceSeed']) ?? 1,
            location: _str(map['location']),
            ttl: _intOrNull(map['ttl']) ?? 5,
            humanPosted: _bool(map['humanPosted'], true),
            likes: _intOrNull(map['likes']) ?? 0,
            likedByMe: _bool(map['likedByMe'], false),
            relays: _intOrNull(map['relays']) ?? 0,
            boostedByMe: _bool(map['boostedByMe'], false),
            comments: comments,
            delivery: _str(map['delivery']) == 'queued' ? DeliveryState.queued : DeliveryState.relayed,
            hops: _intOrNull(map['hops']) ?? 1,
            mediaUrl: storedMedia.isEmpty ? null : storedMedia,
            authorHandle: _str(map['authorHandle']),
            reactions: _parseReactions(map['reactions']),
            myReactions: myReactions,
            poll: PulsePoll.fromJson(map['poll']),
            myVoteIndex: _intOrNull(map['myVoteIndex']),
            editedAt: editedMs == null ? null : DateTime.fromMillisecondsSinceEpoch(editedMs),
          ),
        );
        restored++;
      }
    }
    pulsePosts.sort((PulsePost a, PulsePost b) => b.createdAt.compareTo(a.createdAt));
    final Object? rawChats = data['chats'];
    if (rawChats is List) {
      for (final Object? entry in rawChats) {
        if (entry is! Map) continue;
        final Map<String, dynamic> map = Map<String, dynamic>.from(entry);
        final String threadId = _str(map['id']).trim();
        if (threadId.isEmpty) continue;
        CircleThread? existing = threadById(threadId);
        final Object? rawMessages = map['messages'];
        final List<Map<String, dynamic>> messageRows = <Map<String, dynamic>>[];
        if (rawMessages is List) {
          for (final Object? m in rawMessages) {
            if (m is Map) messageRows.add(Map<String, dynamic>.from(m));
          }
        }
        if (existing == null) {
          final List<CircleMessage> messages = <CircleMessage>[];
          for (final Map<String, dynamic> mm in messageRows) {
            final String mid = _str(mm['id']).trim();
            if (mid.isEmpty) continue;
            final int? expiresMs = _intOrNull(mm['expiresAt']);
            if (expiresMs != null && !DateTime.fromMillisecondsSinceEpoch(expiresMs).isAfter(DateTime.now())) {
              continue;
            }
            final int? editedMs = _intOrNull(mm['editedAt']);
            final int? seenMs = _intOrNull(mm['seenAt']);
            messages.add(
              CircleMessage(
                id: mid,
                senderId: _str(mm['senderId'], 'unknown'),
                senderName: _str(mm['senderName'], 'Neighbour'),
                text: _str(mm['text']),
                createdAt: DateTime.fromMillisecondsSinceEpoch(_intOrNull(mm['createdAt']) ?? 0),
                mine: _bool(mm['mine'], false),
                voiceSeconds: _intOrNull(mm['voiceSeconds']),
                delivery: DeliveryState.relayed,
                hops: _intOrNull(mm['hops']) ?? 0,
                selfDestructSeconds: _intOrNull(mm['selfDestructSeconds']),
                expiresAt: expiresMs == null ? null : DateTime.fromMillisecondsSinceEpoch(expiresMs),
                packetId: _str(mm['packetId']).isEmpty ? null : _str(mm['packetId']),
                viaAgent: _bool(mm['viaAgent'], false),
                editedAt: editedMs == null ? null : DateTime.fromMillisecondsSinceEpoch(editedMs),
                seenAt: seenMs == null ? null : DateTime.fromMillisecondsSinceEpoch(seenMs),
                mediaUrl: _pimpoCleanMediaUrl(mm['mediaUrl']).isEmpty
                    ? (_pimpoCleanMediaUrl(mm['imageUrl']).isEmpty ? null : _pimpoCleanMediaUrl(mm['imageUrl']))
                    : _pimpoCleanMediaUrl(mm['mediaUrl']),
                audioUrl: _pimpoCleanMediaUrl(mm['audioUrl']).isEmpty ? null : _pimpoCleanMediaUrl(mm['audioUrl']),
                audioDurationMs: _intOrNull(mm['audioDurationMs']),
              ),
            );
          }
          threads.add(
            CircleThread(
              id: threadId,
              title: _str(map['title'], 'Circle'),
              subtitle: _str(map['subtitle']),
              kind: _circleKindOr(map['kind']),
              members: _intOrNull(map['members']) ?? 2,
              peerId: _str(map['peerId']).isEmpty ? null : _str(map['peerId']),
              messages: messages,
              unread: 0,
            ),
          );
          restored += messages.isEmpty ? 1 : messages.length;
        } else {
          for (final Map<String, dynamic> mm in messageRows) {
            final String mid = _str(mm['id']).trim();
            if (mid.isEmpty || circleMessageById(mid) != null) continue;
            final int? expiresMs = _intOrNull(mm['expiresAt']);
            if (expiresMs != null && !DateTime.fromMillisecondsSinceEpoch(expiresMs).isAfter(DateTime.now())) {
              continue;
            }
            final int? editedMs = _intOrNull(mm['editedAt']);
            final int? seenMs = _intOrNull(mm['seenAt']);
            existing.messages.add(
              CircleMessage(
                id: mid,
                senderId: _str(mm['senderId'], 'unknown'),
                senderName: _str(mm['senderName'], 'Neighbour'),
                text: _str(mm['text']),
                createdAt: DateTime.fromMillisecondsSinceEpoch(_intOrNull(mm['createdAt']) ?? 0),
                mine: _bool(mm['mine'], false),
                voiceSeconds: _intOrNull(mm['voiceSeconds']),
                delivery: DeliveryState.relayed,
                hops: _intOrNull(mm['hops']) ?? 0,
                selfDestructSeconds: _intOrNull(mm['selfDestructSeconds']),
                expiresAt: expiresMs == null ? null : DateTime.fromMillisecondsSinceEpoch(expiresMs),
                packetId: _str(mm['packetId']).isEmpty ? null : _str(mm['packetId']),
                viaAgent: _bool(mm['viaAgent'], false),
                editedAt: editedMs == null ? null : DateTime.fromMillisecondsSinceEpoch(editedMs),
                seenAt: seenMs == null ? null : DateTime.fromMillisecondsSinceEpoch(seenMs),
                mediaUrl: _pimpoCleanMediaUrl(mm['mediaUrl']).isEmpty
                    ? (_pimpoCleanMediaUrl(mm['imageUrl']).isEmpty ? null : _pimpoCleanMediaUrl(mm['imageUrl']))
                    : _pimpoCleanMediaUrl(mm['mediaUrl']),
                audioUrl: _pimpoCleanMediaUrl(mm['audioUrl']).isEmpty ? null : _pimpoCleanMediaUrl(mm['audioUrl']),
                audioDurationMs: _intOrNull(mm['audioDurationMs']),
              ),
            );
            restored++;
          }
          existing.messages.sort((CircleMessage a, CircleMessage b) => a.createdAt.compareTo(b.createdAt));
        }
      }
    }
    _syncActiveThreadTabs();
    return restored;
  }

  // ---------------------------------------------------------------------------
  // Contacts (private, local)
  // ---------------------------------------------------------------------------

  void _loadContacts() {
    contacts.clear();
    try {
      final String? raw = prefs.getString(_kContacts);
      if (raw == null) return;
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      for (final Object? value in decoded.values) {
        final Contact? contact = Contact.fromJson(value);
        if (contact != null) contacts[contact.userId] = contact;
      }
    } catch (_) {
      // Ignore corrupt contacts.
    }
  }

  void _loadFriendRequests() {
    friendRequests.clear();
    try {
      final String? raw = prefs.getString(_kFriendRequests);
      if (raw == null) return;
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) return;
      for (final Object? entry in decoded) {
        final FriendRequest? req = FriendRequest.fromJson(entry);
        if (req == null) continue;
        if (req.fromUserId == selfId || req.toUserId == selfId) friendRequests.add(req);
      }
    } catch (_) {
      // Ignore corrupt friend requests.
    }
  }

  Future<void> _persistFriendRequests() async {
    try {
      await prefs.setString(
        _kFriendRequests,
        jsonEncode(friendRequests.map((FriendRequest r) => r.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<void> _persistContacts() async {
    try {
      await prefs.setString(
        _kContacts,
        jsonEncode(<String, dynamic>{
          for (final Contact contact in contacts.values) contact.userId: contact.toJson(),
        }),
      );
    } catch (_) {}
  }

  bool isContact(String userId) => contacts.containsKey(userId);
  Contact? contactFor(String userId) => contacts[userId];

  String contactLabelFor(UserProfile profile) {
    final Contact? contact = contacts[profile.id];
    if (contact != null && contact.nickname.trim().isNotEmpty) return contact.nickname.trim();
    if (profile.displayName.trim().isNotEmpty) return profile.displayName.trim();
    return profile.handle.isEmpty ? 'Neighbour' : '@${profile.handle}';
  }

  Future<void> addContact(UserProfile profile) async {
    if (profile.id == selfId) return;
    contacts[profile.id] = Contact(
      userId: profile.id,
      handle: profile.handle,
      displayName: profile.displayName,
      addedAt: DateTime.now(),
    );
    await _persistContacts();
    _notify();
  }

  Future<void> removeContact(String userId) async {
    contacts.remove(userId);
    await _persistContacts();
    _notify();
  }

  Future<void> setContactNickname(String userId, String nickname) async {
    final Contact? contact = contacts[userId];
    if (contact == null) return;
    contact.nickname = nickname.trim();
    await _persistContacts();
    _notify();
  }

  Future<void> setContactBlocked(String userId, bool blocked) async {
    final Contact? contact = contacts[userId];
    if (contact == null) return;
    contact.blocked = blocked;
    await _persistContacts();
    _notify();
  }

  Future<void> reportContact(String userId) async {
    final Contact? contact = contacts[userId];
    if (contact == null) return;
    contact.reported = true;
    contact.blocked = true;
    await _persistContacts();
    _notify();
  }

  // ---------------------------------------------------------------------------
  // Retry outbox (shared_preferences backed)
  // ---------------------------------------------------------------------------

  void _loadOutbox() {
    _outbox
      ..clear()
      ..addAll(MediaStorageService.sectionList('outbox', chats: true));
  }

  Future<void> _persistOutbox() async {
    MediaStorageService.setChatSection(
      'outbox',
      _outbox.map((Map<String, dynamic> e) => Map<String, dynamic>.from(e)).toList(),
    );
  }

  void _enqueueOutbox(String op, Map<String, dynamic> payload) {
    if (payload['id'] != null) {
      final String payloadId = _str(payload['id']);
      _outbox.removeWhere((Map<String, dynamic> e) {
        final Object? raw = e['payload'];
        if (e['op'] != op || raw is! Map) return false;
        return _str(raw['id']) == payloadId;
      });
    }
    _outbox.add(<String, dynamic>{'op': op, 'payload': payload});
    if (_outbox.length > 40) _outbox.removeAt(0);
    unawaited(_persistOutbox());
    _notify();
  }

  void _attemptWrite(String op, Map<String, dynamic> payload, Future<bool> Function() action) {
    unawaited(action().then((bool ok) async {
      if (ok) {
        if (_outbox.isNotEmpty) await _flushOutbox();
      } else {
        _enqueueOutbox(op, payload);
      }
    }));
  }

  Future<void> retryOutbox() async {
    if (_outbox.isEmpty) {
      lastSyncError = null;
      _notify();
      return;
    }
    if (!SupabaseService.online) {
      lastSyncError = 'No internet connection. Queued changes are safe and will retry.';
      _notify();
      return;
    }
    lastSyncError = null;
    await _flushOutbox();
    if (!SupabaseService.online) {
      lastSyncError = 'No internet connection. Queued changes are safe and will retry.';
    } else if (_outbox.isNotEmpty && lastSyncError == null) {
      lastSyncError = 'Could not sync all queued changes yet.';
    }
    _notify();
  }

  Future<void> _flushOutbox() async {
    if (_flushingOutbox || _outbox.isEmpty || _disposed) return;
    if (!SupabaseService.online) {
      lastSyncError = 'No internet connection. Queued changes are safe and will retry.';
      _notify();
      return;
    }
    _flushingOutbox = true;
    try {
      final List<Map<String, dynamic>> pending = List<Map<String, dynamic>>.from(_outbox);
      bool changed = false;
      bool droppedAny = false;
      bool succeededAny = false;
      for (final Map<String, dynamic> entry in pending) {
        if (!_outbox.contains(entry)) continue;
        final String op = _str(entry['op']);
        final Object? rawPayload = entry['payload'];
        if (rawPayload is! Map) {
          _outbox.remove(entry);
          changed = true;
          continue;
        }
        final Map<String, dynamic> payload = Map<String, dynamic>.from(rawPayload);
        final bool ok = await _dispatchOutbox(op, payload);
        if (ok) {
          _outbox.remove(entry);
          changed = true;
          succeededAny = true;
          if (op == 'insert_message') _markMessageSent(_str(payload['id']));
        } else {
          final int retries = (_intOrNull(entry['retries']) ?? 0) + 1;
          entry['retries'] = retries;
          changed = true;
          if (retries >= 3) {
            _outbox.remove(entry);
            droppedAny = true;
            lastSyncError = 'Dropped queued $op after 3 failed attempts.';
          } else {
            lastSyncError = SupabaseService.lastProfileError ??
                'Sync failed for queued $op. Retrying automatically ($retries/3).';
          }
          break;
        }
      }
      if (succeededAny && !droppedAny && _outbox.isEmpty) lastSyncError = null;
      if (changed) {
        await _persistOutbox();
        _notify();
      }
    } finally {
      _flushingOutbox = false;
    }
  }

  Future<bool> _dispatchOutbox(String op, Map<String, dynamic> payload) async {
    switch (op) {
      case 'profile_update':
        final Object? rawFields = payload['fields'];
        if (rawFields is! Map) return true;
        return SupabaseService.updateProfileFields(
          _str(payload['id']),
          Map<String, dynamic>.from(rawFields),
        );
      case 'profile_upsert':
        final ProfileSyncResult ensured = await SupabaseService.ensureOwnProfile(
          id: _str(payload['id']),
          handle: _str(payload['handle']),
          displayName: _str(payload['display_name']),
          publicKey: _str(payload['public_key']),
          lat: _doubleOrNull(payload['lat']),
          lng: _doubleOrNull(payload['lng']),
          area: _str(payload['area']),
          status: _str(payload['status'], 'pending'),
          statusText: _str(payload['status_text']),
          accentColor: _str(payload['accent_color']),
          interests: _str(payload['interests']),
          deviceName: payload['device_name']?.toString(),
          deviceOs: payload['device_os']?.toString(),
          appVersionValue: payload['app_version']?.toString(),
          showOnRadar: payload['show_on_radar'] is bool ? payload['show_on_radar'] as bool : null,
          avatarUrl: payload['avatar_url']?.toString(),
        );
        if (ensured.ok) {
          if (profileSyncError != null) {
            profileSyncError = null;
            _notify();
          }
          if (ensured.inserted) unawaited(prefs.remove(_kPendingSignup));
        }
        return ensured.ok;
      case 'insert_post':
        final Object? reactions = payload['reactions'];
        final Object? poll = payload['poll'];
        return SupabaseService.insertPost(
          id: _str(payload['id']),
          authorId: _str(payload['author_id']),
          authorName: _str(payload['author_name']),
          authorHandle: _str(payload['author_handle']),
          content: _str(payload['content']),
          mediaUrl: _str(payload['media_url']).isEmpty ? null : _str(payload['media_url']),
          location: _str(payload['location'], 'Nearby'),
          likesCount: _intOrNull(payload['likes_count']) ?? 0,
          relaysCount: _intOrNull(payload['relays_count']) ?? 0,
          reactions: reactions is Map ? Map<String, dynamic>.from(reactions) : null,
          poll: poll is Map ? Map<String, dynamic>.from(poll) : null,
          createdAt: DateTime.tryParse(_str(payload['created_at'])),
        );
      case 'insert_comment':
        return SupabaseService.insertComment(
          id: _str(payload['id']),
          postId: _str(payload['post_id']),
          authorId: _str(payload['author_id']),
          authorName: _str(payload['author_name']),
          content: _str(payload['content']),
          createdAt: DateTime.tryParse(_str(payload['created_at'])),
        );
      case 'insert_story':
        return SupabaseService.insertStory(
          id: _str(payload['id']),
          authorId: _str(payload['author_id']),
          authorName: _str(payload['author_name']),
          authorHandle: _str(payload['author_handle']),
          caption: _str(payload['caption']),
          mood: _str(payload['mood']),
          mediaUrl: _str(payload['media_url']).isEmpty ? null : _str(payload['media_url']),
          viewsCount: _intOrNull(payload['views_count']) ?? 0,
          createdAt: DateTime.tryParse(_str(payload['created_at'])),
          expiresAt: DateTime.tryParse(_str(payload['expires_at'])),
        );
      case 'upsert_room':
        return SupabaseService.upsertRoom(
          id: _str(payload['id']),
          name: _str(payload['name']),
          topic: _str(payload['topic']),
          createdBy: _str(payload['created_by']),
          kind: _str(payload['kind'], 'room'),
          members: _intOrNull(payload['members']) ?? 1,
          createdAt: DateTime.tryParse(_str(payload['created_at'])),
        );
      case 'insert_message':
        return SupabaseService.insertMessage(
          id: _str(payload['id']),
          roomId: _str(payload['room_id']),
          kind: _str(payload['kind']),
          senderId: _str(payload['sender_id']),
          senderName: _str(payload['sender_name']),
          recipientId: payload['recipient_id'] == null ? null : _str(payload['recipient_id']),
          content: _str(payload['content']),
          createdAt: DateTime.tryParse(_str(payload['created_at'])),
          mediaUrl: _str(payload['media_url']).isEmpty ? null : _str(payload['media_url']),
          audioUrl: _str(payload['audio_url']).isEmpty ? null : _str(payload['audio_url']),
          audioDurationMs: _intOrNull(payload['audio_duration_ms']),
          expiresAt: DateTime.tryParse(_str(payload['expires_at'])),
          reactions: payload['reactions'] is Map ? Map<String, dynamic>.from(payload['reactions'] as Map) : null,
          msgType: _str(payload['msg_type']).isEmpty ? 'text' : _str(payload['msg_type']),
          metaJson: _v1MapOrNull(payload['meta_json']),
          replyToId: _str(payload['reply_to_id']).isEmpty ? null : _str(payload['reply_to_id']),
          replyPreview: _str(payload['reply_preview']).isEmpty ? null : _str(payload['reply_preview']),
        );
      case 'update_message_reactions':
        final Object? rawReactions = payload['reactions'];
        return SupabaseService.updateMessageReactions(
          _str(payload['id']),
          rawReactions is Map ? Map<String, dynamic>.from(rawReactions) : <String, dynamic>{},
        );
      case 'update_post':
        return SupabaseService.updatePostContent(
          _str(payload['id']),
          _str(payload['content']),
          DateTime.tryParse(_str(payload['edited_at'])) ?? DateTime.now(),
        );
      case 'delete_post':
        return SupabaseService.deletePost(_str(payload['id']));
      case 'delete_music_track':
        return SupabaseService.deleteTableRow('music_tracks', _str(payload['id']));
      case 'update_message':
        return SupabaseService.updateMessageContent(
          _str(payload['id']),
          _str(payload['content']),
          DateTime.tryParse(_str(payload['edited_at'])) ?? DateTime.now(),
        );
      case 'delete_message':
        return SupabaseService.deleteMessage(_str(payload['id']));
      case 'insert_friend_request':
        final Map<String, dynamic>? row = await SupabaseService.insertFriendRequest(
          id: _str(payload['id']),
          fromUserId: _str(payload['sender_id']),
          toUserId: _str(payload['receiver_id']),
        );
        if (row != null) {
          _upsertCloudFriendRequest(row);
          await _persistFriendRequests();
        }
        return row != null;
      case 'update_friend_request':
        return SupabaseService.updateFriendRequestStatus(_str(payload['id']), _str(payload['status']));
      case 'insert_report':
        return SupabaseService.insertReport(
          id: _str(payload['id']),
          reporterId: _str(payload['reporter_id']),
          targetType: _str(payload['target_type']),
          targetId: _str(payload['target_id']),
          reason: _str(payload['reason']),
          resolved: payload['resolved'] == true,
          resolvedAt: DateTime.tryParse(_str(payload['resolved_at'])),
        );
      case 'resolve_report':
        return SupabaseService.resolveReport(
          _str(payload['id']),
          resolvedAt: DateTime.tryParse(_str(payload['resolved_at'])),
        );
      case 'update_message_meta':
        final Object? rawMeta = payload['meta_json'];
        return SupabaseService.updateMessageMetaJson(
          _str(payload['id']),
          rawMeta is Map ? Map<String, dynamic>.from(rawMeta) : <String, dynamic>{},
        );
      case 'delete_report':
        return SupabaseService.deleteReport(_str(payload['id']));
      case 'upsert_vibe_note':
        return SupabaseService.upsertVibeNote(
          id: _str(payload['id']),
          authorId: _str(payload['author_id']),
          authorName: _str(payload['author_name']),
          authorHandle: _str(payload['author_handle']),
          content: _str(payload['content']),
          createdAt: DateTime.tryParse(_str(payload['created_at'])) ?? DateTime.now(),
          expiresAt: DateTime.tryParse(_str(payload['expires_at'])) ??
              DateTime.now().add(const Duration(hours: 24)),
        );
      case 'update_vibe_note':
        return SupabaseService.updateVibeNoteContent(_str(payload['id']), _str(payload['content']));
      case 'delete_vibe_note':
        return SupabaseService.deleteVibeNote(_str(payload['id']));
      case 'upsert_hangout_drop':
        final Object? rawAttendees = payload['attendees'];
        return SupabaseService.upsertHangoutDrop(
          id: _str(payload['id']),
          authorId: _str(payload['author_id']),
          authorName: _str(payload['author_name']),
          authorHandle: _str(payload['author_handle']),
          title: _str(payload['title']),
          place: _str(payload['place']),
          note: _str(payload['note']),
          attendees: _attendeeMapsFromRaw(rawAttendees),
          createdAt: DateTime.tryParse(_str(payload['created_at'])) ?? DateTime.now(),
          expiresAt: DateTime.tryParse(_str(payload['expires_at'])) ??
              DateTime.now().add(const Duration(hours: 6)),
        );
      case 'update_hangout_attendees':
        final Object? rawAttendees = payload['attendees'];
        return SupabaseService.updateHangoutDropAttendees(
          _str(payload['id']),
          _attendeeMapsFromRaw(rawAttendees),
        );
      case 'update_hangout_drop':
        return SupabaseService.updateHangoutDropContent(
          _str(payload['id']),
          title: _str(payload['title']),
          place: _str(payload['place']),
          note: _str(payload['note']),
        );
      case 'delete_hangout_drop':
        return SupabaseService.deleteHangoutDrop(_str(payload['id']));
      case 'update_story':
        return SupabaseService.updateStoryCaption(_str(payload['id']), _str(payload['caption']));
      case 'delete_story':
        return SupabaseService.deleteStory(_str(payload['id']));
      case 'mark_messages_seen':
        final Object? rawIds = payload['ids'];
        return SupabaseService.markMessagesSeen(
          rawIds is List ? rawIds.map((Object? e) => e.toString()).toList(growable: false) : const <String>[],
          DateTime.tryParse(_str(payload['seen_at'])) ?? DateTime.now(),
        );
      default:
        return true;
    }
  }

  void _markMessageSent(String id) {
    final CircleMessage? message = circleMessageById(id);
    if (message == null) return;
    if (message.delivery == DeliveryState.queued) {
      message.delivery = DeliveryState.sent;
      _persistCircles();
      _notify();
    }
  }

  void _persistPulse() {
    try {
      final List<Map<String, dynamic>> data = pulsePosts.map((PulsePost p) {
        return <String, dynamic>{
          'id': p.id,
          'authorName': p.authorName,
          'authorId': p.authorId,
          'text': p.text,
          'createdAt': p.createdAt.millisecondsSinceEpoch,
          'voiceSeconds': p.voiceSeconds,
          'voiceSeed': p.voiceSeed,
          'location': p.location,
          'ttl': p.ttl,
          'humanPosted': p.humanPosted,
          'likes': p.likes,
          'likedByMe': p.likedByMe,
          'relays': p.relays,
          'boostedByMe': p.boostedByMe,
          'delivery': p.delivery.name,
          'hops': p.hops,
          'mediaUrl': p.mediaUrl,
          'authorHandle': p.authorHandle,
          'reactions': p.reactions,
          'myReactions': p.myReactions.toList(),
          'poll': p.poll?.toJson(),
          'myVoteIndex': p.myVoteIndex,
          'editedAt': p.editedAt?.millisecondsSinceEpoch,
          'comments': p.comments
              .map((PulseComment c) => <String, dynamic>{
                    'id': c.id,
                    'author': c.author,
                    'text': c.text,
                    'createdAt': c.createdAt.millisecondsSinceEpoch,
                  })
              .toList(),
        };
      }).toList();
      MediaStorageService.setFeedSection('pulse', data);
    } catch (_) {
      // Best-effort persistence.
    }
  }

  bool _restorePulse() {
    try {
      final List<Map<String, dynamic>> entries = MediaStorageService.sectionList('pulse');
      if (entries.isEmpty) return false;
      pulsePosts.clear();
      for (final Map<String, dynamic> map in entries) {
        final List<PulseComment> comments = <PulseComment>[];
        final Object? rawComments = map['comments'];
        if (rawComments is List) {
          for (final Object? c in rawComments) {
            if (c is! Map) continue;
            final Map<String, dynamic> cm = Map<String, dynamic>.from(c);
            comments.add(
              PulseComment(
                id: _str(cm['id'], newMeshId('pc')),
                author: _str(cm['author'], 'Neighbour'),
                text: _str(cm['text']),
                createdAt: DateTime.fromMillisecondsSinceEpoch(_intOrNull(cm['createdAt']) ?? 0),
              ),
            );
          }
        }
        final String postId = _str(map['id'], newMeshId('pulse'));
        final String legacyPhoto = _str(map['photoBase64']).trim();
        if (legacyPhoto.isNotEmpty) {
          final Uint8List? photoBytes = _pimpoDecodeBase64(legacyPhoto);
          if (photoBytes != null) MediaStorageService.saveMediaBytes(postId, photoBytes, ext: 'jpg');
        }
        final String storedMedia = _str(map['mediaUrl']).isEmpty
            ? _pimpoCleanMediaUrl(map['imageUrl'])
            : _str(map['mediaUrl']).trim();
        final Map<String, int> reactions = _parseReactions(map['reactions']);
        final Set<String> myReactions = <String>{};
        final Object? rawMyReactions = map['myReactions'];
        if (rawMyReactions is List) {
          for (final Object? emoji in rawMyReactions) {
            if (emoji != null) myReactions.add(emoji.toString());
          }
        }
        final int? editedMs = _intOrNull(map['editedAt']);
        pulsePosts.add(
          PulsePost(
            id: postId,
            authorName: _str(map['authorName'], 'Neighbour'),
            authorId: _str(map['authorId'], 'unknown'),
            text: _str(map['text']),
            createdAt: DateTime.fromMillisecondsSinceEpoch(_intOrNull(map['createdAt']) ?? 0),
            voiceSeconds: _intOrNull(map['voiceSeconds']),
            voiceSeed: _intOrNull(map['voiceSeed']) ?? 1,
            location: _str(map['location']),
            ttl: _intOrNull(map['ttl']) ?? 5,
            humanPosted: _bool(map['humanPosted'], true),
            likes: _intOrNull(map['likes']) ?? 0,
            likedByMe: _bool(map['likedByMe'], false),
            relays: _intOrNull(map['relays']) ?? 0,
            boostedByMe: _bool(map['boostedByMe'], false),
            comments: comments,
            delivery: _str(map['delivery']) == 'queued' ? DeliveryState.queued : DeliveryState.relayed,
            hops: _intOrNull(map['hops']) ?? 1,
            mediaUrl: storedMedia.isEmpty ? null : storedMedia,
            authorHandle: _str(map['authorHandle']),
            reactions: reactions,
            myReactions: myReactions,
            poll: PulsePoll.fromJson(map['poll']),
            myVoteIndex: _intOrNull(map['myVoteIndex']),
            editedAt: editedMs == null ? null : DateTime.fromMillisecondsSinceEpoch(editedMs),
          ),
        );
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  void _persistStories() {
    try {
      final List<Map<String, dynamic>> data = stories
          .where((PulseStory s) => !s.demo)
          .map((PulseStory s) => <String, dynamic>{
                'id': s.id,
                'name': s.name,
                'tag': s.tag,
                'title': s.title,
                'text': s.text,
                'timeLabel': s.timeLabel,
                'accent': s.accent,
                'authorId': s.authorId,
                'authorHandle': s.authorHandle,
                'mediaUrl': s.mediaUrl,
                'views': s.views,
                'expiresAt': s.expiresAt?.millisecondsSinceEpoch,
                'mood': s.mood,
                'viewers': s.viewers.map((StoryViewer v) => v.toJson()).toList(growable: false),
              })
          .toList();
      MediaStorageService.setFeedSection('stories', data);
    } catch (_) {
      // Best-effort persistence.
    }
  }

  bool _restoreStories() {
    try {
      final List<Map<String, dynamic>> entries = MediaStorageService.sectionList('stories');
      if (entries.isEmpty) return false;
      final DateTime now = DateTime.now();
      for (final Map<String, dynamic> map in entries) {
        final int? expiresMs = _intOrNull(map['expiresAt']);
        if (expiresMs != null && !DateTime.fromMillisecondsSinceEpoch(expiresMs).isAfter(now)) continue;
        final String id = _str(map['id']);
        if (id.isEmpty || stories.any((PulseStory s) => s.id == id)) continue;
        final String legacyPhoto = _str(map['photoBase64']).trim();
        if (legacyPhoto.isNotEmpty) {
          final Uint8List? photoBytes = _pimpoDecodeBase64(legacyPhoto);
          if (photoBytes != null) MediaStorageService.saveMediaBytes(id, photoBytes, ext: 'jpg');
        }
        final String storedMedia = _str(map['mediaUrl']).isEmpty
            ? _pimpoCleanMediaUrl(map['imageUrl'])
            : _str(map['mediaUrl']).trim();
        stories.add(
          PulseStory(
            id: id,
            name: _str(map['name'], 'Neighbour'),
            tag: _str(map['tag'], 'Live story'),
            title: _str(map['title'], 'Story'),
            text: _str(map['text']),
            timeLabel: _str(map['timeLabel'], 'now'),
            accent: _intOrNull(map['accent']) ?? 0,
            authorId: _str(map['authorId']),
            authorHandle: _str(map['authorHandle']),
            mediaUrl: storedMedia.isEmpty ? null : storedMedia,
            views: _intOrNull(map['views']) ?? 0,
            expiresAt: expiresMs == null ? null : DateTime.fromMillisecondsSinceEpoch(expiresMs),
            mood: _str(map['mood']),
            viewers: _parseStoryViewers(map['viewers']),
          ),
        );
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  void _persistVibeNotes() {
    try {
      final List<Map<String, dynamic>> data = vibeNotes
          .map((VibeNote n) => <String, dynamic>{
                'id': n.id,
                'author_id': n.authorId,
                'author_name': n.authorName,
                'author_handle': n.authorHandle,
                'content': n.text,
                'created_at': n.createdAt.toUtc().toIso8601String(),
                'expires_at': n.expiresAt.toUtc().toIso8601String(),
              })
          .toList();
      MediaStorageService.setFeedSection('vibeNotes', data);
    } catch (_) {}
  }

  bool _restoreVibeNotes() {
    final List<Map<String, dynamic>> entries = MediaStorageService.sectionList('vibeNotes');
    if (entries.isEmpty) return false;
    for (final Map<String, dynamic> entry in entries) {
      _upsertCloudVibeNote(entry);
    }
    return true;
  }

  void _persistHangoutDrops() {
    try {
      final List<Map<String, dynamic>> data = hangoutDrops
          .map((HangoutDrop d) => <String, dynamic>{
                'id': d.id,
                'author_id': d.authorId,
                'author_name': d.authorName,
                'author_handle': d.authorHandle,
                'title': d.title,
                'place': d.place,
                'note': d.note,
                'attendees': d.attendees.map((HangoutAttendee a) => a.toJson()).toList(growable: false),
                'created_at': d.createdAt.toUtc().toIso8601String(),
                'expires_at': d.expiresAt.toUtc().toIso8601String(),
              })
          .toList();
      MediaStorageService.setFeedSection('hangoutDrops', data);
    } catch (_) {}
  }

  bool _restoreHangoutDrops() {
    final List<Map<String, dynamic>> entries = MediaStorageService.sectionList('hangoutDrops');
    if (entries.isEmpty) return false;
    for (final Map<String, dynamic> entry in entries) {
      _upsertCloudHangoutDrop(entry);
    }
    return true;
  }

  void _persistCircles() {
    try {
      final List<Map<String, dynamic>> data = threads.map((CircleThread t) {
        return <String, dynamic>{
          'id': t.id,
          'title': t.title,
          'subtitle': t.subtitle,
          'kind': t.kind.name,
          'members': t.members,
          'peerId': t.peerId,
          'unread': t.unread,
          'messages': t.messages
              .map((CircleMessage m) => <String, dynamic>{
                    'id': m.id,
                    'senderId': m.senderId,
                    'senderName': m.senderName,
                    'text': m.text,
                    'createdAt': m.createdAt.millisecondsSinceEpoch,
                    'mine': m.mine,
                    'voiceSeconds': m.voiceSeconds,
                    'delivery': m.delivery.name,
                    'hops': m.hops,
                    'selfDestructSeconds': m.selfDestructSeconds,
                    'expiresAt': m.expiresAt?.millisecondsSinceEpoch,
                    'packetId': m.packetId,
                    'viaAgent': m.viaAgent,
                    'editedAt': m.editedAt?.millisecondsSinceEpoch,
                    'seenAt': m.seenAt?.millisecondsSinceEpoch,
                    'mediaUrl': m.mediaUrl,
                    'audioUrl': m.audioUrl,
                    'audioDurationMs': m.audioDurationMs,
                    'msgType': m.msgType,
                    'metaJson': m.metaJson,
                    'replyToId': m.replyToId,
                    'replyPreview': m.replyPreview,
                    'reactions': m.reactions,
                    'myReactions': m.myReactions.toList(),
                  })
              .toList(),
        };
      }).toList();
      MediaStorageService.setChatSection('threads', data);
    } catch (_) {
      // Best-effort persistence.
    }
  }

  bool _restoreCircles() {
    try {
      final List<Map<String, dynamic>> entries = MediaStorageService.sectionList('threads', chats: true);
      if (entries.isEmpty) return false;
      final DateTime now = DateTime.now();
      threads.clear();
      for (final Map<String, dynamic> map in entries) {
        final List<CircleMessage> messages = <CircleMessage>[];
        final Object? rawMessages = map['messages'];
        if (rawMessages is List) {
          for (final Object? m in rawMessages) {
            if (m is! Map) continue;
            final Map<String, dynamic> mm = Map<String, dynamic>.from(m);
            final int? expiresMs = _intOrNull(mm['expiresAt']);
            if (expiresMs != null && !DateTime.fromMillisecondsSinceEpoch(expiresMs).isAfter(now)) {
              continue;
            }
            final int? editedMs = _intOrNull(mm['editedAt']);
            final int? seenMs = _intOrNull(mm['seenAt']);
            final String msgId = _str(mm['id'], newMeshId('msg'));
            final String legacyPhoto = _str(mm['photoBase64']).trim();
            if (legacyPhoto.isNotEmpty) {
              final Uint8List? photoBytes = _pimpoDecodeBase64(legacyPhoto);
              if (photoBytes != null) MediaStorageService.saveMediaBytes(msgId, photoBytes, ext: 'jpg');
            }
            final String legacyAudio = _str(mm['audioBase64']).trim();
            if (legacyAudio.isNotEmpty) {
              final Uint8List? audioBytes = _pimpoDecodeBase64(legacyAudio);
              if (audioBytes != null) MediaStorageService.saveMediaBytes(msgId, audioBytes, ext: 'm4a');
            }
            final String storedMedia = _str(mm['mediaUrl']).isEmpty
                ? _pimpoCleanMediaUrl(mm['imageUrl'])
                : _str(mm['mediaUrl']).trim();
            final String storedAudio = _pimpoCleanMediaUrl(mm['audioUrl']);
            final Set<String> myReactions = <String>{};
            final Object? rawMyReactions = mm['myReactions'];
            if (rawMyReactions is List) {
              for (final Object? emoji in rawMyReactions) {
                if (emoji != null) myReactions.add(emoji.toString());
              }
            }
            messages.add(
              CircleMessage(
                id: msgId,
                senderId: _str(mm['senderId'], 'unknown'),
                senderName: _str(mm['senderName'], 'Neighbour'),
                text: _str(mm['text']),
                createdAt: DateTime.fromMillisecondsSinceEpoch(_intOrNull(mm['createdAt']) ?? 0),
                mine: _bool(mm['mine'], false),
                voiceSeconds: _intOrNull(mm['voiceSeconds']),
                delivery: DeliveryState.values.firstWhere(
                  (DeliveryState e) => e.name == _str(mm['delivery']),
                  orElse: () => DeliveryState.relayed,
                ),
                hops: _intOrNull(mm['hops']) ?? 0,
                selfDestructSeconds: _intOrNull(mm['selfDestructSeconds']),
                expiresAt: expiresMs == null ? null : DateTime.fromMillisecondsSinceEpoch(expiresMs),
                packetId: _str(mm['packetId']).isEmpty ? null : _str(mm['packetId']),
                viaAgent: _bool(mm['viaAgent'], false),
                editedAt: editedMs == null ? null : DateTime.fromMillisecondsSinceEpoch(editedMs),
                seenAt: seenMs == null ? null : DateTime.fromMillisecondsSinceEpoch(seenMs),
                mediaUrl: storedMedia.isEmpty ? null : storedMedia,
                audioUrl: storedAudio.isEmpty ? null : storedAudio,
                audioDurationMs: _intOrNull(mm['audioDurationMs']),
                msgType: _str(mm['msgType'], 'text').trim().isEmpty ? 'text' : _str(mm['msgType'], 'text').trim(),
                metaJson: _v1MapOrNull(mm['metaJson']),
                replyToId: _str(mm['replyToId']).trim().isEmpty ? null : _str(mm['replyToId']).trim(),
                replyPreview: _str(mm['replyPreview']).trim().isEmpty ? null : _str(mm['replyPreview']).trim(),
                reactions: _parseReactions(mm['reactions']),
                myReactions: myReactions,
              ),
            );
          }
        }
        threads.add(
          CircleThread(
            id: _str(map['id'], newMeshId('thread')),
            title: _str(map['title'], 'Circle'),
            subtitle: _str(map['subtitle']),
            kind: _circleKindOr(map['kind']),
            members: _intOrNull(map['members']) ?? 2,
            peerId: _str(map['peerId']).isEmpty ? null : _str(map['peerId']),
            messages: messages,
            unread: _intOrNull(map['unread']) ?? 0,
          ),
        );
      }
      _activeThreadByTab.clear();
      final List<CircleThread> friendThreads = threads
          .where((CircleThread t) =>
              t.kind == CircleKind.direct && (t.peerId ?? '').isNotEmpty && isFriend(t.peerId!))
          .toList();
      if (friendThreads.isNotEmpty) _activeThreadByTab[0] = friendThreads.first.id;
      final List<CircleThread> rooms = threads
          .where((CircleThread t) => t.kind == CircleKind.room || t.kind == CircleKind.broadcast)
          .toList();
      if (rooms.isNotEmpty) _activeThreadByTab[1] = rooms.first.id;
      return true;
    } catch (_) {
      return false;
    }
  }

  void _persistSwaps() {
    try {
      final Map<String, dynamic> data = <String, dynamic>{
        'listings': swapListings
            .map((SwapListing l) => <String, dynamic>{
                  'id': l.id,
                  'title': l.title,
                  'description': l.description,
                  'ownerName': l.ownerName,
                  'ownerId': l.ownerId,
                  'category': l.category.name,
                  'distanceKm': l.distanceKm,
                  'createdAt': l.createdAt.millisecondsSinceEpoch,
                  'offer': l.offer,
                  'lookingFor': l.lookingFor,
                  'location': l.location,
                  'mine': l.mine,
                  'delivery': l.delivery.name,
                  'deliveryHops': l.deliveryHops,
                  'requestedByMe': l.requestedByMe,
                  'requestState': l.requestState?.name,
                  'requestHops': l.requestHops,
                  'packetId': l.packetId,
                })
            .toList(),
        'incoming': incomingSwapRequests,
      };
      MediaStorageService.setFeedSection('swaps', data);
    } catch (_) {
      // Best-effort persistence.
    }
  }

  bool _restoreSwaps() {
    try {
      final Map<String, dynamic>? map = MediaStorageService.sectionMap('swaps');
      if (map == null) return false;
      swapListings.clear();
      incomingSwapRequests.clear();
      final Object? rawListings = map['listings'];
      if (rawListings is List) {
        for (final Object? entry in rawListings) {
          if (entry is! Map) continue;
          final Map<String, dynamic> lm = Map<String, dynamic>.from(entry);
          final String? requestState = _str(lm['requestState']).isEmpty ? null : _str(lm['requestState']);
          swapListings.add(
            SwapListing(
              id: _str(lm['id'], newMeshId('swap')),
              title: _str(lm['title'], 'Mesh swap'),
              description: _str(lm['description']),
              ownerName: _str(lm['ownerName'], 'Neighbour'),
              ownerId: _str(lm['ownerId'], 'unknown'),
              category: _swapCategoryOr(lm['category'], SwapCategory.tools),
              distanceKm: (lm['distanceKm'] as num?)?.toDouble() ?? 0.7,
              createdAt: DateTime.fromMillisecondsSinceEpoch(_intOrNull(lm['createdAt']) ?? 0),
              offer: _bool(lm['offer'], true),
              lookingFor: _str(lm['lookingFor']),
              location: _str(lm['location'], 'Nearby'),
              mine: _bool(lm['mine'], false),
              delivery: _str(lm['delivery']) == 'queued' ? DeliveryState.queued : DeliveryState.relayed,
              deliveryHops: _intOrNull(lm['deliveryHops']) ?? 0,
              requestedByMe: _bool(lm['requestedByMe'], false),
              requestState: requestState == 'queued'
                  ? DeliveryState.queued
                  : (requestState == 'relayed' ? DeliveryState.relayed : null),
              requestHops: _intOrNull(lm['requestHops']) ?? 0,
              packetId: _str(lm['packetId']).isEmpty ? null : _str(lm['packetId']),
            ),
          );
        }
      }
      final Object? incoming = map['incoming'];
      if (incoming is Map) {
        incoming.forEach((Object? key, Object? value) {
          incomingSwapRequests[key.toString()] = value.toString();
        });
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  void _persistSos() {
    try {
      final Map<String, dynamic> data = <String, dynamic>{
        'activeCategory': activeSosCategory?.name,
        'activatedAt': sosActivatedAt?.millisecondsSinceEpoch,
        'activeSosId': activeSosId,
        'note': sosNote,
        'logs': sosLogs
            .map((SosLogEntry e) => <String, dynamic>{
                  'id': e.id,
                  'time': e.time.millisecondsSinceEpoch,
                  'sender': e.sender,
                  'message': e.message,
                  'transport': e.transport,
                  'mine': e.mine,
                  'demo': e.demo,
                })
            .toList(),
      };
      MediaStorageService.setFeedSection('sos', data);
    } catch (_) {
      // Best-effort persistence.
    }
  }

  bool _restoreSos() {
    try {
      final Map<String, dynamic>? map = MediaStorageService.sectionMap('sos');
      if (map == null) return false;
      final String categoryName = _str(map['activeCategory']);
      activeSosCategory = null;
      for (final SosCategory category in SosCategory.values) {
        if (category.name == categoryName) {
          activeSosCategory = category;
          break;
        }
      }
      final int? activatedMs = _intOrNull(map['activatedAt']);
      sosActivatedAt = activatedMs == null ? null : DateTime.fromMillisecondsSinceEpoch(activatedMs);
      activeSosId = _str(map['activeSosId']).isEmpty ? null : _str(map['activeSosId']);
      sosNote = _str(map['note']);
      sosLogs.clear();
      final Object? rawLogs = map['logs'];
      if (rawLogs is List) {
        for (final Object? entry in rawLogs) {
          if (entry is! Map) continue;
          final Map<String, dynamic> lm = Map<String, dynamic>.from(entry);
          sosLogs.add(
            SosLogEntry(
              id: _str(lm['id'], newMeshId('soslog')),
              time: DateTime.fromMillisecondsSinceEpoch(_intOrNull(lm['time']) ?? 0),
              sender: _str(lm['sender'], 'Mesh'),
              message: _str(lm['message']),
              transport: _str(lm['transport'], 'Mesh'),
              mine: _bool(lm['mine'], false),
              demo: _bool(lm['demo'], false),
            ),
          );
        }
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  static CircleKind _circleKindOr(Object? value) {
    final String name = _str(value);
    for (final CircleKind kind in CircleKind.values) {
      if (kind.name == name) return kind;
    }
    return CircleKind.room;
  }

  void _persistAll() {
    _persistStories();
    _persistPulse();
    _persistCircles();
    _persistVibeNotes();
    _persistHangoutDrops();
    _persistSwaps();
    _persistSos();
  }

  void startMesh() {
    if (!offlineMeshMode) return;
    if (_engineStarted || _disposed) return;
    _engineStarted = true;
    unawaited(engine.start());
  }

  @override
  void dispose() {
    _disposed = true;
    SupabaseService.onStatusChanged = null;
    unawaited(_stopRadarPositionStream());
    _tickTimer?.cancel();
    _healthTimer?.cancel();
    _agentTimer?.cancel();
    _updateTimer?.cancel();
    _presenceTimer?.cancel();
    _leaderboardTimer?.cancel();
    _stopRadarSyncTimer();
    _stopBackgroundPoll();
    _scanTimer?.cancel();
    unawaited(NotificationService.showScanning(false));
    unawaited(NotificationService.showSyncActive(false));
    for (final Timer timer in _sosTimers) {
      timer.cancel();
    }
    _sosTimers.clear();
    for (final Timer timer in _deliveryTimers.values) {
      timer.cancel();
    }
    _deliveryTimers.clear();
    _deliveryWaiters.clear();
    unawaited(engine.dispose());
    super.dispose();
  }

  void _onTick(Timer timer) {
    if (_disposed) return;
    bool needsRebuild = hasActiveSos;
    final DateTime current = DateTime.now();
    _tickCount++;
    if (!updateDialogPending &&
        availableUpdate != null &&
        _updateSnoozeUntil != null &&
        !current.isBefore(_updateSnoozeUntil!)) {
      updateDialogPending = true;
      needsRebuild = true;
    }
    if (_tickCount % 30 == 0) {
      final BackupStatus next = BackupService.statusFor(prefs, now: current);
      if (_backupStatus?.warning != next.warning ||
          _backupStatus?.overdue != next.overdue ||
          _backupStatus?.daysLeft != next.daysLeft) {
        _backupStatus = next;
        needsRebuild = true;
      }
    }
    bool circlesChanged = false;
    bool storiesChanged = false;
    bool vibeChanged = false;
    bool dropsChanged = false;
    final int storiesBefore = stories.length;
    stories.removeWhere((PulseStory s) => s.expiresAt != null && !s.expiresAt!.isAfter(current));
    if (stories.length != storiesBefore) {
      needsRebuild = true;
      storiesChanged = true;
    }
    final int vibesBefore = vibeNotes.length;
    vibeNotes.removeWhere((VibeNote n) => !n.expiresAt.isAfter(current));
    if (vibeNotes.length != vibesBefore) {
      needsRebuild = true;
      vibeChanged = true;
    }
    final int dropsBefore = hangoutDrops.length;
    hangoutDrops.removeWhere((HangoutDrop d) => !d.expiresAt.isAfter(current));
    if (hangoutDrops.length != dropsBefore) {
      needsRebuild = true;
      dropsChanged = true;
    }
    final List<String> expiredMessageIds = <String>[];
    for (final CircleThread thread in threads) {
      final int before = thread.messages.length;
      thread.messages.removeWhere((CircleMessage m) {
        final bool expired = m.expiresAt != null && !m.expiresAt!.isAfter(current);
        if (expired) expiredMessageIds.add(m.id);
        return expired;
      });
      if (thread.messages.length != before) {
        needsRebuild = true;
        circlesChanged = true;
      }
      if (thread.messages.any((CircleMessage m) => m.expiresAt != null)) needsRebuild = true;
    }
    if (expiredMessageIds.isNotEmpty && isLoggedIn) {
      for (final String id in expiredMessageIds) {
        unawaited(SupabaseService.deleteMessage(id));
      }
    }
    if (circlesChanged) _persistCircles();
    if (storiesChanged) _persistStories();
    if (vibeChanged) _persistVibeNotes();
    if (dropsChanged) _persistHangoutDrops();
    if (needsRebuild) _notify();
  }

  void _onEngineChanged() {
    if (_disposed) return;
    _syncDirectThreads();
    _notify();
  }

  // ---------------------------------------------------------------------------
  // Seeding — rich local-first starting state that works with zero connectivity.
  // ---------------------------------------------------------------------------

  DateTime _ago(Duration duration) => DateTime.now().subtract(duration);

  // ignore: unused_element
  void _seedStories() {
    stories.addAll(const <PulseStory>[
      PulseStory(
        id: 'story-water',
        name: 'Meera Joshi',
        tag: 'Riverside Market',
        title: 'Water till 6 PM',
        text:
            'The tanker is at the market clock tower with 4,000 litres left. Bring clean containers — Kabir and I are helping fill for anyone who cannot carry their own.',
        timeLabel: '12m ago',
        accent: 0,
      ),
      PulseStory(
        id: 'story-road',
        name: 'Kabir',
        tag: 'Old Bridge',
        title: 'Road cleared',
        text:
            'Old Bridge lane is open again for scooters, cycles and walking. Mill Road stays dark until the patrol finishes at 7 — use the market route instead.',
        timeLabel: '26m ago',
        accent: 1,
      ),
      PulseStory(
        id: 'story-hall',
        name: 'Fatima',
        tag: 'Community Hall',
        title: 'Charging + hot food',
        text:
            'Twelve charging sockets are live at the hall from 4 PM, and the community kitchen is serving hot dal and rice until 8. No cost, no questions.',
        timeLabel: '48m ago',
        accent: 2,
      ),
      PulseStory(
        id: 'story-clinic',
        name: 'Dr. Ravi',
        tag: 'Market Lane Clinic',
        title: 'Clinic open late',
        text:
            'The clinic is open until 9 PM tonight. If you cannot travel, send a pulse with your street and a volunteer will try to reach you.',
        timeLabel: '1h ago',
        accent: 3,
      ),
      PulseStory(
        id: 'story-lora',
        name: 'Zoya',
        tag: 'Hilltop Relay',
        title: 'LoRa heartbeat',
        text:
            'Hilltop LoRa relay is up on IN865 with 78% backup power. If the valley goes quiet, this node can carry a short SOS over 8 km.',
        timeLabel: '2h ago',
        accent: 4,
      ),
    ]);
  }

  // ignore: unused_element
  void _seedPulse() {
    pulsePosts.addAll(<PulsePost>[
      PulsePost(
        id: 'pulse-water',
        authorName: 'Meera Joshi',
        authorId: 'node-meera',
        text:
            'Water tanker just reached Riverside Market and will stay till 6 PM. Queue is short right now — bring clean containers.',
        createdAt: _ago(const Duration(minutes: 12)),
        location: 'Riverside Market • 0.4 km',
        likes: 34,
        relays: 9,
        comments: <PulseComment>[
          PulseComment(
            id: 'c-water-1',
            author: 'Kabir',
            text: 'Filling two cans now — I will carry one up for Mrs. Rao.',
            createdAt: _ago(const Duration(minutes: 9)),
          ),
          PulseComment(
            id: 'c-water-2',
            author: 'Fatima',
            text: 'Community hall has ten spare jerrycans if anyone needs to borrow one.',
            createdAt: _ago(const Duration(minutes: 7)),
          ),
        ],
      ),
      PulsePost(
        id: 'pulse-road',
        authorName: 'Kabir',
        authorId: 'node-kabir',
        text:
            'Old Bridge lane is clear again after the fallen tree. Avoid Mill Road until 7 PM; night patrol is walking it at dusk.',
        createdAt: _ago(const Duration(minutes: 26)),
        location: 'Old Bridge • 1.1 km',
        likes: 21,
        relays: 6,
        comments: <PulseComment>[
          PulseComment(
            id: 'c-road-1',
            author: 'Imran',
            text: 'Patrol A starts at 7. Spare torch available if anyone joins.',
            createdAt: _ago(const Duration(minutes: 22)),
          ),
        ],
      ),
      PulsePost(
        id: 'pulse-hall',
        authorName: 'Fatima',
        authorId: 'node-fatima',
        text:
            'Voice update from the community hall: charging desk opens at 4 PM, twelve sockets, and the kitchen has hot dal till 8.',
        createdAt: _ago(const Duration(minutes: 48)),
        voiceSeconds: 14,
        voiceSeed: 17,
        location: 'Community Hall • 0.8 km',
        likes: 41,
        relays: 14,
        comments: <PulseComment>[
          PulseComment(
            id: 'c-hall-1',
            author: 'Dr. Ravi',
            text: 'Sharing this with the clinic queue.',
            createdAt: _ago(const Duration(minutes: 44)),
          ),
          PulseComment(
            id: 'c-hall-2',
            author: 'Zoya',
            text: 'Hilltop relay picked it up — clear as a bell.',
            createdAt: _ago(const Duration(minutes: 38)),
          ),
        ],
      ),
      PulsePost(
        id: 'pulse-ride',
        authorName: 'Arjun',
        authorId: 'node-arjun',
        text:
            'Two seats free in my auto to Sector 9 at 5:30 PM. Leaving from the clock tower — no fare, just split the fuel.',
        createdAt: _ago(const Duration(hours: 1, minutes: 6)),
        location: 'Clock Tower • 0.9 km',
        likes: 17,
        relays: 5,
        comments: <PulseComment>[
          PulseComment(
            id: 'c-ride-1',
            author: 'Sana',
            text: 'Reserving one seat. I will be at the tower by 5:15.',
            createdAt: _ago(const Duration(minutes: 52)),
          ),
        ],
      ),
      PulsePost(
        id: 'pulse-lora',
        authorName: 'Zoya',
        authorId: 'node-zoya',
        text:
            'Hilltop relay online. Battery bank at 78% and skies are clear. Send a pulse if you need a long-range message carried across the valley.',
        createdAt: _ago(const Duration(hours: 2)),
        location: 'Hilltop • 8.2 km • LoRa',
        likes: 29,
        relays: 11,
        comments: <PulseComment>[
          PulseComment(
            id: 'c-lora-1',
            author: 'Fatima',
            text: 'You are our safety net tonight, Zoya.',
            createdAt: _ago(const Duration(hours: 1, minutes: 48)),
          ),
        ],
      ),
    ]);
  }

  CircleMessage _seedCircleMsg({
    required String senderName,
    required String senderId,
    required String text,
    required int minutesAgo,
    bool mine = false,
    DeliveryState delivery = DeliveryState.relayed,
    int hops = 1,
    int? voiceSeconds,
  }) {
    return CircleMessage(
      id: newMeshId('seed-msg'),
      senderId: senderId,
      senderName: senderName,
      text: text,
      createdAt: _ago(Duration(minutes: minutesAgo)),
      mine: mine,
      voiceSeconds: voiceSeconds,
      delivery: delivery,
      hops: hops,
    );
  }

  // ignore: unused_element
  void _seedCircles() {
    threads.addAll(<CircleThread>[
      CircleThread(
        id: 'room-community',
        title: 'Community Square',
        subtitle: '38 neighbours • shared relief room',
        kind: CircleKind.room,
        members: 38,
        messages: <CircleMessage>[
          _seedCircleMsg(
            senderName: 'Meera Joshi',
            senderId: 'node-meera',
            text: 'Water tanker just arrived at Riverside Market. Bring containers — queue is short right now.',
            minutesAgo: 14,
          ),
          _seedCircleMsg(
            senderName: 'Kabir',
            senderId: 'node-kabir',
            text: 'Sector 4 lane is clear again. I can ferry two people across on my scooter around 5.',
            minutesAgo: 11,
          ),
          _seedCircleMsg(
            senderName: 'You',
            senderId: identity.id,
            text: 'I have a spare power bank and two litres of water if anyone near the library needs them.',
            minutesAgo: 7,
            mine: true,
            delivery: DeliveryState.relayed,
            hops: 2,
          ),
          _seedCircleMsg(
            senderName: 'Fatima',
            senderId: 'node-fatima',
            text: 'Neighbourhood Watch is opening the community hall as a charging point from 4 PM.',
            minutesAgo: 3,
          ),
        ],
      ),
      CircleThread(
        id: 'room-relief',
        title: 'Riverside Neighbors',
        subtitle: '24 members • hyperlocal help',
        kind: CircleKind.room,
        members: 24,
        messages: <CircleMessage>[
          _seedCircleMsg(
            senderName: 'Meera Joshi',
            senderId: 'node-meera',
            text: 'Anyone near Block C who can check on the Sharma family? Their landline is down.',
            minutesAgo: 33,
          ),
          _seedCircleMsg(
            senderName: 'Arjun',
            senderId: 'node-arjun',
            text: 'On my way there now. Will report back in ten minutes.',
            minutesAgo: 28,
          ),
        ],
      ),
      CircleThread(
        id: 'room-market',
        title: 'Market Circle',
        subtitle: '16 members • swaps & errands',
        kind: CircleKind.room,
        members: 16,
        messages: <CircleMessage>[
          _seedCircleMsg(
            senderName: 'Kabir',
            senderId: 'node-kabir',
            text: 'Fresh tomatoes from the terrace garden are ready. Two kilos for a lantern or AAA batteries.',
            minutesAgo: 58,
          ),
          _seedCircleMsg(
            senderName: 'Sana',
            senderId: 'node-sana',
            text: 'I have a spare lantern and four batteries. Holding them for you, Kabir.',
            minutesAgo: 51,
          ),
        ],
      ),
      CircleThread(
        id: 'direct-meera',
        title: 'Meera',
        subtitle: 'BLE • 0.4 km away',
        kind: CircleKind.direct,
        members: 2,
        peerId: 'node-meera',
        messages: <CircleMessage>[
          _seedCircleMsg(
            senderName: 'Meera',
            senderId: 'node-meera',
            text: 'Are you still near the library? I can drop off a spare jerrycan on my way home.',
            minutesAgo: 21,
          ),
          _seedCircleMsg(
            senderName: 'You',
            senderId: identity.id,
            text: 'Yes! I am here till 6. Thank you — I will leave two lemons from the garden for you.',
            minutesAgo: 18,
            mine: true,
            delivery: DeliveryState.relayed,
            hops: 1,
          ),
        ],
      ),
      CircleThread(
        id: 'direct-kabir',
        title: 'Kabir',
        subtitle: 'Wi-Fi Direct • 1.1 km away',
        kind: CircleKind.direct,
        members: 2,
        peerId: 'node-kabir',
        messages: <CircleMessage>[
          _seedCircleMsg(
            senderName: 'You',
            senderId: identity.id,
            text: 'Is Old Bridge lane passable for a cycle with a trailer?',
            minutesAgo: 39,
            mine: true,
            delivery: DeliveryState.relayed,
            hops: 2,
          ),
          _seedCircleMsg(
            senderName: 'Kabir',
            senderId: 'node-kabir',
            text: 'Yes, cleared wide enough. Stick to the market side until dusk.',
            minutesAgo: 36,
          ),
        ],
      ),
      CircleThread(
        id: 'direct-zoya',
        title: 'Zoya',
        subtitle: 'LoRa IN865 • 8.2 km away',
        kind: CircleKind.direct,
        members: 2,
        peerId: 'node-zoya',
        messages: <CircleMessage>[
          _seedCircleMsg(
            senderName: 'Zoya',
            senderId: 'node-zoya',
            text: 'If you are heading to the market, could you drop a parcel at the clinic?',
            minutesAgo: 74,
          ),
          _seedCircleMsg(
            senderName: 'You',
            senderId: identity.id,
            text: 'Of course — leaving in ten minutes. Will confirm when Dr. Ravi has it.',
            minutesAgo: 70,
            mine: true,
            delivery: DeliveryState.relayed,
            hops: 3,
          ),
        ],
      ),
      CircleThread(
        id: 'bc-alerts',
        title: 'Riverside Alerts',
        subtitle: 'Broadcast • verified local desk',
        kind: CircleKind.broadcast,
        members: 112,
        messages: <CircleMessage>[
          _seedCircleMsg(
            senderName: 'Neighbourhood Watch',
            senderId: 'node-watch',
            text: 'Road open: Old Bridge lane cleared after fallen tree. Avoid Mill Road until 7 PM.',
            minutesAgo: 25,
          ),
          _seedCircleMsg(
            senderName: 'Civic Bulletin',
            senderId: 'node-civic',
            text: 'Water supply restored in Sector 2 and 3. Boil notice stays until tomorrow morning.',
            minutesAgo: 64,
          ),
          _seedCircleMsg(
            senderName: 'You',
            senderId: identity.id,
            text: 'Community kitchen at the hall has hot meals until 8 PM tonight.',
            minutesAgo: 88,
            mine: true,
            delivery: DeliveryState.relayed,
            hops: 3,
          ),
        ],
      ),
      CircleThread(
        id: 'bc-civic',
        title: 'Civic Bulletin',
        subtitle: 'Broadcast • city desk',
        kind: CircleKind.broadcast,
        members: 240,
        messages: <CircleMessage>[
          _seedCircleMsg(
            senderName: 'Civic Desk',
            senderId: 'node-civic',
            text: 'Repair crew scheduled for Mill Road streetlights tomorrow between 9 AM and noon.',
            minutesAgo: 130,
          ),
          _seedCircleMsg(
            senderName: 'Civic Desk',
            senderId: 'node-civic',
            text: 'Free bus shuttle from Riverside to District Hospital every two hours until services resume.',
            minutesAgo: 170,
          ),
        ],
      ),
    ].where((CircleThread t) => threadById(t.id) == null));
    _activeThreadByTab[0] = 'room-community';
    _activeThreadByTab[1] = 'direct-meera';
    _activeThreadByTab[2] = 'bc-alerts';
  }

  // ignore: unused_element
  void _seedSwaps() {
    swapListings.addAll(<SwapListing>[
      SwapListing(
        id: 'swap-drill',
        title: 'Cordless drill + 25-piece bit set',
        description: '18V, two batteries, both charged. Happy to lend for a day or trade for fresh produce.',
        ownerName: 'Zoya',
        ownerId: 'node-zoya',
        category: SwapCategory.tools,
        distanceKm: 0.4,
        createdAt: _ago(const Duration(minutes: 18)),
        offer: true,
        lookingFor: 'Vegetables or a bike tune-up',
        location: 'Riverside Market',
      ),
      SwapListing(
        id: 'swap-tomato',
        title: 'Organic tomatoes — 2 kg',
        description: 'Picked this morning from the terrace garden. Firm, ripe and chemical-free.',
        ownerName: 'Kabir',
        ownerId: 'node-kabir',
        category: SwapCategory.produce,
        distanceKm: 0.6,
        createdAt: _ago(const Duration(minutes: 34)),
        offer: true,
        lookingFor: 'A spare lantern or AAA batteries',
        location: 'Terrace Gardens',
      ),
      SwapListing(
        id: 'swap-ride9',
        title: 'Shared ride to Sector 9',
        description: 'Leaving at 6:00 PM from the market clock tower. Three seats open, fuel split evenly.',
        ownerName: 'Imran',
        ownerId: 'node-imran',
        category: SwapCategory.rides,
        distanceKm: 0.9,
        createdAt: _ago(const Duration(minutes: 45)),
        offer: true,
        lookingFor: 'A seat for yourself and one bag',
        location: 'Clock Tower',
      ),
      SwapListing(
        id: 'swap-solder',
        title: 'Soldering kit + multimeter',
        description: 'Temperature-controlled iron, solder, wick and a working multimeter. Bring your own project.',
        ownerName: 'Dr. Ravi',
        ownerId: 'node-ravi',
        category: SwapCategory.tools,
        distanceKm: 1.2,
        createdAt: _ago(const Duration(hours: 1, minutes: 12)),
        offer: true,
        lookingFor: 'Any working USB-C cables or a power bank',
        location: 'Market Lane Clinic',
      ),
      SwapListing(
        id: 'swap-auto',
        title: 'Auto ride for market errands',
        description: 'Doing a round trip to the wholesale market at 4:30 PM — room for two crates.',
        ownerName: 'Meera Joshi',
        ownerId: 'node-meera',
        category: SwapCategory.rides,
        distanceKm: 0.4,
        createdAt: _ago(const Duration(hours: 1, minutes: 40)),
        offer: true,
        lookingFor: 'Help loading crates at the market',
        location: 'Riverside Market',
      ),
      SwapListing(
        id: 'swap-loaf',
        title: 'Sourdough loaf + starter jar',
        description: 'Baked at dawn. I have one extra loaf and a small starter jar to share.',
        ownerName: 'Fatima',
        ownerId: 'node-fatima',
        category: SwapCategory.produce,
        distanceKm: 0.8,
        createdAt: _ago(const Duration(hours: 2, minutes: 5)),
        offer: true,
        lookingFor: 'Anything useful for the community kitchen',
        location: 'Community Hall',
      ),
      SwapListing(
        id: 'swap-lantern',
        title: 'Camping lantern + spare batteries',
        description: 'Working LED lantern with three fresh AA batteries. Pickup near Riverside library.',
        ownerName: 'Addie',
        ownerId: selfId,
        category: SwapCategory.tools,
        distanceKm: 0.0,
        createdAt: _ago(const Duration(minutes: 40)),
        offer: true,
        lookingFor: 'Fresh produce or a ride to Sector 9',
        location: 'Riverside Library',
        mine: true,
        delivery: DeliveryState.relayed,
        deliveryHops: 2,
      ),
    ]);
  }

  // ---------------------------------------------------------------------------
  // Shell / theme
  // ---------------------------------------------------------------------------

  void toggleTheme() {
    themeMode = isDarkMode ? ThemeMode.light : ThemeMode.dark;
    unawaited(prefs.setString('pimpo_theme_mode', isDarkMode ? 'dark' : 'light'));
    _notify();
  }

  Future<void> setFontScale(double value) async {
    final double next = value.clamp(0.85, 1.25).toDouble();
    if ((fontScale - next).abs() < 0.001) return;
    fontScale = next;
    await prefs.setDouble(_kFontScale, next);
    _notify();
  }

  void selectTab(int index) {
    if (index < 0 || index > 4) return;
    if (tabIndex == index) {
      unawaited(_refreshProfiles());
      unawaited(_flushOutbox());
      return;
    }
    tabIndex = index;
    _notify();
    unawaited(_refreshProfiles());
    unawaited(_flushOutbox());
  }

  // ---------------------------------------------------------------------------
  // Pulse
  // ---------------------------------------------------------------------------

  void setPulseDigest(bool value) {
    if (pulseDigest == value) return;
    pulseDigest = value;
    _notify();
  }

  PulsePost? postById(String id) {
    for (final PulsePost post in pulsePosts) {
      if (post.id == id) return post;
    }
    return null;
  }

  Future<void> createPulse(
    String rawText, {
    int? voiceSeconds,
    String location = 'Riverside',
    int ttl = 5,
    Uint8List? photoBytes,
    String? photoBase64,
    String? imageUrl,
    String? mediaUrl,
    List<String>? pollOptions,
  }) async {
    final String text = rawText.trim();
    final Uint8List? bytes = (photoBytes != null && photoBytes.isNotEmpty)
        ? photoBytes
        : _pimpoDecodeBase64(photoBase64);
    String remoteMedia = _pimpoCleanMediaUrl(mediaUrl);
    if (remoteMedia.isEmpty) remoteMedia = _pimpoCleanMediaUrl(imageUrl);
    final bool hasPhoto = (bytes != null && bytes.isNotEmpty) || remoteMedia.isNotEmpty;
    final List<String> cleanPoll = (pollOptions ?? const <String>[])
        .map((String o) => o.trim())
        .where((String o) => o.isNotEmpty)
        .toList();
    final bool hasPoll = cleanPoll.length >= 2;
    if (text.isEmpty && voiceSeconds == null && !hasPhoto && !hasPoll) return;
    final String body = text.isEmpty
        ? (hasPoll
            ? 'Poll • ${cleanPoll.first}'
            : (hasPhoto ? 'Photo update from ${identity.name}' : 'Voice update from ${identity.name}'))
        : text;
    final DateTime now = DateTime.now();
    final String loc = location.split('•').first.trim().isEmpty ? 'Nearby' : location.split('•').first.trim();
    final String packetId = newMeshId('pkt');
    final String postId = 'pulse-$packetId';
    if (bytes != null && bytes.isNotEmpty) {
      MediaStorageService.saveMediaBytes(postId, bytes, ext: 'jpg');
      if (remoteMedia.isEmpty) {
        final String? uploaded = await MediaStorageService.uploadImage(
          path: 'posts/$postId.jpg',
          bytes: bytes,
          contentType: 'image/jpeg',
        );
        if (uploaded != null && uploaded.trim().isNotEmpty) remoteMedia = uploaded.trim();
      }
    }
    final int ts = now.millisecondsSinceEpoch;
    final Map<String, dynamic> packetPayload = <String, dynamic>{
      'kind': 'post',
      'text': body,
      'authorName': identity.name,
      'authorHandle': handle,
      'voiceSeconds': voiceSeconds,
      'location': loc,
      'humanPosted': true,
      if (remoteMedia.isNotEmpty) 'mediaUrl': remoteMedia,
      if (hasPoll) 'poll': <String, dynamic>{
        'options': cleanPoll,
        'votes': List<int>.filled(cleanPoll.length, 0),
      },
    };
    final MeshPacket packet = MeshPacket(
      id: packetId,
      type: PacketType.pulse,
      senderName: identity.name,
      senderId: identity.id,
      payload: Map<String, dynamic>.unmodifiable(packetPayload),
      ttl: ttl.clamp(1, 7),
      timestamp: ts,
      signature: signMeshPacket(
        id: packetId,
        senderId: identity.id,
        timestamp: ts,
        payload: packetPayload,
      ),
    );
    final PulsePoll? poll = hasPoll
        ? PulsePoll(options: cleanPoll, votes: List<int>.filled(cleanPoll.length, 0))
        : null;
    final PulsePost post = PulsePost(
      id: postId,
      authorName: identity.name,
      authorId: selfId,
      text: body,
      createdAt: now,
      voiceSeconds: voiceSeconds,
      voiceSeed: packet.id.hashCode.abs() % 97 + 3,
      location: loc,
      ttl: ttl,
      humanPosted: true,
      delivery: DeliveryState.queued,
      hops: 0,
      mediaUrl: remoteMedia.isEmpty ? null : remoteMedia,
      authorHandle: handle,
      poll: poll,
    );
    pulsePosts.insert(0, post);
    _persistPulse();
    _notify();
    _logEvent(
      'post_create',
      'social',
      'Published a pulse${text.isEmpty ? '' : ': ${text.length > 60 ? '${text.substring(0, 60)}…' : text}'}',
    );
    final Map<String, dynamic> postPayload = <String, dynamic>{
      'id': post.id,
      'author_id': selfId,
      'author_name': identity.name,
      'author_handle': handle,
      'content': body,
      if (remoteMedia.isNotEmpty) 'media_url': remoteMedia,
      'location': loc,
      'likes_count': post.likes,
      'relays_count': post.relays,
      if (post.reactions.isNotEmpty) 'reactions': Map<String, dynamic>.from(post.reactions),
      if (poll != null) 'poll': poll.toJson(),
      'created_at': now.toUtc().toIso8601String(),
    };
    _attemptWrite(
      'insert_post',
      postPayload,
      () => SupabaseService.insertPost(
        id: post.id,
        authorId: selfId,
        authorName: identity.name,
        authorHandle: handle,
        content: body,
        mediaUrl: remoteMedia.isEmpty ? null : remoteMedia,
        location: loc,
        likesCount: post.likes,
        relaysCount: post.relays,
        reactions: post.reactions.isEmpty ? null : Map<String, dynamic>.from(post.reactions),
        poll: poll?.toJson(),
        createdAt: now,
      ),
    );
    final MeshSendResult result = await engine.sendPacket(packet);
    if (_disposed) return;
    if (result.queued) {
      _registerDeliveryWaiter(
        packet.id,
        (int hops, String transport) {
          post.delivery = DeliveryState.relayed;
          post.hops = hops;
          post.relays += 1;
          unawaited(
            SupabaseService.updatePostCounters(
              post.id,
              likesCount: post.likes,
              relaysCount: post.relays,
            ),
          );
        },
        baseHops: 1,
        demoSeconds: 2,
      );
    } else {
      post.delivery = DeliveryState.relayed;
      post.hops = 1;
      post.relays += 1;
      _persistPulse();
      _notify();
      unawaited(
        SupabaseService.updatePostCounters(
          post.id,
          likesCount: post.likes,
          relaysCount: post.relays,
        ),
      );
    }
  }

  void toggleLike(String postId) {
    final PulsePost? post = postById(postId);
    if (post == null) return;
    post.likedByMe = !post.likedByMe;
    post.likes += post.likedByMe ? 1 : -1;
    if (post.likes < 0) post.likes = 0;
    _persistPulse();
    _notify();
    unawaited(
      SupabaseService.updatePostCounters(
        post.id,
        likesCount: post.likes,
        relaysCount: post.relays,
      ),
    );
    final MeshPacket packet = MeshPacket.create(
      type: PacketType.pulse,
      senderName: identity.name,
      senderId: identity.id,
      payload: <String, dynamic>{
        'kind': 'like',
        'postId': post.id,
        'liked': post.likedByMe,
      },
    );
    unawaited(engine.sendPacket(packet));
  }

  Future<void> boostPost(String postId) async {
    final PulsePost? post = postById(postId);
    if (post == null || post.boostedByMe) return;
    post.boostedByMe = true;
    post.relays += 2;
    _persistPulse();
    _notify();
    unawaited(
      SupabaseService.updatePostCounters(
        post.id,
        likesCount: post.likes,
        relaysCount: post.relays,
      ),
    );
    final MeshPacket packet = MeshPacket.create(
      type: PacketType.pulse,
      senderName: identity.name,
      senderId: identity.id,
      ttl: 6,
      payload: <String, dynamic>{'kind': 'boost', 'postId': post.id},
    );
    unawaited(engine.sendPacket(packet));
  }

  Future<void> addPulseComment(String postId, String rawText) async {
    final PulsePost? post = postById(postId);
    final String text = rawText.trim();
    if (post == null || text.isEmpty) return;
    final DateTime now = DateTime.now();
    final PulseComment comment = PulseComment(
      id: newMeshId('pc'),
      author: identity.name,
      text: text,
      createdAt: now,
    );
    post.comments.add(comment);
    post.relays += 1;
    _persistPulse();
    _notify();
    _attemptWrite(
      'insert_comment',
      <String, dynamic>{
        'id': comment.id,
        'post_id': post.id,
        'author_id': selfId,
        'author_name': identity.name,
        'content': text,
        'created_at': now.toUtc().toIso8601String(),
      },
      () => SupabaseService.insertComment(
        id: comment.id,
        postId: post.id,
        authorId: selfId,
        authorName: identity.name,
        content: text,
        createdAt: now,
      ),
    );
    unawaited(
      SupabaseService.updatePostCounters(
        post.id,
        likesCount: post.likes,
        relaysCount: post.relays,
      ),
    );
    final MeshPacket packet = MeshPacket.create(
      type: PacketType.pulse,
      senderName: identity.name,
      senderId: identity.id,
      payload: <String, dynamic>{'kind': 'comment', 'postId': post.id, 'text': text},
    );
    unawaited(engine.sendPacket(packet));
  }

  static const List<String> quickReactions = <String>['❤️', '🔥', '😂', '👀'];

  void toggleReaction(String postId, String emoji) {
    final PulsePost? post = postById(postId);
    if (post == null) return;
    final bool active = post.myReactions.contains(emoji);
    if (active) {
      post.myReactions.remove(emoji);
      final int next = (post.reactions[emoji] ?? 1) - 1;
      if (next <= 0) {
        post.reactions.remove(emoji);
      } else {
        post.reactions[emoji] = next;
      }
    } else {
      post.myReactions.add(emoji);
      post.reactions[emoji] = (post.reactions[emoji] ?? 0) + 1;
    }
    _persistPulse();
    _notify();
    unawaited(
      SupabaseService.updatePostReactions(post.id, Map<String, dynamic>.from(post.reactions)),
    );
  }

  Future<void> toggleMessageReaction(String messageId, String emoji) async {
    final CircleMessage? message = circleMessageById(messageId);
    if (message == null || emoji.isEmpty) return;
    if (message.myReactions.contains(emoji)) {
      message.myReactions.remove(emoji);
      final int next = (message.reactions[emoji] ?? 1) - 1;
      if (next <= 0) {
        message.reactions.remove(emoji);
      } else {
        message.reactions[emoji] = next;
      }
    } else {
      message.myReactions.add(emoji);
      message.reactions[emoji] = (message.reactions[emoji] ?? 0) + 1;
    }
    _persistCircles();
    _notify();
    final Map<String, dynamic> cloud = Map<String, dynamic>.from(message.reactions);
    final bool ok = await SupabaseService.updateMessageReactions(message.id, cloud);
    if (!ok) {
      _enqueueOutbox('update_message_reactions', <String, dynamic>{
        'id': message.id,
        'reactions': cloud,
      });
    }
  }

  void votePoll(String postId, int index) {
    final PulsePost? post = postById(postId);
    final PulsePoll? poll = post?.poll;
    if (post == null || poll == null) return;
    if (index < 0 || index >= poll.options.length) return;
    final int? previous = post.myVoteIndex;
    if (previous == index) return;
    if (previous != null && previous >= 0 && previous < poll.votes.length && poll.votes[previous] > 0) {
      poll.votes[previous] -= 1;
    }
    poll.votes[index] += 1;
    poll.myVoteIndex = index;
    post.myVoteIndex = index;
    _persistPulse();
    _notify();
    unawaited(SupabaseService.updatePostPoll(post.id, poll.toJson()));
  }

  Future<void> createStory({
    required String rawCaption,
    String mood = '',
    int ttlMinutes = 1440,
    Uint8List? photoBytes,
    String? photoBase64,
    String? imageUrl,
    String? mediaUrl,
  }) async {
    final String caption = rawCaption.trim();
    final Uint8List? bytes = (photoBytes != null && photoBytes.isNotEmpty)
        ? photoBytes
        : _pimpoDecodeBase64(photoBase64);
    String remote = _pimpoCleanMediaUrl(mediaUrl);
    if (remote.isEmpty) remote = _pimpoCleanMediaUrl(imageUrl);
    final String id = newMeshId('story');
    if (bytes != null && bytes.isNotEmpty) {
      MediaStorageService.saveMediaBytes(id, bytes, ext: 'jpg');
      if (remote.isEmpty) {
        final String? uploaded = await MediaStorageService.uploadImage(
          path: 'stories/$id.jpg',
          bytes: bytes,
          contentType: 'image/jpeg',
        );
        if (uploaded != null && uploaded.trim().isNotEmpty) remote = uploaded.trim();
      }
    }
    final bool hasPhoto = (bytes != null && bytes.isNotEmpty) || remote.isNotEmpty;
    if (caption.isEmpty && !hasPhoto) return;
    final DateTime now = DateTime.now();
    final int cleanTtl = ttlMinutes.clamp(1, 1440);
    final String cleanMood = mood.trim();
    final String title = caption.isEmpty
        ? 'Photo story'
        : (caption.length > 42 ? '${caption.substring(0, 42)}…' : caption);
    final PulseStory story = PulseStory(
      id: id,
      name: identity.name,
      tag: cleanMood.isEmpty ? 'Live story' : cleanMood,
      title: title,
      text: caption,
      timeLabel: 'just now',
      accent: id.hashCode.abs() % 5,
      authorId: selfId,
      authorHandle: handle,
      mediaUrl: remote.isEmpty ? null : remote,
      views: 0,
      expiresAt: now.add(Duration(minutes: cleanTtl)),
      mood: cleanMood,
    );
    stories.removeWhere((PulseStory s) => s.expiresAt != null && !s.expiresAt!.isAfter(now));
    stories.insert(0, story);
    _persistStories();
    _notify();
    _logEvent('story_create', 'social', 'Posted a Flash Story (${cleanTtl}min)');
    _pushActivity(
      id: 'story_$id',
      type: 'story',
      category: 'stories',
      title: 'Story posted',
      body: title,
      targetId: id,
      handle: handle,
      profileId: selfId,
      createdAt: now,
      notify: false,
    );
    final Map<String, dynamic> storyPayload = <String, dynamic>{
      'id': id,
      'author_id': selfId,
      'author_name': identity.name,
      'author_handle': handle,
      'caption': caption,
      'mood': cleanMood,
      if (remote.isNotEmpty) 'media_url': remote,
      'views_count': 0,
      'created_at': now.toUtc().toIso8601String(),
      'expires_at': story.expiresAt?.toUtc().toIso8601String(),
    };
    _attemptWrite(
      'insert_story',
      storyPayload,
      () => SupabaseService.insertStory(
        id: id,
        authorId: selfId,
        authorName: identity.name,
        authorHandle: handle,
        caption: caption,
        mood: cleanMood,
        mediaUrl: remote.isEmpty ? null : remote,
        viewsCount: 0,
        createdAt: now,
        expiresAt: story.expiresAt,
      ),
    );
  }

  Future<bool> editStory(String storyId, String rawCaption) async {
    final int index = stories.indexWhere((PulseStory s) => s.id == storyId);
    if (index < 0) return false;
    final PulseStory old = stories[index];
    if (old.authorId != selfId && !isAdmin) return false;
    final String caption = rawCaption.trim();
    if (caption.isEmpty && old.mediaUrl == null && old.imageUrl == null && !MediaStorageService.hasMedia(old.id)) return false;
    final String title = caption.isEmpty
        ? 'Photo story'
        : (caption.length > 42 ? '${caption.substring(0, 42)}…' : caption);
    stories[index] = PulseStory(
      id: old.id,
      name: old.name,
      tag: old.tag,
      title: title,
      text: caption,
      timeLabel: old.timeLabel,
      accent: old.accent,
      authorId: old.authorId,
      authorHandle: old.authorHandle,
      mediaUrl: old.mediaUrl,
      views: old.views,
      expiresAt: old.expiresAt,
      mood: old.mood,
      demo: old.demo,
      viewers: old.viewers,
    );
    _persistStories();
    _notify();
    _logEvent('story_edit', 'social', 'Edited a Flash Story');
    final bool ok = await SupabaseService.updateStoryCaption(storyId, caption);
    if (!ok) {
      _enqueueOutbox('update_story', <String, dynamic>{'id': storyId, 'caption': caption});
    }
    return true;
  }

  Future<bool> deleteStory(String storyId) async {
    final int index = stories.indexWhere((PulseStory s) => s.id == storyId);
    if (index < 0) return false;
    final PulseStory story = stories[index];
    if (story.authorId != selfId && !isAdmin) return false;
    stories.removeAt(index);
    _persistStories();
    _notify();
    _logEvent('story_delete', 'social', 'Deleted a Flash Story');
    final bool ok = await SupabaseService.deleteStory(storyId);
    if (!ok) _enqueueOutbox('delete_story', <String, dynamic>{'id': storyId});
    return true;
  }

  // ---------------------------------------------------------------------------
  // v0.8.0 Vibe Notes, Hangout Drops, Waves, receipts & permissions
  // ---------------------------------------------------------------------------

  Future<VibeNote?> addVibeNote(String rawText, {int ttlHours = 24}) async {
    final String text = rawText.trim();
    if (text.isEmpty) return null;
    final String clean = text.length > 60 ? text.substring(0, 60) : text;
    final DateTime now = DateTime.now();
    final int hours = ttlHours.clamp(1, 72);
    final VibeNote note = VibeNote(
      id: newMeshId('vibe'),
      authorId: selfId,
      authorName: identity.name,
      authorHandle: handle,
      text: clean,
      createdAt: now,
      expiresAt: now.add(Duration(hours: hours)),
    );
    vibeNotes.removeWhere((VibeNote n) => n.isExpired);
    vibeNotes.insert(0, note);
    _persistVibeNotes();
    _notify();
    _logEvent('vibe_note', 'social', 'Set a Vibe Note: $clean');
    final Map<String, dynamic> payload = <String, dynamic>{
      'id': note.id,
      'author_id': note.authorId,
      'author_name': note.authorName,
      'author_handle': note.authorHandle,
      'content': note.text,
      'created_at': now.toUtc().toIso8601String(),
      'expires_at': note.expiresAt.toUtc().toIso8601String(),
    };
    _attemptWrite(
      'upsert_vibe_note',
      payload,
      () => SupabaseService.upsertVibeNote(
        id: note.id,
        authorId: note.authorId,
        authorName: note.authorName,
        authorHandle: note.authorHandle,
        content: note.text,
        createdAt: now,
        expiresAt: note.expiresAt,
      ),
    );
    return note;
  }

  Future<bool> editVibeNote(String noteId, String rawText) async {
    final int index = vibeNotes.indexWhere((VibeNote n) => n.id == noteId);
    if (index < 0) return false;
    final VibeNote note = vibeNotes[index];
    if (note.authorId != selfId && !isAdmin) return false;
    final String text = rawText.trim();
    if (text.isEmpty) return false;
    note.text = text.length > 60 ? text.substring(0, 60) : text;
    _persistVibeNotes();
    _notify();
    _logEvent('vibe_note_edit', 'social', 'Edited a Vibe Note');
    final bool ok = await SupabaseService.updateVibeNoteContent(noteId, note.text);
    if (!ok) {
      _enqueueOutbox('update_vibe_note', <String, dynamic>{'id': noteId, 'content': note.text});
    }
    return true;
  }

  Future<bool> deleteVibeNote(String noteId) async {
    final int index = vibeNotes.indexWhere((VibeNote n) => n.id == noteId);
    if (index < 0) return false;
    final VibeNote note = vibeNotes[index];
    if (note.authorId != selfId && !isAdmin) return false;
    vibeNotes.removeAt(index);
    _persistVibeNotes();
    _notify();
    _logEvent('vibe_note_delete', 'social', 'Deleted a Vibe Note');
    final bool ok = await SupabaseService.deleteVibeNote(noteId);
    if (!ok) _enqueueOutbox('delete_vibe_note', <String, dynamic>{'id': noteId});
    return true;
  }

  Future<HangoutDrop?> createHangoutDrop({
    required String title,
    required String place,
    String note = '',
    int ttlHours = 6,
  }) async {
    final String cleanTitle = title.trim();
    final String cleanPlace = place.trim();
    if (cleanTitle.isEmpty || cleanPlace.isEmpty) return null;
    final DateTime now = DateTime.now();
    final int hours = ttlHours.clamp(1, 24);
    final HangoutDrop drop = HangoutDrop(
      id: newMeshId('drop'),
      authorId: selfId,
      authorName: identity.name,
      authorHandle: handle,
      title: cleanTitle,
      place: cleanPlace,
      note: note.trim(),
      createdAt: now,
      expiresAt: now.add(Duration(hours: hours)),
      attendees: <HangoutAttendee>[
        _attendeeFromId(
          selfId,
          handleFallback: handle,
          nameFallback: identity.name,
          avatarFallback: myProfile?.avatarUrl ?? '',
        ),
      ],
    );
    hangoutDrops.removeWhere((HangoutDrop d) => d.isExpired);
    hangoutDrops.insert(0, drop);
    _persistHangoutDrops();
    _notify();
    recordHangoutCreated(drop);
    final Map<String, dynamic> payload = <String, dynamic>{
      'id': drop.id,
      'author_id': drop.authorId,
      'author_name': drop.authorName,
      'author_handle': drop.authorHandle,
      'title': drop.title,
      'place': drop.place,
      'note': drop.note,
      'attendees': drop.attendees.map((HangoutAttendee a) => a.toJson()).toList(growable: false),
      'created_at': now.toUtc().toIso8601String(),
      'expires_at': drop.expiresAt.toUtc().toIso8601String(),
    };
    _attemptWrite(
      'upsert_hangout_drop',
      payload,
      () => SupabaseService.upsertHangoutDrop(
        id: drop.id,
        authorId: drop.authorId,
        authorName: drop.authorName,
        authorHandle: drop.authorHandle,
        title: drop.title,
        place: drop.place,
        note: drop.note,
        attendees: drop.attendees.map((HangoutAttendee a) => a.toJson()).toList(growable: false),
        createdAt: now,
        expiresAt: drop.expiresAt,
      ),
    );
    return drop;
  }

  Future<bool> toggleHangoutJoin(String dropId) async {
    final int index = hangoutDrops.indexWhere((HangoutDrop d) => d.id == dropId);
    if (index < 0) return false;
    final HangoutDrop drop = hangoutDrops[index];
    final bool joined = drop.hasAttendee(selfId);
    if (joined) {
      drop.attendees.removeWhere((HangoutAttendee a) => a.id == selfId);
    } else {
      unawaited(HapticFeedback.lightImpact());
      drop.attendees.add(
        _attendeeFromId(
          selfId,
          handleFallback: handle,
          nameFallback: identity.name,
          avatarFallback: myProfile?.avatarUrl ?? '',
        ),
      );
    }
    _persistHangoutDrops();
    _notify();
    recordHangoutJoined(drop, joined: !joined);
    final List<Map<String, dynamic>> attendeeMaps =
        drop.attendees.map((HangoutAttendee a) => a.toJson()).toList(growable: false);
    final bool ok = await SupabaseService.updateHangoutDropAttendees(drop.id, attendeeMaps);
    if (!ok) {
      _enqueueOutbox('update_hangout_attendees', <String, dynamic>{
        'id': drop.id,
        'attendees': attendeeMaps,
      });
    }
    return true;
  }

  Future<bool> editHangoutDrop(String dropId, {String? title, String? place, String? note}) async {
    final int index = hangoutDrops.indexWhere((HangoutDrop d) => d.id == dropId);
    if (index < 0) return false;
    final HangoutDrop drop = hangoutDrops[index];
    if (drop.authorId != selfId && !isAdmin) return false;
    final String nextTitle = (title ?? drop.title).trim();
    final String nextPlace = (place ?? drop.place).trim();
    if (nextTitle.isEmpty || nextPlace.isEmpty) return false;
    drop.title = nextTitle;
    drop.place = nextPlace;
    if (note != null) drop.note = note.trim();
    _persistHangoutDrops();
    _notify();
    _logEvent('hangout_edit', 'social', 'Edited a Hangout Drop');
    final bool ok = await SupabaseService.updateHangoutDropContent(
      drop.id,
      title: drop.title,
      place: drop.place,
      note: drop.note,
    );
    if (!ok) {
      _enqueueOutbox('update_hangout_drop', <String, dynamic>{
        'id': drop.id,
        'title': drop.title,
        'place': drop.place,
        'note': drop.note,
      });
    }
    return true;
  }

  Future<bool> deleteHangoutDrop(String dropId) async {
    final int index = hangoutDrops.indexWhere((HangoutDrop d) => d.id == dropId);
    if (index < 0) return false;
    final HangoutDrop drop = hangoutDrops[index];
    if (drop.authorId != selfId && !isAdmin) return false;
    hangoutDrops.removeAt(index);
    _persistHangoutDrops();
    _notify();
    _logEvent('hangout_delete', 'social', 'Deleted a Hangout Drop');
    final bool ok = await SupabaseService.deleteHangoutDrop(dropId);
    if (!ok) _enqueueOutbox('delete_hangout_drop', <String, dynamic>{'id': dropId});
    return true;
  }

  /// One-tap Wave from Radar: writes a row to Supabase `waves` with a 60s
  /// per-user cooldown, and keeps the friend ping behaviour.
  Future<bool> waveUser(UserProfile profile) async {
    if (profile.id.isEmpty || profile.id == selfId) return false;
    if (hasWaved(profile.id)) return false;
    unawaited(HapticFeedback.lightImpact());
    profiles[profile.id] = profile;
    final DateTime now = DateTime.now();
    _waveCooldowns[profile.id] = now;
    unawaited(_saveWaveCooldowns());
    final String waveId = newMeshId('wave');
    final bool cloudOk = await SupabaseService.insertWave(
      id: waveId,
      fromUserId: selfId,
      fromName: identity.name,
      fromHandle: handle,
      toUserId: profile.id,
      createdAt: now,
    );
    if (isLoggedIn && !cloudOk) {
      if (_waveCooldowns[profile.id] == now) {
        _waveCooldowns.remove(profile.id);
        unawaited(_saveWaveCooldowns());
      }
      _notify();
      return false;
    }
    if (isFriend(profile.id)) {
      _ensureCloudDirectThread(profile);
      CircleThread? thread;
      for (final CircleThread t in threads) {
        if (t.kind == CircleKind.direct && t.peerId == profile.id) {
          thread = t;
          break;
        }
      }
      thread ??= _ensureDirectThread(profile.id, profile.displayName, '', 0.0);
      await sendCircleMessage(thread.id, '👋 Wave from ${identity.name}');
    } else if (!hasPendingOutgoingTo(profile.id)) {
      await sendFriendRequest(profile.id);
    }
    _waveCooldowns[profile.id] = now;
    unawaited(_saveWaveCooldowns());
    final String who = profile.displayName.trim().isEmpty ? 'neighbour' : profile.displayName.trim();
    final String h = profile.handle;
    _pushActivity(
      id: 'wave_$waveId',
      type: 'wave',
      category: 'radar',
      title: 'Wave sent',
      body: 'You waved at $who${h.isEmpty ? '' : ' (@$h)'}.',
      handle: h,
      profileId: profile.id,
      createdAt: now,
      notify: false,
    );
    _logEvent('wave', 'radar', 'Waved at ${h.isEmpty ? who : '@$h'}');
    _notify();
    return true;
  }

  /// Ingests a `waves` row from initial sync or Realtime INSERT.
  bool _ingestCloudWave(Map<String, dynamic> row, {bool live = false}) {
    if (_bool(row['_deleted'], false)) return false;
    final Wave? wave = Wave.fromJson(row);
    if (wave == null) return false;
    final String id = wave.id;
    final String from = wave.fromUserId;
    final String to = wave.toUserId;
    final bool incoming = to == selfId && from != selfId;
    final bool outgoing = from == selfId && to != selfId;
    if (!incoming && !outgoing) return false;
    if (incoming && isBlocked(from)) return false;
    if (outgoing && isBlocked(to)) return false;
    final String activityId = 'wave_$id';
    if (activityFeed.any((ActivityItem a) => a.id == activityId)) return false;
    final String fromName = wave.fromName.trim();
    final String fromHandle = wave.fromHandle.trim();
    final DateTime created = wave.createdAt;
    if (incoming) {
      if (!profiles.containsKey(from)) {
        profiles[from] = UserProfile(
          id: from,
          handle: fromHandle,
          displayName: fromName.isEmpty ? 'Neighbour' : fromName,
          lastSeen: created,
        );
      }
      final String label = fromHandle.isNotEmpty ? '@$fromHandle' : (fromName.isEmpty ? 'Someone' : fromName);
      _pushActivity(
        id: activityId,
        type: 'wave',
        category: 'radar',
        title: 'New wave',
        body: '👋 $label waved at you!',
        handle: fromHandle,
        profileId: from,
        incomingWave: true,
        createdAt: created,
        notify: live,
      );
      return true;
    }
    final int ageMs = DateTime.now().difference(created).inMilliseconds;
    if (ageMs >= 0 && ageMs < 60000) {
      final DateTime? prev = _waveCooldowns[to];
      if (prev == null || created.isAfter(prev)) {
        _waveCooldowns[to] = created;
        unawaited(_saveWaveCooldowns());
      }
    }
    final UserProfile? target = profiles[to];
    final String who = (target?.displayName.trim().isNotEmpty ?? false)
        ? target!.displayName.trim()
        : (target?.handle.isNotEmpty == true ? '@${target!.handle}' : 'a neighbour');
    final String h = target?.handle ?? '';
    _pushActivity(
      id: activityId,
      type: 'wave',
      category: 'radar',
      title: 'Wave sent',
      body: 'You waved at $who${h.isEmpty ? '' : ' (@$h)'}.',
      handle: h,
      profileId: to,
      createdAt: created,
      notify: false,
    );
    return true;
  }

  /// One-tap Wave back from an incoming Activity item.
  Future<bool> waveBack(ActivityItem item) async {
    if (item.profileId.isEmpty || item.profileId == selfId) return false;
    final UserProfile profile = profiles[item.profileId] ??
        UserProfile(
          id: item.profileId,
          handle: item.handle,
          displayName: item.handle.isEmpty ? 'Neighbour' : '@${item.handle}',
        );
    final bool ok = await waveUser(profile);
    if (ok && !item.resolved) {
      item.resolved = true;
      unawaited(_persistActivity());
      _notify();
    }
    return ok;
  }

  /// Marks all incoming messages in a thread as seen and syncs `seen_at`.
  Future<void> markThreadSeen(String threadId) async {
    final CircleThread? thread = threadById(threadId);
    if (thread == null) return;
    bool changed = false;
    if (thread.unread != 0) {
      thread.unread = 0;
      changed = true;
    }
    final DateTime now = DateTime.now();
    final List<String> ids = <String>[];
    if (thread.kind == CircleKind.direct) {
      for (final CircleMessage message in thread.messages) {
        if (message.mine || message.senderId == selfId) continue;
        if (message.seenAt != null) continue;
        message.seenAt = now;
        ids.add(message.id);
        changed = true;
      }
    }
    if (!changed) return;
    _persistCircles();
    _notify();
    if (ids.isEmpty || !isLoggedIn) return;
    final bool ok = await SupabaseService.markMessagesSeen(ids, now);
    if (!ok) {
      _enqueueOutbox('mark_messages_seen', <String, dynamic>{
        'ids': ids,
        'seen_at': now.toUtc().toIso8601String(),
      });
    }
  }

  void viewStory(String storyId) {
    final int index = stories.indexWhere((PulseStory s) => s.id == storyId);
    if (index < 0) return;
    final PulseStory old = stories[index];
    if (old.authorId == selfId) return;
    final String viewerId = selfId;
    final StoryViewer viewer = StoryViewer(
      id: viewerId,
      handle: handle,
      name: identity.name,
      avatarUrl: myProfile?.avatarUrl ?? '',
      viewedAt: DateTime.now(),
    );
    final List<StoryViewer> viewers = List<StoryViewer>.from(old.viewers);
    final int existing = viewers.indexWhere((StoryViewer v) => v.id == viewerId);
    final bool isNewViewer = existing < 0;
    if (existing >= 0) {
      viewers[existing] = viewer;
    } else {
      viewers.add(viewer);
    }
    stories[index] = PulseStory(
      id: old.id,
      name: old.name,
      tag: old.tag,
      title: old.title,
      text: old.text,
      timeLabel: old.timeLabel,
      accent: old.accent,
      authorId: old.authorId,
      authorHandle: old.authorHandle,
      mediaUrl: old.mediaUrl,
      views: isNewViewer ? old.views + 1 : old.views,
      expiresAt: old.expiresAt,
      mood: old.mood,
      demo: old.demo,
      viewers: viewers,
    );
    _persistStories();
    _notify();
    _logEvent(
      'story_view',
      'social',
      'Viewed ${old.name.trim().isEmpty ? 'a' : '@${old.authorHandle}'} story',
    );
    final String viewActId = 'story_viewed_${old.id}_$selfId';
    if (!activityFeed.any((ActivityItem a) => a.id == viewActId)) {
      _pushActivity(
        id: viewActId,
        type: 'story_view',
        category: 'stories',
        title: 'Story viewed',
        body: old.title.trim().isEmpty ? 'Viewed a story' : old.title,
        handle: old.authorHandle,
        profileId: old.authorId,
        targetId: old.id,
        notify: false,
      );
    }
    if (!old.demo) {
      if (isNewViewer) unawaited(SupabaseService.incrementStoryViews(old.id));
      unawaited(
        SupabaseService.updateStoryViewers(
          old.id,
          viewers.map((StoryViewer v) => v.toJson()).toList(growable: false),
        ),
      );
    }
  }

  bool isNearbyPost(PulsePost post) {
    if (post.authorId == selfId) return true;
    final UserProfile? profile = profiles[post.authorId];
    if (myLat != null && myLng != null && profile != null) {
      final double? d = _profileDistanceKm(profile);
      if (d != null) return d <= 5.0;
    }
    if (profile != null &&
        profile.lastSeen != null &&
        DateTime.now().difference(profile.lastSeen!) <= const Duration(hours: 24)) {
      return true;
    }
    if (myArea.isNotEmpty && post.location.toLowerCase().contains(myArea.toLowerCase())) return true;
    return post.location.toLowerCase().contains('nearby');
  }

  PulsePost? get topReactedPost {
    if (pulsePosts.isEmpty) return null;
    final List<PulsePost> sorted = List<PulsePost>.of(pulsePosts)
      ..sort((PulsePost a, PulsePost b) {
        final int scoreA = a.likes + a.totalReactions * 3 + a.comments.length;
        final int scoreB = b.likes + b.totalReactions * 3 + b.comments.length;
        return scoreB.compareTo(scoreA);
      });
    return sorted.first;
  }

  List<PulsePost> get activePollPosts {
    final List<PulsePost> polls = pulsePosts.where((PulsePost p) => p.poll != null).toList()
      ..sort((PulsePost a, PulsePost b) => b.poll!.totalVotes.compareTo(a.poll!.totalVotes));
    return polls;
  }

  List<UserProfile> get nearbyActiveUsers {
    final List<UserProfile> list = profiles.values
        .where((UserProfile p) =>
            p.id != selfId &&
            p.id != identity.id &&
            p.isApproved &&
            p.handle.isNotEmpty &&
            !p.isPresenceOffline)
        .toList();
    if (myLat != null && myLng != null) {
      list.sort((UserProfile a, UserProfile b) {
        final double da = _profileDistanceKm(a) ?? double.infinity;
        final double db = _profileDistanceKm(b) ?? double.infinity;
        return da.compareTo(db);
      });
    } else {
      list.sort((UserProfile a, UserProfile b) =>
          (b.lastSeen ?? DateTime.fromMillisecondsSinceEpoch(0))
              .compareTo(a.lastSeen ?? DateTime.fromMillisecondsSinceEpoch(0)));
    }
    return list;
  }

  List<SosLogEntry> get activeAlertLogs {
    final DateTime now = DateTime.now();
    return sosLogs
        .where((SosLogEntry e) =>
            !e.demo &&
            now.difference(e.time) <= const Duration(hours: 24) &&
            !e.message.toLowerCase().contains('stood down'))
        .toList();
  }

  List<SwapListing> get openSwaps {
    final DateTime now = DateTime.now();
    return swapListings
        .where((SwapListing l) =>
            !l.requestedByMe &&
            now.difference(l.createdAt) <= const Duration(days: 7))
        .toList();
  }

  double? _profileDistanceKm(UserProfile profile) {
    if (myLat == null || myLng == null || profile.lat == null || profile.lng == null) return null;
    return haversineKm(myLat!, myLng!, profile.lat!, profile.lng!);
  }

  double _fallbackDistanceKm(String seed, {double min = 0.4, double max = 2.4}) {
    final int hash = seed.codeUnits.fold<int>(0, (int a, int b) => (a * 31 + b) & 0x7fffffff);
    return min + (hash % 1000) / 1000 * (max - min);
  }

  double _seedAngle(String seed) {
    final int hash = seed.codeUnits.fold<int>(7, (int a, int b) => (a * 33 + b) & 0x7fffffff);
    return (hash % 360) * math.pi / 180;
  }

  PulseDigest buildPulseDigest() {
    final int voices = pulsePosts.where((PulsePost p) => p.voiceSeconds != null).length;
    final int comments = pulsePosts.fold<int>(0, (int sum, PulsePost p) => sum + p.comments.length);
    final PulsePost? lead = topReactedPost;
    final int polls = activePollPosts.length;
    final int swaps = openSwaps.length;
    final int activeUsers = nearbyActiveUsers.length;
    final int alerts = activeAlertLogs.length;
    final String title = lead == null
        ? 'Quiet on the live feed right now'
        : '${pulsePosts.length} pulses • ${comments + voices} replies • $activeUsers nearby';
    final String detail = lead == null
        ? 'Post an update, photo, poll or story — it syncs live to neighbours.'
        : 'Top: ${lead.authorName} — ${lead.text} • $polls poll${polls == 1 ? '' : 's'} • $swaps open swap${swaps == 1 ? '' : 's'} • $alerts alert${alerts == 1 ? '' : 's'}';
    return PulseDigest(title, detail, lead == null ? 0 : (lead.voiceSeconds != null ? 1 : 0));
  }

  List<BriefingLine> buildDailyBriefing() {
    final PulsePost? top = topReactedPost;
    final String topDetail = top == null
        ? 'Quiet on Pulse — share the first live update.'
        : '${top.authorName}: ${top.text} (${top.likes} likes • ${top.totalReactions} reactions)';
    final List<PulsePost> polls = activePollPosts;
    String pollDetail = 'No live polls yet — add one from the Pulse composer.';
    if (polls.isNotEmpty) {
      final PulsePoll poll = polls.first.poll!;
      int leadIndex = 0;
      for (int i = 1; i < poll.votes.length; i++) {
        if (poll.votes[i] > poll.votes[leadIndex]) leadIndex = i;
      }
      pollDetail =
          '${polls.first.authorName}: ${poll.options[leadIndex]} leading with ${poll.votes[leadIndex]}/${poll.totalVotes} votes'
          '${polls.length > 1 ? ' • ${polls.length - 1} more poll${polls.length == 2 ? '' : 's'}' : ''}';
    }
    final List<SwapListing> swaps = openSwaps;
    final String swapDetail = swaps.isEmpty
        ? 'No open swaps right now — post one in Swap.'
        : '${swaps.length} open • ${swaps.first.title} by ${swaps.first.ownerName} (${swaps.first.distanceKm.toStringAsFixed(1)} km)';
    final List<UserProfile> users = nearbyActiveUsers;
    final String nearbyDetail = users.isEmpty
        ? 'No neighbours active in the last 24h — check back soon.'
        : '${users.length} active nearby • ${users.take(3).map((UserProfile u) => u.handle.isEmpty ? u.displayName : '@${u.handle}').join(', ')}';
    final List<SosLogEntry> alerts = activeAlertLogs;
    final String alertDetail = alerts.isEmpty
        ? 'No active local alerts in the last 24h.'
        : '${alerts.length} active • ${alerts.first.sender}: ${alerts.first.message}';
    return <BriefingLine>[
      BriefingLine('Top Pulse', topDetail, 0),
      BriefingLine('Live Polls', pollDetail, 1),
      BriefingLine('Open Swaps', swapDetail, 2),
      BriefingLine('Active Nearby', nearbyDetail, 3),
      BriefingLine('Local Alerts', alertDetail, 0),
    ];
  }

  // ---------------------------------------------------------------------------
  // Delivery receipts — real engine callbacks plus ambient local relay fallback.
  // ---------------------------------------------------------------------------

  void _registerDeliveryWaiter(
    String packetId,
    void Function(int hops, String transport) waiter, {
    required int baseHops,
    int demoSeconds = 2,
  }) {
    _deliveryWaiters[packetId] = waiter;
    _deliveryTimers[packetId]?.cancel();
    _deliveryTimers[packetId] = Timer(Duration(milliseconds: demoSeconds * 1000), () {
      _deliveryTimers.remove(packetId);
      final void Function(int hops, String transport)? pending = _deliveryWaiters.remove(packetId);
      engine.confirmLocalRelay(packetId);
      if (pending != null && !_disposed) {
        final int seed = packetId.codeUnits.fold<int>(0, (int a, int b) => a + b);
        final int hops = (baseHops + (seed % 2)).clamp(1, 7).toInt();
        const List<String> transports = <String>['BLE', 'LAN UDP', 'TCP relay'];
        pending(hops, transports[seed % transports.length]);
        _persistAll();
        _notify();
      }
    });
  }

  void _onPacketDelivered(String packetId, int hops, String transport) {
    if (_disposed) return;
    _deliveryTimers.remove(packetId)?.cancel();
    final void Function(int hops, String transport)? waiter = _deliveryWaiters.remove(packetId);
    engine.confirmLocalRelay(packetId);
    waiter?.call(hops, transport);
    _persistAll();
    _notify();
  }

  // ---------------------------------------------------------------------------
  // Circles
  // ---------------------------------------------------------------------------

  List<CircleThread> threadsForTab(int tab) {
    if (tab == 0) {
      return threads
          .where((CircleThread t) =>
              t.kind == CircleKind.direct &&
              (t.peerId ?? '').isNotEmpty &&
              !isBlocked(t.peerId!) &&
              isFriend(t.peerId!))
          .toList();
    }
    return threads
        .where((CircleThread t) => t.kind == CircleKind.room || t.kind == CircleKind.broadcast)
        .toList();
  }

  CircleThread? threadById(String id) {
    for (final CircleThread thread in threads) {
      if (thread.id == id) return thread;
    }
    return null;
  }

  CircleThread? activeThreadForTab(int tab) {
    final List<CircleThread> list = threadsForTab(tab);
    final String? id = _activeThreadByTab[tab];
    CircleThread? thread;
    if (id != null) {
      thread = threadById(id);
      if (thread != null && list.any((CircleThread t) => t.id == thread!.id)) return thread;
    }
    if (list.isEmpty) {
      _activeThreadByTab.remove(tab);
      return null;
    }
    thread = list.first;
    _activeThreadByTab[tab] = thread.id;
    return thread;
  }

  int _tabForKind(CircleKind kind) => kind == CircleKind.direct ? 0 : 1;

  void setCircleTab(int tab) {
    if (tab < 0 || tab > 1) return;
    circleTab = tab;
    final CircleThread? active = activeThreadForTab(tab);
    if (active != null) active.unread = 0;
    _notify();
  }

  void selectCircleThread(String id) {
    final CircleThread? thread = threadById(id);
    if (thread == null) return;
    final int tab = _tabForKind(thread.kind);
    circleTab = tab;
    _activeThreadByTab[tab] = id;
    thread.unread = 0;
    _notify();
  }

  Future<CircleThread?> createRoom(String rawName, {String topic = ''}) async {
    final String name = rawName.trim();
    if (name.isEmpty) return null;
    String slug = name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    if (slug.length > 24) slug = slug.substring(0, 24);
    if (slug.isEmpty) slug = 'custom';
    final DateTime now = DateTime.now();
    final String id = 'room-$slug-${now.millisecondsSinceEpoch.toRadixString(36)}';
    final String cleanTopic = topic.trim();
    final CircleThread thread = CircleThread(
      id: id,
      title: name,
      subtitle: cleanTopic.isEmpty ? 'User-created room • live' : cleanTopic,
      kind: CircleKind.room,
      members: 1,
    );
    threads.add(thread);
    selectCircleThread(id);
    _persistCircles();
    _notify();
    final Map<String, dynamic> roomPayload = <String, dynamic>{
      'id': id,
      'name': name,
      'topic': cleanTopic,
      'created_by': selfId,
      'kind': 'room',
      'members': 1,
      'created_at': now.toUtc().toIso8601String(),
    };
    _attemptWrite(
      'upsert_room',
      roomPayload,
      () => SupabaseService.upsertRoom(
        id: id,
        name: name,
        topic: cleanTopic,
        createdBy: selfId,
        kind: 'room',
        members: 1,
        createdAt: now,
      ),
    );
    return thread;
  }

  /// Finds any profile (including pending/blocked/offline) by handle, checking
  /// the local directory first and then Supabase for fresh QR scans.
  Future<UserProfile?> lookupProfileByHandle(String rawHandle) async {
    String handle = rawHandle.trim().toLowerCase();
    while (handle.startsWith('@')) {
      handle = handle.substring(1);
    }
    if (handle.isEmpty) return null;
    for (final UserProfile p in profiles.values) {
      if (p.handle.toLowerCase() == handle) return p;
    }
    final Map<String, dynamic>? row = await SupabaseService.fetchProfileByHandle(handle);
    if (_disposed || row == null) return null;
    final String id = _str(row['id']).trim();
    _mergeProfileRow(row);
    _persistAll();
    _notify();
    return profiles[id];
  }

  /// Joins a room from a pasted `pimpo://room/<id>` link or compact room code.
  /// Existing local rooms open immediately; otherwise the room row is fetched
  /// from Supabase and merged so live messages sync right away.
  Future<CircleThread?> joinRoomByLink(String raw) async {
    final String roomId = pimpoRoomCodeFromInput(raw);
    if (roomId.isEmpty) return null;
    CircleThread? thread = threadById(roomId);
    if (thread == null) {
      final Map<String, dynamic>? row = await SupabaseService.fetchRoom(roomId);
      if (_disposed) return null;
      if (row != null) {
        if (_upsertCloudRoom(row)) _persistCircles();
        thread = threadById(roomId);
      }
    }
    if (thread == null) return null;
    selectCircleThread(thread.id);
    selectTab(1);
    _persistCircles();
    _notify();
    return thread;
  }

  /// Sends an accepted friend a direct message with the room invite link.
  Future<bool> inviteFriendToRoom(String threadId, String friendId) async {
    final CircleThread? room = threadById(threadId);
    final UserProfile? friend = profiles[friendId];
    if (room == null || room.kind != CircleKind.room || friend == null) return false;
    if (friendId == selfId || !isFriend(friendId)) return false;
    _ensureCloudDirectThread(friend);
    CircleThread? direct;
    for (final CircleThread t in threads) {
      if (t.kind == CircleKind.direct && t.peerId == friendId) {
        direct = t;
        break;
      }
    }
    if (direct == null) return false;
    final CircleMessage? sent = await sendCircleMessage(
      direct.id,
      'Join my room “${room.title}” on pimpo: ${pimpoRoomInviteLink(room.id)}',
    );
    return sent != null;
  }

  CircleThread? openDirectWithProfile(UserProfile profile) {
    if (profile.id == selfId) return null;
    if (!isFriend(profile.id)) return null;
    profiles[profile.id] = profile;
    _ensureCloudDirectThread(profile);
    CircleThread? thread;
    for (final CircleThread t in threads) {
      if (t.kind == CircleKind.direct && t.peerId == profile.id) {
        thread = t;
        break;
      }
    }
    thread ??= _ensureDirectThread(profile.id, profile.displayName, '', 0.0);
    selectCircleThread(thread.id);
    tabIndex = 1;
    _notify();
    return thread;
  }

  CircleMessage? circleMessageById(String id) {
    for (final CircleThread thread in threads) {
      for (final CircleMessage message in thread.messages) {
        if (message.id == id) return message;
      }
    }
    return null;
  }

  Future<CircleMessage?> sendCircleMessage(
    String threadId,
    String rawText, {
    int? voiceSeconds,
    int? selfDestructSeconds,
    bool viaAgent = false,
    Uint8List? photoBytes,
    Uint8List? audioBytes,
    String? photoBase64,
    String? audioBase64,
    String? mediaUrl,
    String? audioUrl,
    String? audioExt,
    int? audioDurationMs,
    String msgType = 'text',
    Map<String, dynamic>? metaJson,
    String? replyToId,
    String? replyPreview,
  }) async {
    final CircleThread? thread = threadById(threadId);
    if (thread == null) return null;
    if (!canMessageThread(thread)) return null;
    final String trimmed = rawText.trim();
    final Uint8List? resolvedPhoto = (photoBytes != null && photoBytes.isNotEmpty)
        ? photoBytes
        : _pimpoDecodeBase64(photoBase64);
    final Uint8List? resolvedAudio = (audioBytes != null && audioBytes.isNotEmpty)
        ? audioBytes
        : _pimpoDecodeBase64(audioBase64);
    final bool hasPhoto = resolvedPhoto != null && resolvedPhoto.isNotEmpty;
    final bool hasAudio = resolvedAudio != null && resolvedAudio.isNotEmpty;
    final String cleanMsgType = msgType.trim().isEmpty ? 'text' : msgType.trim();
    final bool hasMeta = metaJson != null && metaJson.isNotEmpty;
    final String cleanReplyTo = (replyToId ?? '').trim();
    final String cleanReplyPreview = (replyPreview ?? '').trim();
    if (trimmed.isEmpty &&
        voiceSeconds == null &&
        !hasPhoto &&
        !hasAudio &&
        cleanMsgType == 'text' &&
        !hasMeta) {
      return null;
    }
    final String text = trimmed.isNotEmpty
        ? trimmed
        : (hasAudio
            ? 'Voice note • ${((audioDurationMs ?? 1000) / 1000).round()}s'
            : (voiceSeconds != null
                ? 'Voice note • ${voiceSeconds}s'
                : (hasPhoto ? 'Photo' : (cleanMsgType == 'dedication' ? 'Dedicated a song' : 'Message'))));
    if (text.isEmpty) return null;
    final DateTime now = DateTime.now();
    final DateTime? expiresAt = selfDestructSeconds == null ? null : now.add(Duration(seconds: selfDestructSeconds));
    final String packetId = newMeshId('pkt');
    final String messageId = 'msg-$packetId';
    final String roomId = thread.kind == CircleKind.direct
        ? _directRoomId(selfId, thread.peerId ?? '')
        : thread.id;
    String remotePhoto = _pimpoCleanMediaUrl(mediaUrl);
    String remoteAudio = _pimpoCleanMediaUrl(audioUrl);
    final String cleanAudioExt = (audioExt ?? 'm4a').replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toLowerCase();
    final String audioFileExt = cleanAudioExt.isEmpty ? 'm4a' : cleanAudioExt;
    if (hasPhoto) {
      MediaStorageService.saveMediaBytes(messageId, resolvedPhoto, ext: 'jpg');
      if (remotePhoto.isEmpty) {
        final String? uploaded = await MediaStorageService.uploadImage(
          path: 'chats/$roomId/$messageId.jpg',
          bytes: resolvedPhoto,
          contentType: 'image/jpeg',
        );
        if (uploaded != null && uploaded.trim().isNotEmpty) remotePhoto = uploaded.trim();
      }
    }
    if (hasAudio) {
      MediaStorageService.saveMediaBytes(messageId, resolvedAudio, ext: audioFileExt);
      if (remoteAudio.isEmpty) {
        final String? uploaded = await MediaStorageService.uploadImage(
          path: 'chats/$roomId/$messageId.$audioFileExt',
          bytes: resolvedAudio,
          contentType: 'audio/mp4',
        );
        if (uploaded != null && uploaded.trim().isNotEmpty) remoteAudio = uploaded.trim();
      }
    }
    final int ts = now.millisecondsSinceEpoch;
    final Map<String, dynamic> packetPayload = <String, dynamic>{
      'kind': 'message',
      'threadId': thread.id,
      'threadTitle': thread.title,
      'text': text,
      if (remotePhoto.isNotEmpty) 'mediaUrl': remotePhoto,
      if (remoteAudio.isNotEmpty) 'audioUrl': remoteAudio,
      if (remoteAudio.isNotEmpty) 'audioExt': audioFileExt,
      if (audioDurationMs != null) 'audioDurationMs': audioDurationMs,
      'voiceSeconds': voiceSeconds,
      'selfDestructSeconds': selfDestructSeconds,
      'expiresAt': expiresAt?.millisecondsSinceEpoch,
      'direct': thread.kind == CircleKind.direct,
      'broadcast': thread.kind == CircleKind.broadcast,
      'viaAgent': viaAgent,
      if (cleanMsgType != 'text') 'msgType': cleanMsgType,
      if (hasMeta) 'metaJson': metaJson,
      if (cleanReplyTo.isNotEmpty) 'replyToId': cleanReplyTo,
      if (cleanReplyPreview.isNotEmpty) 'replyPreview': cleanReplyPreview,
    };
    final MeshPacket packet = MeshPacket(
      id: packetId,
      type: PacketType.circle,
      senderName: identity.name,
      senderId: identity.id,
      payload: Map<String, dynamic>.unmodifiable(packetPayload),
      ttl: 5,
      timestamp: ts,
      signature: signMeshPacket(
        id: packetId,
        senderId: identity.id,
        timestamp: ts,
        payload: packetPayload,
      ),
    );
    final CircleMessage message = CircleMessage(
      id: messageId,
      senderId: selfId,
      senderName: identity.name,
      text: text,
      createdAt: now,
      mine: true,
      voiceSeconds: voiceSeconds,
      delivery: DeliveryState.queued,
      hops: 0,
      selfDestructSeconds: selfDestructSeconds,
      expiresAt: expiresAt,
      packetId: packet.id,
      viaAgent: viaAgent,
      mediaUrl: remotePhoto,
      audioUrl: remoteAudio,
      audioDurationMs: audioDurationMs,
      msgType: cleanMsgType,
      metaJson: hasMeta ? Map<String, dynamic>.from(metaJson) : null,
      replyToId: cleanReplyTo.isEmpty ? null : cleanReplyTo,
      replyPreview: cleanReplyPreview.isEmpty ? null : cleanReplyPreview,
      reactions: <String, int>{},
    );
    thread.messages.add(message);
    _persistCircles();
    _notify();
    final String logPreview = text.length > 60 ? '${text.substring(0, 60)}…' : text;
    _logEvent(
      'message_sent',
      'messages',
      thread.kind == CircleKind.direct
          ? 'Sent a direct message to ${thread.title}'
          : 'Sent a message in ${thread.title}: $logPreview',
    );
    final Map<String, dynamic> messagePayload = <String, dynamic>{
      'id': message.id,
      'room_id': roomId,
      'kind': thread.kind.name,
      'sender_id': selfId,
      'sender_name': identity.name,
      'recipient_id': thread.kind == CircleKind.direct ? thread.peerId : null,
      'content': text,
      if (remotePhoto.isNotEmpty) 'media_url': remotePhoto,
      if (remoteAudio.isNotEmpty) 'audio_url': remoteAudio,
      if (audioDurationMs != null) 'audio_duration_ms': audioDurationMs,
      if (expiresAt != null) 'expires_at': expiresAt.toUtc().toIso8601String(),
      if (cleanMsgType != 'text') 'msg_type': cleanMsgType,
      if (hasMeta) 'meta_json': metaJson,
      if (cleanReplyTo.isNotEmpty) 'reply_to_id': cleanReplyTo,
      if (cleanReplyPreview.isNotEmpty) 'reply_preview': cleanReplyPreview,
      if (message.reactions.isNotEmpty) 'reactions': Map<String, dynamic>.from(message.reactions),
      'created_at': now.toUtc().toIso8601String(),
    };
    if (isLoggedIn) {
      unawaited(
        SupabaseService.insertMessage(
          id: message.id,
          roomId: roomId,
          kind: thread.kind.name,
          senderId: selfId,
          senderName: identity.name,
          recipientId: thread.kind == CircleKind.direct ? thread.peerId : null,
          content: text,
          createdAt: now,
          mediaUrl: remotePhoto,
          audioUrl: remoteAudio,
          audioDurationMs: audioDurationMs,
          expiresAt: expiresAt,
          reactions: message.reactions.isEmpty ? null : Map<String, dynamic>.from(message.reactions),
          msgType: cleanMsgType,
          metaJson: hasMeta ? metaJson : null,
          replyToId: cleanReplyTo.isEmpty ? null : cleanReplyTo,
          replyPreview: cleanReplyPreview.isEmpty ? null : cleanReplyPreview,
        ).then((bool ok) async {
          if (_disposed) return;
          if (ok) {
            _markMessageSent(message.id);
            if (_outbox.isNotEmpty) await _flushOutbox();
          } else {
            _enqueueOutbox('insert_message', messagePayload);
          }
        }),
      );
    } else {
      message.delivery = DeliveryState.sent;
      _persistCircles();
      _notify();
    }
    final MeshSendResult result = await engine.sendPacket(packet);
    if (_disposed) return message;
    if (result.queued) {
      _registerDeliveryWaiter(
        packet.id,
        (int hops, String transport) {
          final CircleMessage? current = circleMessageById(message.id);
          if (current == null) return;
          current.delivery = DeliveryState.relayed;
          current.hops = hops;
        },
        baseHops: thread.kind == CircleKind.direct ? 1 : 2,
        demoSeconds: thread.kind == CircleKind.broadcast ? 3 : 2,
      );
    } else {
      message.delivery = DeliveryState.relayed;
      message.hops = 1;
      _persistCircles();
      _notify();
    }
    return message;
  }

  String summarizeThread(CircleThread thread) {
    final List<CircleMessage> messages = thread.messages;
    if (messages.isEmpty) {
      return 'No messages yet. Start the conversation — it will be stored and relayed over the mesh.';
    }
    final int fromOthers = messages.where((CircleMessage m) => !m.mine).length;
    final int voices = messages.where((CircleMessage m) => m.voiceSeconds != null).length;
    final List<String> topics = <String>[];
    final String all = messages.map((CircleMessage m) => m.text.toLowerCase()).join(' ');
    if (all.contains('water') || all.contains('tanker')) topics.add('water tanker at Riverside Market until 6 PM');
    if (all.contains('road') || all.contains('bridge') || all.contains('lane')) {
      topics.add('Old Bridge lane is clear; avoid Mill Road until 7 PM');
    }
    if (all.contains('charging') || all.contains('hall') || all.contains('power')) {
      topics.add('community hall has charging sockets and hot food');
    }
    if (all.contains('ride') || all.contains('scooter') || all.contains('seat')) {
      topics.add('neighbours offering rides and scooter ferries');
    }
    if (all.contains('tomato') || all.contains('lantern') || all.contains('batteries')) {
      topics.add('swap offers for produce and lantern batteries');
    }
    if (topics.isEmpty) topics.add(messages.last.text);
    final String bulletList = topics.take(3).map((String t) => '• $t').join('\n');
    final String voiceNote = voices > 0 ? ' • $voices voice note${voices == 1 ? '' : 's'}' : '';
    return '${messages.length} messages ($fromOthers from neighbours$voiceNote) in ${thread.title}.\n$bulletList';
  }

  void _syncDirectThreads() {
    for (final MeshPeer peer in engine.peers) {
      _ensureDirectThread(peer.id, peer.name, peer.transport, peer.distanceKm);
    }
  }

  CircleThread _ensureDirectThread(String peerId, String name, String transport, double distanceKm) {
    for (final CircleThread thread in threads) {
      if (thread.kind == CircleKind.direct && thread.peerId == peerId) return thread;
    }
    final CircleThread created = CircleThread(
      id: 'direct-$peerId',
      title: name,
      subtitle: '',
      kind: CircleKind.direct,
      members: 2,
      peerId: peerId,
    );
    threads.add(created);
    _activeThreadByTab.putIfAbsent(0, () => created.id);
    _persistCircles();
    return created;
  }

  // ---------------------------------------------------------------------------
  // Incoming mesh packets
  // ---------------------------------------------------------------------------

  void _onMeshPacket(MeshPacket packet, String transport) {
    if (_disposed) return;
    switch (packet.type) {
      case PacketType.pulse:
        _handlePulsePacket(packet, transport);
      case PacketType.circle:
        _handleCirclePacket(packet, transport);
      case PacketType.swap:
        _handleSwapPacket(packet, transport);
      case PacketType.huddle:
        _handleHuddlePacket(packet, transport);
      case PacketType.sos:
        _handleSosPacket(packet, transport);
    }
    _persistAll();
    _notify();
  }

  void _handlePulsePacket(MeshPacket packet, String transport) {
    final Map<String, dynamic> payload = packet.payload;
    final String kind = _str(payload['kind'], 'post');
    if (kind == 'profile') {
      if (packet.senderId == identity.id || packet.senderId.isEmpty) return;
      final UserProfile? existing = profiles[packet.senderId];
      final UserProfile profile = UserProfile(
        id: packet.senderId,
        handle: _sanitizeHandle(_str(payload['handle'])),
        displayName: _str(payload['name'], packet.senderName),
        bio: existing?.bio ?? '',
        publicKey: existing?.publicKey ?? '',
        lastSeen: DateTime.now(),
      );
      profiles[packet.senderId] = profile;
      if (profile.isApproved && isFriend(profile.id)) _ensureCloudDirectThread(profile);
      return;
    }
    if (kind == 'post') {
      final String id = 'pulse-${packet.id}';
      if (postById(id) != null) return;
      final int? voiceSeconds = _intOrNull(payload['voiceSeconds']);
      final String rawPhoto = _str(payload['photoBase64']).trim();
      if (rawPhoto.isNotEmpty) {
        final Uint8List? photoBytes = _pimpoDecodeBase64(rawPhoto);
        if (photoBytes != null) MediaStorageService.saveMediaBytes(id, photoBytes, ext: 'jpg');
      }
      final String remoteImage = _pimpoCleanMediaUrl(payload['mediaUrl']).isNotEmpty
          ? _pimpoCleanMediaUrl(payload['mediaUrl'])
          : _pimpoCleanMediaUrl(payload['imageUrl']);
      final PulsePost post = PulsePost(
        id: id,
        authorName: _str(payload['authorName'], packet.senderName),
        authorId: packet.senderId,
        authorHandle: _str(payload['authorHandle']),
        text: _str(payload['text'], 'Mesh update'),
        createdAt: DateTime.fromMillisecondsSinceEpoch(packet.timestamp),
        voiceSeconds: voiceSeconds,
        voiceSeed: packet.id.hashCode.abs() % 97 + 3,
        location: _str(payload['location'], 'Nearby'),
        ttl: packet.ttl,
        humanPosted: _bool(payload['humanPosted'], true),
        delivery: DeliveryState.relayed,
        hops: packet.hops,
        mediaUrl: remoteImage.isEmpty ? null : remoteImage,
      );
      pulsePosts.insert(0, post);
    } else if (kind == 'like') {
      final PulsePost? post = postById(_str(payload['postId']));
      if (post == null) return;
      final bool liked = _bool(payload['liked'], true);
      post.likes += liked ? 1 : -1;
      if (post.likes < 0) post.likes = 0;
      if (liked && post.authorId == selfId && packet.senderId != selfId && packet.senderId != identity.id) {
        _pushActivity(
          type: 'reaction',
          category: 'social',
          title: 'New like on your pulse',
          body: '${packet.senderName} liked your pulse.',
          postId: post.id,
        );
      }
    } else if (kind == 'comment') {
      final PulsePost? post = postById(_str(payload['postId']));
      final String text = _str(payload['text']).trim();
      if (post == null || text.isEmpty) return;
      if (post.comments.any((PulseComment c) => c.id == 'pc-${packet.id}')) return;
      post.comments.add(
        PulseComment(
          id: 'pc-${packet.id}',
          author: packet.senderName,
          text: text,
          createdAt: DateTime.fromMillisecondsSinceEpoch(packet.timestamp),
        ),
      );
      if (post.authorId == selfId && packet.senderId != selfId && packet.senderId != identity.id) {
        final String preview = text.length > 80 ? '${text.substring(0, 80)}…' : text;
        _pushActivity(
          type: 'comment',
          category: 'social',
          title: '${packet.senderName} commented on your pulse',
          body: preview,
          postId: post.id,
        );
      }
    } else if (kind == 'boost') {
      final PulsePost? post = postById(_str(payload['postId']));
      if (post == null) return;
      post.relays += 1;
    }
  }

  void _handleCirclePacket(MeshPacket packet, String transport) {
    final Map<String, dynamic> payload = packet.payload;
    if (_str(payload['kind'], 'message') != 'message') return;
    final String text = _str(payload['text']).trim();
    final String mediaUrl = _pimpoCleanMediaUrl(payload['mediaUrl']).isNotEmpty
        ? _pimpoCleanMediaUrl(payload['mediaUrl'])
        : _pimpoCleanMediaUrl(payload['imageUrl']);
    final String audioUrl = _pimpoCleanMediaUrl(payload['audioUrl']);
    final String legacyPhoto = _str(payload['photoBase64']).trim();
    final String legacyAudio = _str(payload['audioBase64']).trim();
    final String pMsgTypeRaw = _str(payload['msgType']).trim();
    final String pMsgType = pMsgTypeRaw.isEmpty ? 'text' : pMsgTypeRaw;
    final Map<String, dynamic>? pMeta = _v1MapOrNull(payload['metaJson']);
    final String pReplyTo = _str(payload['replyToId']).trim();
    final String pReplyPreview = _str(payload['replyPreview']).trim();
    if (text.isEmpty &&
        mediaUrl.isEmpty &&
        audioUrl.isEmpty &&
        legacyPhoto.isEmpty &&
        legacyAudio.isEmpty &&
        pMsgType == 'text' &&
        (pMeta == null || pMeta.isEmpty)) {
      return;
    }
    final bool direct = _bool(payload['direct'], false);
    final bool broadcast = _bool(payload['broadcast'], false);
    CircleThread? thread;
    if (direct) {
      for (final CircleThread t in threads) {
        if (t.kind == CircleKind.direct && t.peerId == packet.senderId) {
          thread = t;
          break;
        }
      }
      thread ??= _ensureDirectThread(
        packet.senderId,
        packet.senderName,
        shortTransportLabel(transport),
        0.6,
      );
    } else {
      thread = threadById(_str(payload['threadId']));
      thread ??= broadcast ? threadById('bc-alerts') : threadById('room-community');
    }
    if (thread == null) return;
    final String id = 'msg-${packet.id}';
    if (thread.messages.any((CircleMessage m) => m.id == id)) return;
    final Uint8List? photoBytes = _pimpoDecodeBase64(legacyPhoto);
    if (photoBytes != null) MediaStorageService.saveMediaBytes(id, photoBytes, ext: 'jpg');
    final String cleanAudioExt = _str(payload['audioExt'], 'm4a').replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toLowerCase();
    final String audioExt = cleanAudioExt.isEmpty ? 'm4a' : cleanAudioExt;
    final Uint8List? audioBytes = _pimpoDecodeBase64(legacyAudio);
    if (audioBytes != null) MediaStorageService.saveMediaBytes(id, audioBytes, ext: audioExt);
    final int? selfDestruct = _intOrNull(payload['selfDestructSeconds']);
    final DateTime receivedAt = DateTime.fromMillisecondsSinceEpoch(packet.timestamp);
    thread.messages.add(
      CircleMessage(
        id: id,
        senderId: packet.senderId,
        senderName: packet.senderName,
        text: text.isEmpty
            ? (audioUrl.isNotEmpty || audioBytes != null
                ? 'Voice note'
                : (mediaUrl.isNotEmpty || photoBytes != null
                    ? 'Photo'
                    : (pMsgType == 'dedication' ? 'Dedicated a song' : 'Message')))
            : text,
        createdAt: receivedAt,
        mine: false,
        voiceSeconds: _intOrNull(payload['voiceSeconds']),
        delivery: DeliveryState.relayed,
        hops: packet.hops + 1,
        selfDestructSeconds: selfDestruct,
        expiresAt: selfDestruct == null ? null : DateTime.now().add(Duration(seconds: selfDestruct)),
        mediaUrl: mediaUrl.isEmpty ? null : mediaUrl,
        audioUrl: audioUrl.isEmpty ? null : audioUrl,
        audioDurationMs: _intOrNull(payload['audioDurationMs']),
        msgType: pMsgType,
        metaJson: pMeta,
        replyToId: pReplyTo.isEmpty ? null : pReplyTo,
        replyPreview: pReplyPreview.isEmpty ? null : pReplyPreview,
      ),
    );
    if (packet.senderId != selfId && packet.senderId != identity.id &&
        (mediaUrl.isNotEmpty || photoBytes != null)) {
      unawaited(_maybeAutoSaveIncomingPhoto(
        id,
        mediaUrl: mediaUrl.isEmpty ? null : mediaUrl,
        bytes: photoBytes,
      ));
    }
    final CircleThread? active = activeThreadForTab(circleTab);
    if (active == null || active.id != thread.id) thread.unread += 1;
    if (packet.senderId != selfId && packet.senderId != identity.id) {
      final String preview = text.length > 80 ? '${text.substring(0, 80)}…' : text;
      _pushActivity(
        type: 'message',
        category: 'messages',
        title: 'New message from ${packet.senderName}',
        body: preview,
        profileId: packet.senderId,
        threadId: thread.id,
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Huddles
  // ---------------------------------------------------------------------------

  HuddleRoom get activeHuddle {
    final int index = selectedHuddleIndex.clamp(0, math.max(0, huddleRooms.length - 1)).toInt();
    return huddleRooms[index];
  }

  List<HuddleLine> get activeTranscript => huddleTranscripts[activeHuddle.id] ?? const <HuddleLine>[];

  HuddleSpeaker get activeHuddleSpeaker {
    final HuddleRoom room = activeHuddle;
    final int speakable = math.max(1, room.speakers.length - 1);
    final int index = (_huddleSpeakerIndex[room.id] ?? 0).clamp(0, speakable - 1).toInt();
    return room.speakers[index];
  }

  void selectHuddle(int index) {
    if (index < 0 || index >= huddleRooms.length || index == selectedHuddleIndex) return;
    selectedHuddleIndex = index;
    _notify();
  }

  void setOpenMic(bool value) {
    if (openMic == value) return;
    openMic = value;
    final HuddleRoom room = activeHuddle;
    if (value) {
      unawaited(_sendHuddlePacket(room, 'mic', 'Open mic is live'));
      _huddleTurns[room.id] = (_huddleTurns[room.id] ?? 0) + 1;
    } else {
      unawaited(_sendHuddlePacket(room, 'mic', 'Open mic closed'));
    }
    _notify();
  }

  void rotateHuddleSpeaker(String roomId) {
    HuddleRoom? room;
    for (final HuddleRoom r in huddleRooms) {
      if (r.id == roomId) {
        room = r;
        break;
      }
    }
    if (room == null) return;
    final int speakable = math.max(1, room.speakers.length - 1);
    final int next = ((_huddleSpeakerIndex[room.id] ?? 0) + 1) % speakable;
    _huddleSpeakerIndex[room.id] = next;
    final int turn = _huddleTurns[room.id] ?? 0;
    _huddleTurns[room.id] = turn + 1;
    final HuddleSpeaker speaker = room.speakers[next];
    final String line = room.ambientLines[(turn + 4) % room.ambientLines.length];
    _addHuddleLine(room.id, speaker.name, line);
    _notify();
  }

  void _addHuddleLine(String roomId, String speaker, String text, {bool mine = false}) {
    final List<HuddleLine> lines = huddleTranscripts.putIfAbsent(roomId, () => <HuddleLine>[]);
    lines.add(
      HuddleLine(
        id: newMeshId('hl'),
        speaker: speaker,
        text: text,
        time: DateTime.now(),
        mine: mine,
      ),
    );
    if (lines.length > 36) lines.removeRange(0, lines.length - 36);
  }

  Future<void> _sendHuddlePacket(HuddleRoom room, String kind, String text, {int? seconds}) async {
    final MeshPacket packet = MeshPacket.create(
      type: PacketType.huddle,
      senderName: identity.name,
      senderId: identity.id,
      payload: <String, dynamic>{
        'kind': kind,
        'roomId': room.id,
        'roomName': room.name,
        'text': text,
        'seconds': seconds,
      },
    );
    final MeshSendResult result = await engine.sendPacket(packet);
    if (!_disposed && result.queued) {
      _registerDeliveryWaiter(packet.id, (int hops, String transport) {}, baseHops: 2, demoSeconds: 2);
    }
  }

  void addHuddleVoice(int seconds) {
    final HuddleRoom room = activeHuddle;
    final HuddleSpeaker speaker = activeHuddleSpeaker;
    _addHuddleLine(room.id, identity.name, '🎙 Voice note • ${seconds}s', mine: true);
    // Keep the floor moving to the next speaker after a push-to-talk turn.
    final int speakable = math.max(1, room.speakers.length - 1);
    _huddleSpeakerIndex[room.id] = (room.speakers.indexOf(speaker) + 1) % speakable;
    _notify();
    unawaited(_sendHuddlePacket(room, 'voice', 'Voice note • ${seconds}s', seconds: seconds));
  }

  void _handleHuddlePacket(MeshPacket packet, String transport) {
    final Map<String, dynamic> payload = packet.payload;
    final String kind = _str(payload['kind'], 'transcript');
    HuddleRoom? room;
    for (final HuddleRoom r in huddleRooms) {
      if (r.id == _str(payload['roomId'])) {
        room = r;
        break;
      }
    }
    room ??= activeHuddle;
    final int? seconds = _intOrNull(payload['seconds']);
    final String text = switch (kind) {
      'voice' => '🎙 Voice note • ${seconds ?? _intOrNull(payload['seconds']) ?? 4}s',
      'mic' => '🎙 Open mic • ${_str(payload['text'], 'speaking')}',
      _ => _str(payload['text'], 'Joined the huddle'),
    };
    _addHuddleLine(room.id, packet.senderName, text);
  }

  // ---------------------------------------------------------------------------
  // Swap
  // ---------------------------------------------------------------------------

  List<SwapListing> visibleSwaps() {
    switch (swapTab) {
      case 1:
        return swapListings.where((SwapListing l) => l.category == SwapCategory.tools).toList();
      case 2:
        return swapListings.where((SwapListing l) => l.category == SwapCategory.rides).toList();
      case 3:
        return swapListings.where((SwapListing l) => l.category == SwapCategory.produce).toList();
      case 4:
        return swapListings.where((SwapListing l) => l.mine).toList();
      default:
        return List<SwapListing>.of(swapListings);
    }
  }

  void setSwapTab(int index) {
    if (index < 0 || index > 4 || swapTab == index) return;
    swapTab = index;
    _notify();
  }

  SwapListing? swapListingById(String id) {
    for (final SwapListing listing in swapListings) {
      if (listing.id == id) return listing;
    }
    return null;
  }

  void connectInstantMatch() {
    if (instantMatchConnected) return;
    instantMatchConnected = true;
    SwapListing? target;
    for (final SwapListing listing in swapListings) {
      if (listing.id == 'swap-drill') {
        target = listing;
        break;
      }
    }
    target ??= swapListings.isEmpty ? null : swapListings.first;
    if (target != null) {
      _ensureDirectThread(
        target.ownerId,
        target.ownerName,
        target.ownerName == 'Zoya' ? 'LoRa IN865' : 'Wi-Fi Direct',
        target.distanceKm,
      );
      if (!target.requestedByMe) unawaited(requestSwap(target.id, direct: true));
    }
    _notify();
  }

  Future<void> requestSwap(String listingId, {bool direct = false}) async {
    final SwapListing? listing = swapListingById(listingId);
    if (listing == null || listing.mine || listing.requestedByMe) return;
    listing.requestedByMe = true;
    listing.requestState = DeliveryState.queued;
    listing.requestHops = 0;
    _persistSwaps();
    _notify();
    final String message = direct
        ? 'Instant match: let us connect via direct mesh for "${listing.title}".'
        : 'I would like to swap for "${listing.title}".'
            '${listing.lookingFor.isNotEmpty ? ' I can offer something matching: ${listing.lookingFor}.' : ''}';
    final MeshPacket packet = MeshPacket.create(
      type: PacketType.swap,
      senderName: identity.name,
      senderId: identity.id,
      payload: <String, dynamic>{
        'kind': 'request',
        'listingId': listing.id,
        'title': listing.title,
        'listingOwner': listing.ownerName,
        'message': message,
        'direct': direct,
      },
    );
    listing.packetId = packet.id;
    _persistSwaps();
    unawaited(SupabaseService.updateSwapStatus(listing.id, 'requested'));
    final MeshSendResult result = await engine.sendPacket(packet);
    if (_disposed) return;
    if (result.queued) {
      _registerDeliveryWaiter(
        packet.id,
        (int hops, String transport) {
          listing.requestState = DeliveryState.relayed;
          listing.requestHops = hops;
        },
        baseHops: 2,
        demoSeconds: 2,
      );
    } else {
      listing.requestState = DeliveryState.relayed;
      listing.requestHops = 1;
      _persistSwaps();
      _notify();
    }
  }

  Future<SwapListing?> createSwapListing({
    required String title,
    required String description,
    required SwapCategory category,
    required bool offer,
    String lookingFor = '',
    String location = 'Riverside',
  }) async {
    final String cleanTitle = title.trim();
    final String cleanDesc = description.trim();
    if (cleanTitle.isEmpty) return null;
    final DateTime now = DateTime.now();
    final String cleanLooking = lookingFor.trim();
    final String cleanLocation = location.trim().isEmpty ? 'Riverside' : location.trim();
    final MeshPacket packet = MeshPacket.create(
      type: PacketType.swap,
      senderName: identity.name,
      senderId: identity.id,
      payload: <String, dynamic>{
        'kind': 'listing',
        'title': cleanTitle,
        'description': cleanDesc.isEmpty ? 'Shared by ${identity.name} on the mesh.' : cleanDesc,
        'category': category.name,
        'offer': offer,
        'lookingFor': cleanLooking,
        'location': cleanLocation,
      },
    );
    final SwapListing listing = SwapListing(
      id: 'swap-${packet.id}',
      title: cleanTitle,
      description: cleanDesc.isEmpty ? 'Shared by ${identity.name} on the mesh.' : cleanDesc,
      ownerName: identity.name,
      ownerId: selfId,
      category: category,
      distanceKm: 0.0,
      createdAt: now,
      offer: offer,
      lookingFor: cleanLooking,
      location: cleanLocation,
      mine: true,
      delivery: DeliveryState.queued,
      deliveryHops: 0,
      packetId: packet.id,
    );
    swapListings.insert(0, listing);
    swapTab = 0;
    _persistSwaps();
    _notify();
    unawaited(
      SupabaseService.insertSwap(
        id: listing.id,
        ownerId: selfId,
        ownerName: identity.name,
        category: category.name,
        title: listing.title,
        description: listing.description,
        lookingFor: listing.lookingFor,
        location: listing.location,
        status: 'open',
        createdAt: now,
      ),
    );
    final MeshSendResult result = await engine.sendPacket(packet);
    if (_disposed) return listing;
    if (result.queued) {
      _registerDeliveryWaiter(
        packet.id,
        (int hops, String transport) {
          listing.delivery = DeliveryState.relayed;
          listing.deliveryHops = hops;
        },
        baseHops: 2,
        demoSeconds: 2,
      );
    } else {
      listing.delivery = DeliveryState.relayed;
      listing.deliveryHops = 1;
      _persistSwaps();
      _notify();
    }
    return listing;
  }

  void _handleSwapPacket(MeshPacket packet, String transport) {
    final Map<String, dynamic> payload = packet.payload;
    final String kind = _str(payload['kind'], 'listing');
    if (kind == 'listing') {
      final String id = 'swap-${packet.id}';
      if (swapListingById(id) != null) return;
      final bool offer = _bool(payload['offer'], true);
      swapListings.add(
        SwapListing(
          id: id,
          title: _str(payload['title'], 'Mesh swap'),
          description: _str(payload['description'], ''),
          ownerName: packet.senderName,
          ownerId: packet.senderId,
          category: _swapCategoryOr(payload['category'], SwapCategory.tools),
          distanceKm: 0.7,
          createdAt: DateTime.fromMillisecondsSinceEpoch(packet.timestamp),
          offer: offer,
          lookingFor: _str(payload['lookingFor']),
          location: _str(payload['location'], 'Nearby'),
          mine: false,
          delivery: DeliveryState.relayed,
          deliveryHops: packet.hops + 1,
          packetId: packet.id,
        ),
      );
    } else if (kind == 'request') {
      final String listingId = _str(payload['listingId']);
      final String message = _str(payload['message'], 'Wants to connect about your swap.');
      final String owner = _str(payload['listingOwner']);
      final SwapListing? listing = swapListingById(listingId);
      if (owner.isNotEmpty && owner != identity.name) return;
      incomingSwapRequests[listingId] = '${packet.senderName}: $message';
      if (listing != null) {
        _ensureDirectThread(
          packet.senderId,
          packet.senderName,
          shortTransportLabel(transport),
          listing.distanceKm,
        );
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Agent (pimp.bot) — local rules engine, drafts never leave without approval.
  // ---------------------------------------------------------------------------

  void sendAgentMessage(String raw) {
    final String prompt = raw.trim();
    if (prompt.isEmpty) return;
    agentMessages.add(
      AgentMessage(id: newMeshId('am'), text: prompt, isUser: true, time: DateTime.now()),
    );
    agentThinking = true;
    final int seq = ++_agentSeq;
    _agentTimer?.cancel();
    _notify();
    _agentTimer = Timer(const Duration(milliseconds: 720), () {
      if (_disposed) return;
      unawaited(_replyToAgent(prompt, seq));
    });
  }

  void runAgentQuickAction(String label) {
    final String prompt = switch (label) {
      'Water nearby' => 'Where can I find drinking water nearby right now?',
      'Power status' => 'Which areas have power or charging points right now?',
      'Find a ride' => 'I need a ride to Sector 9 at 6 PM',
      'Draft a request' => 'Ask Community Square if anyone has a spare USB-C charger',
      _ => label,
    };
    sendAgentMessage(prompt);
  }

  Future<void> _replyToAgent(String prompt, int seq) async {
    String channel = 'Community Square';
    String threadId = 'room-community';
    final String lower = prompt.toLowerCase();
    if (lower.contains('broadcast') || lower.contains('alerts')) {
      channel = 'Riverside Alerts';
      threadId = 'bc-alerts';
    } else if (lower.contains('neighbor') || lower.contains('neighbour')) {
      channel = 'Riverside Neighbors';
      threadId = 'room-relief';
    }
    final String localReply = _localAgentAnswer(prompt);
    String reply = localReply;
    // Optional local Ollama on Linux; Android and offline hosts fall back silently.
    final String? aiReply = await _askOllama(prompt, localReply);
    if (_disposed || seq != _agentSeq) return;
    if (aiReply != null && aiReply.trim().isNotEmpty) {
      reply = aiReply.trim();
    }
    String? draftId;
    if (_wantsDraft(prompt)) {
      final AgentDraft draft = _createDraft(
        channel: channel,
        threadId: threadId,
        text: _draftTextFromPrompt(prompt),
      );
      draftId = draft.id;
      reply = '$reply\n\nI drafted a message for $channel. Nothing leaves this device until you tap Approve & Send.';
    }
    agentThinking = false;
    agentMessages.add(
      AgentMessage(
        id: newMeshId('am'),
        text: reply,
        isUser: false,
        time: DateTime.now(),
        draftId: draftId,
      ),
    );
    _notify();
  }

  Future<String?> _askOllama(String prompt, String localAnswer) async {
    if (!Platform.isLinux) return null;
    final HttpClient client = HttpClient()..connectionTimeout = const Duration(milliseconds: 350);
    try {
      if (!_ollamaChecked) {
        _ollamaChecked = true;
        final HttpClientRequest tagRequest = await client
            .getUrl(Uri.parse('http://127.0.0.1:11434/api/tags'))
            .timeout(const Duration(milliseconds: 450));
        final HttpClientResponse tagResponse =
            await tagRequest.close().timeout(const Duration(milliseconds: 450));
        if (tagResponse.statusCode == 200) {
          final String tagBody = await tagResponse.transform(utf8.decoder).join().timeout(
                const Duration(milliseconds: 450),
              );
          final Object? decoded = jsonDecode(tagBody);
          if (decoded is Map && decoded['models'] is List) {
            final List<dynamic> models = decoded['models'] as List<dynamic>;
            if (models.isNotEmpty && models.first is Map) {
              _ollamaModel = _str((models.first as Map)['name']);
            }
          }
        } else {
          await tagResponse.drain<void>();
        }
        ollamaAvailable = _ollamaModel != null && _ollamaModel!.isNotEmpty;
      }
      if (!ollamaAvailable || _ollamaModel == null) return null;
      final HttpClientRequest genRequest = await client
          .postUrl(Uri.parse('http://127.0.0.1:11434/api/generate'))
          .timeout(const Duration(milliseconds: 450));
      genRequest.headers.contentType = ContentType.json;
      genRequest.write(
        jsonEncode(<String, dynamic>{
          'model': _ollamaModel,
          'prompt':
              'You are pimp.bot, an offline neighbourhood mesh assistant. Reply in at most 70 words using only this local mesh state. If state lacks the answer, say so briefly.\n\nLocal state summary: $localAnswer\n\nUser: $prompt\nAssistant:',
          'stream': false,
          'options': <String, dynamic>{'temperature': 0.4, 'num_predict': 140},
        }),
      );
      final HttpClientResponse genResponse =
          await genRequest.close().timeout(const Duration(seconds: 3));
      final String genBody = await genResponse.transform(utf8.decoder).join().timeout(
            const Duration(seconds: 3),
          );
      if (genResponse.statusCode != 200) return null;
      final Object? genDecoded = jsonDecode(genBody);
      if (genDecoded is Map) return _str(genDecoded['response']);
      return null;
    } catch (_) {
      ollamaAvailable = false;
      return null;
    } finally {
      client.close(force: true);
    }
  }

  bool _wantsDraft(String prompt) {
    final String l = prompt.toLowerCase().trim();
    if (l.startsWith('where ') || l.startsWith('which ') || l.startsWith('what ') || l.startsWith('who ') || l.startsWith('how ')) {
      return false;
    }
    const List<String> keys = <String>[
      'i need',
      'i am looking',
      "i'm looking",
      'looking for',
      'ask ',
      'tell ',
      'draft',
      'post ',
      'anyone have',
      'does anyone',
      'can someone',
      'request',
      'spare',
    ];
    return keys.any(l.contains);
  }

  String _localAgentAnswer(String prompt) {
    final String l = prompt.toLowerCase();
    final List<String> tokens = l
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((String t) => t.length > 3 && !<String>{'what', 'where', 'which', 'there', 'right', 'about', 'near', 'nearby', 'find', 'want', 'need', 'have', 'does', 'anyone'}.contains(t))
        .toList();
    if (l.contains('sos') || l.contains('emergency') || l.contains('medical') || l.contains('injured') || l.contains('alert')) {
      final List<SosLogEntry> alerts = activeAlertLogs;
      if (alerts.isNotEmpty) {
        return 'Active local alert${alerts.length == 1 ? '' : 's'} (${alerts.length}): ${alerts.take(2).map((SosLogEntry e) => '${e.sender} — ${e.message}').join(' • ')}. If this is urgent, hold the SOS button for 3 seconds.';
      }
      return 'No active local alerts right now. If this is urgent, hold the SOS button for 3 seconds — SOS uses TTL 7 and priority-floods every transport.';
    }
    if (l.contains('briefing') || l.contains('digest') || l.contains('summary') || l.contains('today')) {
      return buildDailyBriefing().map((BriefingLine b) => '• ${b.title}: ${b.detail}').join('\n');
    }
    if (l.contains('poll') || l.contains('vote')) {
      final List<PulsePost> polls = activePollPosts;
      if (polls.isEmpty) return 'No live polls on Pulse yet. Toggle Add Poll in the Pulse composer to start one.';
      return polls.take(2).map((PulsePost p) {
        final PulsePoll poll = p.poll!;
        int lead = 0;
        for (int i = 1; i < poll.votes.length; i++) {
          if (poll.votes[i] > poll.votes[lead]) lead = i;
        }
        final int total = poll.totalVotes;
        final int pct = total == 0 ? 0 : (poll.votes[lead] * 100 / total).round();
        return 'Live poll by ${p.authorName}: ${p.text} — ${poll.options[lead]} leads $pct% ($total vote${total == 1 ? '' : 's'}).';
      }).join('\n');
    }
    if (l.contains('active nearby') ||
        l.contains('nearby user') ||
        l.contains('nearby neighbour') ||
        l.contains('who is nearby') ||
        l.contains("who's nearby") ||
        l.contains('online now') ||
        l.contains('active user') ||
        l.contains('who is online')) {
      final List<UserProfile> users = nearbyActiveUsers;
      if (users.isEmpty) return 'No neighbours active in the last 24h yet. Check Radar as people come online.';
      final String names = users.take(4).map((UserProfile u) {
        final double? d = _profileDistanceKm(u);
        final String label = u.handle.isEmpty ? u.displayName : '@${u.handle}';
        return d == null ? label : '$label (${d.toStringAsFixed(1)} km)';
      }).join(', ');
      return '${users.length} neighbours active in the last 24h: $names.';
    }
    if (l.contains('top') || l.contains('trending') || l.contains('pulse') || l.contains('update') || l.contains('feed')) {
      final PulsePost? top = topReactedPost;
      if (top != null) {
        return 'Top Pulse right now: ${top.authorName} — ${top.text} (${top.likes} likes, ${top.totalReactions} reactions, ${top.comments.length} replies).';
      }
    }
    for (final PulsePost post in pulsePosts) {
      final String haystack = '${post.text} ${post.location} ${post.authorName} ${post.authorHandle}'.toLowerCase();
      if (tokens.any(haystack.contains)) {
        return 'From ${post.authorName} on Pulse (${pimpoTimeAgo(post.createdAt)}): ${post.text}';
      }
    }
    final List<SwapListing> swaps = openSwaps;
    for (final SwapListing listing in swaps) {
      final String haystack =
          '${listing.title} ${listing.description} ${listing.lookingFor} ${listing.category.label} ${listing.ownerName}'.toLowerCase();
      if (tokens.any(haystack.contains)) {
        final double? ownerDistance = _profileDistanceOfOwner(listing.ownerId);
        final double km = ownerDistance ?? listing.distanceKm;
        return 'Swap match: ${listing.title} by ${listing.ownerName}, ${km.toStringAsFixed(1)} km away at ${listing.location}.';
      }
    }
    if (l.contains('swap') || l.contains('trade') || l.contains('lend')) {
      if (swaps.isEmpty) return 'No open swaps right now. Post one in Swap to offer or request something nearby.';
      return 'Open swaps: ${swaps.take(3).map((SwapListing s) => '${s.title} (${s.ownerName}, ${s.distanceKm.toStringAsFixed(1)} km)').join(' • ')}.';
    }
    if (l.contains('water') || l.contains('tanker') || l.contains('drink')) {
      return 'No live water update matched right now. Check Pulse or ask in Community Square.';
    }
    if (l.contains('power') || l.contains('charging') || l.contains('electric') || l.contains('light')) {
      return 'No live power update matched right now. Check Pulse or ask in Community Square.';
    }
    if (l.contains('ride') || l.contains('sector 9') || l.contains('lift')) {
      return 'No live ride post matched right now. Check Swap for shared rides or ask in Community Square.';
    }
    if (l.contains('charger') || l.contains('usb')) {
      return 'No USB-C charger is listed live yet. Community Square is the right room to ask.';
    }
    if (l.contains('road') || l.contains('bridge') || l.contains('route')) {
      return 'No live road update matched right now. Check the Local Alerts room or Pulse for the latest.';
    }
    final PulsePost? top = topReactedPost;
    if (top != null) {
      return 'No exact live match. Top Pulse right now — ${top.authorName}: ${top.text}';
    }
    return 'Nothing live matched yet. I can prepare a post or message draft to ask neighbours.';
  }

  double? _profileDistanceOfOwner(String ownerId) {
    final UserProfile? profile = profiles[ownerId];
    if (profile == null) return null;
    return _profileDistanceKm(profile);
  }

  String _draftTextFromPrompt(String prompt) {
    final String lower = prompt.toLowerCase();
    if (lower.contains('charger') || lower.contains('usb-c')) {
      return 'Does anyone near Riverside Market have a spare USB-C charger? I can trade fresh tomatoes or help with a bike tune-up.';
    }
    if (lower.contains('ride') && lower.contains('sector 9')) {
      return 'I need a ride to Sector 9 around 6 PM. Happy to split fuel or help with errands in return.';
    }
    if (lower.contains('water')) {
      return 'Does anyone know where I can fill clean drinking water nearby? I can help carry containers for neighbours.';
    }
    if (lower.contains('power') || lower.contains('charging')) {
      return 'Is there a charging point open near Riverside? Our lane is still dark and I can share updates in return.';
    }
    String body = prompt.trim();
    const List<String> prefixes = <String>[
      'ask community square if ',
      'ask community square ',
      'ask riverside neighbors if ',
      'ask neighbors if ',
      'tell everyone ',
      'draft a request to ',
      'draft ',
      'post ',
      'ask ',
    ];
    for (final String prefix in prefixes) {
      if (body.toLowerCase().startsWith(prefix)) {
        body = body.substring(prefix.length).trim();
        break;
      }
    }
    if (body.isEmpty) body = prompt.trim();
    body = body[0].toUpperCase() + body.substring(1);
    if (!body.endsWith('?') && !body.endsWith('.') && !body.endsWith('!')) body = '$body.';
    return body;
  }

  AgentDraft _createDraft({required String channel, required String threadId, required String text}) {
    final String id = newMeshId('draft');
    final AgentDraft draft = AgentDraft(id: id, channel: channel, threadId: threadId, text: text);
    agentDrafts[id] = draft;
    return draft;
  }

  AgentDraft? draftById(String id) => agentDrafts[id];

  CircleThread? _ensureDraftThread(AgentDraft draft) {
    final CircleThread? directMatch = threadById(draft.threadId);
    if (directMatch != null) return directMatch;
    for (final CircleThread thread in threads) {
      if (thread.title == draft.channel) return thread;
    }
    for (final CircleThread thread in threads) {
      if (thread.kind == CircleKind.room) return thread;
    }
    return null;
  }

  void approveAgentDraft(String id) {
    final AgentDraft? draft = agentDrafts[id];
    if (draft == null || draft.status != AgentDraftStatus.pending) return;
    draft.status = AgentDraftStatus.sent;
    final CircleThread? thread = _ensureDraftThread(draft);
    final String targetThread = thread?.id ?? draft.threadId;
    unawaited(
      sendCircleMessage(targetThread, draft.text, viaAgent: true).then((CircleMessage? message) {
        if (_disposed) return;
        if (message != null) {
          draft.messageId = message.id;
          _notify();
        }
      }),
    );
    agentMessages.add(
      AgentMessage(
        id: newMeshId('am'),
        text: 'Sent to ${draft.channel} over the mesh. I will flag replies as they arrive.',
        isUser: false,
        time: DateTime.now(),
      ),
    );
    _notify();
  }

  void dismissAgentDraft(String id) {
    final AgentDraft? draft = agentDrafts[id];
    if (draft == null || draft.status != AgentDraftStatus.pending) return;
    draft.status = AgentDraftStatus.dismissed;
    _notify();
  }

  // ---------------------------------------------------------------------------
  // SOS — 3-second hold is enforced by the UI, controller floods priority TTL 7.
  // ---------------------------------------------------------------------------

  void _cancelSosTimers() {
    for (final Timer timer in _sosTimers) {
      timer.cancel();
    }
    _sosTimers.clear();
  }

  void _addSosLog(String sender, String message, String transport,
      {bool mine = false, bool demo = false, String? id}) {
    sosLogs.insert(
      0,
      SosLogEntry(
        id: id ?? newMeshId('soslog'),
        time: DateTime.now(),
        sender: sender,
        message: message,
        transport: shortTransportLabel(transport),
        mine: mine,
        demo: demo,
      ),
    );
    if (sosLogs.length > 40) sosLogs.removeRange(40, sosLogs.length);
    _persistSos();
  }

  Future<void> broadcastSos(SosCategory category, String rawNote) async {
    _cancelSosTimers();
    final DateTime now = DateTime.now();
    final String note = rawNote.trim();
    final String sosId = newMeshId('sos');
    activeSosCategory = category;
    sosActivatedAt = now;
    activeSosId = sosId;
    sosNote = note;
    _addSosLog(
      'You',
      '${category.label.toUpperCase()}${note.isEmpty ? '' : ' • $note'} — priority flood TTL 7',
      'Priority flood',
      mine: true,
      id: sosId,
    );
    _persistSos();
    _notify();
    unawaited(
      SupabaseService.insertSos(
        id: sosId,
        senderId: selfId,
        senderName: identity.name,
        category: category.name,
        note: note,
        active: true,
        createdAt: now,
      ),
    );
    final MeshPacket packet = MeshPacket.create(
      type: PacketType.sos,
      senderName: identity.name,
      senderId: identity.id,
      ttl: 7,
      payload: <String, dynamic>{
        'kind': 'sos',
        'category': category.name,
        'label': category.label,
        'prompt': category.prompt,
        'note': note,
      },
    );
    unawaited(engine.sendPacket(packet));
    final List<(double, String, String, String)> responders = <(double, String, String, String)>[
      (1.1, 'Meera Joshi', 'ACK — I see your SOS. Bringing the first-aid kit and water, 4 minutes away.', 'BLE'),
      (2.4, 'Dr. Ravi', 'ACK — Clinic desk alerted. If this is medical, stay where you are and keep the channel free.', 'LAN UDP'),
      (3.8, 'Neighborhood Watch', 'ACK — Relay 2 active. Priority flood pushed to 6 nodes.', 'TCP relay'),
      (5.2, 'Hilltop LoRa', 'ACK — Gateway received SOS over LoRa IN865. Forwarding to the valley watch.', 'LoRa IN865'),
      (6.7, 'Riverside Alerts', 'ACK — Broadcast desk notified. Relief team standing by.', 'Broadcast'),
    ];
    if (showDemo) {
      for (final (double delay, String sender, String message, String transport) in responders) {
        _sosTimers.add(
          Timer(Duration(milliseconds: (delay * 1000).round()), () {
            if (_disposed || activeSosCategory == null || !showDemo) return;
            _addSosLog(sender, message, transport, demo: true);
            _notify();
          }),
        );
      }
    }
  }

  void standDownSos() {
    if (activeSosCategory == null) return;
    _cancelSosTimers();
    final String? sosId = activeSosId;
    if (sosId != null) unawaited(SupabaseService.standDownSos(sosId));
    activeSosCategory = null;
    sosActivatedAt = null;
    activeSosId = null;
    sosNote = '';
    _addSosLog('You', 'Stand down — alert resolved or help has arrived.', 'Priority flood cleared', mine: true);
    _persistSos();
    _notify();
    final MeshPacket packet = MeshPacket.create(
      type: PacketType.sos,
      senderName: identity.name,
      senderId: identity.id,
      ttl: 7,
      payload: <String, dynamic>{'kind': 'stand_down'},
    );
    unawaited(engine.sendPacket(packet));
  }

  void _handleSosPacket(MeshPacket packet, String transport) {
    final Map<String, dynamic> payload = packet.payload;
    final String kind = _str(payload['kind'], 'sos');
    if (kind == 'stand_down') {
      _addSosLog(packet.senderName, 'Stood down their alert.', transport);
      return;
    }
    if (kind == 'ack') {
      _addSosLog(packet.senderName, 'ACK — ${_str(payload['text'], 'Received your SOS.')}', transport);
      return;
    }
    final String label = _str(payload['label'], 'SOS');
    final String note = _str(payload['note']);
    _addSosLog(
      packet.senderName,
      '${label.toUpperCase()}${note.isEmpty ? '' : ' — $note'}',
      transport,
    );
  }

  // ---------------------------------------------------------------------------
  // Radar + radio switches
  // ---------------------------------------------------------------------------

  bool get relayMode => engine.relayMode;
  set relayMode(bool value) {
    engine.setRelayMode(value);
    _notify();
  }

  bool get bleEnabled => engine.bleEnabled;
  set bleEnabled(bool value) {
    engine.setBleEnabled(value);
    _notify();
  }

  bool get wifiEnabled => engine.wifiEnabled;
  set wifiEnabled(bool value) {
    engine.setWifiEnabled(value);
    _notify();
  }

  bool get loraEnabled => engine.loraEnabled;
  set loraEnabled(bool value) {
    engine.setLoraEnabled(value);
    _notify();
  }

  List<MeshPeer> get _cloudRadarPeers {
    final DateTime now = DateTime.now();
    final List<MeshPeer> list = <MeshPeer>[];
    for (final UserProfile profile in profiles.values) {
      if (profile.id == selfId) continue;
      final DateTime? lastSeen = profile.lastSeen;
      if (lastSeen == null || now.difference(lastSeen) > const Duration(hours: 24)) continue;
      final double distance = _profileDistanceKm(profile) ?? _fallbackDistanceKm('user-${profile.id}');
      final String display = profile.displayName.trim().isEmpty
          ? (profile.handle.isEmpty ? 'Neighbour' : '@${profile.handle}')
          : profile.displayName.trim();
      list.add(
        MeshPeer(
          id: profile.id,
          name: display,
          transport: 'Cloud live',
          location: profile.area.isEmpty
              ? (profile.handle.isEmpty ? 'Nearby' : '@${profile.handle}')
              : profile.area,
          distanceKm: distance,
          angleRadians: _seedAngle(profile.id),
          signal: 86,
          relayDepth: 1,
          lastSeen: lastSeen,
          relaying: false,
          demo: false,
        ),
      );
    }
    int pulseCount = 0;
    for (final PulsePost post in pulsePosts) {
      if (pulseCount >= 12) break;
      if (now.difference(post.createdAt) > const Duration(hours: 24)) continue;
      final UserProfile? author = profiles[post.authorId];
      final double? real = post.authorId == selfId
          ? null
          : (author != null ? _profileDistanceKm(author) : null);
      final double distance = real ??
          _fallbackDistanceKm('pulse-${post.id}', min: post.authorId == selfId ? 0.2 : 0.5, max: post.authorId == selfId ? 0.4 : 2.2);
      list.add(
        MeshPeer(
          id: 'pulse:${post.id}',
          name: post.authorName,
          transport: 'Live Pulse',
          location: post.location.isEmpty ? 'Nearby' : post.location,
          distanceKm: distance,
          angleRadians: _seedAngle('pulse-${post.id}'),
          signal: 82,
          relayDepth: 1,
          lastSeen: post.createdAt,
          relaying: false,
          demo: false,
        ),
      );
      pulseCount += 1;
    }
    int swapCount = 0;
    for (final SwapListing listing in openSwaps) {
      if (swapCount >= 12) break;
      if (listing.mine) continue;
      final UserProfile? owner = profiles[listing.ownerId];
      final double? real = owner != null ? _profileDistanceKm(owner) : null;
      final double distance = real ??
          (listing.distanceKm > 0
              ? listing.distanceKm
              : _fallbackDistanceKm('swap-${listing.id}'));
      list.add(
        MeshPeer(
          id: 'swap:${listing.id}',
          name: listing.title,
          transport: 'Open Swap',
          location: listing.location.isEmpty ? 'Nearby' : listing.location,
          distanceKm: distance,
          angleRadians: _seedAngle('swap-${listing.id}'),
          signal: 78,
          relayDepth: 1,
          lastSeen: listing.createdAt,
          relaying: false,
          demo: false,
        ),
      );
      swapCount += 1;
    }
    return list;
  }

  List<MeshPeer> get allPeers {
    final Map<String, MeshPeer> merged = <String, MeshPeer>{};
    if (showDemo) {
      for (final MeshPeer peer in demoPeers) {
        merged[peer.id] = peer;
      }
    }
    for (final MeshPeer peer in _cloudRadarPeers) {
      merged[peer.id] = peer;
    }
    for (final MeshPeer peer in engine.peers) {
      merged[peer.id] = peer;
    }
    final List<MeshPeer> list = merged.values.toList()
      ..sort((MeshPeer a, MeshPeer b) => a.distanceKm.compareTo(b.distanceKm));
    return list;
  }

  UserProfile? liveProfileForPeer(MeshPeer peer) {
    if (peer.transport != 'Cloud live') return null;
    final UserProfile? profile = profiles[peer.id];
    if (profile == null || profile.id == selfId) return null;
    return profile;
  }

  bool isUserOnline(String userId) {
    if (userId.isEmpty) return false;
    if (userId == selfId) return true;
    final UserProfile? profile = profiles[userId];
    final DateTime? lastSeen = profile?.lastSeen;
    if (lastSeen == null) return false;
    return DateTime.now().difference(lastSeen) <= const Duration(minutes: 5);
  }

  PulsePost? pulseForRadarPeer(MeshPeer peer) {
    if (!peer.id.startsWith('pulse:')) return null;
    return postById(peer.id.substring(6));
  }

  SwapListing? swapForRadarPeer(MeshPeer peer) {
    if (!peer.id.startsWith('swap:')) return null;
    return swapListingById(peer.id.substring(5));
  }

  double? distanceToProfile(UserProfile profile) => _profileDistanceKm(profile);

  MeshPeer? peerById(String id) {
    for (final MeshPeer peer in allPeers) {
      if (peer.id == id) return peer;
    }
    return null;
  }

  int get activeNodeCount => allPeers.length;

  double get meshRangeKm {
    double range = 0;
    for (final MeshPeer peer in allPeers) {
      if (peer.distanceKm > range) range = peer.distanceKm;
    }
    return range;
  }

  String get rangeLabel => meshRangeKm <= 0 ? '0 km' : '${meshRangeKm.toStringAsFixed(1)} km';

  int get relayMaxHops {
    int hops = 1;
    for (final MeshPeer peer in allPeers) {
      if (peer.relayDepth > hops) hops = peer.relayDepth;
    }
    return hops;
  }

  int get queuedDtnCount => engine.queuedCount;
  int get seenPacketCount => engine.seenCount;
  bool get lanActive => engine.lanActive;
  bool get nearbyActive => engine.nearbyActive;
  String get engineTransportLabel => engine.transportLabel;
  String? get internetBroker => engine.internetBroker;

  Future<int> pingMesh() async {
    final int realPeers = await engine.pingMesh();
    if (!_disposed) _notify();
    return realPeers;
  }

  Future<void> pingPeer(MeshPeer peer) async {
    if (peer.demo ||
        peer.transport.startsWith('Cloud') ||
        peer.transport.startsWith('Live') ||
        peer.transport.startsWith('Open')) {
      await Future<void>.delayed(const Duration(milliseconds: 380));
      if (!_disposed) _notify();
      return;
    }
    final MeshPacket packet = MeshPacket.create(
      type: PacketType.pulse,
      senderName: identity.name,
      senderId: identity.id,
      payload: <String, dynamic>{'kind': 'ping', 'targetId': peer.id, 'targetName': peer.name},
    );
    MeshPeer? target;
    for (final MeshPeer candidate in engine.peers) {
      if (candidate.id == peer.id) {
        target = candidate;
        break;
      }
    }
    await engine.sendPacket(packet, targetPeer: target);
    if (!_disposed) _notify();
  }
}

/// Quick action labels rendered as chips on the Agent screen.
const List<String> kAgentQuickActions = <String>[
  'Water nearby',
  'Power status',
  'Find a ride',
  'Draft a request',
];

/// Normalises transport names coming from packets or peers into short labels.
String shortTransportLabel(String raw) {
  final String lower = raw.toLowerCase();
  if (lower.contains('lora')) return 'LoRa IN865';
  if (lower.contains('wi-fi direct')) return 'Wi-Fi Direct';
  if (lower.contains('ble') || lower.contains('bluetooth')) return 'BLE';
  if (lower.contains('lan') || lower.contains('udp')) return 'LAN UDP';
  if (lower.contains('tcp')) return 'TCP relay';
  if (lower.contains('priority') || lower.contains('broadcast')) return raw.trim();
  if (lower.contains('nearby')) return 'Nearby';
  return raw.trim().isEmpty ? 'Mesh' : raw.trim();
}

String pimpoTimeAgo(DateTime time) {
  final Duration diff = DateTime.now().difference(time);
  if (diff.inSeconds < 10) return 'just now';
  if (diff.inSeconds < 60) return '${diff.inSeconds}s ago';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  return '${diff.inDays}d ago';
}

String pimpoFormatDistanceKm(double km) {
  if (km < 1.0) {
    final int meters = (km * 1000).round();
    if (meters < 1000) return '$meters m';
  }
  return '${km.toStringAsFixed(1)} km';
}

double haversineKm(double lat1, double lng1, double lat2, double lng2) {
  const double earthRadiusKm = 6371.0;
  final double dLat = (lat2 - lat1) * math.pi / 180.0;
  final double dLng = (lng2 - lng1) * math.pi / 180.0;
  final double a = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(lat1 * math.pi / 180.0) *
          math.cos(lat2 * math.pi / 180.0) *
          math.sin(dLng / 2) *
          math.sin(dLng / 2);
  final double c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  return earthRadiusKm * c;
}

String _str(Object? value, [String fallback = '']) => value == null ? fallback : value.toString();

int? _intOrNull(Object? value) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

double? _doubleOrNull(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '');
}

bool _bool(Object? value, [bool fallback = false]) {
  if (value is bool) return value;
  if (value == 'true') return true;
  if (value == 'false') return false;
  return fallback;
}

/// v0.9.5: `radar_visible` is visible unless explicitly false / "false".
bool _radarVisibleFlag(Object? value, {required bool fallback}) {
  if (value == null) return true;
  if (value is bool) return value;
  if (value is num) return value != 0;
  final String raw = value.toString().trim().toLowerCase();
  if (raw.isEmpty || raw == 'null') return true;
  if (raw == 'false' || raw == '0' || raw == 'no' || raw == 'off') return false;
  if (raw == 'true' || raw == '1' || raw == 'yes' || raw == 'on') return true;
  return fallback;
}

List<String> _parseInterestsList(Object? raw) {
  final List<String> items = <String>[];
  void add(String value) {
    final String clean = value.trim();
    if (clean.isEmpty) return;
    if (!items.any((String item) => item.toLowerCase() == clean.toLowerCase())) items.add(clean);
  }

  if (raw is List) {
    for (final Object? item in raw) {
      add(item?.toString() ?? '');
    }
  } else if (raw != null) {
    for (final String part in raw.toString().split(RegExp(r'[,\n;]'))) {
      add(part);
    }
  }
  return items.take(12).toList();
}

String _interestsToDb(List<String> interests) =>
    interests.map((String item) => item.trim()).where((String item) => item.isNotEmpty).join(', ');

SwapCategory _swapCategoryOr(Object? value, SwapCategory fallback) {
  final String? name = value?.toString();
  for (final SwapCategory category in SwapCategory.values) {
    if (category.name == name) return category;
  }
  return fallback;
}

