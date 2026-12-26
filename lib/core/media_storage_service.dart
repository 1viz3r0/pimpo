import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'supabase_service.dart';

/// Central media pipeline: Supabase Storage (`pimpo-media`) uploads, local
/// file-backed cache in `documents/pimpo_cache`, legacy cache migration, and
/// manually consented MediaStore gallery auto-save.
class MediaStorageService {
  MediaStorageService._();

  static const MethodChannel _galleryChannel =
      MethodChannel('com.pimpo.app/media_saver');
  static const String _prefsAutoSaveIds = 'pimpo_autosave_ids_v1';

  static const List<String> _legacyFeedKeys = <String>[
    'pimpo_activity_v1',
    'pimpo_pulse_v1',
    'pimpo_stories_v1',
    'pimpo_vibe_notes_v1',
    'pimpo_hangout_drops_v1',
    'pimpo_swaps_v1',
    'pimpo_sos_v1',
  ];
  static const List<String> _legacyChatKeys = <String>[
    'pimpo_circles_v1',
    'pimpo_outbox_v1',
  ];

  static late Directory _cacheDir;
  static late Directory _mediaDir;
  static Map<String, dynamic> _feed = <String, dynamic>{};
  static Map<String, dynamic> _chats = <String, dynamic>{};
  static Set<String> _autoSaveIds = <String>{};
  static SharedPreferences? _prefs;
  static bool _ready = false;

  static bool get isReady => _ready;

  static File get feedFile => File('${_cacheDir.path}/feed.json');
  static File get chatsFile => File('${_cacheDir.path}/chats.json');

  static Future<void> init(SharedPreferences prefs) async {
    _prefs = prefs;
    _autoSaveIds = (prefs.getStringList(_prefsAutoSaveIds) ?? const <String>[]).toSet();
    try {
      final Directory docs = await getApplicationDocumentsDirectory();
      _cacheDir = Directory('${docs.path}/pimpo_cache');
      _mediaDir = Directory('${_cacheDir.path}/media');
      if (!await _cacheDir.exists()) await _cacheDir.create(recursive: true);
      if (!await _mediaDir.exists()) await _mediaDir.create(recursive: true);
      _ready = true;
    } catch (_) {
      final Directory fallback = Directory('${Directory.systemTemp.path}/pimpo_cache');
      _cacheDir = fallback;
      _mediaDir = Directory('${fallback.path}/media');
      try {
        if (!fallback.existsSync()) fallback.createSync(recursive: true);
        if (!_mediaDir.existsSync()) _mediaDir.createSync(recursive: true);
        _ready = true;
      } catch (_) {
        _ready = false;
      }
    }
    if (!_ready) return;

    _feed = _readJsonMap(feedFile);
    _chats = _readJsonMap(chatsFile);

    // Sanitize any previously cached files that still contain base64 blobs.
    final Object? cleanFeed = _sanitizeJson(_feed);
    if (cleanFeed is Map) _feed = Map<String, dynamic>.from(cleanFeed);
    final Object? cleanChats = _sanitizeJson(_chats);
    if (cleanChats is Map) _chats = Map<String, dynamic>.from(cleanChats);

    await _migrateLegacyPrefs(prefs);
    _writeJson(feedFile, _feed);
    _writeJson(chatsFile, _chats);
  }

  static Map<String, dynamic> _readJsonMap(File file) {
    try {
      if (!file.existsSync()) return <String, dynamic>{};
      final String raw = file.readAsStringSync();
      if (raw.trim().isEmpty) return <String, dynamic>{};
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return <String, dynamic>{};
  }

  static void _writeJson(File file, Map<String, dynamic> data) {
    if (!_ready) return;
    try {
      file.writeAsStringSync(jsonEncode(data), flush: false);
    } catch (_) {}
  }

  static Future<void> _migrateLegacyPrefs(SharedPreferences prefs) async {
    final bool hadLegacyFeed = _legacyFeedKeys.any((String k) => prefs.containsKey(k));
    for (final String key in _legacyFeedKeys) {
      final String? raw = prefs.getString(key);
      if (raw == null || raw.trim().isEmpty) continue;
      try {
        final Object? decoded = jsonDecode(raw);
        final Object? clean = _sanitizeJson(decoded);
        final String section = switch (key) {
          'pimpo_activity_v1' => 'activity',
          'pimpo_pulse_v1' => 'pulse',
          'pimpo_stories_v1' => 'stories',
          'pimpo_vibe_notes_v1' => 'vibeNotes',
          'pimpo_hangout_drops_v1' => 'hangoutDrops',
          'pimpo_swaps_v1' => 'swaps',
          'pimpo_sos_v1' => 'sos',
          _ => '',
        };
        if (section.isNotEmpty && !_feed.containsKey(section)) _feed[section] = clean;
        await prefs.remove(key);
      } catch (_) {
        await prefs.remove(key);
      }
    }
    for (final String key in _legacyChatKeys) {
      final String? raw = prefs.getString(key);
      if (raw == null || raw.trim().isEmpty) continue;
      try {
        final Object? decoded = jsonDecode(raw);
        final Object? clean = _sanitizeJson(decoded);
        final String section = key == 'pimpo_circles_v1' ? 'threads' : 'outbox';
        if (!_chats.containsKey(section)) _chats[section] = clean;
        await prefs.remove(key);
      } catch (_) {
        await prefs.remove(key);
      }
    }
    // Profile pref is tiny, but legacy avatars could be embedded as base64.
    final String? rawProfile = prefs.getString('pimpo_profile_v1');
    if (rawProfile != null && rawProfile.isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(rawProfile);
        if (decoded is Map) {
          final Object? clean = _sanitizeJson(decoded);
          if (clean is Map) {
            await prefs.setString('pimpo_profile_v1', jsonEncode(clean));
          }
        }
      } catch (_) {}
    }
    if (hadLegacyFeed) _writeJson(feedFile, _feed);
  }

  /// Extracts legacy base64 blobs into deterministic local media files and
  /// removes them from the JSON structure so they never touch disk/prefs/json.
  static Object? _sanitizeJson(Object? value, {String fallbackId = ''}) {
    if (value is List) {
      return value.map((Object? item) => _sanitizeJson(item, fallbackId: fallbackId)).toList();
    }
    if (value is Map) {
      final String? id = value['id']?.toString();
      final String ownId = (id != null && id.trim().isNotEmpty) ? id.trim() : fallbackId;
      final Map<String, dynamic> out = <String, dynamic>{};
      for (final MapEntry<Object?, Object?> entry in value.entries) {
        final String key = entry.key.toString();
        final Object? v = entry.value;
        if (key == 'photoBase64' || key == 'imageBase64' || key == 'photo_base64') {
          _extractBase64(v, ownId, ext: 'jpg', avatar: false);
          continue;
        }
        if (key == 'avatarBase64' || key == 'avatar_base64') {
          _extractBase64(v, ownId, ext: 'jpg', avatar: true);
          continue;
        }
        if (key == 'audioBase64' || key == 'audio_base64') {
          _extractBase64(v, ownId, ext: 'm4a', avatar: false, audio: true);
          continue;
        }
        out[key] = _sanitizeJson(v, fallbackId: ownId);
      }
      return out;
    }
    return value;
  }

  static void _extractBase64(
    Object? raw,
    String id, {
    required String ext,
    required bool avatar,
    bool audio = false,
  }) {
    final String encoded = raw?.toString().trim() ?? '';
    if (encoded.isEmpty || !_ready) return;
    try {
      final List<int> decoded = base64Decode(encoded);
      if (decoded.isEmpty) return;
      final String cleanId = id.isEmpty
          ? 'legacy_${encoded.hashCode.abs()}'
          : sanitizeId(id);
      final String fileName = avatar ? 'avatar_$cleanId' : cleanId;
      final File file = mediaFile(fileName, ext: audio ? 'm4a' : ext);
      if (!file.existsSync()) file.writeAsBytesSync(Uint8List.fromList(decoded));
    } catch (_) {}
  }

  static String sanitizeId(String id) {
    final String cleaned = id.trim().replaceAll(RegExp(r'[^A-Za-z0-9_\-]'), '_');
    return cleaned.length > 96 ? cleaned.substring(0, 96) : cleaned;
  }

  // ---------------------------------------------------------------------------
  // Cache file sections
  // ---------------------------------------------------------------------------

  static Object? feedSection(String key) => _feed[key];
  static Object? chatSection(String key) => _chats[key];

  static List<Map<String, dynamic>> sectionList(String key, {bool chats = false}) {
    final Object? raw = chats ? _chats[key] : _feed[key];
    if (raw is! List) return <Map<String, dynamic>>[];
    return raw
        .whereType<Map>()
        .map((Map e) => Map<String, dynamic>.from(e))
        .toList(growable: false);
  }

  static Map<String, dynamic>? sectionMap(String key, {bool chats = false}) {
    final Object? raw = chats ? _chats[key] : _feed[key];
    if (raw is! Map) return null;
    return Map<String, dynamic>.from(raw);
  }

  static void setFeedSection(String key, Object? value) {
    if (value == null) {
      _feed.remove(key);
    } else {
      _feed[key] = value;
    }
    _writeJson(feedFile, _feed);
  }

  static void removeFeedSection(String key) {
    _feed.remove(key);
    _writeJson(feedFile, _feed);
  }

  static void setChatSection(String key, Object? value) {
    if (value == null) {
      _chats.remove(key);
    } else {
      _chats[key] = value;
    }
    _writeJson(chatsFile, _chats);
  }

  // ---------------------------------------------------------------------------
  // Local media cache
  // ---------------------------------------------------------------------------

  static File mediaFile(String id, {String ext = 'jpg'}) {
    final String safeExt = ext.trim().replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    return File('${_mediaDir.path}/${sanitizeId(id)}.${safeExt.isEmpty ? 'jpg' : safeExt}');
  }

  static String mediaPath(String id, {String ext = 'jpg'}) => mediaFile(id, ext: ext).path;

  static bool hasMedia(String id, {String ext = 'jpg'}) {
    if (!_ready || id.trim().isEmpty) return false;
    try {
      final File file = mediaFile(id, ext: ext);
      return file.existsSync() && file.lengthSync() > 0;
    } catch (_) {
      return false;
    }
  }

  static Uint8List? readMedia(String id, {String ext = 'jpg'}) {
    if (!_ready || id.trim().isEmpty) return null;
    try {
      final File file = mediaFile(id, ext: ext);
      if (!file.existsSync()) return null;
      final Uint8List bytes = file.readAsBytesSync();
      return bytes.isEmpty ? null : bytes;
    } catch (_) {
      return null;
    }
  }

  static void saveMediaBytes(String id, Uint8List bytes, {String ext = 'jpg'}) {
    if (!_ready || id.trim().isEmpty || bytes.isEmpty) return;
    try {
      final File file = mediaFile(id, ext: ext);
      file.writeAsBytesSync(bytes, flush: false);
    } catch (_) {}
  }

  /// Deletes cached local media files for a message (e.g. after a view-once
  /// photo is opened). Never touches remote storage.
  static Future<bool> deleteMedia(String id, {List<String> exts = const <String>['jpg', 'm4a']}) async {
    if (!_ready || id.trim().isEmpty) return false;
    bool removed = false;
    for (final String ext in exts) {
      try {
        final File file = mediaFile(id, ext: ext);
        if (file.existsSync()) {
          file.deleteSync();
          removed = true;
        }
      } catch (_) {}
    }
    return removed;
  }

  /// Total size in bytes of `documents/pimpo_cache` for the diagnostics card.
  static int cacheSizeBytes() {
    if (!_ready) return 0;
    try {
      if (!_cacheDir.existsSync()) return 0;
      int total = 0;
      for (final FileSystemEntity entity in _cacheDir.listSync(recursive: true, followLinks: false)) {
        if (entity is File) {
          try {
            total += entity.lengthSync();
          } catch (_) {}
        }
      }
      return total;
    } catch (_) {
      return 0;
    }
  }

  /// Clears `documents/pimpo_cache` (including cached media and local snapshots)
  /// and recreates the empty cache directories. Returns false if storage is
  /// unavailable or deletion failed.
  static bool clearLocalCache() {
    if (!_ready) return false;
    try {
      if (_cacheDir.existsSync()) _cacheDir.deleteSync(recursive: true);
      _cacheDir.createSync(recursive: true);
      if (!_mediaDir.existsSync()) _mediaDir.createSync(recursive: true);
      _feed = <String, dynamic>{};
      _chats = <String, dynamic>{};
      return true;
    } catch (_) {
      return false;
    }
  }

  static void saveAvatarBytes(String userId, Uint8List bytes) {
    if (userId.trim().isEmpty || bytes.isEmpty) return;
    saveMediaBytes('avatar_${sanitizeId(userId)}', bytes, ext: 'jpg');
  }

  static Uint8List? readAvatarBytes(String userId) {
    if (userId.trim().isEmpty) return null;
    return readMedia('avatar_${sanitizeId(userId)}', ext: 'jpg');
  }

  /// Extracts `avatars/<userId>.jpg` from a Supabase public URL.
  static String avatarUserIdFromUrl(String url) {
    final String raw = url.trim();
    if (raw.isEmpty) return '';
    try {
      final Uri uri = Uri.parse(raw);
      final List<String> segments = uri.pathSegments;
      for (int i = 0; i < segments.length; i++) {
        if (segments[i] == 'avatars' && i + 1 < segments.length) {
          return segments[i + 1].replaceFirst(RegExp(r'\.[A-Za-z0-9]+$'), '');
        }
      }
    } catch (_) {}
    return '';
  }

  static Future<void> cacheRemoteMedia(String cacheId, String? url, {String ext = 'jpg'}) async {
    if (!_ready || cacheId.trim().isEmpty) return;
    final String address = (url ?? '').trim();
    if (address.isEmpty || !(address.startsWith('http://') || address.startsWith('https://'))) {
      return;
    }
    if (hasMedia(cacheId, ext: ext)) return;
    try {
      final HttpClient client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
      final HttpClientRequest request = await client.getUrl(Uri.parse(address));
      final HttpClientResponse response = await request.close();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        client.close(force: true);
        return;
      }
      final BytesBuilder builder = BytesBuilder(copy: false);
      await for (final List<int> chunk in response) {
        builder.add(chunk);
        if (builder.length > 8 * 1024 * 1024) break;
      }
      client.close(force: true);
      final Uint8List bytes = builder.takeBytes();
      if (bytes.isNotEmpty && bytes.length <= 8 * 1024 * 1024) {
        saveMediaBytes(cacheId, bytes, ext: ext);
      }
    } catch (_) {}
  }

  // ---------------------------------------------------------------------------
  // Picker + Supabase Storage uploads
  // ---------------------------------------------------------------------------

  static Future<Uint8List?> pickCompressedPhoto({
    required ImageSource source,
    bool avatar = false,
  }) async {
    try {
      final XFile? file = await ImagePicker().pickImage(
        source: source,
        maxWidth: avatar ? 512 : 1280,
        maxHeight: avatar ? 512 : 1280,
        imageQuality: avatar ? 82 : 78,
      );
      if (file == null) return null;
      final Uint8List bytes = await file.readAsBytes();
      if (bytes.isEmpty) return null;
      if (bytes.length > (avatar ? 2 : 6) * 1024 * 1024) return null;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  /// Uploads bytes to `pimpo-media` bucket and returns the public URL.
  static Future<String?> uploadImage({
    required String path,
    required Uint8List bytes,
    String contentType = 'image/jpeg',
  }) async {
    if (bytes.isEmpty || path.trim().isEmpty) return null;
    final SupabaseClient? client = SupabaseService.client;
    if (client == null) return null;
    try {
      await client.storage.from(SupabaseService.mediaBucket).uploadBinary(
            path,
            bytes,
            fileOptions: FileOptions(contentType: contentType, upsert: true),
          );
      return client.storage.from(SupabaseService.mediaBucket).getPublicUrl(path);
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // Gallery save + auto-save permission / dedupe
  // ---------------------------------------------------------------------------

  static Future<bool> saveToGallery(
    Uint8List bytes, {
    required String fileName,
    String mimeType = 'image/jpeg',
  }) async {
    if (!Platform.isAndroid || bytes.isEmpty) return false;
    try {
      final bool? ok = await _galleryChannel.invokeMethod<bool>('saveToGallery', <String, dynamic>{
        'bytes': bytes,
        'fileName': fileName,
        'mimeType': mimeType,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  /// True only after the user manually granted Photos or Storage access.
  static Future<bool> hasGalleryPermission() async {
    if (!Platform.isAndroid) return false;
    try {
      final PermissionStatus photos = await Permission.photos.status;
      if (photos.isGranted || photos.isLimited) return true;
    } catch (_) {}
    try {
      final PermissionStatus storage = await Permission.storage.status;
      if (storage.isGranted || storage.isLimited) return true;
    } catch (_) {}
    return false;
  }

  static bool claimAutoSaveId(String messageId) {
    final String id = messageId.trim();
    if (id.isEmpty || _autoSaveIds.contains(id)) return false;
    _autoSaveIds.add(id);
    if (_autoSaveIds.length > 500) {
      final List<String> trimmed = _autoSaveIds.toList();
      _autoSaveIds = trimmed.sublist(trimmed.length - 500).toSet();
    }
    final SharedPreferences? prefs = _prefs;
    if (prefs != null) {
      unawaited(prefs.setStringList(_prefsAutoSaveIds, _autoSaveIds.toList()));
    }
    return true;
  }
}
