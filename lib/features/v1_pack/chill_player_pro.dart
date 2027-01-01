import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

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
import 'motion_kit.dart';

export '../../core/music_player_service.dart' show RepeatMode;

/// Opens a full-song search for a 30s preview without showing any URL in UI.
Future<bool> openFullSongForTrack(MusicTrack track) {
  final String query = '${track.title} ${track.artist}'.trim();
  return openExternalUrl(
    'https://music.youtube.com/search?q=${Uri.encodeQueryComponent(query)}',
  );
}

/// v1.0.4 full-length unified music search.
///
/// Queries every full-length source in parallel with clean white-label badges:
/// Full Track, Live Radio, On Device, Downloaded and 30s Preview.
class ChillPlayerService {
  ChillPlayerService._();

  static final ChillPlayerService instance = ChillPlayerService._();

  static const MethodChannel _deviceMusic = MethodChannel(
    'com.pimpo.app/device_music',
  );

  static const Map<String, String> _headers = <String, String>{
    'User-Agent': 'Pimpo/1.0.4',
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
    'Full Track',
    'Live Radio',
    'On Device',
    'Downloaded',
    '30s Preview',
  };

  static bool isPreviewTrack(MusicTrack track) {
    final String badge = track.badge.trim();
    return track.isPreviewTrack ||
        badge == '30s Preview' ||
        badge == 'Preview' ||
        track.id.startsWith('preview_');
  }

  static bool isLiveTrack(MusicTrack track) {
    return track.isRadio ||
        track.isLive ||
        track.badge.trim() == 'Live Radio' ||
        track.id.startsWith('radio_');
  }

  static String badgeLabel(MusicTrack track) {
    if (isPreviewTrack(track)) return '30s Preview';
    if (isLiveTrack(track)) return 'Live Radio';
    final String badge = track.badge.trim();
    final String path = track.localPath.replaceAll('\\', '/');
    if (badge == 'Downloaded' ||
        badge == 'Downloads' ||
        path.contains('/pimpo_cache/music/')) {
      return 'Downloaded';
    }
    if (track.isLocal) return 'On Device';
    if (badge == 'Full Track' ||
        badge == 'Archive' ||
        track.isFullTrack ||
        track.audioUrl.trim().isNotEmpty) {
      return 'Full Track';
    }
    return badge.isEmpty ? '' : 'Full Track';
  }

  static int rankOf(MusicTrack track) {
    final String label = badgeLabel(track);
    if (label == 'Downloaded') return 0;
    if (label == 'Full Track' || label == 'On Device') return 1;
    if (label == 'Live Radio') return 2;
    return 3;
  }

  static List<MusicTrack> sortAndDedupe(Iterable<MusicTrack> tracks) {
    final List<MusicTrack> normalized = <MusicTrack>[];
    for (final MusicTrack track in tracks) {
      if (!track.isPlayable) continue;
      final String label = badgeLabel(track);
      if (label.isNotEmpty) track.badge = label;
      if (label == 'Live Radio') {
        track.isRadio = true;
        track.isLive = true;
        track.isFullTrack = false;
      } else if (label == '30s Preview') {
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
    return search(q, chip: clean, includePreviews: includePreviews);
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
    final List<MusicTrack> out = <MusicTrack>[...stations];
    final Set<String> seenUrls =
        out.map((MusicTrack t) => t.audioUrl).toSet();
    for (final MusicTrack fallback in fallbackStations) {
      if (seenUrls.add(fallback.audioUrl)) {
        fallback.isLive = true;
        fallback.isFullTrack = false;
        fallback.isRadio = true;
        fallback.badge = 'Live Radio';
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
          badge: 'Full Track',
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
        badge: 'Full Track',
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
          badge: 'Full Track',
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
          artist: 'Live Radio · $label',
          audioUrl: stream,
          isRadio: true,
          isLive: true,
          badge: 'Live Radio',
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
          badge: '30s Preview',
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
          badge: '30s Preview',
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
        final MusicTrack track = MusicTrack(
          id: 'device_${id.isEmpty ? _stableHash(path) : id}',
          title: title.isEmpty ? 'Local audio' : title,
          artist: artist.isEmpty ? 'Unknown artist' : artist,
          audioUrl: '',
          localPath: path,
          durationMs: durationMs,
          badge: 'On Device',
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
      track.badge = 'Downloaded';
      track.isFullTrack = true;
      track.isRadio = false;
      track.isLive = false;
      out.add(track);
    }
    return out;
  }
}

/// Queue engine facade over the single [MusicPlayerService] AudioPlayer.
///
/// Every visible list tap loads the entire visible track list into the queue
/// and selects the tapped index so Next/Previous/Shuffle/Repeat stay in sync.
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
