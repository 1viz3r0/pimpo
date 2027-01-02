import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'app_state.dart';

/// Multi-library music hub for Pimpo Chill.
///
/// Unified search across full-track, open archive and preview catalogs with
/// clean Pimpo labels. No third-party brand names are shown in the UI.
class ChillService {
  ChillService._();

  static const List<String> filterChips = <String>[
    'Hindi',
    'Punjabi',
    'English',
    'Bollywood',
    'Lo-Fi',
    'Hip-Hop',
    'Chill',
  ];

  static const List<String> genres = filterChips;

  static const Map<String, String> _headers = <String, String>{
    'User-Agent': 'Pimpo/0.9.12',
    'Accept': 'application/json',
  };

  static const MethodChannel _deviceMusic = MethodChannel(
    'com.pimpo.app/device_music',
  );

  static const Map<String, String> _radioTags = <String, String>{
    'Hindi': 'hindi',
    'Punjabi': 'punjabi',
    'English': 'english',
    'Bollywood': 'bollywood',
    'Lo-Fi': 'lofi',
    'Hip-Hop': 'hip-hop',
    'Chill': 'chill',
  };

  static const Set<String> _indiaChips = <String>{
    'Hindi',
    'Punjabi',
    'Bollywood',
  };

  static const List<String> _bannedBrands = <String>[
    'audius',
    'deezer',
    'itunes',
    'internet archive',
    'archive',
    'radio browser',
    'radio-browser',
    'somafm',
    'soma fm',
    'spotify',
    'supabase',
    'webrtc',
    'github',
  ];

  static List<MusicTrack> get fallbackStations => <MusicTrack>[
    MusicTrack(
      id: 'radio_pimpo_groove',
      title: 'Pimpo Chill',
      artist: 'Pimpo · 24/7 Live Radio',
      audioUrl: 'https://ice1.somafm.com/groovesalad-128-mp3',
      isRadio: true,
      badge: 'Live Radio',
    ),
    MusicTrack(
      id: 'radio_pimpo_lush',
      title: 'Pimpo Lush',
      artist: 'Pimpo · 24/7 Live Radio',
      audioUrl: 'https://ice1.somafm.com/lush-128-mp3',
      isRadio: true,
      badge: 'Live Radio',
    ),
    MusicTrack(
      id: 'radio_pimpo_drone',
      title: 'Pimpo Drift',
      artist: 'Pimpo · 24/7 Live Radio',
      audioUrl: 'https://ice1.somafm.com/dronezone-128-mp3',
      isRadio: true,
      badge: 'Live Radio',
    ),
    MusicTrack(
      id: 'radio_pimpo_vapor',
      title: 'Pimpo Nights',
      artist: 'Pimpo · 24/7 Live Radio',
      audioUrl: 'https://ice1.somafm.com/vaporwaves-128-mp3',
      isRadio: true,
      badge: 'Live Radio',
    ),
  ];

  static String streamUrl(String id) =>
      'https://api.audius.co/v1/tracks/$id/stream?app_name=Pimpo';

  static String _stableHash(String value) {
    int hash = 0;
    for (final int code in value.codeUnits) {
      hash = ((hash * 31) + code) & 0x7fffffff;
    }
    return hash.toRadixString(16);
  }

  static String safeKey(String raw) =>
      raw.trim().replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');

  static List<MusicTrack> _dedupe(Iterable<MusicTrack> tracks) {
    final List<MusicTrack> out = <MusicTrack>[];
    final Set<String> ids = <String>{};
    final Set<String> keys = <String>{};
    for (final MusicTrack track in tracks) {
      if (!track.isPlayable) continue;
      final String titleKey = track.title.trim().toLowerCase().replaceAll(
        RegExp(r'\s+'),
        ' ',
      );
      final String artistKey = track.artist.trim().toLowerCase().replaceAll(
        RegExp(r'\s+'),
        ' ',
      );
      final String key = '$titleKey|$artistKey';
      if (ids.contains(track.id)) continue;
      if (titleKey.isNotEmpty && keys.contains(key)) continue;
      ids.add(track.id);
      if (titleKey.isNotEmpty) keys.add(key);
      out.add(track);
    }
    return out;
  }

  /// Discovers songs for a language/mood chip.
  static Future<List<MusicTrack>> discover(String chip) async {
    final String clean = chip.trim().isEmpty ? filterChips.last : chip.trim();
    const Set<String> moodChips = <String>{'Lo-Fi', 'Hip-Hop', 'Chill'};
    if (!moodChips.contains(clean)) return searchAll(clean);
    final List<List<MusicTrack>> parts = await Future.wait<List<MusicTrack>>(
      <Future<List<MusicTrack>>>[
        _safeSource(_audiusTrending(clean)),
        searchAll(clean),
      ],
    );
    return _dedupe(parts.expand((List<MusicTrack> list) => list));
  }

  /// Unified multi-library search: parallel requests, 6s timeout per source,
  /// deduplicated, and never throws if one source is slow or offline.
  static Future<List<MusicTrack>> searchAll(String query) async {
    final String q = query.trim();
    if (q.isEmpty) return const <MusicTrack>[];
    final List<List<MusicTrack>> groups =
        await Future.wait<List<MusicTrack>>(<Future<List<MusicTrack>>>[
          _safeSource(_audiusSearch(q)),
          _safeSource(_archiveSearch(q)),
          _safeSource(_previewSearch(q)),
        ]);
    return _dedupe(groups.expand((List<MusicTrack> list) => list));
  }

  static Future<List<MusicTrack>> _safeSource(
    Future<List<MusicTrack>> future,
  ) async {
    try {
      return await future.timeout(
        const Duration(seconds: 6),
        onTimeout: () => const <MusicTrack>[],
      );
    } catch (_) {
      return const <MusicTrack>[];
    }
  }

  // ---------------------------------------------------------------------------
  // Full tracks
  // ---------------------------------------------------------------------------

  static Future<List<MusicTrack>> _audiusSearch(String query) async {
    final Uri uri = Uri.parse(
      'https://api.audius.co/v1/tracks/search?query=${Uri.encodeQueryComponent(query)}&app_name=Pimpo',
    );
    final http.Response res = await http
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 6));
    if (res.statusCode < 200 || res.statusCode >= 300)
      return const <MusicTrack>[];
    return _parseAudius(res.body);
  }

  static Future<List<MusicTrack>> _audiusTrending(String genre) async {
    final Uri uri = Uri.parse(
      'https://api.audius.co/v1/tracks/trending?genre=${Uri.encodeQueryComponent(genre)}&app_name=Pimpo',
    );
    final http.Response res = await http
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 6));
    if (res.statusCode < 200 || res.statusCode >= 300)
      return const <MusicTrack>[];
    return _parseAudius(res.body);
  }

  static List<MusicTrack> _parseAudius(String rawBody) {
    final dynamic decoded = jsonDecode(rawBody);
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
      if (artist.isEmpty)
        artist = (item['artist'] ?? 'Chill').toString().trim();
      int durationMs = 0;
      final Object? duration = item['duration'];
      if (duration is num) durationMs = (duration * 1000).round();
      out.add(
        MusicTrack(
          id: 'online_$id',
          title: title.isEmpty ? 'Untitled' : title,
          artist: artist.isEmpty ? 'Chill' : artist,
          audioUrl: streamUrl(id),
          durationMs: durationMs,
          artworkUrl: _artworkUrl(item),
          badge: 'Full Track',
          downloadable: true,
        ),
      );
      if (out.length >= 12) break;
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
        if (value.startsWith('http://') || value.startsWith('https://'))
          return value;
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
        if (value.startsWith('http://') || value.startsWith('https://'))
          return value;
      }
    }
    final String direct = (item['artwork_url'] ?? '').toString().trim();
    if (direct.startsWith('http://') || direct.startsWith('https://'))
      return direct;
    return '';
  }

  // ---------------------------------------------------------------------------
  // Open Archive full MP3s
  // ---------------------------------------------------------------------------

  static Future<List<MusicTrack>> _archiveSearch(String query) async {
    final String q = '($query) AND mediatype:audio AND format:"VBR MP3"';
    final Uri searchUri = Uri.parse(
      'https://archive.org/advancedsearch.php?q=${Uri.encodeQueryComponent(q)}&fl[]=identifier,title,creator&rows=8&output=json',
    );
    final http.Response res = await http
        .get(searchUri, headers: _headers)
        .timeout(const Duration(seconds: 6));
    if (res.statusCode < 200 || res.statusCode >= 300)
      return const <MusicTrack>[];
    final dynamic decoded = jsonDecode(res.body);
    if (decoded is! Map) return const <MusicTrack>[];
    final Object? responseObj = decoded['response'];
    if (responseObj is! Map) return const <MusicTrack>[];
    final Object? docsRaw = responseObj['docs'];
    if (docsRaw is! List) return const <MusicTrack>[];
    final List<Map<String, dynamic>> docs = <Map<String, dynamic>>[];
    for (final Object? raw in docsRaw) {
      if (raw is Map) docs.add(Map<String, dynamic>.from(raw));
      if (docs.length >= 8) break;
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
      final http.Response res = await http
          .get(metaUri, headers: _headers)
          .timeout(const Duration(seconds: 6));
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      final dynamic decoded = jsonDecode(res.body);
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
      if (seconds != null && seconds > 0) durationMs = (seconds * 1000).round();
      final String title = titleRaw.isEmpty ? identifier : titleRaw;
      return MusicTrack(
        id: 'archive_${safeKey(identifier)}_${_stableHash(fileName)}',
        title: title,
        artist: creator.isEmpty ? 'Unknown artist' : creator,
        audioUrl:
            'https://archive.org/download/${Uri.encodeComponent(identifier)}/$encodedPath',
        durationMs: durationMs,
        artworkUrl:
            'https://archive.org/services/img/${Uri.encodeComponent(identifier)}',
        badge: 'FULL',
        downloadable: true,
      );
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // Global preview catalog (Deezer + iTunes fallback)
  // ---------------------------------------------------------------------------

  static Future<List<MusicTrack>> _previewSearch(String query) async {
    final List<MusicTrack> primary = await _deezerSearch(query);
    if (primary.isNotEmpty) return primary;
    return _itunesSearch(query);
  }

  static Future<List<MusicTrack>> _deezerSearch(String query) async {
    try {
      final Uri uri = Uri.parse(
        'https://api.deezer.com/search?q=${Uri.encodeQueryComponent(query)}&limit=10',
      );
      final http.Response res = await http
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 6));
      if (res.statusCode < 200 || res.statusCode >= 300)
        return const <MusicTrack>[];
      final dynamic decoded = jsonDecode(res.body);
      if (decoded is! Map) return const <MusicTrack>[];
      final Object? data = decoded['data'];
      if (data is! List) return const <MusicTrack>[];
      final List<MusicTrack> out = <MusicTrack>[];
      for (final dynamic raw in data) {
        if (raw is! Map) continue;
        final Map<String, dynamic> item = Map<String, dynamic>.from(raw);
        final String id = (item['id'] ?? '').toString().trim();
        final String preview = (item['preview'] ?? '').toString().trim();
        if (id.isEmpty || preview.isEmpty) continue;
        String artist = '';
        final Object? artistObj = item['artist'];
        if (artistObj is Map)
          artist = (artistObj['name'] ?? '').toString().trim();
        String artwork = '';
        final Object? album = item['album'];
        if (album is Map) {
          artwork = (album['cover_medium'] ?? album['cover_big'] ?? '')
              .toString()
              .trim();
        }
        int durationMs = 0;
        final Object? duration = item['duration'];
        if (duration is num) durationMs = (duration * 1000).round();
        final String title = (item['title'] ?? 'Untitled').toString().trim();
        out.add(
          MusicTrack(
            id: 'preview_deezer_$id',
            title: title.isEmpty ? 'Untitled' : title,
            artist: artist.isEmpty ? 'Preview' : artist,
            audioUrl: preview,
            durationMs: durationMs,
            artworkUrl: artwork,
            badge: 'Preview',
          ),
        );
        if (out.length >= 10) break;
      }
      return out;
    } catch (_) {
      return const <MusicTrack>[];
    }
  }

  static Future<List<MusicTrack>> _itunesSearch(String query) async {
    try {
      final Uri uri = Uri.parse(
        'https://itunes.apple.com/search?term=${Uri.encodeQueryComponent(query)}&media=music&entity=song&country=IN&limit=10',
      );
      final http.Response res = await http
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 6));
      if (res.statusCode < 200 || res.statusCode >= 300)
        return const <MusicTrack>[];
      final dynamic decoded = jsonDecode(res.body);
      if (decoded is! Map) return const <MusicTrack>[];
      final Object? results = decoded['results'];
      if (results is! List) return const <MusicTrack>[];
      final List<MusicTrack> out = <MusicTrack>[];
      for (final dynamic raw in results) {
        if (raw is! Map) continue;
        final Map<String, dynamic> item = Map<String, dynamic>.from(raw);
        final String id = (item['trackId'] ?? '').toString().trim();
        final String preview = (item['previewUrl'] ?? '').toString().trim();
        if (id.isEmpty || preview.isEmpty) continue;
        final String title = (item['trackName'] ?? 'Untitled')
            .toString()
            .trim();
        final String artist = (item['artistName'] ?? 'Preview')
            .toString()
            .trim();
        final String artwork = (item['artworkUrl100'] ?? '')
            .toString()
            .trim()
            .replaceAll('100x100', '300x300');
        int durationMs = 0;
        final Object? time = item['trackTimeMillis'];
        if (time is num) durationMs = time.toInt();
        out.add(
          MusicTrack(
            id: 'preview_itunes_$id',
            title: title.isEmpty ? 'Untitled' : title,
            artist: artist.isEmpty ? 'Preview' : artist,
            audioUrl: preview,
            durationMs: durationMs,
            artworkUrl: artwork,
            badge: 'Preview',
          ),
        );
        if (out.length >= 10) break;
      }
      return out;
    } catch (_) {
      return const <MusicTrack>[];
    }
  }

  // ---------------------------------------------------------------------------
  // Live radio
  // ---------------------------------------------------------------------------

  static String sanitizeStationName(
    String raw, {
    required String chip,
    required int index,
  }) {
    String name = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    for (final String brand in _bannedBrands) {
      name = name.replaceAll(
        RegExp(RegExp.escape(brand), caseSensitive: false),
        ' ',
      );
    }
    name = name.replaceAll(RegExp(r'[\s\-_|·:]+'), ' ').trim();
    if (name.length > 54) name = name.substring(0, 54).trim();
    if (name.isEmpty) return 'Live $chip Radio ${index + 1}';
    return name;
  }

  static Future<List<MusicTrack>> fetchRadioStations(String chip) async {
    final String cleanChip = filterChips.contains(chip) ? chip : 'Chill';
    final String tag = _radioTags[cleanChip] ?? 'chill';
    final List<MusicTrack> stations = <MusicTrack>[];
    try {
      String url =
          'https://de1.api.radio-browser.info/json/stations/search?tag=${Uri.encodeQueryComponent(tag)}&limit=20&hidebroken=true&order=clickcount&reverse=true';
      if (_indiaChips.contains(cleanChip)) url += '&countrycode=IN';
      final http.Response res = await http
          .get(Uri.parse(url), headers: _headers)
          .timeout(const Duration(seconds: 6));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final dynamic decoded = jsonDecode(res.body);
        if (decoded is List) {
          int index = 0;
          for (final dynamic raw in decoded) {
            if (raw is! Map) continue;
            final String stream = (raw['url_resolved'] ?? raw['url'] ?? '')
                .toString()
                .trim();
            if (stream.isEmpty) continue;
            final String rawName = (raw['name'] ?? '').toString();
            final String title = sanitizeStationName(
              rawName,
              chip: cleanChip,
              index: index,
            );
            final String uuid = (raw['stationuuid'] ?? 'station_$index')
                .toString();
            stations.add(
              MusicTrack(
                id: 'radio_$uuid',
                title: title,
                artist: 'Live Radio · $cleanChip',
                audioUrl: stream,
                isRadio: true,
                badge: 'Live Radio',
              ),
            );
            index++;
            if (index >= 20) break;
          }
        }
      }
    } catch (_) {
      // Curated fallbacks below keep radio available if the directory fails.
    }
    final Set<String> seenUrls = stations
        .map((MusicTrack t) => t.audioUrl)
        .toSet();
    for (final MusicTrack fallback in fallbackStations) {
      if (seenUrls.add(fallback.audioUrl)) stations.add(fallback);
    }
    return stations;
  }

  // ---------------------------------------------------------------------------
  // On-device audio scan
  // ---------------------------------------------------------------------------

  static Future<List<MusicTrack>> scanDeviceAudio() async {
    if (kIsWeb || !Platform.isAndroid) return const <MusicTrack>[];
    try {
      final dynamic result = await _deviceMusic.invokeMethod<dynamic>(
        'scanDeviceAudio',
      );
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
        out.add(
          MusicTrack(
            id: 'device_${id.isEmpty ? _stableHash(path) : id}',
            title: title.isEmpty ? 'Local audio' : title,
            artist: artist.isEmpty ? 'My Phone' : artist,
            audioUrl: '',
            localPath: path,
            durationMs: durationMs,
            badge: 'My Phone',
          ),
        );
      }
      return out;
    } catch (_) {
      return const <MusicTrack>[];
    }
  }
}
