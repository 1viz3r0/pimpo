import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'app_state.dart';

class PimpoPlaylist {
  PimpoPlaylist({required this.id, required this.name, List<MusicTrack>? tracks})
      : tracks = tracks ?? <MusicTrack>[];

  final String id;
  String name;
  final List<MusicTrack> tracks;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'tracks': tracks.map((MusicTrack t) => t.toJson()).toList(),
      };

  static PimpoPlaylist? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final String id = (raw['id'] ?? '').toString().trim();
    final String name = (raw['name'] ?? '').toString().trim();
    if (id.isEmpty || name.isEmpty) return null;
    final List<MusicTrack> tracks = <MusicTrack>[];
    final Object? rawTracks = raw['tracks'];
    if (rawTracks is List) {
      for (final Object? item in rawTracks) {
        final MusicTrack? track = MusicTrack.fromJson(item);
        if (track != null && track.isPlayable) tracks.add(track);
      }
    }
    return PimpoPlaylist(id: id, name: name, tracks: tracks);
  }
}

/// Local custom playlists stored at
/// `getApplicationDocumentsDirectory()/pimpo_cache/playlists.json`.
class PlaylistService extends ChangeNotifier {
  PlaylistService._();

  static final PlaylistService instance = PlaylistService._();

  final List<PimpoPlaylist> playlists = <PimpoPlaylist>[];
  bool loaded = false;
  bool _loading = false;
  Future<void>? _loadFuture;

  Future<File> _file() async {
    final Directory docs = await getApplicationDocumentsDirectory();
    final Directory dir = Directory('${docs.path}/pimpo_cache');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return File('${dir.path}/playlists.json');
  }

  Future<void> load() {
    if (loaded) return Future<void>.value();
    return _loadFuture ??= _loadInternal();
  }

  Future<void> _loadInternal() async {
    if (_loading) return;
    _loading = true;
    try {
      final File file = await _file();
      if (await file.exists()) {
        final String raw = await file.readAsString();
        if (raw.trim().isNotEmpty) {
          final dynamic decoded = jsonDecode(raw);
          final Object? rawList = decoded is Map ? decoded['playlists'] : decoded;
          if (rawList is List) {
            playlists.clear();
            for (final Object? item in rawList) {
              final PimpoPlaylist? playlist = PimpoPlaylist.fromJson(item);
              if (playlist != null) playlists.add(playlist);
            }
          }
        }
      }
    } catch (_) {
      playlists.clear();
    } finally {
      loaded = true;
      _loading = false;
      _loadFuture = null;
      notifyListeners();
    }
  }

  Future<void> save() async {
    try {
      final File file = await _file();
      final String body = jsonEncode(<String, dynamic>{
        'version': 1,
        'playlists': playlists.map((PimpoPlaylist p) => p.toJson()).toList(),
      });
      await file.writeAsString(body, flush: true);
    } catch (_) {
      // Keep in-memory playlists even if disk write fails.
    }
  }

  Future<PimpoPlaylist> create(String name) async {
    await load();
    final String clean = name.trim().isEmpty ? 'My Playlist' : name.trim();
    final PimpoPlaylist playlist = PimpoPlaylist(
      id: 'pl_${DateTime.now().microsecondsSinceEpoch}',
      name: clean,
    );
    playlists.insert(0, playlist);
    notifyListeners();
    await save();
    return playlist;
  }

  Future<void> delete(String id) async {
    await load();
    playlists.removeWhere((PimpoPlaylist p) => p.id == id);
    notifyListeners();
    await save();
  }

  Future<bool> addTrack(String playlistId, MusicTrack track) async {
    await load();
    final int index = playlists.indexWhere((PimpoPlaylist p) => p.id == playlistId);
    if (index < 0) return false;
    final PimpoPlaylist playlist = playlists[index];
    if (playlist.tracks.any((MusicTrack t) => t.id == track.id)) return false;
    playlist.tracks.add(track);
    notifyListeners();
    await save();
    return true;
  }

  Future<void> removeTrack(String playlistId, String trackId) async {
    await load();
    final int index = playlists.indexWhere((PimpoPlaylist p) => p.id == playlistId);
    if (index < 0) return;
    playlists[index].tracks.removeWhere((MusicTrack t) => t.id == trackId);
    notifyListeners();
    await save();
  }

  Future<void> reorderTracks(
    String playlistId,
    int oldIndex,
    int newIndex,
  ) async {
    await load();
    final int index = playlists.indexWhere((PimpoPlaylist p) => p.id == playlistId);
    if (index < 0) return;
    final List<MusicTrack> tracks = playlists[index].tracks;
    if (oldIndex < 0 || oldIndex >= tracks.length) return;
    int target = newIndex;
    if (target < 0) target = 0;
    if (target >= tracks.length) target = tracks.length - 1;
    if (target == oldIndex) return;
    final MusicTrack moved = tracks.removeAt(oldIndex);
    tracks.insert(target, moved);
    notifyListeners();
    await save();
  }
}
