import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/app_state.dart';
import '../../core/music_player_service.dart';
import '../../core/playlist_service.dart';
import '../../core/supabase_service.dart';
import '../../core/theme.dart';
import '../../core/track_cover_art.dart';
import '../../core/v8_widgets.dart';
import '../../core/widgets.dart';
import 'chill_player_pro.dart';
import 'motion_kit.dart';
import 'safety_privacy_pack.dart';

List<String> _v1StringList(Object? raw) {
  if (raw is List) {
    return raw.map((Object? e) => (e ?? '').toString().trim()).where((String e) => e.isNotEmpty).toList();
  }
  if (raw is String && raw.trim().startsWith('[')) {
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is List) return _v1StringList(decoded);
    } catch (_) {}
  }
  if (raw == null) return <String>[];
  final String text = raw.toString().trim();
  if (text.isEmpty) return <String>[];
  return text.split(RegExp(r'[,\n;]')).map((String e) => e.trim()).where((String e) => e.isNotEmpty).toList();
}

int _v1Int(Object? raw, [int fallback = 0]) {
  if (raw is num) {
    if (!raw.isFinite) return fallback;
    return raw.toInt();
  }
  final double? parsed = double.tryParse(raw?.toString().trim() ?? '');
  if (parsed == null || !parsed.isFinite) return fallback;
  return parsed.toInt();
}

Map<String, dynamic> _v1Map(Object? raw) {
  Map<String, dynamic> convert(Object? value) {
    if (value is! Map) return <String, dynamic>{};
    final Map<String, dynamic> out = <String, dynamic>{};
    value.forEach((Object? key, Object? item) {
      final String k = (key ?? '').toString();
      if (k.isNotEmpty) out[k] = item;
    });
    return out;
  }
  if (raw is Map) return convert(raw);
  if (raw is String && raw.trim().startsWith('{')) {
    try {
      return convert(jsonDecode(raw));
    } catch (_) {}
  }
  return <String, dynamic>{};
}

class V1ChillRoom {
  V1ChillRoom({
    required this.id,
    required this.hostId,
    required this.hostName,
    this.trackId = '',
    this.trackTitle = '',
    this.trackArtist = '',
    this.trackUrl = '',
    this.trackArtwork = '',
    this.playing = false,
    this.positionMs = 0,
    DateTime? updatedAt,
    List<String>? members,
  })  : updatedAt = updatedAt ?? DateTime.now(),
        members = members ?? <String>[];

  final String id;
  final String hostId;
  final String hostName;
  String trackId;
  String trackTitle;
  String trackArtist;
  String trackUrl;
  String trackArtwork;
  bool playing;
  int positionMs;
  DateTime updatedAt;
  final List<String> members;

  MusicTrack? get track {
    if (trackUrl.trim().isEmpty && trackId.trim().isEmpty) return null;
    return MusicTrack(
      id: trackId.trim().isEmpty ? 'room-${trackTitle.hashCode}' : trackId.trim(),
      title: trackTitle.trim().isEmpty ? 'Chill track' : trackTitle.trim(),
      artist: trackArtist.trim().isEmpty ? 'Pimpo' : trackArtist.trim(),
      audioUrl: trackUrl.trim(),
      artworkUrl: trackArtwork.trim(),
    );
  }

  Map<String, dynamic> toRow() => <String, dynamic>{
        'id': id,
        'host_id': hostId,
        'host_name': hostName,
        'track_id': trackId,
        'track_title': trackTitle,
        'track_artist': trackArtist,
        'track_url': trackUrl,
        'track_artwork': trackArtwork,
        'track': <String, dynamic>{
          'id': trackId,
          'title': trackTitle,
          'artist': trackArtist,
          'url': trackUrl,
          'audio_url': trackUrl,
          'cover': trackArtwork,
          'artwork_url': trackArtwork,
        },
        'playing': playing,
        'position_ms': positionMs,
        'updated_at': updatedAt.toUtc().toIso8601String(),
        'members': members,
      };

  static V1ChillRoom? fromRow(Map<String, dynamic> row) {
    final String id = (row['id'] ?? '').toString().trim();
    if (id.isEmpty) return null;
    final Map<String, dynamic> t = _v1Map(row['track']);
    return V1ChillRoom(
      id: id,
      hostId: (row['host_id'] ?? row['hostId'] ?? '').toString().trim(),
      hostName: (row['host_name'] ?? row['hostName'] ?? 'Pimpo host').toString().trim(),
      trackId: (row['track_id'] ?? t['id'] ?? '').toString().trim(),
      trackTitle: (row['track_title'] ?? t['title'] ?? '').toString().trim(),
      trackArtist: (row['track_artist'] ?? t['artist'] ?? '').toString().trim(),
      trackUrl: (row['track_url'] ?? t['url'] ?? t['audio_url'] ?? '').toString().trim(),
      trackArtwork: (row['track_artwork'] ?? t['cover'] ?? t['artwork_url'] ?? '').toString().trim(),
      playing: row['playing'] == true || row['playing'] == 'true',
      positionMs: _v1Int(row['position_ms']),
      updatedAt: DateTime.tryParse((row['updated_at'] ?? '').toString())?.toLocal() ?? DateTime.now(),
      members: _v1StringList(row['members'] ?? row['member_ids']),
    );
  }
}

class V1SharedPlaylist {
  V1SharedPlaylist({
    required this.id,
    required this.name,
    required this.ownerId,
    required this.ownerName,
    required this.memberIds,
    required this.tracks,
  });

  final String id;
  String name;
  final String ownerId;
  String ownerName;
  final List<String> memberIds;
  final List<MusicTrack> tracks;

  Map<String, dynamic> toRow() => <String, dynamic>{
        'id': id,
        'name': name,
        'owner_id': ownerId,
        'owner_name': ownerName,
        'member_ids': memberIds,
        'tracks': tracks.map((MusicTrack t) => t.toJson()).toList(),
      };

  static V1SharedPlaylist? fromRow(Map<String, dynamic> row) {
    final String id = (row['id'] ?? '').toString().trim();
    if (id.isEmpty) return null;
    final List<MusicTrack> tracks = <MusicTrack>[];
    final Object? rawTracks = row['tracks'];
    if (rawTracks is List) {
      for (final Object? raw in rawTracks) {
        final MusicTrack? t = MusicTrack.fromJson(raw);
        if (t != null) tracks.add(t);
      }
    } else if (rawTracks is String && rawTracks.trim().startsWith('[')) {
      try {
        final Object? decoded = jsonDecode(rawTracks);
        if (decoded is List) {
          for (final Object? raw in decoded) {
            final MusicTrack? t = MusicTrack.fromJson(raw);
            if (t != null) tracks.add(t);
          }
        }
      } catch (_) {}
    }
    return V1SharedPlaylist(
      id: id,
      name: (row['name'] ?? 'Shared Playlist').toString().trim(),
      ownerId: (row['owner_id'] ?? row['ownerId'] ?? '').toString().trim(),
      ownerName: (row['owner_name'] ?? row['ownerName'] ?? '').toString().trim(),
      memberIds: _v1StringList(row['member_ids'] ?? row['memberIds']),
      tracks: tracks,
    );
  }
}

class V1ChillService extends ChangeNotifier {
  V1ChillService._();

  static final V1ChillService instance = V1ChillService._();

  PimpoController? _controller;
  bool _bound = false;
  final List<V1ChillRoom> rooms = <V1ChillRoom>[];
  final List<V1SharedPlaylist> playlists = <V1SharedPlaylist>[];
  String? activeRoomId;
  DateTime? sleepEndsAt;
  int sleepMinutes = 0;
  Timer? _timer;
  RealtimeChannel? _roomsChannel;
  RealtimeChannel? _playlistsChannel;
  int _tick = 0;
  bool _syncingRemote = false;
  String _lastHostSig = '';
  bool _evaluatingBadges = false;

  V1ChillRoom? get activeRoom {
    final String? id = activeRoomId;
    if (id == null) return null;
    for (final V1ChillRoom r in rooms) {
      if (r.id == id) return r;
    }
    return null;
  }

  bool get isHost => activeRoom != null && activeRoom!.hostId == _controller?.selfId;
  Duration? get sleepRemaining {
    final DateTime? end = sleepEndsAt;
    if (end == null) return null;
    final Duration left = end.difference(DateTime.now());
    return left.isNegative ? Duration.zero : left;
  }

  Future<void> bind(PimpoController c) async {
    if (_bound && identical(_controller, c)) return;
    if (_bound) unbind();
    _controller = c;
    _bound = true;
    sleepEndsAt = null;
    sleepMinutes = 0;
    await fetchRooms();
    await fetchPlaylists();
    if (!_bound || !identical(_controller, c)) return;
    _subscribeRealtime();
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
    unawaited(evaluateBadges(c));
  }

  /// Cancels the 1s timer and unsubscribes realtime channels. Safe to call
  /// repeatedly (shell dispose / logout).
  void unbind() {
    _timer?.cancel();
    _timer = null;
    final RealtimeChannel? rooms = _roomsChannel;
    final RealtimeChannel? playlists = _playlistsChannel;
    _roomsChannel = null;
    _playlistsChannel = null;
    try {
      rooms?.unsubscribe();
    } catch (_) {}
    try {
      playlists?.unsubscribe();
    } catch (_) {}
    _controller = null;
    _bound = false;
    sleepEndsAt = null;
    sleepMinutes = 0;
  }

  @override
  void dispose() {
    unbind();
    super.dispose();
  }

  Future<void> fetchRooms() async {
    final dynamic client = SupabaseService.client;
    if (client == null) return;
    try {
      final dynamic res = await client
          .from('chill_rooms')
          .select()
          .order('updated_at', ascending: false)
          .limit(40);
      if (res is List) {
        final List<V1ChillRoom> parsed = <V1ChillRoom>[];
        for (final dynamic e in res) {
          if (e is! Map) continue;
          final V1ChillRoom? room = V1ChillRoom.fromRow(_v1Map(e));
          if (room != null) parsed.add(room);
        }
        rooms
          ..clear()
          ..addAll(parsed);
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> fetchPlaylists() async {
    final dynamic client = SupabaseService.client;
    final PimpoController? c = _controller;
    if (client == null || c == null) return;
    try {
      final dynamic res = await client
          .from('shared_playlists')
          .select()
          .order('created_at', ascending: false)
          .limit(60);
      if (res is List) {
        final List<V1SharedPlaylist> parsed = <V1SharedPlaylist>[];
        for (final dynamic e in res) {
          if (e is! Map) continue;
          final V1SharedPlaylist? p = V1SharedPlaylist.fromRow(_v1Map(e));
          if (p == null) continue;
          if (p.ownerId == c.selfId || p.memberIds.contains(c.selfId)) parsed.add(p);
        }
        playlists
          ..clear()
          ..addAll(parsed);
        notifyListeners();
      }
    } catch (_) {}
  }

  void _subscribeRealtime() {
    final dynamic client = SupabaseService.client;
    if (client == null) return;
    try {
      _roomsChannel = client.channel('pimpo-v1-chill-rooms') as RealtimeChannel;
      _roomsChannel!.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'chill_rooms',
        callback: (PostgresChangePayload payload) {
          if (payload.eventType == PostgresChangeEvent.delete) {
            final Map<String, dynamic> old = _v1Map(payload.oldRecord);
            final String id = (old['id'] ?? '').toString();
            rooms.removeWhere((V1ChillRoom r) => r.id == id);
            if (activeRoomId == id) activeRoomId = null;
            notifyListeners();
            return;
          }
          if (payload.newRecord.isEmpty) return;
          final V1ChillRoom? room = V1ChillRoom.fromRow(_v1Map(payload.newRecord));
          if (room == null) return;
          final int idx = rooms.indexWhere((V1ChillRoom r) => r.id == room.id);
          if (idx >= 0) {
            rooms[idx] = room;
          } else {
            rooms.insert(0, room);
          }
          notifyListeners();
        },
      );
      _roomsChannel!.subscribe();
    } catch (_) {}
    try {
      _playlistsChannel = client.channel('pimpo-v1-shared-playlists') as RealtimeChannel;
      _playlistsChannel!.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'shared_playlists',
        callback: (PostgresChangePayload payload) {
          final PimpoController? c = _controller;
          if (c == null) return;
          if (payload.eventType == PostgresChangeEvent.delete) {
            final Map<String, dynamic> old = _v1Map(payload.oldRecord);
            final String id = (old['id'] ?? '').toString();
            playlists.removeWhere((V1SharedPlaylist p) => p.id == id);
            notifyListeners();
            return;
          }
          if (payload.newRecord.isEmpty) return;
          final V1SharedPlaylist? p = V1SharedPlaylist.fromRow(_v1Map(payload.newRecord));
          if (p == null) return;
          if (p.ownerId != c.selfId && !p.memberIds.contains(c.selfId)) return;
          final int idx = playlists.indexWhere((V1SharedPlaylist x) => x.id == p.id);
          if (idx >= 0) {
            playlists[idx] = p;
          } else {
            playlists.insert(0, p);
          }
          notifyListeners();
        },
      );
      _playlistsChannel!.subscribe();
    } catch (_) {}
  }

  void _onTick() {
    _tick++;
    _tickSleep();
    _tickRoom();
  }

  void _tickSleep() {
    final DateTime? end = sleepEndsAt;
    if (end == null) return;
    if (DateTime.now().isBefore(end)) {
      notifyListeners();
      return;
    }
    sleepEndsAt = null;
    sleepMinutes = 0;
    if (MusicPlayerService.instance.playing) {
      unawaited(MusicPlayerService.instance.togglePlayPause());
    }
    notifyListeners();
  }

  void _tickRoom() {
    final PimpoController? c = _controller;
    final V1ChillRoom? room = activeRoom;
    if (c == null || room == null) return;
    if (room.hostId == c.selfId) {
      final MusicPlayerService player = MusicPlayerService.instance;
      final MusicTrack? cur = player.current;
      if (cur != null) {
        final String nextUrl = cur.audioUrl.trim().isNotEmpty ? cur.audioUrl.trim() : cur.localPath.trim();
        if (room.trackId != cur.id || room.trackTitle != cur.title || room.trackUrl != nextUrl) {
          room.trackId = cur.id;
          room.trackTitle = cur.title;
          room.trackArtist = cur.artist;
          room.trackUrl = nextUrl;
          room.trackArtwork = cur.artworkUrl;
          room.positionMs = player.position.inMilliseconds;
          room.playing = player.playing;
          room.updatedAt = DateTime.now();
          _lastHostSig = '${room.trackId}|${room.playing}';
          unawaited(_upsertRoom(room));
          notifyListeners();
          return;
        }
      }
      final int pos = player.position.inMilliseconds;
      final String sig = '${room.trackId}|${player.playing}';
      if (sig != _lastHostSig) {
        _lastHostSig = sig;
        room.playing = player.playing;
        room.positionMs = pos;
        room.updatedAt = DateTime.now();
        unawaited(_upsertRoom(room));
        notifyListeners();
      } else if (_tick % 4 == 0) {
        room.playing = player.playing;
        room.positionMs = pos;
        room.updatedAt = DateTime.now();
        unawaited(_upsertRoom(room));
      }
      return;
    }
    _applyListenerSync(room);
  }

  void _applyListenerSync(V1ChillRoom room) {
    if (_syncingRemote) return;
    final MusicTrack? track = room.track;
    if (track == null || !track.isPlayable) return;
    final MusicPlayerService player = MusicPlayerService.instance;
    if (player.current?.id != track.id) {
      _syncingRemote = true;
      unawaited(player.playTrack(track).whenComplete(() {
        _syncingRemote = false;
        if (room.playing && MusicPlayerService.instance.playing != room.playing) {
          unawaited(MusicPlayerService.instance.togglePlayPause());
        }
      }));
      return;
    }
    if (player.playing != room.playing) {
      _syncingRemote = true;
      unawaited(player.togglePlayPause().whenComplete(() => _syncingRemote = false));
      return;
    }
    if (!room.playing) return;
    final int targetMs = room.positionMs + DateTime.now().difference(room.updatedAt).inMilliseconds;
    if (targetMs < 0) return;
    final int drift = targetMs - player.position.inMilliseconds;
    if (drift.abs() > 2500) {
      _syncingRemote = true;
      unawaited(player.seek(Duration(milliseconds: targetMs)).whenComplete(() => _syncingRemote = false));
    }
  }

  Future<void> _upsertRoom(V1ChillRoom room) async {
    final dynamic client = SupabaseService.client;
    if (client == null) return;
    try {
      await client.from('chill_rooms').upsert(room.toRow(), onConflict: 'id');
    } catch (_) {}
  }

  Future<void> _upsertPlaylist(V1SharedPlaylist p) async {
    final dynamic client = SupabaseService.client;
    if (client == null) return;
    try {
      await client.from('shared_playlists').upsert(p.toRow(), onConflict: 'id');
    } catch (_) {}
  }

  Future<V1ChillRoom?> createRoom() async {
    final PimpoController? c = _controller;
    if (c == null) return null;
    final MusicPlayerService player = MusicPlayerService.instance;
    final MusicTrack? cur = player.current;
    final DateTime now = DateTime.now();
    final V1ChillRoom room = V1ChillRoom(
      id: 'chill-${now.microsecondsSinceEpoch.toRadixString(36)}',
      hostId: c.selfId,
      hostName: c.displayName,
      trackId: cur?.id ?? '',
      trackTitle: cur?.title ?? '',
      trackArtist: cur?.artist ?? '',
      trackUrl: cur == null ? '' : (cur.audioUrl.trim().isNotEmpty ? cur.audioUrl.trim() : cur.localPath.trim()),
      trackArtwork: cur?.artworkUrl ?? '',
      playing: player.playing,
      positionMs: player.position.inMilliseconds,
      updatedAt: now,
      members: <String>[c.selfId],
    );
    rooms.removeWhere((V1ChillRoom r) => r.id == room.id);
    rooms.insert(0, room);
    activeRoomId = room.id;
    _lastHostSig = '${room.trackId}|${room.playing}';
    notifyListeners();
    await _upsertRoom(room);
    c.recordChillRoomStarted(
      roomId: room.id,
      title: cur == null ? '${c.displayName} listening' : '${cur.title} · ${c.displayName}',
    );
    return room;
  }

  Future<void> joinRoom(V1ChillRoom room) async {
    final PimpoController? c = _controller;
    if (c == null) return;
    activeRoomId = room.id;
    if (!room.members.contains(c.selfId)) {
      room.members.add(c.selfId);
      unawaited(_upsertRoom(room));
    }
    notifyListeners();
    _applyListenerSync(room);
  }

  void leaveRoom() {
    if (activeRoomId == null) return;
    final PimpoController? c = _controller;
    final V1ChillRoom? room = activeRoom;
    if (room != null && c != null) {
      if (room.hostId == c.selfId) {
        unawaited(_endRoom(room));
        return;
      }
      room.members.remove(c.selfId);
      unawaited(_upsertRoom(room));
    }
    activeRoomId = null;
    notifyListeners();
  }

  Future<void> _endRoom(V1ChillRoom room) async {
    rooms.removeWhere((V1ChillRoom r) => r.id == room.id);
    if (activeRoomId == room.id) activeRoomId = null;
    notifyListeners();
    final dynamic client = SupabaseService.client;
    if (client == null) return;
    try {
      await client.from('chill_rooms').delete().eq('id', room.id);
    } catch (_) {}
  }

  Future<void> syncHostNow() async {
    final V1ChillRoom? room = activeRoom;
    if (room == null || !isHost) return;
    final MusicPlayerService player = MusicPlayerService.instance;
    final MusicTrack? cur = player.current;
    if (cur != null) {
      room.trackId = cur.id;
      room.trackTitle = cur.title;
      room.trackArtist = cur.artist;
      room.trackUrl = cur.audioUrl.trim().isNotEmpty ? cur.audioUrl.trim() : cur.localPath.trim();
      room.trackArtwork = cur.artworkUrl;
    }
    room.playing = player.playing;
    room.positionMs = player.position.inMilliseconds;
    room.updatedAt = DateTime.now();
    _lastHostSig = '${room.trackId}|${room.playing}';
    await _upsertRoom(room);
    notifyListeners();
  }

  void startSleepTimer(int minutes) {
    if (minutes <= 0) {
      cancelSleepTimer();
      return;
    }
    sleepMinutes = minutes;
    sleepEndsAt = DateTime.now().add(Duration(minutes: minutes));
    notifyListeners();
  }

  void cancelSleepTimer() {
    sleepEndsAt = null;
    sleepMinutes = 0;
    notifyListeners();
  }

  Future<V1SharedPlaylist> createPlaylist(String rawName, {List<MusicTrack>? initialTracks}) async {
    final PimpoController? c = _controller;
    final DateTime now = DateTime.now();
    final String id = 'spl-${now.microsecondsSinceEpoch.toRadixString(36)}';
    final V1SharedPlaylist p = V1SharedPlaylist(
      id: id,
      name: rawName.trim().isEmpty ? 'Shared Playlist' : rawName.trim(),
      ownerId: c?.selfId ?? '',
      ownerName: c?.displayName ?? 'Pimpo user',
      memberIds: <String>[if (c != null) c.selfId],
      tracks: List<MusicTrack>.from(initialTracks ?? const <MusicTrack>[]),
    );
    playlists.insert(0, p);
    notifyListeners();
    await _upsertPlaylist(p);
    return p;
  }

  Future<void> inviteToPlaylist(V1SharedPlaylist p, String userId) async {
    if (userId.isEmpty || p.memberIds.contains(userId)) return;
    p.memberIds.add(userId);
    notifyListeners();
    await _upsertPlaylist(p);
  }

  Future<void> addTrackToPlaylist(V1SharedPlaylist p, MusicTrack track) async {
    if (p.tracks.any((MusicTrack t) => t.id == track.id)) return;
    p.tracks.add(track);
    notifyListeners();
    await _upsertPlaylist(p);
    _controller?.recordPlaylistAdd(p.name, track);
  }

  Future<void> removeTrackFromPlaylist(V1SharedPlaylist p, String trackId) async {
    p.tracks.removeWhere((MusicTrack t) => t.id == trackId);
    notifyListeners();
    await _upsertPlaylist(p);
  }

  Future<void> reorderTracksInPlaylist(V1SharedPlaylist p, int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= p.tracks.length) return;
    int target = newIndex;
    if (target < 0) target = 0;
    if (target >= p.tracks.length) target = p.tracks.length - 1;
    if (target == oldIndex) return;
    final MusicTrack moved = p.tracks.removeAt(oldIndex);
    p.tracks.insert(target, moved);
    notifyListeners();
    await _upsertPlaylist(p);
  }

  Future<void> removePlaylist(V1SharedPlaylist p) async {
    playlists.removeWhere((V1SharedPlaylist x) => x.id == p.id);
    notifyListeners();
    final dynamic client = SupabaseService.client;
    if (client == null) return;
    try {
      await client.from('shared_playlists').delete().eq('id', p.id);
    } catch (_) {}
  }

  Future<void> playSharedPlaylist(V1SharedPlaylist p) async {
    if (p.tracks.isEmpty) return;
    await MusicPlayerService.instance.playCollection(p.tracks);
  }

  Future<void> setAnthem(MusicTrack track) async {
    final PimpoController? c = _controller;
    if (c == null) return;
    await c.updateOwnV1ProfileFields(<String, dynamic>{
      'anthem_json': <String, dynamic>{
        'id': track.id,
        'title': track.title,
        'artist': track.artist,
        'url': track.audioUrl,
        'cover': track.artworkUrl,
      },
    });
  }

  Future<List<String>> evaluateBadges(PimpoController c) async {
    if (_evaluatingBadges) return c.myProfile?.badges ?? const <String>[];
    _evaluatingBadges = true;
    try {
      final List<String> earned = <String>[];
      final int hour = DateTime.now().hour;
      if (hour >= 22 || hour < 5 || c.dailyListenSec >= 1200) earned.add('Night Owl');
      if (playlists.any((V1SharedPlaylist p) => p.ownerId == c.selfId) ||
          PlaylistService.instance.playlists.isNotEmpty ||
          c.musicTracks.any((MusicTrack t) => t.uploadedBy == c.selfId)) {
        earned.add('DJ');
      }
      if (c.streakDays >= 7) earned.add('Streak 7');
      if (c.friends.length >= 3) earned.add('Social Butterfly');
      final bool hasVoice = c.threads.any((CircleThread t) => t.messages.any(
            (CircleMessage m) =>
                m.voiceSeconds != null ||
                (m.audioUrl ?? '').trim().isNotEmpty ||
                (m.audioBase64 ?? '').trim().isNotEmpty,
          ));
      if (hasVoice || c.dailyActiveSec >= 600) earned.add('Voice Pro');
      final List<String> merged = <String>[...?c.myProfile?.badges];
      bool changed = false;
      for (final String b in earned) {
        if (!merged.contains(b)) {
          merged.add(b);
          changed = true;
        }
      }
      if (changed) {
        await c.updateOwnV1ProfileFields(<String, dynamic>{'badges': merged});
      }
      return merged;
    } finally {
      _evaluatingBadges = false;
    }
  }
}

Future<bool> dedicateTrackToFriend(PimpoController controller, MusicTrack track, UserProfile friend) async {
  final CircleThread? thread = controller.ensureDirectThreadFor(friend.id);
  if (thread == null) return false;
  final CircleMessage? sent = await controller.sendCircleMessage(
    thread.id,
    '🎵 Dedicated ${track.title} · ${track.artist}',
    msgType: 'dedication',
    metaJson: <String, dynamic>{
      'title': track.title,
      'artist': track.artist,
      'url': track.audioUrl,
      'cover': track.artworkUrl,
    },
  );
  if (sent != null) {
    controller.recordSongDedicated(track, friend.id);
  }
  return sent != null;
}

class V1ChillPills extends StatelessWidget {
  const V1ChillPills({super.key, required this.controller});

  final PimpoController controller;

  String _fmt(Duration d) {
    final int m = d.inMinutes;
    final int s = d.inSeconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: V1ChillService.instance,
      builder: (BuildContext context, Widget? _) {
        final V1ChillService svc = V1ChillService.instance;
        final Duration? sleep = svc.sleepRemaining;
        final V1ChillRoom? room = svc.activeRoom;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: <Widget>[
              V8PillButton(
                label: room == null ? 'Live Rooms' : 'Live · ${room.hostId == controller.selfId ? 'Hosting' : room.hostName}',
                icon: Icons.podcasts_rounded,
                color: room == null ? PimpoColors.cobalt : PimpoColors.vermilion,
                filled: room != null,
                height: 32,
                fontSize: 9.5,
                onTap: () => unawaited(showChillRoomsSheet(context, controller)),
              ),
              const SizedBox(width: 6),
              V8PillButton(
                label: 'Shared Playlists',
                icon: Icons.queue_music_rounded,
                color: PimpoColors.violet,
                height: 32,
                fontSize: 9.5,
                onTap: () => unawaited(showSharedPlaylistsSheet(context, controller)),
              ),
              const SizedBox(width: 6),
              V8PillButton(
                label: sleep != null ? 'Sleep ${_fmt(sleep)}' : 'Sleep Timer',
                icon: Icons.bedtime_rounded,
                color: PimpoColors.mint,
                filled: sleep != null,
                height: 32,
                fontSize: 9.5,
                onTap: () => unawaited(showSleepTimerSheet(context)),
              ),
              const SizedBox(width: 6),
              V8PillButton(
                label: 'Drive Mode',
                icon: Icons.directions_car_filled_rounded,
                color: PimpoColors.marigold,
                height: 32,
                fontSize: 9.5,
                onTap: () => unawaited(showDriveMode(context)),
              ),
            ],
          ),
        );
      },
    );
  }
}

Future<void> showSleepTimerSheet(BuildContext context) async {
  final V1ChillService svc = V1ChillService.instance;
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (BuildContext sheetContext) {
      return SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.all(12),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
          decoration: sheetContext.pZineCard(radius: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const Icon(Icons.bedtime_rounded, size: 18, color: PimpoColors.mint),
                  const SizedBox(width: 7),
                  Text('SLEEP TIMER', style: sheetContext.pMono(size: 11, weight: FontWeight.w900)),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final int m in const <int>[15, 30, 45, 60])
                    V8PillButton(
                      label: '$m min',
                      color: PimpoColors.mint,
                      filled: svc.sleepMinutes == m,
                      height: 34,
                      fontSize: 10.5,
                      onTap: () {
                        svc.startSleepTimer(m);
                        Navigator.of(sheetContext).pop();
                        showPimpoToast(context, 'Sleep timer set for $m min.');
                      },
                    ),
                  V8PillButton(
                    label: 'Off',
                    color: PimpoColors.vermilion,
                    height: 34,
                    fontSize: 10.5,
                    onTap: () {
                      svc.cancelSleepTimer();
                      Navigator.of(sheetContext).pop();
                      showPimpoToast(context, 'Sleep timer turned off.');
                    },
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Music pauses automatically when the countdown reaches zero.',
                style: sheetContext.pStyle(size: 10.5, color: sheetContext.pMuted),
              ),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> showDriveMode(BuildContext context) async {
  await Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => const _DriveModeScreen()),
  );
}

class _DriveModeScreen extends StatefulWidget {
  const _DriveModeScreen();

  @override
  State<_DriveModeScreen> createState() => _DriveModeScreenState();
}

class _DriveModeScreenState extends State<_DriveModeScreen> {
  @override
  void initState() {
    super.initState();
    unawaited(V1Native.setKeepScreenOn(true));
  }

  @override
  void dispose() {
    unawaited(V1Native.setKeepScreenOn(false));
    super.dispose();
  }

  String _fmt(Duration d) {
    final int m = d.inMinutes;
    final int s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final MusicPlayerService player = MusicPlayerService.instance;
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: player,
          builder: (BuildContext context, Widget? _) {
            final MusicTrack? cur = player.current;
            return Column(
              children: <Widget>[
                Align(
                  alignment: Alignment.topRight,
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: IconButton(
                      icon: const Icon(Icons.close_rounded, color: Colors.white, size: 32),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ),
                ),
                const Spacer(),
                const Icon(Icons.directions_car_filled_rounded, color: Color(0xFF2563EB), size: 48),
                const SizedBox(height: 18),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  child: Text(
                    cur?.title ?? 'No track playing',
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w900, height: 1.1),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  cur?.artist ?? 'Pick a track in Chill',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Color(0xFFB8B8C0), fontSize: 20, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 26),
                Text(
                  '${_fmt(player.position)} / ${_fmt(player.duration)}',
                  style: const TextStyle(color: Colors.white70, fontSize: 20, fontWeight: FontWeight.w700, fontFamily: 'JetBrainsMono'),
                ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 34),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: <Widget>[
                      _DriveButton(
                        icon: Icons.skip_previous_rounded,
                        onTap: () => unawaited(player.previous()),
                      ),
                      _DriveButton(
                        icon: player.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                        primary: true,
                        onTap: () => unawaited(player.togglePlayPause()),
                      ),
                      _DriveButton(
                        icon: Icons.skip_next_rounded,
                        onTap: () => unawaited(player.next()),
                      ),
                    ],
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

class _DriveButton extends StatelessWidget {
  const _DriveButton({required this.icon, required this.onTap, this.primary = false});

  final IconData icon;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final double size = primary ? 112 : 82;
    return InkWell(
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: primary ? const Color(0xFF2563EB) : Colors.white,
          border: Border.all(color: Colors.white24, width: 3),
        ),
        child: Icon(icon, size: primary ? 62 : 44, color: Colors.black),
      ),
    );
  }
}

class _ChillRoomsSheet extends StatefulWidget {
  const _ChillRoomsSheet({required this.controller});

  final PimpoController controller;

  @override
  State<_ChillRoomsSheet> createState() => _ChillRoomsSheetState();
}

class _ChillRoomsSheetState extends State<_ChillRoomsSheet> {
  bool _busy = false;

  Future<void> _host() async {
    if (_busy) return;
    setState(() => _busy = true);
    final V1ChillRoom? room = await V1ChillService.instance.createRoom();
    if (!mounted) return;
    setState(() => _busy = false);
    if (room != null && MusicPlayerService.instance.current == null) {
      showPimpoToast(context, 'Room is live. Start a track in Chill to sync it.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final PimpoController c = widget.controller;
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[V1ChillService.instance, c, MusicPlayerService.instance]),
      builder: (BuildContext context, Widget? _) {
        final V1ChillService svc = V1ChillService.instance;
        final V1ChillRoom? active = svc.activeRoom;
        final List<V1ChillRoom> list = svc.rooms.where((V1ChillRoom r) => r.id != active?.id).toList();
        final String? curTitle = MusicPlayerService.instance.current?.title;
        return SafeArea(
          top: false,
          child: Container(
            margin: const EdgeInsets.all(12),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.82),
            decoration: context.pZineCard(radius: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const Icon(Icons.podcasts_rounded, size: 18, color: PimpoColors.cobalt),
                    const SizedBox(width: 7),
                    Expanded(child: Text('SYNCED CHILL ROOMS', style: context.pMono(size: 11, weight: FontWeight.w900))),
                    PimpoIconButton(
                      icon: Icons.close_rounded,
                      size: 28,
                      onTap: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (active != null)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      color: PimpoColors.cobalt.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: PimpoColors.cobalt.withValues(alpha: 0.55)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Container(width: 8, height: 8, decoration: const BoxDecoration(color: PimpoColors.vermilion, shape: BoxShape.circle)),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                active.hostId == c.selfId ? 'YOU ARE HOSTING' : 'LISTENING WITH ${active.hostName.toUpperCase()}',
                                style: context.pMono(size: 9, weight: FontWeight.w900, color: PimpoColors.cobalt),
                              ),
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                OdometerNumber(
                                  value: active.members.length,
                                  style: context.pMono(
                                    size: 9,
                                    weight: FontWeight.w900,
                                    color: PimpoColors.mint,
                                  ),
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  'listening',
                                  style: context.pMono(
                                    size: 8.5,
                                    weight: FontWeight.w800,
                                    color: PimpoColors.mint,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          active.trackTitle.isEmpty ? 'No track yet' : '${active.trackTitle} · ${active.trackArtist}',
                          style: context.pStyle(size: 13, weight: FontWeight.w800),
                        ),
                        const SizedBox(height: 8),
                        AvatarFanOut(
                          items: <AvatarFanItem>[
                            for (final String id in active.members)
                              AvatarFanItem(
                                id: id,
                                name: id == c.selfId
                                    ? 'You'
                                    : (c.profiles[id]?.displayName ?? 'Listener'),
                                imageUrl: c.profiles[id]?.avatarUrl ?? '',
                              ),
                          ],
                          size: 26,
                          maxVisible: 6,
                          label: '${active.members.length} active room members',
                        ),
                        const SizedBox(height: 9),
                        Row(
                          children: <Widget>[
                            if (active.hostId == c.selfId) ...<Widget>[
                              Expanded(
                                child: V8PillButton(
                                  label: 'Sync Now',
                                  icon: Icons.sync_rounded,
                                  color: PimpoColors.cobalt,
                                  filled: true,
                                  height: 30,
                                  fontSize: 9.5,
                                  expand: true,
                                  onTap: () async {
                                    await svc.syncHostNow();
                                    if (context.mounted) showPimpoToast(context, 'Playback synced to listeners.');
                                  },
                                ),
                              ),
                              const SizedBox(width: 6),
                            ],
                            Expanded(
                              child: V8PillButton(
                                label: active.hostId == c.selfId ? 'End Room' : 'Leave Room',
                                color: PimpoColors.vermilion,
                                height: 30,
                                fontSize: 9.5,
                                expand: true,
                                onTap: svc.leaveRoom,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: V8PillButton(
                        label: _busy ? 'Starting…' : 'Host Current Track',
                        icon: Icons.play_circle_fill_rounded,
                        color: PimpoColors.cobalt,
                        filled: true,
                        height: 36,
                        fontSize: 10.5,
                        expand: true,
                        onTap: _busy ? null : _host,
                      ),
                    ),
                  ],
                ),
                if (curTitle != null) ...<Widget>[
                  const SizedBox(height: 5),
                  Text('Ready: $curTitle', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.pMono(size: 8.5, color: context.pMuted)),
                ],
                const SizedBox(height: 10),
                Text('LIVE NOW', style: context.pMono(size: 9, weight: FontWeight.w900, color: context.pMuted)),
                const SizedBox(height: 6),
                Flexible(
                  child: list.isEmpty
                      ? Container(
                          width: double.infinity,
                          margin: const EdgeInsets.symmetric(vertical: 8),
                          padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
                          decoration: BoxDecoration(
                            color: context.pField,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: context.pLine),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              const Icon(Icons.podcasts_rounded, size: 26, color: PimpoColors.cobalt),
                              const SizedBox(height: 6),
                              Text(
                                'No live rooms yet',
                                style: context.pStyle(size: 12, weight: FontWeight.w800),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                'Start one and friends can tune in from Chill.',
                                textAlign: TextAlign.center,
                                style: context.pStyle(size: 10.5, color: context.pMuted),
                              ),
                              const SizedBox(height: 10),
                              V8PillButton(
                                label: _busy ? 'Starting…' : 'Start a Live Room',
                                icon: Icons.play_circle_fill_rounded,
                                color: PimpoColors.cobalt,
                                filled: true,
                                height: 32,
                                fontSize: 10,
                                onTap: _busy ? null : _host,
                              ),
                            ],
                          ),
                        )
                      : ListView(
                          shrinkWrap: true,
                          children: <Widget>[
                            for (final V1ChillRoom r in list)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 7),
                                child: Container(
                                  padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
                                  decoration: BoxDecoration(
                                    color: context.pField,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: context.pLine),
                                  ),
                                  child: Row(
                                    children: <Widget>[
                                      const Icon(Icons.headphones_rounded, size: 18, color: PimpoColors.cobalt),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: <Widget>[
                                            Row(
                                              children: <Widget>[
                                                Flexible(
                                                  child: Text(
                                                    r.hostName,
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: context.pStyle(size: 11.5, weight: FontWeight.w800),
                                                  ),
                                                ),
                                                const SizedBox(width: 4),
                                                Text('·', style: context.pStyle(size: 11.5, weight: FontWeight.w800)),
                                                const SizedBox(width: 4),
                                                OdometerNumber(
                                                  value: r.members.length,
                                                  style: context.pMono(
                                                    size: 9,
                                                    weight: FontWeight.w900,
                                                    color: PimpoColors.cobalt,
                                                  ),
                                                ),
                                                const SizedBox(width: 3),
                                                Text(
                                                  'listening',
                                                  style: context.pStyle(size: 10.5, weight: FontWeight.w700, color: context.pMuted),
                                                ),
                                              ],
                                            ),
                                            Text(
                                              r.trackTitle.isEmpty ? 'Waiting for track' : '${r.trackTitle} · ${r.trackArtist}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: context.pMono(size: 8.5, color: context.pMuted),
                                            ),
                                          ],
                                        ),
                                      ),
                                      V8PillButton(
                                        label: 'Join',
                                        color: PimpoColors.cobalt,
                                        filled: true,
                                        height: 28,
                                        fontSize: 9.5,
                                        onTap: () => unawaited(svc.joinRoom(r)),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

Future<void> showChillRoomsSheet(BuildContext context, PimpoController controller) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => _ChillRoomsSheet(controller: controller),
  );
}

class _SharedPlaylistsSheet extends StatefulWidget {
  const _SharedPlaylistsSheet({required this.controller});

  final PimpoController controller;

  @override
  State<_SharedPlaylistsSheet> createState() => _SharedPlaylistsSheetState();
}

class _SharedPlaylistsSheetState extends State<_SharedPlaylistsSheet> {
  final TextEditingController _name = TextEditingController();
  final FocusNode _nameFocus = FocusNode();
  final Set<String> _collapsingTracks = <String>{};
  bool _busy = false;

  @override
  void dispose() {
    _nameFocus.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_busy) return;
    final String name = _name.text.trim();
    if (name.isEmpty) {
      showPimpoToast(context, 'Name your shared playlist first.', coral: true);
      return;
    }
    setState(() => _busy = true);
    await V1ChillService.instance.createPlaylist(name);
    if (!mounted) return;
    _name.clear();
    setState(() => _busy = false);
  }

  Future<void> _invite(V1SharedPlaylist p) async {
    final List<UserProfile> friends = widget.controller.friends.where((UserProfile f) => !p.memberIds.contains(f.id)).toList();
    if (friends.isEmpty) {
      showPimpoToast(context, 'All friends are already in this playlist.');
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) {
        return SafeArea(
          top: false,
          child: Container(
            margin: const EdgeInsets.all(12),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
            decoration: sheetContext.pZineCard(radius: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('INVITE TO ${p.name.toUpperCase()}', style: sheetContext.pMono(size: 10.5, weight: FontWeight.w900)),
                const SizedBox(height: 8),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: <Widget>[
                      for (final UserProfile f in friends)
                        ListTile(
                          dense: true,
                          leading: AvatarCircle(name: f.displayName, size: 32, imageUrl: f.avatarUrl, cacheKey: f.id),
                          title: Text(f.displayName, style: sheetContext.pStyle(size: 12, weight: FontWeight.w700)),
                          trailing: const Icon(Icons.person_add_alt_1_rounded, color: PimpoColors.cobalt),
                          onTap: () async {
                            await V1ChillService.instance.inviteToPlaylist(p, f.id);
                            if (sheetContext.mounted) Navigator.of(sheetContext).pop();
                          },
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final PimpoController c = widget.controller;
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[V1ChillService.instance, c]),
      builder: (BuildContext context, Widget? _) {
        final V1ChillService svc = V1ChillService.instance;
        final List<V1SharedPlaylist> list = svc.playlists;
        final MusicTrack? cur = MusicPlayerService.instance.current;
        return SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
            child: Container(
              margin: const EdgeInsets.all(12),
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.84),
              decoration: context.pZineCard(radius: 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const Icon(Icons.queue_music_rounded, size: 18, color: PimpoColors.violet),
                      const SizedBox(width: 7),
                      Expanded(child: Text('SHARED PLAYLISTS', style: context.pMono(size: 11, weight: FontWeight.w900))),
                      PimpoIconButton(
                        icon: Icons.close_rounded,
                        size: 28,
                        onTap: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: TextField(
                          controller: _name,
                          focusNode: _nameFocus,
                          maxLength: 48,
                          decoration: const InputDecoration(hintText: 'New shared playlist name', counterText: '', isDense: true),
                        ),
                      ),
                      const SizedBox(width: 7),
                      V8PillButton(
                        label: _busy ? '…' : 'Create',
                        icon: Icons.add_rounded,
                        color: PimpoColors.violet,
                        filled: true,
                        height: 36,
                        fontSize: 10,
                        onTap: _busy ? null : _create,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Flexible(
                    child: list.isEmpty
                        ? Container(
                            width: double.infinity,
                            margin: const EdgeInsets.symmetric(vertical: 8),
                            padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
                            decoration: BoxDecoration(
                              color: context.pField,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: context.pLine),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                const Icon(Icons.queue_music_rounded, size: 26, color: PimpoColors.violet),
                                const SizedBox(height: 6),
                                Text('No shared playlists yet', style: context.pStyle(size: 12, weight: FontWeight.w800)),
                                const SizedBox(height: 3),
                                Text(
                                  'Create one, invite friends, and add tracks together.',
                                  textAlign: TextAlign.center,
                                  style: context.pStyle(size: 10.5, color: context.pMuted),
                                ),
                                const SizedBox(height: 10),
                                V8PillButton(
                                  label: _busy ? 'Creating…' : 'Create Playlist',
                                  icon: Icons.add_rounded,
                                  color: PimpoColors.violet,
                                  filled: true,
                                  height: 32,
                                  fontSize: 10,
                                  onTap: _busy
                                      ? null
                                      : () {
                                          if (_name.text.trim().isEmpty) {
                                            _nameFocus.requestFocus();
                                          } else {
                                            unawaited(_create());
                                          }
                                        },
                                ),
                              ],
                            ),
                          )
                        : ListView(
                            shrinkWrap: true,
                            children: <Widget>[
                              for (final V1SharedPlaylist p in list)
                                Container(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  padding: const EdgeInsets.fromLTRB(10, 9, 8, 9),
                                  decoration: BoxDecoration(
                                    color: context.pField,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: context.pLine),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Row(
                                        children: <Widget>[
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: <Widget>[
                                                Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.pStyle(size: 12.5, weight: FontWeight.w800)),
                                                Row(
                                                  children: <Widget>[
                                                    OdometerNumber(
                                                      value: p.tracks.length,
                                                      style: context.pMono(size: 8.5, color: context.pMuted),
                                                    ),
                                                    Text(' tracks · ', style: context.pMono(size: 8.5, color: context.pMuted)),
                                                    OdometerNumber(
                                                      value: p.memberIds.length,
                                                      style: context.pMono(size: 8.5, color: context.pMuted),
                                                    ),
                                                    Flexible(
                                                      child: Text(
                                                        ' members${p.ownerId == c.selfId ? ' · yours' : ''}',
                                                        maxLines: 1,
                                                        overflow: TextOverflow.ellipsis,
                                                        style: context.pMono(size: 8.5, color: context.pMuted),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ],
                                            ),
                                          ),
                                          V8PillButton(
                                            label: 'Play',
                                            icon: Icons.play_arrow_rounded,
                                            color: PimpoColors.mint,
                                            filled: true,
                                            height: 28,
                                            fontSize: 9,
                                            onTap: p.tracks.isEmpty ? null : () => unawaited(svc.playSharedPlaylist(p)),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 7),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 5,
                                        children: <Widget>[
                                          V8PillButton(
                                            label: 'Invite',
                                            icon: Icons.person_add_alt_1_rounded,
                                            color: PimpoColors.cobalt,
                                            height: 26,
                                            fontSize: 8.5,
                                            onTap: () => unawaited(_invite(p)),
                                          ),
                                          V8PillButton(
                                            label: 'Add Current',
                                            icon: Icons.add_rounded,
                                            color: PimpoColors.violet,
                                            height: 26,
                                            fontSize: 8.5,
                                            onTap: cur == null ? null : () => unawaited(svc.addTrackToPlaylist(p, cur)),
                                          ),
                                          if (p.ownerId == c.selfId)
                                            V8PillButton(
                                              label: 'Delete',
                                              icon: Icons.delete_outline_rounded,
                                              color: PimpoColors.vermilion,
                                              height: 26,
                                              fontSize: 8.5,
                                              onTap: () => unawaited(svc.removePlaylist(p)),
                                            ),
                                        ],
                                      ),
                                      if (p.tracks.isNotEmpty) ...<Widget>[
                                        const SizedBox(height: 7),
                                        DragLiftList(
                                          itemCount: p.tracks.length,
                                          shrinkWrap: true,
                                          physics: const NeverScrollableScrollPhysics(),
                                          buildDefaultDragHandles: false,
                                          onReorder: (int oldIndex, int newIndex) {
                                            unawaited(svc.reorderTracksInPlaylist(p, oldIndex, newIndex));
                                          },
                                          itemBuilder: (BuildContext context, int index) {
                                            final MusicTrack t = p.tracks[index];
                                            final String collapseKey = '${p.id}:${t.id}';
                                            return Padding(
                                              key: ValueKey<String>(collapseKey),
                                              padding: const EdgeInsets.only(bottom: 3),
                                              child: DeleteCollapseItem(
                                                collapsed: _collapsingTracks.contains(collapseKey),
                                                onCollapsed: () {
                                                  if (!mounted) return;
                                                  setState(() => _collapsingTracks.remove(collapseKey));
                                                  unawaited(svc.removeTrackFromPlaylist(p, t.id));
                                                },
                                                child: SwipeActionRow(
                                                  actions: <SwipeAction>[
                                                    SwipeAction(
                                                      label: 'Delete',
                                                      icon: Icons.close_rounded,
                                                      color: PimpoColors.vermilion,
                                                      onTap: () {
                                                        if (!mounted) return;
                                                        setState(() => _collapsingTracks.add(collapseKey));
                                                      },
                                                    ),
                                                  ],
                                                  actionWidth: 58,
                                                  child: Container(
                                                    color: context.pField,
                                                    padding: const EdgeInsets.fromLTRB(4, 3, 2, 3),
                                                    child: Row(
                                                      children: <Widget>[
                                                        Expanded(
                                                          child: Text(
                                                            '• ${t.title} · ${t.artist}',
                                                            maxLines: 1,
                                                            overflow: TextOverflow.ellipsis,
                                                            style: context.pStyle(size: 10.5, color: context.pMuted),
                                                          ),
                                                        ),
                                                        ReorderableDragStartListener(
                                                          index: index,
                                                          child: Padding(
                                                            padding: const EdgeInsets.all(3),
                                                            child: Icon(Icons.drag_handle_rounded, size: 15, color: context.pMuted),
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
                                    ],
                                  ),
                                ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

Future<void> showSharedPlaylistsSheet(BuildContext context, PimpoController controller) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => _SharedPlaylistsSheet(controller: controller),
  );
}

Future<void> showSaveSearchToSharedPlaylist(
  BuildContext context,
  PimpoController controller,
  List<MusicTrack> tracks,
  String query,
) async {
  final TextEditingController name = TextEditingController(text: query.trim().isEmpty ? 'Chill mix' : '${query.trim()} mix');
  final bool? ok = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) {
      return AlertDialog(
        backgroundColor: dialogContext.pCard,
        title: const Text('Save to Shared Playlist'),
        content: TextField(
          controller: name,
          maxLength: 48,
          decoration: const InputDecoration(labelText: 'Playlist name', counterText: ''),
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              final String n = name.text.trim();
              Navigator.of(dialogContext).pop(true);
              await V1ChillService.instance.createPlaylist(n.isEmpty ? 'Chill mix' : n, initialTracks: tracks.take(30).toList());
            },
            child: Text('Save ${tracks.length.clamp(0, 30)} tracks'),
          ),
        ],
      );
    },
  );
  name.dispose();
  if (ok == true && context.mounted) showPimpoToast(context, 'Saved to Shared Playlists.');
}

class V1SaveSearchButton extends StatelessWidget {
  const V1SaveSearchButton({
    super.key,
    required this.controller,
    required this.tracks,
    required this.query,
  });

  final PimpoController controller;
  final List<MusicTrack> tracks;
  final String query;

  @override
  Widget build(BuildContext context) {
    if (tracks.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: V8PillButton(
        label: '+ Shared Playlist',
        icon: Icons.queue_music_rounded,
        color: PimpoColors.violet,
        filled: true,
        height: 34,
        fontSize: 10,
        expand: true,
        onTap: () => unawaited(showSaveSearchToSharedPlaylist(context, controller, tracks, query)),
      ),
    );
  }
}

Future<void> showChillTrackActions(BuildContext context, PimpoController controller, MusicTrack track) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (BuildContext sheetContext) {
      return SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.all(12),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
          decoration: sheetContext.pZineCard(radius: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const Icon(Icons.music_note_rounded, size: 18, color: PimpoColors.cobalt),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: sheetContext.pStyle(size: 13, weight: FontWeight.w800)),
                        Text(track.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: sheetContext.pMono(size: 9, color: sheetContext.pMuted)),
                      ],
                    ),
                  ),
                  PimpoIconButton(icon: Icons.close_rounded, size: 28, onTap: () => Navigator.of(sheetContext).pop()),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  Expanded(
                    child: V8PillButton(
                      label: 'Play Next',
                      icon: Icons.playlist_play_rounded,
                      color: PimpoColors.cobalt,
                      filled: true,
                      height: 36,
                      fontSize: 10.5,
                      expand: true,
                      onTap: () async {
                        Navigator.of(sheetContext).pop();
                        final bool ok = await ChillQueueController.instance
                            .playNextTrack(track);
                        if (context.mounted) {
                          showPimpoToast(
                            context,
                            ok
                                ? '${track.title} plays next.'
                                : 'Could not add to Play Next.',
                            coral: !ok,
                          );
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: V8PillButton(
                      label: 'Add to Queue',
                      icon: Icons.queue_music_rounded,
                      color: PimpoColors.mint,
                      height: 36,
                      fontSize: 10.5,
                      expand: true,
                      onTap: () async {
                        Navigator.of(sheetContext).pop();
                        final bool ok = await ChillQueueController.instance
                            .addToQueue(track);
                        if (context.mounted) {
                          showPimpoToast(
                            context,
                            ok
                                ? '${track.title} added to queue.'
                                : 'Already in the queue.',
                            coral: !ok,
                          );
                        }
                      },
                    ),
                  ),
                ],
              ),
              if (ChillPlayerService.isPreviewTrack(track)) ...<Widget>[
                const SizedBox(height: 8),
                V8PillButton(
                  label: 'Open Full Song',
                  icon: Icons.open_in_new_rounded,
                  color: PimpoColors.marigold,
                  filled: true,
                  height: 36,
                  fontSize: 10.5,
                  expand: true,
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    unawaited(openFullSongForTrack(track));
                  },
                ),
              ],
              const SizedBox(height: 8),
              V8PillButton(
                label: 'Set as Profile Anthem',
                icon: Icons.star_rounded,
                color: PimpoColors.marigold,
                filled: true,
                height: 36,
                fontSize: 10.5,
                expand: true,
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  await V1ChillService.instance.setAnthem(track);
                  if (context.mounted) showPimpoToast(context, 'Profile Anthem updated.');
                },
              ),
              const SizedBox(height: 8),
              V8PillButton(
                label: 'Dedicate to Friend',
                icon: Icons.favorite_rounded,
                color: PimpoColors.vermilion,
                height: 36,
                fontSize: 10.5,
                expand: true,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(showDedicateTrackSheet(context, controller, track));
                },
              ),
              const SizedBox(height: 8),
              V8PillButton(
                label: 'Add to Shared Playlist',
                icon: Icons.queue_music_rounded,
                color: PimpoColors.violet,
                height: 36,
                fontSize: 10.5,
                expand: true,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(showAddTrackToSharedSheet(context, controller, track));
                },
              ),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> showDedicateTrackSheet(BuildContext context, PimpoController controller, MusicTrack track) async {
  final List<UserProfile> friends = controller.friends;
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (BuildContext sheetContext) {
      return SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.all(12),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.7),
          decoration: sheetContext.pZineCard(radius: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('DEDICATE · ${track.title.toUpperCase()}', maxLines: 1, overflow: TextOverflow.ellipsis, style: sheetContext.pMono(size: 10.5, weight: FontWeight.w900)),
              const SizedBox(height: 8),
              if (friends.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text('Add a friend first to dedicate a song.', style: sheetContext.pStyle(size: 11, color: sheetContext.pMuted)),
                )
              else
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: <Widget>[
                      for (final UserProfile f in friends)
                        ListTile(
                          dense: true,
                          leading: AvatarCircle(name: f.displayName, size: 32, imageUrl: f.avatarUrl, cacheKey: f.id),
                          title: Text(f.displayName, style: sheetContext.pStyle(size: 12, weight: FontWeight.w700)),
                          trailing: const Icon(Icons.favorite_rounded, color: PimpoColors.vermilion, size: 18),
                          onTap: () async {
                            Navigator.of(sheetContext).pop();
                            final bool ok = await dedicateTrackToFriend(controller, track, f);
                            if (context.mounted) {
                              showPimpoToast(context, ok ? 'Dedication sent to ${f.displayName}.' : 'Could not send dedication.', coral: !ok);
                            }
                          },
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> showAddTrackToSharedSheet(BuildContext context, PimpoController controller, MusicTrack track) async {
  final V1ChillService svc = V1ChillService.instance;
  final List<V1SharedPlaylist> list = svc.playlists;
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (BuildContext sheetContext) {
      return SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.all(12),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
          decoration: sheetContext.pZineCard(radius: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('ADD TO SHARED PLAYLIST', style: sheetContext.pMono(size: 10.5, weight: FontWeight.w900)),
              const SizedBox(height: 8),
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text('No shared playlists yet. Create one with this track.', style: sheetContext.pStyle(size: 11, color: sheetContext.pMuted)),
                )
              else
                for (final V1SharedPlaylist p in list)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.queue_music_rounded, color: PimpoColors.violet),
                    title: Text(p.name, style: sheetContext.pStyle(size: 12, weight: FontWeight.w700)),
                    subtitle: Text('${p.tracks.length} tracks', style: sheetContext.pMono(size: 8.5, color: sheetContext.pMuted)),
                    onTap: () async {
                      Navigator.of(sheetContext).pop();
                      await svc.addTrackToPlaylist(p, track);
                      if (context.mounted) showPimpoToast(context, 'Added to ${p.name}.');
                    },
                  ),
              const SizedBox(height: 8),
              V8PillButton(
                label: 'New Shared Playlist with this song',
                icon: Icons.add_rounded,
                color: PimpoColors.violet,
                filled: true,
                height: 34,
                fontSize: 10,
                expand: true,
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  await svc.createPlaylist('${track.title} mix', initialTracks: <MusicTrack>[track]);
                  if (context.mounted) showPimpoToast(context, 'Shared playlist created.');
                },
              ),
            ],
          ),
        ),
      );
    },
  );
}

class V1AnthemCard extends StatelessWidget {
  const V1AnthemCard({super.key, required this.profile, this.controller, this.compact = false});

  final UserProfile? profile;
  final PimpoController? controller;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final Map<String, dynamic>? meta = profile?.anthemJson;
    if (profile == null || meta == null || meta.isEmpty) return const SizedBox.shrink();
    final String title = (meta['title'] ?? '').toString().trim();
    final String artist = (meta['artist'] ?? '').toString().trim();
    final String url = (meta['url'] ?? '').toString().trim();
    final String cover = (meta['cover'] ?? '').toString().trim();
    if (title.isEmpty) return const SizedBox.shrink();
    final MusicTrack track = MusicTrack(
      id: (meta['id'] ?? 'anthem-${profile!.id}').toString(),
      title: title,
      artist: artist.isEmpty ? 'Pimpo' : artist,
      audioUrl: url,
      artworkUrl: cover,
    );
    return Padding(
      padding: EdgeInsets.only(top: compact ? 7 : 10, bottom: compact ? 0 : 2),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          if (track.isPlayable) {
            unawaited(MusicPlayerService.instance.playTrack(track));
            showPimpoToast(context, 'Playing ${track.title}');
          } else {
            showPimpoToast(context, 'Anthem is not playable on this device.');
          }
        },
        child: Container(
          padding: const EdgeInsets.fromLTRB(9, 7, 9, 7),
          decoration: BoxDecoration(
            color: PimpoColors.marigold.withValues(alpha: context.pDark ? 0.10 : 0.08),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: PimpoColors.marigold.withValues(alpha: 0.55), width: context.pBorderWidth),
          ),
          child: Row(
            children: <Widget>[
              TrackCoverArt(url: cover, title: title, size: 34, radius: 8),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('PROFILE ANTHEM', style: context.pMono(size: 8, weight: FontWeight.w900, color: PimpoColors.marigold)),
                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.pStyle(size: compact ? 11 : 12, weight: FontWeight.w800)),
                    Text(artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.pMono(size: 8.5, color: context.pMuted)),
                  ],
                ),
              ),
              Icon(Icons.play_circle_fill_rounded, size: 26, color: PimpoColors.marigold),
            ],
          ),
        ),
      ),
    );
  }
}

class V1BadgePills extends StatelessWidget {
  const V1BadgePills({super.key, required this.badges});

  final List<String> badges;

  static const Map<String, (Color, IconData)> _style = <String, (Color, IconData)>{
    'Night Owl': (PimpoColors.violet, Icons.nightlight_round),
    'DJ': (PimpoColors.cobalt, Icons.headphones_rounded),
    'Streak 7': (PimpoColors.vermilion, Icons.local_fire_department_rounded),
    'Social Butterfly': (PimpoColors.mint, Icons.groups_rounded),
    'Voice Pro': (PimpoColors.marigold, Icons.mic_rounded),
  };

  @override
  Widget build(BuildContext context) {
    if (badges.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: <Widget>[
        for (final String b in badges)
          Builder(
            builder: (BuildContext context) {
              final (Color, IconData) style = _style[b] ?? (PimpoColors.cobalt, Icons.auto_awesome_rounded);
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: style.$1.withValues(alpha: context.pDark ? 0.12 : 0.08),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: style.$1, width: 1.5),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(style.$2, size: 12, color: style.$1),
                    const SizedBox(width: 4),
                    Text(b.toUpperCase(), style: context.pMono(size: 8, weight: FontWeight.w900, color: style.$1)),
                  ],
                ),
              );
            },
          ),
      ],
    );
  }
}

Future<void> showWeeklyWrapped(BuildContext context, PimpoController controller) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => _WeeklyWrappedSheet(controller: controller),
  );
}

class _WeeklyWrappedSheet extends StatefulWidget {
  const _WeeklyWrappedSheet({required this.controller});

  final PimpoController controller;

  @override
  State<_WeeklyWrappedSheet> createState() => _WeeklyWrappedSheetState();
}

class _WeeklyWrappedSheetState extends State<_WeeklyWrappedSheet> {
  final PageController _page = PageController();
  int _pageIndex = 0;

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final PimpoController c = widget.controller;
    int sent = 0;
    int received = 0;
    int voice = 0;
    for (final CircleThread t in c.threads) {
      for (final CircleMessage m in t.messages) {
        if (m.mine) {
          sent++;
        } else {
          received++;
        }
        if (m.voiceSeconds != null || (m.audioUrl ?? '').isNotEmpty) voice++;
      }
    }
    final int joined = c.activeHangoutDrops.where((HangoutDrop d) => d.hasAttendee(c.selfId)).length;
    final MusicTrack? cur = MusicPlayerService.instance.current;
    final String topSong = cur != null ? '${cur.title} · ${cur.artist}' : (c.myProfile?.nowPlaying.trim().isNotEmpty == true ? c.myProfile!.nowPlaying : 'No track yet');
    final List<String> badges = c.myProfile?.badges ?? const <String>[];
    final List<Widget> slides = <Widget>[
      _wrappedSlide(
        context,
        kicker: 'PIMPO WRAPPED',
        big: '${sent + received}',
        title: 'messages exchanged',
        body: '$sent sent · $received received across ${c.threads.length} circles',
        tone: PimpoColors.cobalt,
        icon: Icons.chat_bubble_rounded,
      ),
      _wrappedSlide(
        context,
        kicker: 'YOUR SOUND',
        big: '${(c.dailyListenSec / 60).round()}m',
        title: 'listened today',
        body: 'Top track: $topSong',
        tone: PimpoColors.violet,
        icon: Icons.nightlife_rounded,
      ),
      _wrappedSlide(
        context,
        kicker: 'YOUR PEOPLE',
        big: '${c.friends.length}',
        title: 'friends in your corner',
        body: '$voice voice notes · $joined hangouts joined · ${c.streakDays}-day streak',
        tone: PimpoColors.mint,
        icon: Icons.groups_rounded,
      ),
      _wrappedSlide(
        context,
        kicker: 'YOUR ZINE',
        big: '${badges.length}',
        title: 'badges unlocked',
        body: badges.isEmpty ? 'Keep listening, chatting and showing up to unlock badges.' : badges.join(' · '),
        tone: PimpoColors.vermilion,
        icon: Icons.auto_awesome_rounded,
        footer: badges.isEmpty ? null : V1BadgePills(badges: badges),
      ),
    ];
    return SafeArea(
      top: false,
      child: Container(
        height: MediaQuery.sizeOf(context).height * 0.78,
        margin: const EdgeInsets.all(12),
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 14),
        decoration: context.pZineCard(radius: 10),
        child: Column(
          children: <Widget>[
            Row(
              children: <Widget>[
                const Icon(Icons.auto_awesome_rounded, size: 17, color: PimpoColors.highlighter),
                const SizedBox(width: 6),
                TextDecodeWidget(
                  text: 'WEEKLY PIMPO WRAPPED',
                  style: context.pMono(size: 10.5, weight: FontWeight.w900),
                ),
                const Spacer(),
                PimpoIconButton(icon: Icons.close_rounded, size: 28, onTap: () => Navigator.of(context).pop()),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: DepthCarousel(
                controller: _page,
                itemCount: slides.length,
                onPageChanged: (int i) => setState(() => _pageIndex = i),
                itemBuilder: (BuildContext context, int index) => slides[index],
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                for (int i = 0; i < slides.length; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: i == _pageIndex ? 18 : 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: i == _pageIndex ? PimpoColors.cobalt : context.pLine,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
              ],
            ),
            if (_pageIndex == slides.length - 1) ...<Widget>[
              const SizedBox(height: 9),
              V8PillButton(
                label: 'Done',
                icon: Icons.check_rounded,
                color: PimpoColors.cobalt,
                filled: true,
                height: 34,
                fontSize: 10.5,
                expand: true,
                onTap: () => Navigator.of(context).pop(),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _wrappedSlide(
    BuildContext context, {
    required String kicker,
    required String big,
    required String title,
    required String body,
    required Color tone,
    required IconData icon,
    Widget? footer,
  }) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: context.pDark ? 0.12 : 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tone, width: 1.5),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Icon(icon, size: 38, color: tone),
          const SizedBox(height: 8),
          Text(kicker, style: context.pMono(size: 9.5, weight: FontWeight.w900, color: tone, letterSpacing: 0.8)),
          const SizedBox(height: 10),
          Text(big, style: context.pStyle(size: 52, weight: FontWeight.w900, color: tone, height: 1.0)),
          const SizedBox(height: 4),
          Text(title, textAlign: TextAlign.center, style: context.pStyle(size: 16, weight: FontWeight.w800)),
          const SizedBox(height: 10),
          Text(body, textAlign: TextAlign.center, style: context.pStyle(size: 11.5, color: context.pMuted, height: 1.4)),
          if (footer != null) ...<Widget>[
            const SizedBox(height: 12),
            footer,
          ],
        ],
      ),
    );
  }
}
