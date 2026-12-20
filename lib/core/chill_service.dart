import 'dart:convert';

import 'package:http/http.dart' as http;

import 'app_state.dart';

/// Ad-free online music catalog for the v0.9.6 Chill Section.
///
/// On-demand full MP3s stream from Audius (zero uploads, zero ads) and 24/7
/// radio stations come from Radio Browser with instant SomaFM fallbacks.
class ChillService {
  ChillService._();

  static const List<String> genres = <String>[
    'Lo-Fi',
    'Ambient',
    'Electronic',
    'Hip-Hop/Rap',
    'Acoustic',
  ];

  static const Map<String, String> _headers = <String, String>{
    'User-Agent': 'Pimpo/0.9.6 (https://github.com/pimpo)',
    'Accept': 'application/json',
  };

  static const String radioBrowserUrl =
      'https://de1.api.radio-browser.info/json/stations/bytag/lofi?limit=15&hidebroken=true&order=clickcount&reverse=true';

  static List<MusicTrack> get fallbackStations => <MusicTrack>[
        MusicTrack(
          id: 'radio_somafm_groovesalad',
          title: 'SomaFM Groove Salad',
          artist: 'SomaFM · 24/7 Radio',
          audioUrl: 'https://ice1.somafm.com/groovesalad-128-mp3',
          isRadio: true,
        ),
        MusicTrack(
          id: 'radio_somafm_lush',
          title: 'SomaFM Lush',
          artist: 'SomaFM · 24/7 Radio',
          audioUrl: 'https://ice1.somafm.com/lush-128-mp3',
          isRadio: true,
        ),
        MusicTrack(
          id: 'radio_somafm_dronezone',
          title: 'SomaFM Drone Zone',
          artist: 'SomaFM · 24/7 Radio',
          audioUrl: 'https://ice1.somafm.com/dronezone-128-mp3',
          isRadio: true,
        ),
        MusicTrack(
          id: 'radio_somafm_vaporwaves',
          title: 'SomaFM Vaporwaves',
          artist: 'SomaFM · 24/7 Radio',
          audioUrl: 'https://ice1.somafm.com/vaporwaves-128-mp3',
          isRadio: true,
        ),
      ];

  static String audiusStreamUrl(String id) =>
      'https://api.audius.co/v1/tracks/$id/stream?app_name=Pimpo';

  static Future<List<MusicTrack>> fetchTrending(String genre) async {
    final Uri uri = Uri.parse(
      'https://api.audius.co/v1/tracks/trending?genre=${Uri.encodeQueryComponent(genre)}&app_name=Pimpo',
    );
    final http.Response res = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 14));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Audius trending failed (${res.statusCode}).');
    }
    return _parseAudius(res.body);
  }

  static Future<List<MusicTrack>> search(String query) async {
    final String q = query.trim();
    if (q.isEmpty) return const <MusicTrack>[];
    final Uri uri = Uri.parse(
      'https://api.audius.co/v1/tracks/search?query=${Uri.encodeQueryComponent(q)}&app_name=Pimpo',
    );
    final http.Response res = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 14));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Audius search failed (${res.statusCode}).');
    }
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
      if (artist.isEmpty) artist = (item['artist'] ?? 'Audius').toString().trim();
      int durationMs = 0;
      final Object? duration = item['duration'];
      if (duration is num) durationMs = (duration * 1000).round();
      out.add(MusicTrack(
        id: 'audius_$id',
        title: title.isEmpty ? 'Untitled' : title,
        artist: artist.isEmpty ? 'Audius' : artist,
        audioUrl: audiusStreamUrl(id),
        durationMs: durationMs,
        artworkUrl: _audiusArtwork(item),
      ));
    }
    return out;
  }

  static String _audiusArtwork(Map<String, dynamic> item) {
    final Object? art = item['artwork'];
    if (art is Map) {
      for (final String key in const <String>['480x480', '1000x1000', '150x150', '640x480']) {
        final String value = (art[key] ?? '').toString().trim();
        if (value.startsWith('http://') || value.startsWith('https://')) return value;
      }
    }
    final Object? cover = item['cover_art_sizes'];
    if (cover is Map) {
      for (final String key in const <String>['480x480', '1000x1000', '150x150']) {
        final String value = (cover[key] ?? '').toString().trim();
        if (value.startsWith('http://') || value.startsWith('https://')) return value;
      }
    }
    final String direct = (item['artwork_url'] ?? '').toString().trim();
    if (direct.startsWith('http://') || direct.startsWith('https://')) return direct;
    return '';
  }

  /// Fetches working lofi stations, filters empty `url_resolved` values and
  /// appends the instant SomaFM fallbacks so radio is always playable.
  static Future<List<MusicTrack>> fetchRadioStations() async {
    final List<MusicTrack> stations = <MusicTrack>[];
    try {
      final Uri uri = Uri.parse(radioBrowserUrl);
      final http.Response res = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 14));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final dynamic decoded = jsonDecode(res.body);
        if (decoded is List) {
          int index = 0;
          for (final dynamic raw in decoded) {
            if (raw is! Map) continue;
            final String url = (raw['url_resolved'] ?? '').toString().trim();
            if (url.isEmpty) continue;
            final String name = (raw['name'] ?? 'Chill Radio').toString().trim();
            final String favicon = (raw['favicon'] ?? '').toString().trim();
            stations.add(MusicTrack(
              id: 'radio_${(raw['stationuuid'] ?? 'station_$index').toString()}',
              title: name.isEmpty ? 'Chill Radio' : name,
              artist: '24/7 Radio · Radio Browser',
              audioUrl: url,
              isRadio: true,
              artworkUrl: favicon.startsWith('http://') || favicon.startsWith('https://') ? favicon : '',
            ));
            index++;
          }
        }
      }
    } catch (_) {
      // Fallback stations below keep radio available offline/on API failure.
    }
    final Set<String> seen = stations.map((MusicTrack t) => t.audioUrl).toSet();
    for (final MusicTrack fallback in fallbackStations) {
      if (seen.add(fallback.audioUrl)) stations.add(fallback);
    }
    return stations;
  }
}
