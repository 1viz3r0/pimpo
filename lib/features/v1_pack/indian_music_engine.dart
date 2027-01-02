import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/app_state.dart';
import '../../core/download_service.dart';
import '../../core/supabase_service.dart';

/// v1.2.0 3-layer Indian & Global full-length music engine.
///
/// Layer 1: Full Songs (cached in public.music_cache, API key from app_config
///          `yt_api_key`, embedded native player with "Full Song" badge).
/// Layer 2: 24/7 Indian Live Radio from radio-browser (countrycode=IN).
/// Layer 3: Shared Pimpo MP3 Vault (public.pimpo_tracks), Audius full /stream
///          redirect-resolved, Internet Archive .mp3, on-device MediaStore
///          and Music/Pimpo downloads.
class IndianMusicEngine {
  IndianMusicEngine._();

  static final IndianMusicEngine instance = IndianMusicEngine._();

  static const MethodChannel _deviceMusic = MethodChannel(
    'com.pimpo.app/device_music',
  );

  static const List<String> radioChips = <String>[
    'All',
    'Punjabi',
    'Bollywood',
    'Hindi',
    '90s Hindi',
    'Sufi',
    'Hindi Lo-Fi',
    'English',
  ];

  static const Map<String, String> _radioTagByChip = <String, String>{
    'All': 'hindi',
    'Punjabi': 'punjabi',
    'Bollywood': 'bollywood',
    'Hindi': 'hindi',
    '90s Hindi': '90s',
    'Sufi': 'sufi',
    'Hindi Lo-Fi': 'lofi',
    'English': 'english',
  };

  static const Map<String, String> _headers = <String, String>{
    'User-Agent': 'Pimpo/1.2.0',
    'Accept': 'application/json',
  };

  SupabaseClient? get _client => SupabaseService.client;

  // ---------------------------------------------------------------------------
  // Layer 1 — Full Songs (cache +YouTube Data API search, zero-quota cache)
  // ---------------------------------------------------------------------------

  Future<List<MusicTrack>> searchFullSongs(String query) async {
    final String q = query.trim();
    final String key = q.toLowerCase().trim();
    if (key.isEmpty) return const <MusicTrack>[];

    final List<MusicTrack> cached = await _readCache(key);
    if (cached.isNotEmpty) return cached;

    final String apiKey = await _apiKey();
    if (apiKey.isEmpty) return const <MusicTrack>[];

    final Uri uri = Uri.parse(
      'https://www.googleapis.com/youtube/v3/search?part=snippet&type=video'
      '&videoCategoryId=10&videoEmbeddable=true&maxResults=15&regionCode=IN'
      '&q=${Uri.encodeQueryComponent(q)}&key=${Uri.encodeQueryComponent(apiKey)}',
    );
    try {
      final http.Response res = await http
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 7));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return const <MusicTrack>[];
      }
      final Object? decoded = jsonDecode(res.body);
      if (decoded is! Map) return const <MusicTrack>[];
      final Object? items = decoded['items'];
      if (items is! List) return const <MusicTrack>[];
      final List<MusicTrack> out = <MusicTrack>[];
      for (final Object? raw in items) {
        if (raw is! Map) continue;
        final Map<String, dynamic> item = Map<String, dynamic>.from(raw);
        String videoId = '';
        final Object? idObj = item['id'];
        if (idObj is Map) {
          videoId = (idObj['videoId'] ?? '').toString().trim();
        } else if (idObj is String) {
          videoId = idObj.trim();
        }
        if (videoId.isEmpty) continue;
        final Object? snippetRaw = item['snippet'];
        if (snippetRaw is! Map) continue;
        final Map<String, dynamic> snippet = Map<String, dynamic>.from(snippetRaw);
        final String title = _cleanText((snippet['title'] ?? 'Untitled').toString());
        final String artist = _cleanText((snippet['channelTitle'] ?? 'Unknown artist').toString());
        String artwork = '';
        final Object? thumbs = snippet['thumbnails'];
        if (thumbs is Map) {
          for (final String size in const <String>['high', 'medium', 'default']) {
            final Object? t = thumbs[size];
            if (t is Map) {
              final String url = (t['url'] ?? '').toString().trim();
              if (url.isNotEmpty) {
                artwork = url;
                break;
              }
            }
          }
        }
        out.add(
          MusicTrack(
            id: 'embed_$videoId',
            title: title.isEmpty ? 'Full Song' : title,
            artist: artist.isEmpty ? 'Unknown artist' : artist,
            audioUrl: 'https://www.youtube.com/watch?v=$videoId',
            artworkUrl: artwork,
            badge: 'Full Song',
            isEmbedFullSong: true,
            videoId: videoId,
            isFullTrack: true,
            durationMs: 0,
          ),
        );
        if (out.length >= 15) break;
      }
      if (out.isNotEmpty) await _writeCache(key, out);
      return out;
    } catch (_) {
      return const <MusicTrack>[];
    }
  }

  Future<String> _apiKey() async {
    try {
      final Map<String, dynamic>? cfg = await SupabaseService.fetchAppConfig('yt_api_key');
      if (cfg == null) return '';
      for (final String field in const <String>['key', 'api_key', 'value', 'yt_api_key']) {
        final String v = (cfg[field] ?? '').toString().trim();
        if (v.isNotEmpty) return v;
      }
      return '';
    } catch (_) {
      return '';
    }
  }

  Future<List<MusicTrack>> _readCache(String key) async {
    final SupabaseClient? client = _client;
    if (client == null) return const <MusicTrack>[];
    try {
      final dynamic row = await client
          .from('music_cache')
          .select()
          .eq('query', key)
          .limit(1)
          .maybeSingle()
          .timeout(const Duration(seconds: 5));
      if (row is! Map) return const <MusicTrack>[];
      final Object? raw = row['results'] ?? row['tracks'];
      Object? decoded = raw;
      if (raw is String && raw.trim().isNotEmpty) {
        try {
          decoded = jsonDecode(raw);
        } catch (_) {
          return const <MusicTrack>[];
        }
      }
      if (decoded is! List) return const <MusicTrack>[];
      final List<MusicTrack> out = <MusicTrack>[];
      for (final Object? item in decoded) {
        if (item is! Map) continue;
        final Map<String, dynamic> m = Map<String, dynamic>.from(item);
        String videoId = (m['video_id'] ?? m['videoId'] ?? '').toString().trim();
        if (videoId.isEmpty) {
          final String id = (m['id'] ?? '').toString().trim();
          if (id.startsWith('embed_')) videoId = id.substring(6);
        }
        if (videoId.isEmpty) continue;
        final String title = _cleanText((m['title'] ?? 'Untitled').toString());
        final String artist = _cleanText((m['artist'] ?? m['channelTitle'] ?? 'Unknown artist').toString());
        final String art = (m['artworkUrl'] ?? m['artwork_url'] ?? m['thumbnail'] ?? '').toString().trim();
        out.add(
          MusicTrack(
            id: 'embed_$videoId',
            title: title.isEmpty ? 'Full Song' : title,
            artist: artist.isEmpty ? 'Unknown artist' : artist,
            audioUrl: 'https://www.youtube.com/watch?v=$videoId',
            artworkUrl: art,
            badge: 'Full Song',
            isEmbedFullSong: true,
            videoId: videoId,
            isFullTrack: true,
          ),
        );
        if (out.length >= 15) break;
      }
      return out;
    } catch (_) {
      return const <MusicTrack>[];
    }
  }

  Future<void> _writeCache(String key, List<MusicTrack> tracks) async {
    final SupabaseClient? client = _client;
    if (client == null) return;
    final List<Map<String, dynamic>> rows = <Map<String, dynamic>>[
      for (final MusicTrack t in tracks)
        <String, dynamic>{
          'id': t.id,
          'video_id': t.videoId,
          'title': t.title,
          'artist': t.artist,
          'artworkUrl': t.artworkUrl,
        },
    ];
    final Map<String, dynamic> payload = <String, dynamic>{
      'query': key,
      'results': jsonEncode(rows),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    try {
      await client
          .from('music_cache')
          .upsert(payload, onConflict: 'query')
          .timeout(const Duration(seconds: 5));
    } catch (_) {
      try {
        await client.from('music_cache').insert(payload).timeout(const Duration(seconds: 5));
      } catch (_) {}
    }
  }

  static String _cleanText(String raw) {
    return raw
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .trim();
  }

  // ---------------------------------------------------------------------------
  // Layer 2 — 24/7 Indian Live Radio (zero-key, countrycode=IN)
  // ---------------------------------------------------------------------------

  Future<List<MusicTrack>> radioStations(String chip) async {
    final String clean = radioChips.contains(chip.trim()) ? chip.trim() : 'All';
    final String tag = _radioTagByChip[clean] ?? 'hindi';
    final Uri uri = Uri.parse(
      'https://de1.api.radio-browser.info/json/stations/search?countrycode=IN'
      '&tag=${Uri.encodeQueryComponent(tag)}&limit=20&hidebroken=true'
      '&order=clickcount&reverse=true',
    );
    try {
      final http.Response res = await http
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 7));
      if (res.statusCode < 200 || res.statusCode >= 300) return const <MusicTrack>[];
      final Object? decoded = jsonDecode(res.body);
      if (decoded is! List) return const <MusicTrack>[];
      final List<MusicTrack> out = <MusicTrack>[];
      int index = 0;
      for (final Object? raw in decoded) {
        if (raw is! Map) continue;
        final String stream = (raw['url_resolved'] ?? raw['url'] ?? '').toString().trim();
        if (stream.isEmpty) continue;
        final String rawName = _cleanText((raw['name'] ?? 'Live Radio').toString());
        final String title = rawName
            .replaceAll(RegExp(r'\s*[-|·]\s*'), ' · ')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        final String uuid = (raw['stationuuid'] ?? 'station_$index').toString();
        out.add(
          MusicTrack(
            id: 'radio_$uuid',
            title: title.isEmpty ? 'Live Radio' : title,
            artist: 'LIVE · $clean',
            audioUrl: stream,
            isRadio: true,
            isLive: true,
            badge: 'LIVE',
          ),
        );
        index++;
        if (index >= 20) break;
      }
      return out;
    } catch (_) {
      return const <MusicTrack>[];
    }
  }

  // ---------------------------------------------------------------------------
  // Layer 3 — Shared Pimpo MP3 Vault + open full tracks + on-device
  // ---------------------------------------------------------------------------

  Future<List<MusicTrack>> searchAll(String query, {String chip = 'All'}) async {
    final List<List<MusicTrack>> groups = await Future.wait<List<MusicTrack>>(
      <Future<List<MusicTrack>>>[
        _safe(searchFullSongs(query)),
        _safe(searchVault(query)),
        _safe(searchOpenFull(query)),
        _safe(radioStations(chip)),
      ],
    );
    return _sortDedupe(groups.expand((List<MusicTrack> l) => l));
  }

  Future<List<MusicTrack>> discover(String chip) async {
    final String clean = chip.trim();
    final bool radioChip = radioChips.contains(clean) && clean != 'All';
    final List<List<MusicTrack>> groups = await Future.wait<List<MusicTrack>>(
      <Future<List<MusicTrack>>>[
        _safe(radioStations(clean)),
        _safe(searchVault('')),
        _safe(_audiusTrending()),
        if (!radioChip) _safe(_archiveSearch(clean == 'All' || clean.isEmpty ? 'hindi songs' : clean)),
        if (!radioChip) _safe(searchOpenFull('')),
      ],
    );
    return _sortDedupe(groups.expand((List<MusicTrack> l) => l));
  }

  Future<List<MusicTrack>> searchOpenFull(String query) async {
    final List<List<MusicTrack>> groups = await Future.wait<List<MusicTrack>>(
      <Future<List<MusicTrack>>>[
        _safe(query.trim().isEmpty ? _audiusTrending() : _audiusSearch(query)),
        _safe(query.trim().isEmpty ? Future<List<MusicTrack>>.value(const <MusicTrack>[]) : _archiveSearch(query)),
        _safe(_deviceTracks(query)),
        _safe(_musicPimpoTracks(query)),
      ],
    );
    return _sortDedupe(groups.expand((List<MusicTrack> l) => l));
  }

  Future<List<MusicTrack>> searchVault(String query) async {
    final SupabaseClient? client = _client;
    if (client == null) return const <MusicTrack>[];
    final String q = query.trim().toLowerCase();
    try {
      final List<dynamic> rows = await client
          .from('pimpo_tracks')
          .select()
          .order('created_at', ascending: false)
          .limit(60)
          .timeout(const Duration(seconds: 6));
      final List<MusicTrack> out = <MusicTrack>[];
      for (final dynamic raw in rows) {
        if (raw is! Map) continue;
        final Map<String, dynamic> m = Map<String, dynamic>.from(raw);
        final String url = (m['audio_url'] ?? m['url'] ?? m['public_url'] ?? '').toString().trim();
        if (url.isEmpty) continue;
        final String title = (m['title'] ?? 'Untitled').toString().trim();
        final String artist = (m['artist'] ?? m['uploader_name'] ?? 'Pimpo Vault').toString().trim();
        if (q.isNotEmpty &&
            !title.toLowerCase().contains(q) &&
            !artist.toLowerCase().contains(q)) {
          continue;
        }
        final String id = (m['id'] ?? url.hashCode.toString()).toString();
        final Object? dur = m['duration_ms'] ?? m['durationMs'];
        out.add(
          MusicTrack(
            id: 'vault_$id',
            title: title.isEmpty ? 'Untitled' : title,
            artist: artist.isEmpty ? 'Pimpo Vault' : artist,
            audioUrl: url,
            uploadedBy: (m['uploaded_by'] ?? m['uploadedBy'] ?? '').toString(),
            uploaderName: (m['uploader_name'] ?? m['uploaderName'] ?? '').toString(),
            durationMs: dur is num ? dur.toInt() : 0,
            artworkUrl: (m['artwork_url'] ?? m['artworkUrl'] ?? '').toString(),
            badge: 'VAULT',
            isVault: true,
            isFullTrack: true,
            downloadable: true,
          ),
        );
      }
      return out;
    } catch (_) {
      return const <MusicTrack>[];
    }
  }

  Future<MusicTrack?> uploadVaultMp3({
    required String title,
    required String artist,
    required List<int> bytes,
    int durationMs = 0,
  }) async {
    if (bytes.isEmpty) return null;
    final SupabaseClient? client = _client;
    if (client == null) return null;
    try {
      final String id = 'vault_${DateTime.now().microsecondsSinceEpoch}';
      final String path = 'vault/$id.mp3';
      await client.storage.from(SupabaseService.mediaBucket).uploadBinary(
            path,
            Uint8List.fromList(bytes),
            fileOptions: const FileOptions(contentType: 'audio/mpeg', upsert: true),
          );
      final String url = client.storage.from(SupabaseService.mediaBucket).getPublicUrl(path);
      final String cleanTitle = title.trim().isEmpty ? 'Untitled' : title.trim();
      final String cleanArtist = artist.trim().isEmpty ? 'Pimpo Vault' : artist.trim();
      final Map<String, dynamic> row = <String, dynamic>{
        'id': id,
        'title': cleanTitle,
        'artist': cleanArtist,
        'audio_url': url,
        'uploaded_by': '',
        'uploader_name': cleanArtist,
        'duration_ms': durationMs,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      };
      try {
        await client.from('pimpo_tracks').insert(row).timeout(const Duration(seconds: 6));
      } catch (_) {
        try {
          await SupabaseService.safeInsert('pimpo_tracks', row, upsert: false);
        } catch (_) {}
      }
      return MusicTrack(
        id: id,
        title: cleanTitle,
        artist: cleanArtist,
        audioUrl: url,
        uploaderName: cleanArtist,
        durationMs: durationMs,
        badge: 'VAULT',
        isVault: true,
        isFullTrack: true,
        downloadable: true,
      );
    } catch (_) {
      return null;
    }
  }

  Future<List<MusicTrack>> _audiusSearch(String query) async {
    if (query.trim().isEmpty) return const <MusicTrack>[];
    final Uri uri = Uri.parse(
      'https://api.audius.co/v1/tracks/search?query=${Uri.encodeQueryComponent(query.trim())}&app_name=Pimpo',
    );
    final dynamic decoded = await _getJson(uri);
    return _parseAudius(decoded, 15);
  }

  Future<List<MusicTrack>> _audiusTrending() async {
    final Uri uri = Uri.parse('https://api.audius.co/v1/tracks/trending?app_name=Pimpo');
    final dynamic decoded = await _getJson(uri);
    return _parseAudius(decoded, 12);
  }

  Future<List<MusicTrack>> _parseAudius(dynamic decoded, int limit) async {
    if (decoded is! Map) return const <MusicTrack>[];
    final Object? data = decoded['data'];
    if (data is! List) return const <MusicTrack>[];
    final List<MusicTrack> base = <MusicTrack>[];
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
      if (artist.isEmpty) artist = (item['artist'] ?? 'Unknown artist').toString().trim();
      int durationMs = 0;
      final Object? duration = item['duration'];
      if (duration is num && duration > 0) durationMs = (duration * 1000).round();
      String art = '';
      final Object? artwork = item['artwork'];
      if (artwork is Map) {
        for (final String k in const <String>['480x480', '150x150', '1000x1000']) {
          final String v = (artwork[k] ?? '').toString().trim();
          if (v.startsWith('http')) {
            art = v;
            break;
          }
        }
      }
      base.add(
        MusicTrack(
          id: 'online_$id',
          title: title.isEmpty ? 'Untitled' : title,
          artist: artist.isEmpty ? 'Unknown artist' : artist,
          audioUrl: 'https://api.audius.co/v1/tracks/$id/stream?app_name=Pimpo',
          durationMs: durationMs,
          artworkUrl: art,
          badge: 'FULL',
          isFullTrack: true,
          downloadable: true,
        ),
      );
      if (base.length >= limit) break;
    }
    // Resolve redirects for Audius /stream full tracks.
    final List<MusicTrack> resolved = await Future.wait<MusicTrack>(
      base.map((MusicTrack t) async {
        final String finalUrl = await resolveStreamRedirect(t.audioUrl);
        if (finalUrl.isNotEmpty) t.audioUrl = finalUrl;
        return t;
      }),
    );
    return resolved;
  }

  Future<String> resolveStreamRedirect(String url) async {
    String current = url.trim();
    if (current.isEmpty) return current;
    try {
      for (int hop = 0; hop < 3; hop++) {
        final http.Request req = http.Request('HEAD', Uri.parse(current));
        req.followRedirects = false;
        final http.StreamedResponse res = await req.send().timeout(const Duration(seconds: 4));
        final String? loc = res.headers['location'];
        if (res.statusCode >= 300 && res.statusCode < 400 && loc != null && loc.trim().isNotEmpty) {
          current = Uri.parse(current).resolve(loc.trim()).toString();
        } else {
          break;
        }
      }
    } catch (_) {}
    return current;
  }

  Future<List<MusicTrack>> _archiveSearch(String query) async {
    final String q = query.trim();
    if (q.isEmpty) return const <MusicTrack>[];
    try {
      final Uri searchUri = Uri.parse(
        'https://archive.org/advancedsearch.php?q=${Uri.encodeQueryComponent('($q) AND mediatype:audio')}'
        '&fl[]=identifier,title,creator&rows=6&output=json',
      );
      final dynamic decoded = await _getJson(searchUri);
      if (decoded is! Map) return const <MusicTrack>[];
      final Object? responseObj = decoded['response'];
      if (responseObj is! Map) return const <MusicTrack>[];
      final Object? docsRaw = responseObj['docs'];
      if (docsRaw is! List) return const <MusicTrack>[];
      final List<MusicTrack> out = <MusicTrack>[];
      for (final Object? raw in docsRaw) {
        if (raw is! Map) continue;
        final Map<String, dynamic> doc = Map<String, dynamic>.from(raw);
        final String identifier = (doc['identifier'] ?? '').toString().trim();
        if (identifier.isEmpty) continue;
        final dynamic meta = await _getJson(
          Uri.parse('https://archive.org/metadata/$identifier'),
        ).timeout(const Duration(seconds: 5), onTimeout: () => null);
        if (meta is! Map) continue;
        final Object? files = meta['files'];
        if (files is! List) continue;
        String fileName = '';
        for (final Object? f in files) {
          if (f is! Map) continue;
          final String name = (f['name'] ?? '').toString();
          final String lower = name.toLowerCase();
          if (lower.endsWith('.mp3') && !lower.contains('sample')) {
            fileName = name;
            break;
          }
        }
        if (fileName.isEmpty) continue;
        final String title = _cleanText((doc['title'] ?? identifier).toString());
        String artist = '';
        final Object? creator = doc['creator'];
        if (creator is List) {
          artist = creator.map((Object? e) => e.toString()).join(', ');
        } else {
          artist = (creator ?? 'Unknown artist').toString();
        }
        final Uri fileUri = Uri.parse(
          'https://archive.org/download/$identifier/${Uri.encodeComponent(fileName)}',
        );
        out.add(
          MusicTrack(
            id: 'archive_${identifier}_${fileName.hashCode}',
            title: title.isEmpty ? 'Untitled' : title,
            artist: artist.trim().isEmpty ? 'Unknown artist' : artist.trim(),
            audioUrl: fileUri.toString(),
            badge: 'FULL',
            isFullTrack: true,
            downloadable: true,
          ),
        );
        if (out.length >= 8) break;
      }
      return out;
    } catch (_) {
      return const <MusicTrack>[];
    }
  }

  Future<List<MusicTrack>> _deviceTracks(String query) async {
    if (kIsWeb || !Platform.isAndroid) return const <MusicTrack>[];
    final String q = query.trim().toLowerCase();
    try {
      final dynamic result = await _deviceMusic.invokeMethod<dynamic>('scanDeviceAudio');
      if (result is! List) return const <MusicTrack>[];
      final List<MusicTrack> out = <MusicTrack>[];
      for (final dynamic raw in result) {
        if (raw is! Map) continue;
        final String path = (raw['path'] ?? '').toString().trim();
        if (path.isEmpty) continue;
        final String id = (raw['id'] ?? '').toString().trim();
        final String title = (raw['title'] ?? 'Local audio').toString().trim();
        final String artist = (raw['artist'] ?? 'Unknown artist').toString().trim();
        if (q.isNotEmpty &&
            !title.toLowerCase().contains(q) &&
            !artist.toLowerCase().contains(q)) {
          continue;
        }
        int durationMs = 0;
        final Object? dur = raw['durationMs'];
        if (dur is num) durationMs = dur.toInt();
        final String normalized = path.replaceAll('\\', '/');
        final bool saved = normalized.contains('/Music/Pimpo/');
        out.add(
          MusicTrack(
            id: 'device_${id.isEmpty ? path.hashCode : id}',
            title: title.isEmpty ? 'Local audio' : title,
            artist: artist.isEmpty ? 'Unknown artist' : artist,
            audioUrl: '',
            localPath: path,
            savedPath: saved ? 'Music/Pimpo/${normalized.split('/').last}' : '',
            durationMs: durationMs,
            badge: saved ? 'SAVED' : 'On Device',
            isFullTrack: true,
          ),
        );
        if (out.length >= 40) break;
      }
      return out;
    } catch (_) {
      return const <MusicTrack>[];
    }
  }

  Future<List<MusicTrack>> _musicPimpoTracks(String query) async {
    try {
      await DownloadService.instance.load();
    } catch (_) {}
    final String q = query.trim().toLowerCase();
    final List<MusicTrack> out = <MusicTrack>[];
    for (final MusicTrack t in DownloadService.instance.tracks) {
      if (q.isNotEmpty &&
          !t.title.toLowerCase().contains(q) &&
          !t.artist.toLowerCase().contains(q)) {
        continue;
      }
      final String path = '${t.localPath} ${t.savedPath}'.replaceAll('\\', '/');
      if (!path.contains('/Music/Pimpo/') && t.savedPath.trim().isEmpty) continue;
      out.add(t);
    }
    return out;
  }

  Future<dynamic> _getJson(Uri uri) async {
    try {
      final http.Response res = await http
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 6));
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      return jsonDecode(res.body);
    } catch (_) {
      return null;
    }
  }

  static Future<List<MusicTrack>> _safe(Future<List<MusicTrack>> future) async {
    try {
      return await future;
    } catch (_) {
      return const <MusicTrack>[];
    }
  }

  static List<MusicTrack> _sortDedupe(Iterable<MusicTrack> tracks) {
    final List<MusicTrack> list = <MusicTrack>[];
    final Set<String> ids = <String>{};
    final Set<String> keys = <String>{};
    for (final MusicTrack t in tracks) {
      if (!t.isPlayable) continue;
      if (!ids.add(t.id)) continue;
      final String key = '${t.title.toLowerCase()}|${t.artist.toLowerCase()}|${t.videoId}';
      if (!keys.add(key)) continue;
      t.badge = _badgeFor(t);
      list.add(t);
    }
    int rank(MusicTrack t) {
      switch (_badgeFor(t)) {
        case 'SAVED':
          return 0;
        case 'FULL':
        case 'VAULT':
        case 'On Device':
          return 1;
        case 'LIVE':
          return 2;
        default:
          return 3;
      }
    }
    list.sort((MusicTrack a, MusicTrack b) => rank(a).compareTo(rank(b)));
    return list;
  }

  static String _badgeFor(MusicTrack t) {
    if (t.isEmbedFullSong) return 'Full Song';
    if (t.isRadio || t.isLive) return 'LIVE';
    if (t.isSaved) return 'SAVED';
    if (t.isVault) return 'VAULT';
    if (t.isLocal) {
      final String path = '${t.localPath} ${t.savedPath}'.replaceAll('\\', '/');
      if (path.contains('/Music/Pimpo/')) return 'SAVED';
      return 'On Device';
    }
    return 'FULL';
  }
}
