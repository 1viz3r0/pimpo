import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../features/v1_pack/chill_player_pro.dart';
import 'app_state.dart';
import 'stream_resolver.dart';

/// Offline download store for full-length music tracks.
///
/// Files are saved to
/// `getApplicationDocumentsDirectory()/pimpo_cache/music/<safeId>.mp3`
/// with metadata persisted in `downloads.json` next to the cache directory.
/// The music folder is also scanned on load so manually copied audio files
/// appear as Downloaded tracks with instant offline playback and seeking.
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
    final Directory dir = Directory('${cache.path}/music');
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
              track.isFullTrack = true;
              track.isRadio = false;
              track.isLive = false;
              if (track.badge.trim().isEmpty ||
                  track.badge.trim() == 'Downloads' ||
                  track.badge.trim() == 'Archive' ||
                  track.badge.trim() == 'Preview' ||
                  track.badge.trim() == 'My Phone' ||
                  track.badge.trim() == 'Downloaded') {
                track.badge = 'SAVED';
              }
              _downloads[track.id] = track;
            }
          }
        }
      }
      await _scanMusicDir();
    } catch (_) {
      // Keep any in-memory downloads if metadata cannot be read.
    } finally {
      loaded = true;
      _loading = false;
      _loadFuture = null;
      notifyListeners();
    }
  }

  static bool _isAudioFile(String path) {
    final String lower = path.toLowerCase();
    return lower.endsWith('.mp3') ||
        lower.endsWith('.m4a') ||
        lower.endsWith('.aac') ||
        lower.endsWith('.flac') ||
        lower.endsWith('.wav') ||
        lower.endsWith('.ogg');
  }

  Future<void> _scanMusicDir() async {
    try {
      final Directory dir = await _downloadsDir();
      final Set<String> knownPaths = _downloads.values
          .map((MusicTrack t) => t.localPath)
          .toSet();
      await for (final FileSystemEntity entity in dir.list()) {
        if (entity is! File) continue;
        final String path = entity.path;
        if (!_isAudioFile(path)) continue;
        if (knownPaths.contains(path)) continue;
        final String fileName = path.split(Platform.pathSeparator).last;
        final String stem = fileName.replaceFirst(
          RegExp(r'\.(mp3|m4a|aac|flac|wav|ogg)$', caseSensitive: false),
          '',
        );
        final List<String> parts = stem.split(' - ');
        final String title = parts.length > 1
            ? parts.sublist(1).join(' - ').trim()
            : stem.trim();
        final String artist = parts.length > 1 ? parts.first.trim() : 'Offline';
        if (stem.trim().isEmpty) continue;
        String id = 'downloaded_${safeFileName(stem)}';
        int suffix = 1;
        while (_downloads.containsKey(id)) {
          id = 'downloaded_${safeFileName(stem)}_${suffix++}';
        }
        final MusicTrack track = MusicTrack(
          id: id,
          title: title.isEmpty ? 'Offline track' : title,
          artist: artist.isEmpty ? 'Offline' : artist,
          audioUrl: '',
          localPath: path,
          badge: 'SAVED',
          isFullTrack: true,
          downloadable: true,
          createdAt: await entity.lastModified(),
        );
        _downloads[id] = track;
        knownPaths.add(path);
      }
    } catch (_) {
      // Empty or unreadable music folder keeps existing downloads.
    }
  }

  /// Re-scans `pimpo_cache/music/` so offline files are always listed.
  Future<void> refresh() async {
    await load();
    await _scanMusicDir();
    notifyListeners();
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

  static String musicFileName(MusicTrack track) {
    final String raw =
        '${track.title.trim()} - ${track.artist.trim()}'
            .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
    final String stem = raw.isEmpty ? safeFileName(track.id) : raw;
    final String clipped = stem.length > 80 ? stem.substring(0, 80) : stem;
    return clipped.toLowerCase().endsWith('.mp3')
        ? clipped
        : '$clipped.mp3';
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
      final ResolvedStream resolved = await StreamResolver.resolve(url);
      String finalUrl = resolved.finalUrl;
      if (finalUrl.trim().isEmpty) finalUrl = url;
      final Directory dir = await _downloadsDir();
      target = File('${dir.path}/${safeFileName(track.id)}.mp3');
      client = StreamResolver.createClient();
      final HttpClientRequest request = await client.getUrl(Uri.parse(finalUrl));
      request.headers.set(HttpHeaders.userAgentHeader, StreamResolver.userAgent);
      request.followRedirects = true;
      request.maxRedirects = StreamResolver.maxRedirects;
      final HttpClientResponse response = await request.close().timeout(
        StreamResolver.responseTimeout,
      );
      if (response.statusCode != 200) {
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
      final int bytesLength = await target.length();
      if (received <= 8192 || bytesLength <= 8192) {
        throw Exception('Audio file too small');
      }
      _progress[track.id] = 1;
      notifyListeners();
      String savedPath = '';
      try {
        final String? result = await saveAudioToDownloads(
          sourcePath: target.path,
          fileName: musicFileName(track),
          title: track.title,
          artist: track.artist,
        );
        savedPath = result ?? '';
      } catch (_) {
        savedPath = '';
      }
      final MusicTrack saved = MusicTrack(
        id: track.id,
        title: track.title,
        artist: track.artist,
        audioUrl: finalUrl,
        uploadedBy: track.uploadedBy,
        uploaderName: track.uploaderName,
        durationMs: track.durationMs,
        createdAt: track.createdAt,
        localPath: target.path,
        savedPath: savedPath,
        isRadio: false,
        isFullTrack: true,
        isLive: false,
        artworkUrl: track.artworkUrl,
        badge: 'SAVED',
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

  Future<void> clearAll() async {
    await load();
    final List<MusicTrack> all = _downloads.values.toList();
    _downloads.clear();
    for (final MusicTrack track in all) {
      try {
        final File file = File(track.localPath);
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
    await _save();
    notifyListeners();
  }
}
