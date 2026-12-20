import 'dart:convert';

import 'package:http/http.dart' as http;

import 'app_state.dart';

/// Ad-free online music catalog for the Chill section.
///
/// On-demand full MP3s stream at 320kbps and 24/7 radio stations are curated
/// with clean Pimpo labels. No third-party brand names are shown in the UI.
class ChillService {
  ChillService._();

  static const List<String> genres = <String>[
    'Lo-Fi',
    'Chill',
    'Beats',
    'Indie',
    'Ambient',
    'Acoustic',
  ];

  static const Map<String, String> _headers = <String, String>{
    'User-Agent': 'Pimpo/0.9.8',
    'Accept': 'application/json',
  };

  static const String radioDirectoryUrl =
      'https://de1.api.radio-browser.info/json/stations/bytag/lofi?limit=15&hidebroken=true&order=clickcount&reverse=true';

  static List<MusicTrack> get fallbackStations => <MusicTrack>[
        MusicTrack(
          id: 'radio_pimpo_groove',
          title: 'Pimpo Chill',
          artist: 'Pimpo · 24/7 Live Radio',
          audioUrl: 'https://ice1.somafm.com/groovesalad-128-mp3',
          isRadio: true,
        ),
        MusicTrack(
          id: 'radio_pimpo_lush',
          title: 'Pimpo Lush',
          artist: 'Pimpo · 24/7 Live Radio',
          audioUrl: 'https://ice1.somafm.com/lush-128-mp3',
          isRadio: true,
        ),
        MusicTrack(
          id: 'radio_pimpo_drone',
          title: 'Pimpo Drift',
          artist: 'Pimpo · 24/7 Live Radio',
          audioUrl: 'https://ice1.somafm.com/dronezone-128-mp3',
          isRadio: true,
        ),
        MusicTrack(
          id: 'radio_pimpo_vapor',
          title: 'Pimpo Nights',
          artist: 'Pimpo · 24/7 Live Radio',
          audioUrl: 'https://ice1.somafm.com/vaporwaves-128-mp3',
          isRadio: true,
        ),
      ];

  static String streamUrl(String id) =>
      'https://api.audius.co/v1/tracks/$id/stream?app_name=Pimpo';

  static Future<List<MusicTrack>> fetchTrending(String genre) async {
    final Uri uri = Uri.parse(
      'https://api.audius.co/v1/tracks/trending?genre=${Uri.encodeQueryComponent(genre)}&app_name=Pimpo',
    );
    final http.Response res = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 14));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Music catalog unavailable (${res.statusCode}).');
    }
    return _parseCatalog(res.body);
  }

  static Future<List<MusicTrack>> search(String query) async {
    final String q = query.trim();
    if (q.isEmpty) return const <MusicTrack>[];
    final Uri uri = Uri.parse(
      'https://api.audius.co/v1/tracks/search?query=${Uri.encodeQueryComponent(q)}&app_name=Pimpo',
    );
    final http.Response res = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 14));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Music search unavailable (${res.statusCode}).');
    }
    return _parseCatalog(res.body);
  }

  static List<MusicTrack> _parseCatalog(String rawBody) {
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
      if (artist.isEmpty) artist = (item['artist'] ?? 'Chill').toString().trim();
      int durationMs = 0;
      final Object? duration = item['duration'];
      if (duration is num) durationMs = (duration * 1000).round();
      out.add(MusicTrack(
        id: 'online_$id',
        title: title.isEmpty ? 'Untitled' : title,
        artist: artist.isEmpty ? 'Chill' : artist,
        audioUrl: streamUrl(id),
        durationMs: durationMs,
        artworkUrl: _artworkUrl(item),
      ));
    }
    return out;
  }

  static String _artworkUrl(Map<String, dynamic> item) {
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

  /// Fetches live 24/7 stations with clean generic Pimpo labels and appends
  /// curated fallbacks so radio is always playable.
  static Future<List<MusicTrack>> fetchRadioStations() async {
    final List<MusicTrack> stations = <MusicTrack>[];
    try {
      final Uri uri = Uri.parse(radioDirectoryUrl);
      final http.Response res = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 14));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final dynamic decoded = jsonDecode(res.body);
        if (decoded is List) {
          int index = 0;
          for (final dynamic raw in decoded) {
            if (raw is! Map) continue;
            final String url = (raw['url_resolved'] ?? '').toString().trim();
            if (url.isEmpty) continue;
            stations.add(MusicTrack(
              id: 'radio_live_${(raw['stationuuid'] ?? 'station_$index').toString()}',
              title: 'Live Chill Radio ${index + 1}',
              artist: 'Pimpo · 24/7 Live Radio',
              audioUrl: url,
              isRadio: true,
            ));
            index++;
            if (index >= 10) break;
          }
        }
      }
    } catch (_) {
      // Curated fallbacks below keep radio available if the directory fails.
    }
    final Set<String> seen = stations.map((MusicTrack t) => t.audioUrl).toSet();
    for (final MusicTrack fallback in fallbackStations) {
      if (seen.add(fallback.audioUrl)) stations.add(fallback);
    }
    return stations;
  }
}
