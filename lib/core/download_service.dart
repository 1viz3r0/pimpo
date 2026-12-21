import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'app_state.dart';

/// Offline download store for Chill Full Track / Archive MP3s.
///
/// Files are saved to
/// `getApplicationDocumentsDirectory()/pimpo_cache/downloads/<safeId>.mp3`
/// with metadata persisted in `downloads.json` next to the cache directory.
class DownloadService extends ChangeNotifier {
  DownloadService._();

  static final DownloadService instance = DownloadService._();

  final Map<String, MusicTrack> _downloads = <String, MusicTrack>{};
  final Set<String> _downloading = <String>{};
  final Map<String, double> _progress = <String, double>{};
  bool loaded = false;
  bool _loading = false;
  Future<void>? _loadFuture;

  List<MusicTrack> get tracks {
    final List<MusicTrack> list = _downloads.values.toList();
    list.sort(
      (MusicTrack a, MusicTrack b) => b.createdAt.compareTo(a.createdAt),
    );
    return list;
  }

  int get count => _downloads.length;

  bool isDownloaded(String id) => _downloads.containsKey(id);
  bool isDownloading(String id) => _downloading.contains(id);
  double progressFor(String id) => _progress[id] ?? 0;
  MusicTrack? findDownloaded(String id) => _downloads[id];

  Future<Directory> _cacheDir() async {
    final Directory docs = await getApplicationDocumentsDirectory();
    final Directory dir = Directory('${docs.path}/pimpo_cache');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<File> _metaFile() async {
    final Directory cache = await _cacheDir();
    return File('${cache.path}/downloads.json');
  }

  Future<Directory> _downloadsDir() async {
    final Directory cache = await _cacheDir();
    final Directory dir = Directory('${cache.path}/downloads');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<void> load() {
    if (loaded) return Future<void>.value();
    return _loadFuture ??= _loadInternal();
  }

  Future<void> _loadInternal() async {
    if (_loading) return;
    _loading = true;
    try {
      final File file = await _metaFile();
      if (await file.exists()) {
        final String raw = await file.readAsString();
        if (raw.trim().isNotEmpty) {
          final dynamic decoded = jsonDecode(raw);
          final Object? rawList = decoded is Map ? decoded['tracks'] : decoded;
          if (rawList is List) {
            _downloads.clear();
            for (final Object? item in rawList) {
              final MusicTrack? track = MusicTrack.fromJson(item);
              if (track == null) continue;
              final String path = track.localPath.trim();
              if (path.isEmpty) continue;
              if (!await File(path).exists()) continue;
              _downloads[track.id] = track;
            }
          }
        }
      }
    } catch (_) {
      // Keep any in-memory downloads if metadata cannot be read.
    } finally {
      loaded = true;
      _loading = false;
      _loadFuture = null;
      notifyListeners();
    }
  }

  Future<void> _save() async {
    try {
      final File file = await _metaFile();
      final String body = jsonEncode(<String, dynamic>{
        'version': 1,
        'tracks': _downloads.values.map((MusicTrack t) => t.toJson()).toList(),
      });
      await file.writeAsString(body, flush: true);
    } catch (_) {
      // Keep in-memory downloads even if the metadata write fails.
    }
  }

  static String safeFileName(String id) {
    final String clean = id.trim().replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    if (clean.isEmpty) return 'track_${DateTime.now().microsecondsSinceEpoch}';
    return clean.length > 90 ? clean.substring(0, 90) : clean;
  }

  Future<MusicTrack?> download(MusicTrack track) async {
    await load();
    final MusicTrack? existing = _downloads[track.id];
    if (existing != null) return existing;
    if (!_downloading.add(track.id)) return null;
    _progress[track.id] = 0;
    notifyListeners();
    HttpClient? client;
    IOSink? sink;
    File? target;
    try {
      final String url = track.audioUrl.trim();
      if (url.isEmpty) throw Exception('No audio URL');
      final Directory dir = await _downloadsDir();
      target = File('${dir.path}/${safeFileName(track.id)}.mp3');
      client = HttpClient();
      client.connectionTimeout = const Duration(seconds: 15);
      final HttpClientRequest request = await client.getUrl(Uri.parse(url));
      request.headers.set(HttpHeaders.userAgentHeader, 'Pimpo/0.9.9');
      final HttpClientResponse response = await request.close().timeout(
        const Duration(seconds: 30),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('Download failed (${response.statusCode})');
      }
      final int total = response.contentLength;
      int received = 0;
      sink = target.openWrite();
      await for (final List<int> chunk in response.timeout(
        const Duration(seconds: 30),
      )) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) {
          _progress[track.id] = (received / total).clamp(0.0, 1.0).toDouble();
          notifyListeners();
        }
      }
      await sink.flush();
      await sink.close();
      sink = null;
      if (received <= 0) throw Exception('Empty file');
      final MusicTrack saved = MusicTrack(
        id: track.id,
        title: track.title,
        artist: track.artist,
        audioUrl: track.audioUrl,
        uploadedBy: track.uploadedBy,
        uploaderName: track.uploaderName,
        durationMs: track.durationMs,
        createdAt: track.createdAt,
        localPath: target.path,
        isRadio: false,
        artworkUrl: track.artworkUrl,
        badge: track.badge.isEmpty ? 'Downloads' : track.badge,
        downloadable: true,
      );
      _downloads[track.id] = saved;
      await _save();
      return saved;
    } catch (_) {
      try {
        await sink?.close();
      } catch (_) {}
      try {
        if (target != null && await target.exists()) await target.delete();
      } catch (_) {}
      return null;
    } finally {
      client?.close(force: true);
      _downloading.remove(track.id);
      _progress.remove(track.id);
      notifyListeners();
    }
  }

  Future<void> remove(String id) async {
    await load();
    final MusicTrack? track = _downloads.remove(id);
    if (track == null) return;
    try {
      final File file = File(track.localPath);
      if (await file.exists()) await file.delete();
    } catch (_) {}
    await _save();
    notifyListeners();
  }
}
