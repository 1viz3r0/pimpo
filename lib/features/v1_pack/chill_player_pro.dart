import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../../core/app_state.dart';
import '../../core/chill_service.dart';
import '../../core/download_service.dart';
import '../../core/music_player_service.dart';
import '../../core/platform_links.dart';
import '../../core/supabase_service.dart';
import '../../core/theme.dart';
import '../../core/track_cover_art.dart';
import '../../core/v8_widgets.dart';
import '../../core/widgets.dart';
import 'indian_music_engine.dart';
import 'motion_kit.dart';

export '../../core/music_player_service.dart' show RepeatMode;

/// Opens a full-song search for a 30s preview without showing any URL in UI.
Future<bool> openFullSongForTrack(MusicTrack track) {
  final String query = '${track.title} ${track.artist}'.trim();
  return openExternalUrl(
    'https://music.youtube.com/search?q=${Uri.encodeQueryComponent(query)}',
  );
}

/// v1.0.5 full-length unified music search.
///
/// Queries every full-length source in parallel with clean white-label badges:
/// FULL, LIVE, SAVED, ON DEVICE and optional 30s previews.
class ChillPlayerService {
  ChillPlayerService._();

  static final ChillPlayerService instance = ChillPlayerService._();

  static const MethodChannel _deviceMusic = MethodChannel(
    'com.pimpo.app/device_music',
  );

  static const Map<String, String> _headers = <String, String>{
    'User-Agent': 'Pimpo/1.2.0',
    'Accept': 'application/json',
  };

  static const Map<String, String> _radioTags = <String, String>{
    'Hindi': 'hindi',
    'Punjabi': 'punjabi',
    'English': 'english',
    'Bollywood': 'bollywood',
    'Lo-Fi': 'lofi',
    'Hip-Hop': 'hiphop',
    'Chill': 'chill',
  };

  static const Set<String> _indiaChips = <String>{
    'Hindi',
    'Punjabi',
    'Bollywood',
  };

  static const Set<String> _genreChips = <String>{
    'Hindi',
    'Punjabi',
    'English',
    'Bollywood',
    'Lo-Fi',
    'Chill',
  };

  static const Duration _sourceTimeout = Duration(seconds: 7);

  static List<MusicTrack> get fallbackStations => ChillService.fallbackStations;

  String? _jamendoCache;
  DateTime _jamendoCachedAt = DateTime.fromMillisecondsSinceEpoch(0);

  void invalidateConfigCache() {
    _jamendoCache = null;
    _jamendoCachedAt = DateTime.fromMillisecondsSinceEpoch(0);
  }

  static const Set<String> allowedBadges = <String>{
    'FULL',
    'LIVE',
    'VAULT',
    'SAVED',
    'ON DEVICE',
    '30s',
  };

  static bool isPreviewTrack(MusicTrack track) {
    final String badge = track.badge.trim();
    return track.isPreviewTrack ||
        badge == '30s' ||
        badge == '30s Preview' ||
        badge == 'Preview' ||
        track.id.startsWith('preview_');
  }

  static bool isLiveTrack(MusicTrack track) {
    return track.isRadio ||
        track.isLive ||
        track.badge.trim() == 'LIVE' ||
        track.badge.trim() == 'Live Radio' ||
        track.id.startsWith('radio_');
  }

  static bool isSavedTrack(MusicTrack track) {
    if (track.savedPath.trim().isNotEmpty) return true;
    final String badge = track.badge.trim();
    if (badge == 'SAVED' || badge == 'Downloaded' || badge == 'Downloads') {
      return true;
    }
    final String path = '${track.localPath} ${track.savedPath}'
        .replaceAll('\\', '/');
    return path.contains('/pimpo_cache/music/') ||
        path.contains('/Music/Pimpo/');
  }

  static String badgeLabel(MusicTrack track) {
    if (isPreviewTrack(track)) return '30s';
    if (isLiveTrack(track)) return 'LIVE';
    if (isSavedTrack(track)) return 'SAVED';
    if (track.isEmbedFullSong) return 'FULL';
    if (track.isVault) return 'VAULT';
    if (track.isLocal) return 'ON DEVICE';
    return 'FULL';
  }

  static int rankOf(MusicTrack track) {
    final String label = badgeLabel(track);
    if (label == 'SAVED') return 0;
    if (label == 'FULL' || label == 'ON DEVICE') return 1;
    if (label == 'LIVE') return 2;
    return 3;
  }

  static List<MusicTrack> sortAndDedupe(Iterable<MusicTrack> tracks) {
    final List<MusicTrack> normalized = <MusicTrack>[];
    for (final MusicTrack track in tracks) {
      if (!track.isPlayable) continue;
      final String label = badgeLabel(track);
      if (label.isNotEmpty) track.badge = label;
      if (label == 'LIVE') {
        track.isRadio = true;
        track.isLive = true;
        track.isFullTrack = false;
      } else if (label == '30s') {
        track.isFullTrack = false;
        track.isLive = false;
        track.isRadio = false;
      } else {
        track.isFullTrack = true;
        track.isLive = false;
        track.isRadio = false;
      }
      normalized.add(track);
    }
    normalized.sort(
      (MusicTrack a, MusicTrack b) => rankOf(a).compareTo(rankOf(b)),
    );
    final List<MusicTrack> out = <MusicTrack>[];
    final Set<String> ids = <String>{};
    final Set<String> keys = <String>{};
    for (final MusicTrack track in normalized) {
      if (!ids.add(track.id)) continue;
      final String titleKey = track.title.trim().toLowerCase().replaceAll(
        RegExp(r'\s+'),
        ' ',
      );
      final String artistKey = track.artist.trim().toLowerCase().replaceAll(
        RegExp(r'\s+'),
        ' ',
      );
      final String key = '$titleKey|$artistKey';
      if (titleKey.isNotEmpty && keys.contains(key)) continue;
      if (titleKey.isNotEmpty) keys.add(key);
      out.add(track);
    }
    return out;
  }

  static String _stableHash(String value) {
    int hash = 0;
    for (final int code in value.codeUnits) {
      hash = ((hash * 31) + code) & 0x7fffffff;
    }
    return hash.toRadixString(16);
  }

  static bool _matches(MusicTrack track, String query) {
    final String q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return track.title.toLowerCase().contains(q) ||
        track.artist.toLowerCase().contains(q);
  }

  static Future<List<MusicTrack>> _safe(Future<List<MusicTrack>> future) async {
    try {
      return await future.timeout(
        _sourceTimeout,
        onTimeout: () => const <MusicTrack>[],
      );
    } catch (_) {
      return const <MusicTrack>[];
    }
  }

  static Future<dynamic> _getJson(Uri uri) async {
    final http.Response res = await http
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 6));
    if (res.statusCode < 200 || res.statusCode >= 300) return null;
    return jsonDecode(res.body);
  }

  /// Unified full-length search across all sources in parallel.
  Future<List<MusicTrack>> search(
    String query, {
    String chip = 'All',
    bool includePreviews = false,
  }) async {
    final String q = query.trim();
    final String cleanChip = chip.trim();
    final List<Future<List<MusicTrack>>> jobs = <Future<List<MusicTrack>>>[
      _safe(_audiusSearch(q)),
      _safe(_audiusTrending()),
      _safe(_archiveSearch(q)),
      _safe(_jamendoSearch(q)),
      _safe(_radioSearch(query: q, chip: cleanChip)),
      _safe(_deviceTracks(q)),
      _safe(_downloadedTracks(q)),
      _safe(IndianMusicEngine.instance.searchAll(q, chip: cleanChip)),
      _safe(IndianMusicEngine.instance.searchFullSongs(q)),
    ];
    if (includePreviews) {
      jobs.add(_safe(_previewSearch(q)));
    }
    final List<List<MusicTrack>> groups =
        await Future.wait<List<MusicTrack>>(jobs);
    return sortAndDedupe(groups.expand((List<MusicTrack> list) => list));
  }

  Future<List<MusicTrack>> discover(
    String chip, {
    bool includePreviews = false,
  }) async {
    final String clean = chip.trim().isEmpty ? 'Chill' : chip.trim();
    final String q = clean == 'All' ? 'Chill' : clean;
    final List<MusicTrack> base = await search(q, chip: clean, includePreviews: includePreviews);
    final List<MusicTrack> packed = await _safe(IndianMusicEngine.instance.discover(clean));
    return sortAndDedupe(<MusicTrack>[...base, ...packed]);
  }

  Future<List<MusicTrack>> trending() async {
    final List<List<MusicTrack>> groups =
        await Future.wait<List<MusicTrack>>(<Future<List<MusicTrack>>>[
          _safe(_audiusTrending()),
          _safe(_radioByTag('Chill')),
        ]);
    return sortAndDedupe(groups.expand((List<MusicTrack> list) => list));
  }

  Future<List<MusicTrack>> radioStations(String chip) async {
    final String cleanChip = _radioTags.containsKey(chip.trim())
        ? chip.trim()
        : 'Chill';
    final List<MusicTrack> stations =
        await _safe(_radioByTag(cleanChip));
    final List<MusicTrack> packed =
        await _safe(IndianMusicEngine.instance.radioStations(cleanChip));
    final List<MusicTrack> out = <MusicTrack>[...packed, ...stations];
    final Set<String> seenUrls =
        out.map((MusicTrack t) => t.audioUrl).toSet();
    for (final MusicTrack fallback in fallbackStations) {
      if (seenUrls.add(fallback.audioUrl)) {
        fallback.isLive = true;
        fallback.isFullTrack = false;
        fallback.isRadio = true;
        fallback.badge = 'LIVE';
        out.add(fallback);
      }
    }
    return out;
  }

  Future<List<MusicTrack>> scanDeviceAudio() => _deviceTracks('');

  Future<List<MusicTrack>> offlineTracks() => _downloadedTracks('');

  // ---------------------------------------------------------------------------
  // Full tracks: Audius
  // ---------------------------------------------------------------------------

  static Future<List<MusicTrack>> _audiusSearch(String query) async {
    if (query.isEmpty) return const <MusicTrack>[];
    final Uri uri = Uri.parse(
      'https://api.audius.co/v1/tracks/search?query=${Uri.encodeQueryComponent(query)}&app_name=Pimpo',
    );
    final dynamic decoded = await _getJson(uri);
    return _parseAudius(decoded, 15);
  }

  static Future<List<MusicTrack>> _audiusTrending({String genre = ''}) async {
    final String cleanGenre = genre.trim();
    final String url = cleanGenre.isEmpty
        ? 'https://api.audius.co/v1/tracks/trending?app_name=Pimpo'
        : 'https://api.audius.co/v1/tracks/trending?genre=${Uri.encodeQueryComponent(cleanGenre)}&app_name=Pimpo';
    final dynamic decoded = await _getJson(Uri.parse(url));
    return _parseAudius(decoded, 15);
  }

  static List<MusicTrack> _parseAudius(dynamic decoded, int limit) {
    if (decoded is! Map) return const <MusicTrack>[];
    final Object? data = decoded['data'];
    if (data is! List) return const <MusicTrack>[];
    final List<MusicTrack> out = <MusicTrack>[];
    for (final dynamic raw in data) {
      if (raw is! Map) continue;
      final Map<String, dynamic> item = Map<String, dynamic>.from(raw);
      final String id = (item['id'] ?? '').toString().trim();
      if (id.isEmpty) continue;
      final String title = (item['title'] ?? 'Untitled').toString().trim();
      String artist = '';
      final Object? user = item['user'];
      if (user is Map) {
        artist = (user['name'] ?? user['handle'] ?? '').toString().trim();
      }
      if (artist.isEmpty) {
        artist = (item['artist'] ?? 'Unknown artist').toString().trim();
      }
      int durationMs = 0;
      final Object? duration = item['duration'];
      if (duration is num && duration > 0) {
        durationMs = (duration * 1000).round();
      }
      out.add(
        MusicTrack(
          id: 'online_$id',
          title: title.isEmpty ? 'Untitled' : title,
          artist: artist.isEmpty ? 'Unknown artist' : artist,
          audioUrl:
              'https://api.audius.co/v1/tracks/$id/stream?app_name=Pimpo',
          durationMs: durationMs,
          artworkUrl: _artworkUrl(item),
          badge: 'FULL',
          isFullTrack: true,
          downloadable: true,
        ),
      );
      if (out.length >= limit) break;
    }
    return out;
  }

  static String _artworkUrl(Map<String, dynamic> item) {
    final Object? art = item['artwork'];
    if (art is Map) {
      for (final String key in const <String>[
        '480x480',
        '1000x1000',
        '150x150',
        '640x480',
      ]) {
        final String value = (art[key] ?? '').toString().trim();
        if (value.startsWith('http://') || value.startsWith('https://')) {
          return value;
        }
      }
    }
    final Object? cover = item['cover_art_sizes'];
    if (cover is Map) {
      for (final String key in const <String>[
        '480x480',
        '1000x1000',
        '150x150',
      ]) {
        final String value = (cover[key] ?? '').toString().trim();
        if (value.startsWith('http://') || value.startsWith('https://')) {
          return value;
        }
      }
    }
    final String direct = (item['artwork_url'] ?? '').toString().trim();
    if (direct.startsWith('http://') || direct.startsWith('https://')) {
      return direct;
    }
    return '';
  }

  // ---------------------------------------------------------------------------
  // Full tracks: Internet Archive
  // ---------------------------------------------------------------------------

  static Future<List<MusicTrack>> _archiveSearch(String query) async {
    if (query.isEmpty) return const <MusicTrack>[];
    final String q = '($query) AND mediatype:audio';
    final Uri searchUri = Uri.parse(
      'https://archive.org/advancedsearch.php?q=${Uri.encodeQueryComponent(q)}&fl[]=identifier,title,creator&rows=12&output=json',
    );
    final dynamic decoded = await _getJson(searchUri);
    if (decoded is! Map) return const <MusicTrack>[];
    final Object? responseObj = decoded['response'];
    if (responseObj is! Map) return const <MusicTrack>[];
    final Object? docsRaw = responseObj['docs'];
    if (docsRaw is! List) return const <MusicTrack>[];
    final List<Map<String, dynamic>> docs = <Map<String, dynamic>>[];
    for (final Object? raw in docsRaw) {
      if (raw is Map) docs.add(Map<String, dynamic>.from(raw));
      if (docs.length >= 12) break;
    }
    if (docs.isEmpty) return const <MusicTrack>[];
    final List<MusicTrack?> resolved = await Future.wait<MusicTrack?>(
      docs.map(_resolveArchiveDoc),
    );
    final List<MusicTrack> out = <MusicTrack>[];
    for (final MusicTrack? track in resolved) {
      if (track != null) out.add(track);
    }
    return out;
  }

  static String _stringOrList(Object? value) {
    if (value is List) {
      return value
          .map((Object? e) => e.toString().trim())
          .where((String e) => e.isNotEmpty)
          .join(', ');
    }
    return (value ?? '').toString().trim();
  }

  static Future<MusicTrack?> _resolveArchiveDoc(
    Map<String, dynamic> doc,
  ) async {
    try {
      final String identifier = (doc['identifier'] ?? '').toString().trim();
      if (identifier.isEmpty) return null;
      final Uri metaUri = Uri.parse(
        'https://archive.org/metadata/${Uri.encodeComponent(identifier)}/files',
      );
      final dynamic decoded = await _getJson(metaUri);
      List<dynamic>? files;
      if (decoded is List) {
        files = decoded;
      } else if (decoded is Map) {
        if (decoded['result'] is List) {
          files = decoded['result'] as List<dynamic>;
        } else if (decoded['files'] is List) {
          files = decoded['files'] as List<dynamic>;
        }
      }
      if (files == null) return null;
      String fileName = '';
      String fileLength = '';
      for (final dynamic raw in files) {
        if (raw is! Map) continue;
        final String name = (raw['name'] ?? '').toString().trim();
        if (!name.toLowerCase().endsWith('.mp3')) continue;
        fileName = name;
        fileLength = (raw['length'] ?? '').toString().trim();
        break;
      }
      if (fileName.isEmpty) return null;
      final String encodedPath = fileName
          .split('/')
          .map(Uri.encodeComponent)
          .join('/');
      final String titleRaw = _stringOrList(doc['title']);
      final String creator = _stringOrList(doc['creator']);
      int durationMs = 0;
      final double? seconds = double.tryParse(fileLength);
      if (seconds != null && seconds > 0) {
        durationMs = (seconds * 1000).round();
      }
      return MusicTrack(
        id: 'archive_${ChillService.safeKey(identifier)}_${_stableHash(fileName)}',
        title: titleRaw.isEmpty ? identifier : titleRaw,
        artist: creator.isEmpty ? 'Unknown artist' : creator,
        audioUrl:
            'https://archive.org/download/${Uri.encodeComponent(identifier)}/$encodedPath',
        durationMs: durationMs,
        artworkUrl:
            'https://archive.org/services/img/${Uri.encodeComponent(identifier)}',
        badge: 'FULL',
        isFullTrack: true,
        downloadable: true,
      );
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // Full tracks: Jamendo v3 (optional app_config key)
  // ---------------------------------------------------------------------------

  Future<String> _jamendoClientId() async {
    final DateTime now = DateTime.now();
    if (_jamendoCache != null &&
        now.difference(_jamendoCachedAt) < const Duration(seconds: 30)) {
      return _jamendoCache!;
    }
    String id = '';
    try {
      final Map<String, dynamic>? cfg =
          await SupabaseService.fetchAppConfig('jamendo_client_id').timeout(
        const Duration(seconds: 4),
        onTimeout: () => null,
      );
      if (cfg != null) {
        final Object? raw = cfg['client_id'] ??
            cfg['clientId'] ??
            cfg['jamendo_client_id'] ??
            cfg['value'] ??
            cfg['id'];
        if (raw is Map) {
          id = (raw['client_id'] ??
                  raw['clientId'] ??
                  raw['jamendo_client_id'] ??
                  raw['value'] ??
                  '')
              .toString()
              .trim();
        } else if (raw != null) {
          final String text = raw.toString().trim();
          if (text.startsWith('{')) {
            try {
              final Object? parsed = jsonDecode(text);
              if (parsed is Map) {
                id = (parsed['client_id'] ??
                        parsed['clientId'] ??
                        parsed['jamendo_client_id'] ??
                        parsed['value'] ??
                        '')
                    .toString()
                    .trim();
              }
            } catch (_) {
              id = text;
            }
          } else {
            id = text;
          }
        }
      }
    } catch (_) {
      id = '';
    }
    _jamendoCache = id;
    _jamendoCachedAt = now;
    return id;
  }

  Future<List<MusicTrack>> _jamendoSearch(String query) async {
    if (query.isEmpty) return const <MusicTrack>[];
    final String clientId = await _jamendoClientId();
    if (clientId.isEmpty) return const <MusicTrack>[];
    final Uri uri = Uri.parse(
      'https://api.jamendo.com/v3.0/tracks/?client_id=${Uri.encodeQueryComponent(clientId)}&format=json&limit=15&audioformat=mp32&search=${Uri.encodeQueryComponent(query)}',
    );
    final dynamic decoded = await _getJson(uri);
    if (decoded is! Map) return const <MusicTrack>[];
    final Object? results = decoded['results'];
    if (results is! List) return const <MusicTrack>[];
    final List<MusicTrack> out = <MusicTrack>[];
    for (final dynamic raw in results) {
      if (raw is! Map) continue;
      final String id = (raw['id'] ?? '').toString().trim();
      final String audio = (raw['audio'] ?? '').toString().trim();
      if (id.isEmpty || audio.isEmpty) continue;
      final String title = (raw['name'] ?? 'Untitled').toString().trim();
      final String artist = (raw['artist_name'] ?? 'Unknown artist')
          .toString()
          .trim();
      int durationMs = 0;
      final Object? duration = raw['duration'];
      if (duration is num && duration > 0) {
        durationMs = (duration * 1000).round();
      }
      final String artwork = (raw['image'] ??
              raw['album_image'] ??
              raw['artist_image'] ??
              '')
          .toString()
          .trim();
      out.add(
        MusicTrack(
          id: 'jamendo_$id',
          title: title.isEmpty ? 'Untitled' : title,
          artist: artist.isEmpty ? 'Unknown artist' : artist,
          audioUrl: audio,
          durationMs: durationMs,
          artworkUrl: artwork,
          badge: 'FULL',
          isFullTrack: true,
          downloadable: true,
        ),
      );
      if (out.length >= 15) break;
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // Live Radio
  // ---------------------------------------------------------------------------

  static Future<List<MusicTrack>> _radioSearch({
    required String query,
    required String chip,
  }) async {
    final List<Future<List<MusicTrack>>> jobs = <Future<List<MusicTrack>>>[];
    if (query.isNotEmpty) {
      jobs.add(_radioByName(query));
    }
    final String cleanChip = chip.trim();
    if (_genreChips.contains(cleanChip)) {
      jobs.add(_radioByTag(cleanChip));
    } else if (query.isEmpty) {
      jobs.add(_radioByTag('Chill'));
    }
    if (jobs.isEmpty) return const <MusicTrack>[];
    final List<List<MusicTrack>> groups =
        await Future.wait<List<MusicTrack>>(jobs);
    return groups.expand((List<MusicTrack> list) => list).toList();
  }

  static Future<List<MusicTrack>> _radioByName(String query) async {
    final String q = query.trim();
    if (q.isEmpty) return const <MusicTrack>[];
    final Uri uri = Uri.parse(
      'https://de1.api.radio-browser.info/json/stations/search?name=${Uri.encodeQueryComponent(q)}&limit=15&hidebroken=true&order=clickcount&reverse=true',
    );
    final dynamic decoded = await _getJson(uri);
    return _parseRadio(decoded, chip: q, limit: 15);
  }

  static Future<List<MusicTrack>> _radioByTag(String chip) async {
    final String cleanChip = _radioTags.containsKey(chip.trim())
        ? chip.trim()
        : 'Chill';
    final String tag = _radioTags[cleanChip] ?? 'chill';
    String url =
        'https://de1.api.radio-browser.info/json/stations/search?tag=${Uri.encodeQueryComponent(tag)}&limit=15&hidebroken=true&order=clickcount&reverse=true';
    if (_indiaChips.contains(cleanChip)) url += '&countrycode=IN';
    final dynamic decoded = await _getJson(Uri.parse(url));
    return _parseRadio(decoded, chip: cleanChip, limit: 15);
  }

  static List<MusicTrack> _parseRadio(
    dynamic decoded, {
    required String chip,
    required int limit,
  }) {
    if (decoded is! List) return const <MusicTrack>[];
    final List<MusicTrack> stations = <MusicTrack>[];
    int index = 0;
    for (final dynamic raw in decoded) {
      if (raw is! Map) continue;
      final String stream = (raw['url_resolved'] ?? raw['url'] ?? '')
          .toString()
          .trim();
      if (stream.isEmpty) continue;
      final String rawName = (raw['name'] ?? '').toString();
      final String title = ChillService.sanitizeStationName(
        rawName,
        chip: chip,
        index: index,
      );
      final String uuid =
          (raw['stationuuid'] ?? 'station_$index').toString();
      final String label =
          chip.trim().isEmpty || chip.trim() == 'All' ? 'Radio' : chip.trim();
      stations.add(
        MusicTrack(
          id: 'radio_$uuid',
          title: title,
          artist: 'LIVE · $label',
          audioUrl: stream,
          isRadio: true,
          isLive: true,
          badge: 'LIVE',
        ),
      );
      index++;
      if (index >= limit) break;
    }
    return stations;
  }

  // ---------------------------------------------------------------------------
  // 30s previews (opt-in only)
  // ---------------------------------------------------------------------------

  static Future<List<MusicTrack>> _previewSearch(String query) async {
    if (query.isEmpty) return const <MusicTrack>[];
    final List<List<MusicTrack>> groups =
        await Future.wait<List<MusicTrack>>(<Future<List<MusicTrack>>>[
          _safe(_deezerSearch(query)),
          _safe(_itunesSearch(query)),
        ]);
    return groups.expand((List<MusicTrack> list) => list).toList();
  }

  static Future<List<MusicTrack>> _deezerSearch(String query) async {
    final Uri uri = Uri.parse(
      'https://api.deezer.com/search?q=${Uri.encodeQueryComponent(query)}&limit=10',
    );
    final dynamic decoded = await _getJson(uri);
    if (decoded is! Map) return const <MusicTrack>[];
    final Object? data = decoded['data'];
    if (data is! List) return const <MusicTrack>[];
    final List<MusicTrack> out = <MusicTrack>[];
    for (final dynamic raw in data) {
      if (raw is! Map) continue;
      final String id = (raw['id'] ?? '').toString().trim();
      final String preview = (raw['preview'] ?? '').toString().trim();
      if (id.isEmpty || preview.isEmpty) continue;
      String artist = '';
      final Object? artistObj = raw['artist'];
      if (artistObj is Map) {
        artist = (artistObj['name'] ?? '').toString().trim();
      }
      String artwork = '';
      final Object? album = raw['album'];
      if (album is Map) {
        artwork =
            (album['cover_medium'] ?? album['cover_big'] ?? '').toString().trim();
      }
      int durationMs = 0;
      final Object? duration = raw['duration'];
      if (duration is num && duration > 0) {
        durationMs = (duration * 1000).round();
      }
      final String title = (raw['title'] ?? 'Untitled').toString().trim();
      out.add(
        MusicTrack(
          id: 'preview_deezer_$id',
          title: title.isEmpty ? 'Untitled' : title,
          artist: artist.isEmpty ? 'Unknown artist' : artist,
          audioUrl: preview,
          durationMs: durationMs,
          artworkUrl: artwork,
          badge: '30s',
        ),
      );
      if (out.length >= 10) break;
    }
    return out;
  }

  static Future<List<MusicTrack>> _itunesSearch(String query) async {
    final Uri uri = Uri.parse(
      'https://itunes.apple.com/search?term=${Uri.encodeQueryComponent(query)}&media=music&entity=song&country=IN&limit=10',
    );
    final dynamic decoded = await _getJson(uri);
    if (decoded is! Map) return const <MusicTrack>[];
    final Object? results = decoded['results'];
    if (results is! List) return const <MusicTrack>[];
    final List<MusicTrack> out = <MusicTrack>[];
    for (final dynamic raw in results) {
      if (raw is! Map) continue;
      final String id = (raw['trackId'] ?? '').toString().trim();
      final String preview = (raw['previewUrl'] ?? '').toString().trim();
      if (id.isEmpty || preview.isEmpty) continue;
      final String title =
          (raw['trackName'] ?? 'Untitled').toString().trim();
      final String artist =
          (raw['artistName'] ?? 'Unknown artist').toString().trim();
      final String artwork = (raw['artworkUrl100'] ?? '')
          .toString()
          .trim()
          .replaceAll('100x100', '300x300');
      int durationMs = 0;
      final Object? time = raw['trackTimeMillis'];
      if (time is num && time > 0) durationMs = time.toInt();
      out.add(
        MusicTrack(
          id: 'preview_itunes_$id',
          title: title.isEmpty ? 'Untitled' : title,
          artist: artist.isEmpty ? 'Unknown artist' : artist,
          audioUrl: preview,
          durationMs: durationMs,
          artworkUrl: artwork,
          badge: '30s',
        ),
      );
      if (out.length >= 10) break;
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // On-device audio + offline downloads
  // ---------------------------------------------------------------------------

  static Future<List<MusicTrack>> _deviceTracks(String query) async {
    if (kIsWeb || !Platform.isAndroid) return const <MusicTrack>[];
    try {
      final dynamic result =
          await _deviceMusic.invokeMethod<dynamic>('scanDeviceAudio');
      if (result is! List) return const <MusicTrack>[];
      final List<MusicTrack> out = <MusicTrack>[];
      for (final dynamic raw in result) {
        if (raw is! Map) continue;
        final String path = (raw['path'] ?? '').toString().trim();
        if (path.isEmpty) continue;
        final String id = (raw['id'] ?? '').toString().trim();
        final String title = (raw['title'] ?? '').toString().trim();
        final String artist = (raw['artist'] ?? '').toString().trim();
        int durationMs = 0;
        final Object? dur = raw['durationMs'];
        if (dur is num) durationMs = dur.toInt();
        final String normalizedPath = path.replaceAll('\\', '/');
        final bool saved = normalizedPath.contains('/Music/Pimpo/');
        final MusicTrack track = MusicTrack(
          id: 'device_${id.isEmpty ? _stableHash(path) : id}',
          title: title.isEmpty ? 'Local audio' : title,
          artist: artist.isEmpty ? 'Unknown artist' : artist,
          audioUrl: '',
          localPath: path,
          savedPath: saved
              ? 'Music/Pimpo/${normalizedPath.split('/').last}'
              : '',
          durationMs: durationMs,
          badge: saved ? 'SAVED' : 'ON DEVICE',
          isFullTrack: true,
        );
        if (_matches(track, query)) out.add(track);
      }
      return out;
    } catch (_) {
      return const <MusicTrack>[];
    }
  }

  static Future<List<MusicTrack>> _downloadedTracks(String query) async {
    try {
      await DownloadService.instance.load();
    } catch (_) {}
    final List<MusicTrack> out = <MusicTrack>[];
    for (final MusicTrack track in DownloadService.instance.tracks) {
      if (!track.isPlayable) continue;
      if (!_matches(track, query)) continue;
      track.badge = 'SAVED';
      track.isFullTrack = true;
      track.isRadio = false;
      track.isLive = false;
      out.add(track);
    }
    return out;
  }
}

const MethodChannel _nativeSaveChannel = MethodChannel('pimpo/native');

/// Saves a downloaded temp file into public `Music/Pimpo` through the native
/// `saveAudioToDownloads` MediaStore bridge. Returns `Music/Pimpo/<fileName>`.
Future<String?> saveAudioToDownloads({
  required String sourcePath,
  required String fileName,
  required String title,
  required String artist,
}) async {
  if (kIsWeb || !Platform.isAndroid) return null;
  try {
    final dynamic result = await _nativeSaveChannel.invokeMethod<dynamic>(
      'saveAudioToDownloads',
      <String, dynamic>{
        'sourcePath': sourcePath,
        'fileName': fileName,
        'title': title,
        'artist': artist,
      },
    );
    if (result is String && result.trim().isNotEmpty) return result.trim();
    return null;
  } catch (_) {
    return null;
  }
}

/// Small animated 3-bar equalizer used in the docked mini-player and active
/// rows. Bars animate with [AnimatedContainer] only while [playing] is true.
class AudioEqualizerBars extends StatefulWidget {
  const AudioEqualizerBars({
    super.key,
    required this.playing,
    this.color = const Color(0xFF22C55E),
    this.barCount = 3,
    this.height = 16,
    this.barWidth = 3,
  });

  final bool playing;
  final Color color;
  final int barCount;
  final double height;
  final double barWidth;

  @override
  State<AudioEqualizerBars> createState() => _AudioEqualizerBarsState();
}

class _AudioEqualizerBarsState extends State<AudioEqualizerBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 860),
    );
    if (widget.playing) _controller.repeat();
  }

  @override
  void didUpdateWidget(covariant AudioEqualizerBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.playing && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.playing && _controller.isAnimating) {
      _controller.stop();
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final double width =
        widget.barCount * widget.barWidth + (widget.barCount - 1) * 2;
    return SizedBox(
      width: width,
      height: widget.height,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (BuildContext context, Widget? _) {
          final double t = _controller.value;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              for (int i = 0; i < widget.barCount; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  curve: Curves.easeInOut,
                  width: widget.barWidth,
                  height: widget.playing
                      ? (widget.height *
                                (0.32 +
                                    0.68 *
                                        ((math.sin(t * 2 * math.pi + i * 1.7) +
                                                1) /
                                            2)))
                            .clamp(3.0, widget.height)
                            .toDouble()
                      : widget.height * 0.32,
                  decoration: BoxDecoration(
                    color: widget.color,
                    borderRadius: BorderRadius.circular(widget.barWidth),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

String _npFmt(Duration value) {
  final int total = value.inSeconds < 0 ? 0 : value.inSeconds;
  final int minutes = total ~/ 60;
  final int seconds = total % 60;
  return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
}

double _npNextSpeed(double current) {
  const List<double> steps = <double>[0.75, 1.0, 1.25, 1.5];
  for (int i = 0; i < steps.length; i++) {
    if ((steps[i] - current).abs() < 0.01) {
      return steps[(i + 1) % steps.length];
    }
  }
  return 1.0;
}

String _npSpeedLabel(double speed) {
  if ((speed - 1.0).abs() < 0.01) return '1x';
  if ((speed - 0.75).abs() < 0.01) return '0.75x';
  if ((speed - 1.25).abs() < 0.01) return '1.25x';
  if ((speed - 1.5).abs() < 0.01) return '1.5x';
  return '${speed.toStringAsFixed(2)}x';
}

/// Opens the full-screen [NowPlayingSheet] with a smooth slide-up transition
/// and shared-element Hero album art expansion.
Future<void> showNowPlayingSheetPro(
  BuildContext context,
  PimpoController controller, {
  VoidCallback? onSleepTimer,
  VoidCallback? onDriveMode,
}) async {
  // The controller is kept in the signature so every caller can share the
  // same route while the sheet reads live state from [ChillQueueController].
  assert(controller.hashCode >= 0);
  await Navigator.of(context).push<void>(
    PageRouteBuilder<void>(
      opaque: false,
      barrierColor: const Color(0xCC000000),
      transitionDuration: const Duration(milliseconds: 330),
      reverseTransitionDuration: const Duration(milliseconds: 230),
      pageBuilder:
          (
            BuildContext routeContext,
            Animation<double> animation,
            Animation<double> secondaryAnimation,
          ) => NowPlayingSheet(
            onSleepTimer: onSleepTimer,
            onDriveMode: onDriveMode,
          ),
      transitionsBuilder:
          (
            BuildContext context,
            Animation<double> animation,
            Animation<double> secondaryAnimation,
            Widget child,
          ) {
            final CurvedAnimation curved = CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
            );
            return SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 1),
                end: Offset.zero,
              ).animate(curved),
              child: FadeTransition(
                opacity: Tween<double>(begin: 0.55, end: 1).animate(curved),
                child: child,
              ),
            );
          },
    ),
  );
}

/// Full-screen Now Playing sheet with blurred ambient cover art, Hero album
/// art, live seek slider, full transport row and action strip.
class NowPlayingSheet extends StatelessWidget {
  const NowPlayingSheet({super.key, this.onSleepTimer, this.onDriveMode});

  final VoidCallback? onSleepTimer;
  final VoidCallback? onDriveMode;

  Future<void> _saveCurrent(BuildContext context, MusicTrack track) async {
    if (ChillPlayerService.isSavedTrack(track) ||
        DownloadService.instance.isDownloaded(track.id)) {
      showPimpoToast(context, 'Saved to Music/Pimpo');
      return;
    }
    if (track.audioUrl.trim().isEmpty) {
      showPimpoToast(context, 'This track is already on your device.');
      return;
    }
    showPimpoToast(context, 'Saving to Music/Pimpo...');
    final MusicTrack? saved = await DownloadService.instance.download(track);
    if (!context.mounted) return;
    if (saved == null) {
      showPimpoToast(context, 'Could not save this track.', coral: true);
      return;
    }
    unawaited(
      showMotionCheckmark(
        context,
        label: 'Saved to Music/Pimpo',
        message: track.title,
      ),
    );
    showPimpoToast(context, 'Saved to Music/Pimpo');
  }

  @override
  Widget build(BuildContext context) {
    final ChillQueueController queue = ChillQueueController.instance;
    final double sheetHeight = MediaQuery.sizeOf(context).height * 0.96;
    final double bgSize = MediaQuery.sizeOf(context).width * 1.4;
    return Material(
      color: Colors.transparent,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: GestureDetector(
          onVerticalDragEnd: (DragEndDetails details) {
            if ((details.primaryVelocity ?? 0) > 520) {
              Navigator.of(context).maybePop();
            }
          },
          child: Container(
            height: sheetHeight,
            clipBehavior: Clip.antiAlias,
            decoration: const BoxDecoration(
              color: Color(0xFF0B0C0E),
              borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
            ),
            child: ListenableBuilder(
              listenable: queue,
              builder: (BuildContext context, Widget? _) {
                final MusicTrack? track = queue.current;
                if (track == null) {
                  return SafeArea(
                    top: false,
                    child: Center(
                      child: Text(
                        'Nothing playing',
                        style: context.pStyle(
                          size: 12,
                          weight: FontWeight.w700,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                  );
                }
                final bool live = ChillPlayerService.isLiveTrack(track);
                final bool playing = queue.playing;
                final String badge = ChillPlayerService.badgeLabel(track);
                final double durMs = queue.duration.inMilliseconds > 0
                    ? queue.duration.inMilliseconds.toDouble()
                    : math.max(1.0, track.durationMs.toDouble());
                final double sliderMax = durMs <= 0 ? 1.0 : durMs;
                final double posMs = queue.position.inMilliseconds
                    .toDouble()
                    .clamp(0.0, sliderMax)
                    .toDouble();
                final double artSize = math.min(
                  MediaQuery.sizeOf(context).width - 92,
                  244,
                );
                final List<MusicTrack> upNext = queue.queue;
                final bool saved =
                    ChillPlayerService.isSavedTrack(track) ||
                    DownloadService.instance.isDownloaded(track.id);
                return Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    Positioned.fill(
                      child: ImageFiltered(
                        imageFilter: ImageFilter.blur(
                          sigmaX: 42,
                          sigmaY: 42,
                          tileMode: TileMode.clamp,
                        ),
                        child: Transform.scale(
                          scale: 1.45,
                          child: Opacity(
                            opacity: 0.55,
                            child: TrackCoverArt(
                              url: track.artworkUrl,
                              title: track.title,
                              size: bgSize,
                              radius: 0,
                              isRadio: live,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: <Color>[
                              const Color(0xFF0B0C0E).withValues(alpha: 0.48),
                              const Color(0xFF0B0C0E).withValues(alpha: 0.9),
                            ],
                          ),
                        ),
                      ),
                    ),
                    SafeArea(
                      top: false,
                      child: Column(
                        children: <Widget>[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 8, 6, 0),
                            child: Column(
                              children: <Widget>[
                                Container(
                                  width: 38,
                                  height: 4,
                                  decoration: BoxDecoration(
                                    color: Colors.white24,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                                Row(
                                  children: <Widget>[
                                    IconButton(
                                      tooltip: 'Close',
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () =>
                                          Navigator.of(context).maybePop(),
                                      icon: const Icon(
                                        Icons.keyboard_arrow_down_rounded,
                                        size: 26,
                                        color: Colors.white,
                                      ),
                                    ),
                                    Expanded(
                                      child: Text(
                                        'NOW PLAYING',
                                        style: context.pMono(
                                          size: 11,
                                          weight: FontWeight.w900,
                                          color: Colors.white,
                                          letterSpacing: 1.0,
                                        ),
                                      ),
                                    ),
                                    if (badge.isNotEmpty) ...<Widget>[
                                      _NowPlayingBadge(label: badge),
                                      const SizedBox(width: 4),
                                    ],
                                    IconButton(
                                      tooltip: 'Up Next',
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () =>
                                          unawaited(showChillQueueSheet(context)),
                                      icon: const Icon(
                                        Icons.queue_music_rounded,
                                        size: 21,
                                        color: Colors.white70,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: SingleChildScrollView(
                              physics: const BouncingScrollPhysics(),
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 22),
                              child: Column(
                                children: <Widget>[
                                  Hero(
                                    tag: 'track_art_${track.id}',
                                    child: TrackCoverArt(
                                      url: track.artworkUrl,
                                      title: track.title,
                                      size: artSize,
                                      radius: 24,
                                      isRadio: live,
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  Text(
                                    track.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: context.pStyle(
                                      size: 18,
                                      weight: FontWeight.w900,
                                      color: Colors.white,
                                      height: 1.2,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    track.artist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: context.pMono(
                                      size: 10.5,
                                      color: Colors.white60,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  if (live)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 7,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(
                                          0xFFEF4444,
                                        ).withValues(alpha: 0.18),
                                        borderRadius: BorderRadius.circular(20),
                                        border: Border.all(
                                          color: const Color(0xFFEF4444),
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: <Widget>[
                                          const Icon(
                                            Icons.radio_rounded,
                                            size: 14,
                                            color: Color(0xFFEF4444),
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            'LIVE',
                                            style: context.pMono(
                                              size: 10,
                                              weight: FontWeight.w900,
                                              color: const Color(0xFFEF4444),
                                            ),
                                          ),
                                        ],
                                      ),
                                    )
                                  else ...<Widget>[
                                    SliderTheme(
                                      data: SliderTheme.of(context).copyWith(
                                        trackHeight: 3,
                                        thumbShape:
                                            const RoundSliderThumbShape(
                                              enabledThumbRadius: 6,
                                            ),
                                        overlayShape:
                                            const RoundSliderOverlayShape(
                                              overlayRadius: 14,
                                            ),
                                        activeTrackColor: PimpoColors.mint,
                                        inactiveTrackColor: const Color(
                                          0xFF2A2A33,
                                        ),
                                        thumbColor: Colors.white,
                                        overlayColor: PimpoColors.mint
                                            .withValues(alpha: 0.18),
                                      ),
                                      child: Slider(
                                        value: posMs,
                                        min: 0,
                                        max: sliderMax,
                                        onChanged: (double value) => unawaited(
                                          queue.seek(
                                            Duration(
                                              milliseconds: value.round(),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                      ),
                                      child: Row(
                                        children: <Widget>[
                                          Text(
                                            _npFmt(queue.position),
                                            style: context.pMono(
                                              size: 9.5,
                                              color: Colors.white60,
                                            ),
                                          ),
                                          const Spacer(),
                                          Text(
                                            _npFmt(
                                              queue.duration.inMilliseconds > 0
                                                  ? queue.duration
                                                  : Duration(
                                                      milliseconds:
                                                          track.durationMs,
                                                    ),
                                            ),
                                            style: context.pMono(
                                              size: 9.5,
                                              color: Colors.white60,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 6),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: <Widget>[
                                      IconButton(
                                        tooltip: 'Shuffle',
                                        constraints: const BoxConstraints.tightFor(
                                          width: 40,
                                          height: 46,
                                        ),
                                        padding: EdgeInsets.zero,
                                        onPressed: queue.toggleShuffle,
                                        icon: Icon(
                                          Icons.shuffle_rounded,
                                          size: 21,
                                          color: queue.shuffle
                                              ? PimpoColors.mint
                                              : Colors.white60,
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Previous',
                                        constraints: const BoxConstraints.tightFor(
                                          width: 40,
                                          height: 46,
                                        ),
                                        padding: EdgeInsets.zero,
                                        onPressed: () =>
                                            unawaited(queue.previous()),
                                        icon: const Icon(
                                          Icons.skip_previous_rounded,
                                          size: 26,
                                          color: Colors.white,
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Back 10 seconds',
                                        constraints: const BoxConstraints.tightFor(
                                          width: 40,
                                          height: 46,
                                        ),
                                        padding: EdgeInsets.zero,
                                        onPressed: live
                                            ? null
                                            : () => unawaited(queue.skipBy(-10)),
                                        icon: Icon(
                                          Icons.replay_10_rounded,
                                          size: 23,
                                          color: live
                                              ? Colors.white24
                                              : Colors.white,
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: playing ? 'Pause' : 'Play',
                                        constraints: const BoxConstraints.tightFor(
                                          width: 44,
                                          height: 48,
                                        ),
                                        padding: EdgeInsets.zero,
                                        onPressed: () =>
                                            unawaited(queue.togglePlayPause()),
                                        icon: AnimatedSwitcher(
                                          duration: const Duration(
                                            milliseconds: 180,
                                          ),
                                          transitionBuilder: (
                                            Widget child,
                                            Animation<double> anim,
                                          ) => ScaleTransition(
                                            scale: anim,
                                            child: FadeTransition(
                                              opacity: anim,
                                              child: child,
                                            ),
                                          ),
                                          child: Icon(
                                            playing
                                                ? Icons.pause_circle_filled_rounded
                                                : Icons.play_circle_fill_rounded,
                                            key: ValueKey<bool>(playing),
                                            size: 50,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Forward 10 seconds',
                                        constraints: const BoxConstraints.tightFor(
                                          width: 40,
                                          height: 46,
                                        ),
                                        padding: EdgeInsets.zero,
                                        onPressed: live
                                            ? null
                                            : () => unawaited(queue.skipBy(10)),
                                        icon: Icon(
                                          Icons.forward_10_rounded,
                                          size: 23,
                                          color: live
                                              ? Colors.white24
                                              : Colors.white,
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Next',
                                        constraints: const BoxConstraints.tightFor(
                                          width: 40,
                                          height: 46,
                                        ),
                                        padding: EdgeInsets.zero,
                                        onPressed: () =>
                                            unawaited(queue.playNext()),
                                        icon: const Icon(
                                          Icons.skip_next_rounded,
                                          size: 26,
                                          color: Colors.white,
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Repeat',
                                        constraints: const BoxConstraints.tightFor(
                                          width: 40,
                                          height: 46,
                                        ),
                                        padding: EdgeInsets.zero,
                                        onPressed: queue.toggleRepeat,
                                        icon: Icon(
                                          queue.repeatMode == RepeatMode.one
                                              ? Icons.repeat_one_rounded
                                              : Icons.repeat_rounded,
                                          size: 21,
                                          color:
                                              queue.repeatMode == RepeatMode.off
                                              ? Colors.white60
                                              : PimpoColors.mint,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.fromLTRB(
                                      10,
                                      10,
                                      10,
                                      10,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(alpha: 0.06),
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(
                                        color: Colors.white.withValues(
                                          alpha: 0.08,
                                        ),
                                      ),
                                    ),
                                    child: SingleChildScrollView(
                                      scrollDirection: Axis.horizontal,
                                      child: Row(
                                        children: <Widget>[
                                          V8PillButton(
                                            label: 'Save to Music/Pimpo',
                                            icon: Icons.download_rounded,
                                            color: PimpoColors.mint,
                                            filled: saved,
                                            height: 32,
                                            fontSize: 9.5,
                                            onTap: () => unawaited(
                                              _saveCurrent(context, track),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          V8PillButton(
                                            label: 'Up Next',
                                            icon: Icons.queue_music_rounded,
                                            color: PimpoColors.cobalt,
                                            height: 32,
                                            fontSize: 9.5,
                                            onTap: () => unawaited(
                                              showChillQueueSheet(context),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          V8PillButton(
                                            label:
                                                'Speed ${_npSpeedLabel(queue.playbackSpeed)}',
                                            icon: Icons.speed_rounded,
                                            color: PimpoColors.violet,
                                            filled:
                                                (queue.playbackSpeed - 1.0)
                                                    .abs() >
                                                0.01,
                                            height: 32,
                                            fontSize: 9.5,
                                            onTap: () => unawaited(
                                              queue.setSpeed(
                                                _npNextSpeed(
                                                  queue.playbackSpeed,
                                                ),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          V8PillButton(
                                            label: 'Sleep Timer',
                                            icon: Icons.bedtime_rounded,
                                            color: PimpoColors.marigold,
                                            height: 32,
                                            fontSize: 9.5,
                                            onTap: onSleepTimer,
                                          ),
                                          const SizedBox(width: 6),
                                          V8PillButton(
                                            label: 'Drive Mode',
                                            icon: Icons
                                                .directions_car_filled_rounded,
                                            color: PimpoColors.vermilion,
                                            height: 32,
                                            fontSize: 9.5,
                                            onTap: onDriveMode,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  Row(
                                    children: <Widget>[
                                      const Icon(
                                        Icons.queue_music_rounded,
                                        size: 16,
                                        color: PimpoColors.mint,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        'UP NEXT',
                                        style: context.pMono(
                                          size: 10,
                                          weight: FontWeight.w900,
                                          color: Colors.white,
                                          letterSpacing: 0.8,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        '${upNext.length}',
                                        style: context.pMono(
                                          size: 9,
                                          color: Colors.white60,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  if (upNext.isEmpty)
                                    Container(
                                      width: double.infinity,
                                      padding: const EdgeInsets.all(14),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(
                                          alpha: 0.05,
                                        ),
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(
                                          color: Colors.white.withValues(
                                            alpha: 0.08,
                                          ),
                                        ),
                                      ),
                                      child: Text(
                                        'Queue is empty. Tap any track to load the full list.',
                                        textAlign: TextAlign.center,
                                        style: context.pStyle(
                                          size: 10.5,
                                          color: Colors.white60,
                                        ),
                                      ),
                                    )
                                  else
                                    DragLiftList(
                                      itemCount: upNext.length,
                                      shrinkWrap: true,
                                      physics: const NeverScrollableScrollPhysics(),
                                      buildDefaultDragHandles: false,
                                      onReorder: queue.reorder,
                                      itemBuilder:
                                          (
                                            BuildContext context,
                                            int index,
                                          ) {
                                            final MusicTrack item =
                                                upNext[index];
                                            final bool active =
                                                track.id == item.id;
                                            return Padding(
                                              key: ValueKey<String>(
                                                'now-up-${item.id}',
                                              ),
                                              padding: const EdgeInsets.only(
                                                bottom: 6,
                                              ),
                                              child: Material(
                                                color: Colors.transparent,
                                                child: InkWell(
                                                  borderRadius:
                                                      BorderRadius.circular(12),
                                                  onTap: () => unawaited(
                                                    queue.jumpTo(index),
                                                  ),
                                                  child: Container(
                                                    padding:
                                                        const EdgeInsets.fromLTRB(
                                                          8,
                                                          6,
                                                          4,
                                                          6,
                                                        ),
                                                    decoration: BoxDecoration(
                                                      color: active
                                                          ? PimpoColors.mint
                                                                .withValues(
                                                                  alpha: 0.14,
                                                                )
                                                          : Colors.white
                                                                .withValues(
                                                                  alpha: 0.05,
                                                                ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            12,
                                                          ),
                                                      border: Border.all(
                                                        color: active
                                                            ? PimpoColors.mint
                                                                  .withValues(
                                                                    alpha: 0.55,
                                                                  )
                                                            : Colors.white
                                                                  .withValues(
                                                                    alpha: 0.07,
                                                                  ),
                                                      ),
                                                    ),
                                                    child: Row(
                                                      children: <Widget>[
                                                        TrackCoverArt(
                                                          url: item.artworkUrl,
                                                          title: item.title,
                                                          size: 34,
                                                          radius: 9,
                                                          isRadio:
                                                              ChillPlayerService
                                                                  .isLiveTrack(
                                                                    item,
                                                                  ),
                                                        ),
                                                        const SizedBox(width: 8),
                                                        Expanded(
                                                          child: Column(
                                                            crossAxisAlignment:
                                                                CrossAxisAlignment
                                                                    .start,
                                                            children: <Widget>[
                                                              Text(
                                                                item.title,
                                                                maxLines: 1,
                                                                overflow:
                                                                    TextOverflow
                                                                        .ellipsis,
                                                                style: context.pStyle(
                                                                  size: 11,
                                                                  weight:
                                                                      FontWeight
                                                                          .w700,
                                                                  color: Colors
                                                                      .white,
                                                                ),
                                                              ),
                                                              Text(
                                                                item.artist,
                                                                maxLines: 1,
                                                                overflow:
                                                                    TextOverflow
                                                                        .ellipsis,
                                                                style: context.pMono(
                                                                  size: 8.5,
                                                                  color: Colors
                                                                      .white60,
                                                                ),
                                                              ),
                                                            ],
                                                          ),
                                                        ),
                                                        ReorderableDragStartListener(
                                                          index: index,
                                                          child: const Padding(
                                                            padding:
                                                                EdgeInsets.all(
                                                                  6,
                                                                ),
                                                            child: Icon(
                                                              Icons
                                                                  .drag_handle_rounded,
                                                              size: 18,
                                                              color: Colors
                                                                  .white60,
                                                            ),
                                                          ),
                                                        ),
                                                        IconButton(
                                                          tooltip: 'Remove',
                                                          constraints:
                                                              const BoxConstraints.tightFor(
                                                                width: 30,
                                                                height: 30,
                                                              ),
                                                          padding:
                                                              EdgeInsets.zero,
                                                          onPressed: () =>
                                                              unawaited(
                                                                queue.removeAt(
                                                                  index,
                                                                ),
                                                              ),
                                                          icon: const Icon(
                                                            Icons.close_rounded,
                                                            size: 16,
                                                            color: Colors.white54,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            );
                                          },
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _NowPlayingBadge extends StatelessWidget {
  const _NowPlayingBadge({required this.label});

  final String label;

  Color get _color {
    switch (label) {
      case 'LIVE':
        return const Color(0xFFEF4444);
      case 'SAVED':
        return PimpoColors.mint;
      case '30s':
        return PimpoColors.marigold;
      case 'ON DEVICE':
        return PimpoColors.mint;
      default:
        return PimpoColors.cobalt;
    }
  }

  @override
  Widget build(BuildContext context) {
    final Color tone = _color;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: tone.withValues(alpha: 0.55)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: tone,
          fontSize: 7.5,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}

/// Queue engine facade over the single [MusicPlayerService] AudioPlayer.
///
/// Every visible list tap loads the entire visible track list into the queue
/// and selects the tapped index so Next/Previous/Shuffle/Repeat stay in sync.
/// Seek bars stay live through the player's `onPositionChanged` and
/// `onDurationChanged` streams; completion auto-advances via
/// `onPlayerComplete`, so the Chill UI never owns a second audio player.
class ChillQueueController extends ChangeNotifier {
  ChillQueueController._() {
    MusicPlayerService.instance.addListener(_onPlayerChanged);
  }

  static final ChillQueueController instance = ChillQueueController._();

  MusicPlayerService get player => MusicPlayerService.instance;

  void _onPlayerChanged() => notifyListeners();

  List<MusicTrack> get queue => player.queue;
  int get currentIndex => player.currentIndex;
  MusicTrack? get current => player.current;
  bool get playing => player.playing;
  bool get shuffle => player.shuffle;
  RepeatMode get repeatMode => player.repeatMode;
  double get playbackSpeed => player.playbackSpeed;
  bool get isLive => player.isLive;
  Duration get position => player.position;
  Duration get duration => player.duration;
  bool get loading => player.loading;
  String? get error => player.error;

  Future<void> playFromList(
    List<MusicTrack> visible,
    int index, {
    bool shuffle = false,
  }) {
    return player.playCollectionAt(visible, index, shuffle: shuffle);
  }

  Future<void> playTrackInList(
    List<MusicTrack> visible,
    MusicTrack track, {
    bool shuffle = false,
  }) {
    final int index = visible.indexWhere((MusicTrack t) => t.id == track.id);
    return playFromList(visible, index < 0 ? 0 : index, shuffle: shuffle);
  }

  Future<void> playCollection(
    List<MusicTrack> tracks, {
    bool shuffle = false,
  }) {
    return player.playCollection(tracks, shuffle: shuffle);
  }

  Future<void> playNext() => player.next();
  Future<void> previous() => player.previous();
  Future<void> togglePlayPause() => player.togglePlayPause();
  Future<void> seek(Duration target) => player.seek(target);
  Future<void> seekToMs(int ms) => player.seek(Duration(milliseconds: ms));
  Future<void> skipBy(int seconds) => player.skipBy(seconds);
  Future<void> setSpeed(double speed) => player.setPlaybackSpeed(speed);
  Future<bool> playNextTrack(MusicTrack track) => player.playNextTrack(track);
  Future<bool> addToQueue(MusicTrack track) => player.addToQueue(track);
  void reorder(int oldIndex, int newIndex) =>
      player.reorderQueue(oldIndex, newIndex);
  Future<void> removeAt(int index) => player.removeQueueAt(index);
  Future<void> jumpTo(int index) => player.jumpToQueueIndex(index);
  void toggleShuffle() => player.toggleShuffle();
  void toggleRepeat() => player.toggleRepeat();
  Future<void> close() => player.close();
}

/// Up-Next queue sheet with drag reordering, tap jump and swipe remove.
Future<void> showChillQueueSheet(BuildContext context) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext sheetContext) => const _ChillQueueSheet(),
  );
}

class _ChillQueueSheet extends StatefulWidget {
  const _ChillQueueSheet();

  @override
  State<_ChillQueueSheet> createState() => _ChillQueueSheetState();
}

class _ChillQueueSheetState extends State<_ChillQueueSheet> {
  final Set<String> _collapsing = <String>{};

  @override
  Widget build(BuildContext context) {
    final ChillQueueController queue = ChillQueueController.instance;
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 14),
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.76,
        ),
        decoration: context.pZineCard(radius: 18),
        child: ListenableBuilder(
          listenable: queue,
          builder: (BuildContext context, Widget? _) {
            final List<MusicTrack> list = queue.queue;
            final MusicTrack? current = queue.current;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const Icon(
                      Icons.queue_music_rounded,
                      size: 18,
                      color: PimpoColors.cobalt,
                    ),
                    const SizedBox(width: 7),
                    Text(
                      'UP NEXT',
                      style: context.pMono(
                        size: 11,
                        weight: FontWeight.w900,
                        color: context.pInk,
                        letterSpacing: 0.9,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Text(
                      '${list.length}',
                      style: context.pMono(
                        size: 9,
                        weight: FontWeight.w700,
                        color: context.pMuted,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(
                        Icons.close_rounded,
                        size: 19,
                        color: context.pMuted,
                      ),
                    ),
                  ],
                ),
                Text(
                  current == null
                      ? 'Nothing playing'
                      : 'Playing · ${current.title}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.pStyle(
                    size: 10.5,
                    weight: FontWeight.w600,
                    color: context.pMuted,
                  ),
                ),
                const SizedBox(height: 10),
                if (list.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: context.pCardAlt,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: context.pLine),
                    ),
                    child: Text(
                      'Queue is empty. Tap any song to load the full list.',
                      textAlign: TextAlign.center,
                      style: context.pStyle(
                        size: 10.5,
                        color: context.pMuted,
                      ),
                    ),
                  )
                else
                  Flexible(
                    child: DragLiftList(
                      itemCount: list.length,
                      shrinkWrap: true,
                      physics: const ClampingScrollPhysics(),
                      buildDefaultDragHandles: false,
                      onReorder: queue.reorder,
                      itemBuilder: (BuildContext context, int index) {
                        final MusicTrack track = list[index];
                        final bool active = current?.id == track.id;
                        final bool collapsing = _collapsing.contains(track.id);
                        final String badge = ChillPlayerService.badgeLabel(track);
                        return Padding(
                          key: ValueKey<String>('queue-${track.id}'),
                          padding: const EdgeInsets.only(bottom: 6),
                          child: DeleteCollapseItem(
                            collapsed: collapsing,
                            onCollapsed: () {
                              if (!mounted) return;
                              setState(() => _collapsing.remove(track.id));
                              unawaited(queue.removeAt(index));
                            },
                            child: SwipeActionRow(
                              actions: <SwipeAction>[
                                SwipeAction(
                                  label: 'Remove',
                                  icon: Icons.delete_outline_rounded,
                                  color: PimpoColors.vermilion,
                                  onTap: () {
                                    if (!mounted) return;
                                    setState(() => _collapsing.add(track.id));
                                  },
                                ),
                              ],
                              child: Material(
                                color: Colors.transparent,
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: () => unawaited(queue.jumpTo(index)),
                                  child: Container(
                                    padding: const EdgeInsets.fromLTRB(
                                      10,
                                      8,
                                      4,
                                      8,
                                    ),
                                    decoration: BoxDecoration(
                                      color: active
                                          ? PimpoColors.cobalt.withValues(
                                              alpha: 0.12,
                                            )
                                          : context.pCardAlt,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: active
                                            ? PimpoColors.cobalt
                                            : context.pLine,
                                      ),
                                    ),
                                    child: Row(
                                      children: <Widget>[
                                        Icon(
                                          active && queue.playing
                                              ? Icons.graphic_eq_rounded
                                              : (ChillPlayerService.isLiveTrack(
                                                      track)
                                                  ? Icons.radio_rounded
                                                  : Icons.music_note_rounded),
                                          size: 16,
                                          color: active
                                              ? PimpoColors.cobalt
                                              : context.pMuted,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: <Widget>[
                                              Text(
                                                track.title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: context.pStyle(
                                                  size: 11.5,
                                                  weight: active
                                                      ? FontWeight.w800
                                                      : FontWeight.w700,
                                                  color: context.pInk,
                                                ),
                                              ),
                                              Text(
                                                '${track.artist} · $badge',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: context.pMono(
                                                  size: 8.5,
                                                  color: context.pMuted,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        ReorderableDragStartListener(
                                          index: index,
                                          child: Padding(
                                            padding: const EdgeInsets.all(7),
                                            child: Icon(
                                              Icons.drag_handle_rounded,
                                              size: 18,
                                              color: context.pMuted,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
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
      ),
    );
  }
}
