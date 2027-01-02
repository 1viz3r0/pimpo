import 'dart:async';
import 'dart:io' show File, Platform;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'app_state.dart';
import 'download_service.dart';
import 'stream_resolver.dart';

enum RepeatMode { off, all, one }

/// Singleton Spotify-style music player for Pimpo v0.9.5.
///
/// Uses `audioplayers` in mediaPlayer mode with Android music/media/gain audio
/// context, a local MP3 picker MethodChannel, shared `music_tracks` rows and a
/// native keep-alive media notification with Play/Pause.
class MusicPlayerService extends ChangeNotifier {
  MusicPlayerService._() {
    unawaited(_init());
  }

  static final MusicPlayerService instance = MusicPlayerService._();
  static const MethodChannel _picker = MethodChannel('com.pimpo.app/mp3_picker');
  static const MethodChannel _keepAlive = MethodChannel('com.pimpo.app/keepalive');
  static const MethodChannel _embed = MethodChannel('pimpo/embed_ctrl');

  final AudioPlayer _player = AudioPlayer();
  PimpoController? _controller;
  final List<MusicTrack> queue = <MusicTrack>[];
  String? _currentId;
  bool _syncing = false;
  String _lastPublished = '';
  String _lastPublishedUrl = '';
  String? _lastLoggedTrackId;

  bool playing = false;
  Duration position = Duration.zero;
  Duration duration = Duration.zero;
  RepeatMode repeatMode = RepeatMode.off;
  bool shuffle = false;
  double playbackSpeed = 1.0;
  final List<int> _shuffleOrder = <int>[];
  bool loading = false;
  String? error;

  MusicTrack? get current {
    final String? id = _currentId;
    if (id == null) return null;
    for (final MusicTrack track in queue) {
      if (track.id == id) return track;
    }
    return null;
  }

  int get currentIndex {
    final String? id = _currentId;
    if (id == null) return -1;
    return queue.indexWhere((MusicTrack track) => track.id == id);
  }

  bool get isLive => current?.isLiveStream ?? false;
  bool get hasTrack => current != null;
  double get progress {
    if (duration.inMilliseconds <= 0) return 0;
    return (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0).toDouble();
  }

  Future<void> _init() async {
    try {
      await _player.setAudioContext(
        AudioContext(
          android: const AudioContextAndroid(
            contentType: AndroidContentType.music,
            usageType: AndroidUsageType.media,
            audioFocus: AndroidAudioFocus.gain,
          ),
        ),
      );
      await _player.setPlayerMode(PlayerMode.mediaPlayer);
      await _player.setReleaseMode(ReleaseMode.stop);
    } catch (_) {}
    _player.onPlayerStateChanged.listen((PlayerState state) {
      if (state == PlayerState.playing) {
        if (!playing) {
          playing = true;
          _publishNowPlaying();
          notifyListeners();
        }
      } else if (state == PlayerState.paused) {
        if (playing) {
          playing = false;
          _updateNativeMedia();
          _publishNowPlaying();
          notifyListeners();
        }
      } else if (state == PlayerState.stopped || state == PlayerState.completed) {
        if (playing) {
          playing = false;
          _updateNativeMedia();
          _publishNowPlaying();
          notifyListeners();
        }
      }
    });
    _player.onPositionChanged.listen((Duration value) {
      if (isLive) return;
      position = value;
      notifyListeners();
    });
    _player.onDurationChanged.listen((Duration value) {
      if (isLive) return;
      if (value.inMilliseconds > 0) {
        duration = value;
        final MusicTrack? track = current;
        if (track != null && track.durationMs <= 0) {
          track.durationMs = value.inMilliseconds;
        }
        notifyListeners();
      }
    });
    _player.onPlayerComplete.listen((_) => _handleComplete());
    try {
      _keepAlive.setMethodCallHandler(_onNativeMediaCall);
    } catch (_) {}
    try {
      _embed.setMethodCallHandler(_onEmbedCall);
    } catch (_) {}
  }

  bool get isEmbedCurrent => current?.isEmbedFullSong ?? false;

  /// Re-attaches the native WebView after its PlatformView is (re)created.
  Future<void> syncEmbed() async {
    final MusicTrack? track = current;
    if (track == null || !track.isEmbedFullSong || track.videoId.trim().isEmpty) {
      return;
    }
    await _safeEmbed('loadVideo', <String, dynamic>{'videoId': track.videoId.trim()});
    if (playing) {
      await _safeEmbed('play', null);
    } else {
      await _safeEmbed('pause', null);
    }
  }

  Future<void> _safeEmbed(String method, Object? args) async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _embed.invokeMethod<dynamic>(method, args);
    } catch (_) {}
  }

  Future<dynamic> _onEmbedCall(MethodCall call) async {
    if (call.method == 'onState') {
      final Object? raw = call.arguments;
      if (raw is Map && (current?.isEmbedFullSong ?? false)) {
        final bool p = raw['playing'] == true;
        final double posSec = raw['posSec'] is num ? (raw['posSec'] as num).toDouble() : 0;
        final double durSec = raw['durSec'] is num ? (raw['durSec'] as num).toDouble() : 0;
        if (durSec > 0) {
          duration = Duration(milliseconds: (durSec * 1000).round());
          final MusicTrack? track = current;
          if (track != null && track.durationMs <= 0) {
            track.durationMs = duration.inMilliseconds;
          }
        }
        if (posSec >= 0) {
          position = Duration(milliseconds: (posSec * 1000).round());
        }
        if (playing != p) {
          playing = p;
          _controller?.setChillAudioPlaying(playing);
          _publishNowPlaying();
        }
        notifyListeners();
      }
      return null;
    }
    if (call.method == 'onEnded') {
      if (current?.isEmbedFullSong ?? false) {
        await _handleComplete();
      }
      return null;
    }
    return null;
  }

  Future<dynamic> _onNativeMediaCall(MethodCall call) async {
    if (call.method != 'onMediaAction') return null;
    final Object? raw = call.arguments;
    final String action = raw is Map ? (raw['action'] ?? '').toString() : raw.toString();
    switch (action) {
      case 'toggle':
        await togglePlayPause();
        break;
      case 'play':
        if (!playing) await togglePlayPause();
        break;
      case 'pause':
        if (playing) await togglePlayPause();
        break;
      case 'next':
        await next();
        break;
      case 'prev':
      case 'previous':
        await previous();
        break;
      case 'close':
        await close();
        break;
    }
    return null;
  }

  /// Binds the controller so shared tracks and `profiles.now_playing` stay in sync.
  void bind(PimpoController controller) {
    if (identical(_controller, controller)) return;
    _controller?.removeListener(_onControllerChanged);
    _controller = controller;
    _controller?.setChillAudioPlaying(playing);
    controller.addListener(_onControllerChanged);
    _syncSharedTracks();
  }

  void _onControllerChanged() {
    _syncSharedTracks();
  }

  void _syncSharedTracks() {
    final PimpoController? controller = _controller;
    if (controller == null || _syncing) return;
    _syncing = true;
    bool changed = false;
    final bool seedQueue = queue.isEmpty && _currentId == null;
    try {
      for (final MusicTrack track in controller.musicTracks) {
        if (!track.isPlayable) continue;
        final int index = queue.indexWhere((MusicTrack q) => q.id == track.id);
        if (index < 0) {
          if (seedQueue) {
            queue.add(track);
            changed = true;
          }
        } else if (track.audioUrl.isNotEmpty && queue[index].audioUrl != track.audioUrl) {
          queue[index].audioUrl = track.audioUrl;
          changed = true;
        }
      }
      if (changed && shuffle) _rebuildShuffleOrder(anchorIndex: currentIndex);
    } finally {
      _syncing = false;
    }
    if (changed) notifyListeners();
  }

  Future<void> refreshLibrary() async {
    await _controller?.refreshMusicTracks();
    _syncSharedTracks();
  }

  /// Explicit keep-alive start, called only after login and permission gate.
  Future<void> ensureKeepAlive() async {
    await _safeInvokeKeepAlive('start', null);
  }

  Future<MusicTrack?> pickLocalAudio({bool playNow = false}) => pickLocalMp3(playNow: playNow);

  Future<MusicTrack?> pickLocalMp3({bool playNow = false}) async {
    error = null;
    if (kIsWeb || !Platform.isAndroid) {
      error = 'Local audio picker is available on Android.';
      notifyListeners();
      return null;
    }
    try {
      final dynamic result = await _picker.invokeMethod<dynamic>('pickMp3');
      if (result is! Map) return null;
      final String path = (result['path'] ?? '').toString().trim();
      final String name = (result['name'] ?? '').toString().trim();
      if (path.isEmpty) return null;
      final String base = name
          .replaceAll(RegExp(r'\.(mp3|m4a|wav|aac|flac|ogg)$', caseSensitive: false), '')
          .trim();
      final List<String> parts = base.split(' - ');
      final String title = parts.length > 1 ? parts.sublist(1).join(' - ').trim() : (base.isEmpty ? 'Local audio' : base);
      final String artist = parts.length > 1 ? parts.first.trim() : 'Local file';
      final MusicTrack track = MusicTrack(
        id: 'local_${DateTime.now().microsecondsSinceEpoch}',
        title: title.isEmpty ? 'Local audio' : title,
        artist: artist.isEmpty ? 'Local file' : artist,
        audioUrl: '',
        uploadedBy: _controller?.selfId ?? '',
        uploaderName: 'Local',
        localPath: path,
        isFullTrack: true,
        badge: 'On Device',
      );
      queue.add(track);
      notifyListeners();
      if (playNow) await playTrack(track);
      return track;
    } catch (_) {
      error = 'Could not pick audio file.';
      notifyListeners();
      return null;
    }
  }

  Future<MusicTrack?> uploadTrack(MusicTrack local, {String? title, String? artist}) async {
    final PimpoController? controller = _controller;
    if (controller == null || local.localPath.isEmpty) return null;
    error = null;
    try {
      final File file = File(local.localPath);
      if (!await file.exists()) {
        error = 'MP3 file not found.';
        notifyListeners();
        return null;
      }
      final Uint8List bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        error = 'MP3 file is empty.';
        notifyListeners();
        return null;
      }
      final MusicTrack? uploaded = await controller.uploadMusicTrack(
        title: title?.trim().isNotEmpty == true ? title!.trim() : local.title,
        artist: artist?.trim().isNotEmpty == true ? artist!.trim() : local.artist,
        bytes: bytes,
        durationMs: local.durationMs,
      );
      if (uploaded == null) {
        error = 'MP3 upload failed.';
        notifyListeners();
        return null;
      }
      final int localIndex = queue.indexWhere((MusicTrack t) => t.id == local.id);
      if (localIndex >= 0) queue.removeAt(localIndex);
      if (!queue.any((MusicTrack t) => t.id == uploaded.id)) queue.add(uploaded);
      if (_currentId == local.id) _currentId = uploaded.id;
      notifyListeners();
      return uploaded;
    } catch (_) {
      error = 'MP3 upload failed.';
      notifyListeners();
      return null;
    }
  }

  Future<void> playTrack(MusicTrack track, {bool start = true}) async {
    if (!track.isPlayable) return;
    error = null;
    loading = true;
    final int existing = queue.indexWhere((MusicTrack t) => t.id == track.id);
    if (existing < 0) {
      queue.add(track);
    } else {
      queue[existing] = track;
    }
    _currentId = track.id;
    position = Duration.zero;
    duration = track.isLiveStream ? Duration.zero : Duration(milliseconds: track.durationMs);
    notifyListeners();
    if (track.isEmbedFullSong && track.videoId.trim().isNotEmpty) {
      try {
        await _player.stop();
        await _safeEmbed('loadVideo', <String, dynamic>{'videoId': track.videoId.trim()});
        if (start) {
          await _safeEmbed('play', null);
          playing = true;
          final PimpoController? controller = _controller;
          if (controller != null) {
            final bool changed = _lastLoggedTrackId != null && _lastLoggedTrackId != track.id;
            _lastLoggedTrackId = track.id;
            controller.recordMusicPlayed(track, changed: changed);
          }
        } else {
          await _safeEmbed('pause', null);
          playing = false;
        }
        _updateNativeMedia();
        _publishNowPlaying();
      } catch (_) {
        playing = false;
        error = 'Could not play this track.';
      } finally {
        loading = false;
        _controller?.setChillAudioPlaying(playing);
        notifyListeners();
      }
      return;
    }
    await _safeEmbed('pause', null);
    try {
      await _player.stop();
      String localPath = track.localPath.trim();
      if (localPath.isEmpty) {
        try {
          localPath = DownloadService.instance.findDownloaded(track.id)?.localPath.trim() ?? '';
        } catch (_) {
          localPath = '';
        }
      }
      bool hasLocalFile = false;
      if (localPath.isNotEmpty) {
        try {
          hasLocalFile = await File(localPath).exists();
        } catch (_) {
          hasLocalFile = false;
        }
      }
      if (hasLocalFile) {
        await _player.setSource(DeviceFileSource(localPath));
      } else {
        final String rawUrl = track.audioUrl.trim();
        final String finalUrl = (track.isRadio || track.isLiveStream)
            ? rawUrl
            : await StreamResolver.resolveForPlayback(rawUrl);
        await _player.setSource(UrlSource(finalUrl.isEmpty ? rawUrl : finalUrl));
      }
      try {
        await _player.setPlaybackRate(playbackSpeed);
      } catch (_) {}
      if (start) {
        await _player.resume();
        playing = true;
        final PimpoController? controller = _controller;
        if (controller != null) {
          final bool changed =
              _lastLoggedTrackId != null && _lastLoggedTrackId != track.id;
          _lastLoggedTrackId = track.id;
          controller.recordMusicPlayed(track, changed: changed);
        }
      } else {
        playing = false;
      }
      _updateNativeMedia();
      _publishNowPlaying();
    } catch (_) {
      playing = false;
      error = 'Could not play this track.';
    } finally {
      loading = false;
      _controller?.setChillAudioPlaying(playing);
      notifyListeners();
    }
  }

  /// Fisher-Yates shuffled index order for queue playback.
  static List<int> fisherYatesIndices(int length, {math.Random? random}) {
    final math.Random rng = random ?? math.Random();
    final List<int> indices = List<int>.generate(length, (int i) => i);
    for (int i = length - 1; i > 0; i--) {
      final int j = rng.nextInt(i + 1);
      final int tmp = indices[i];
      indices[i] = indices[j];
      indices[j] = tmp;
    }
    return indices;
  }

  void _rebuildShuffleOrder({int anchorIndex = -1}) {
    _shuffleOrder.clear();
    if (!shuffle || queue.isEmpty) return;
    _shuffleOrder.addAll(fisherYatesIndices(queue.length));
    if (anchorIndex >= 0 && anchorIndex < queue.length) {
      final int pos = _shuffleOrder.indexOf(anchorIndex);
      if (pos > 0) {
        _shuffleOrder.removeAt(pos);
        _shuffleOrder.insert(0, anchorIndex);
      }
    }
  }

  List<int> _playbackOrder() {
    if (!shuffle) {
      return List<int>.generate(queue.length, (int i) => i);
    }
    if (_shuffleOrder.length != queue.length) {
      _rebuildShuffleOrder(anchorIndex: currentIndex);
    }
    return List<int>.from(_shuffleOrder);
  }

  Future<void> playCollectionAt(
    List<MusicTrack> tracks,
    int startIndex, {
    bool shuffle = false,
  }) async {
    final List<MusicTrack> playable = tracks.where((MusicTrack t) => t.isPlayable).toList();
    if (playable.isEmpty) {
      error = 'No playable tracks in this list.';
      notifyListeners();
      return;
    }
    final String? wantedId =
        startIndex >= 0 && startIndex < tracks.length ? tracks[startIndex].id : null;
    int index = wantedId == null
        ? 0
        : playable.indexWhere((MusicTrack t) => t.id == wantedId);
    if (index < 0) index = startIndex.clamp(0, playable.length - 1);
    queue
      ..clear()
      ..addAll(playable);
    this.shuffle = shuffle;
    _rebuildShuffleOrder(anchorIndex: index);
    await playTrack(playable[index]);
  }

  Future<void> playCollection(List<MusicTrack> tracks, {bool shuffle = false}) async {
    await playCollectionAt(tracks, 0, shuffle: shuffle);
  }

  Future<void> togglePlayPause() async {
    if (current == null) {
      if (queue.isNotEmpty) await playTrack(queue.first);
      return;
    }
    if (current!.isEmbedFullSong) {
      try {
        if (playing) {
          await _safeEmbed('pause', null);
          playing = false;
        } else {
          await _safeEmbed('play', null);
          playing = true;
        }
        _updateNativeMedia();
        _publishNowPlaying();
      } catch (_) {
        error = 'Playback control failed.';
      }
      _controller?.setChillAudioPlaying(playing);
      notifyListeners();
      return;
    }
    try {
      if (playing) {
        await _player.pause();
        playing = false;
      } else {
        if (duration > Duration.zero && position >= duration) {
          await _player.seek(Duration.zero);
          position = Duration.zero;
        }
        await _player.resume();
        playing = true;
      }
      _updateNativeMedia();
      _publishNowPlaying();
    } catch (_) {
      error = 'Playback control failed.';
    }
    notifyListeners();
  }

  Future<void> next() async {
    if (queue.isEmpty) return;
    final List<int> order = _playbackOrder();
    if (order.isEmpty) return;
    final int index = currentIndex;
    int pos = order.indexOf(index);
    if (pos < 0) pos = -1;
    int nextPos = pos + 1;
    if (nextPos >= order.length) nextPos = 0;
    final int nextIndex = order[nextPos];
    if (nextIndex < 0 || nextIndex >= queue.length) return;
    await playTrack(queue[nextIndex]);
  }

  Future<void> previous() async {
    if (queue.isEmpty) return;
    if (!isLive && position > const Duration(seconds: 3)) {
      await seek(Duration.zero);
      return;
    }
    final List<int> order = _playbackOrder();
    if (order.isEmpty) return;
    final int index = currentIndex;
    int pos = order.indexOf(index);
    if (pos < 0) pos = 0;
    final int prevPos = pos <= 0 ? order.length - 1 : pos - 1;
    final int prevIndex = order[prevPos];
    if (prevIndex < 0 || prevIndex >= queue.length) return;
    await playTrack(queue[prevIndex]);
  }

  Future<void> seek(Duration target) async {
    if (isLive) return;
    Duration clamped = target;
    if (clamped.isNegative) clamped = Duration.zero;
    if (duration > Duration.zero && clamped > duration) clamped = duration;
    position = clamped;
    notifyListeners();
    if (current?.isEmbedFullSong ?? false) {
      await _safeEmbed('seekTo', <String, dynamic>{'seconds': clamped.inMilliseconds / 1000.0});
      return;
    }
    try {
      await _player.seek(clamped);
    } catch (_) {}
  }

  Future<void> skipBy(int seconds) async {
    if (isLive) return;
    await seek(position + Duration(seconds: seconds));
  }

  Future<void> setPlaybackSpeed(double speed) async {
    final double next = speed.isFinite ? speed.clamp(0.5, 2.0).toDouble() : 1.0;
    playbackSpeed = next;
    try {
      await _player.setPlaybackRate(next);
    } catch (_) {}
    notifyListeners();
  }

  Future<void> _handleComplete() async {
    final bool embed = current?.isEmbedFullSong ?? false;
    if (embed) {
      if (repeatMode == RepeatMode.one) {
        await _safeEmbed('seekTo', <String, dynamic>{'seconds': 0.0});
        await _safeEmbed('play', null);
        playing = true;
        position = Duration.zero;
        _updateNativeMedia();
        _controller?.setChillAudioPlaying(playing);
        notifyListeners();
        return;
      }
      if (queue.isEmpty) return;
      final List<int> order = _playbackOrder();
      final int index = currentIndex;
      final int pos = order.indexOf(index);
      if (pos >= 0 && pos + 1 < order.length) {
        await playTrack(queue[order[pos + 1]]);
        return;
      }
      if (repeatMode == RepeatMode.all && order.isNotEmpty) {
        await playTrack(queue[order[0]]);
        return;
      }
      playing = false;
      position = duration;
      _updateNativeMedia();
      _publishNowPlaying();
      notifyListeners();
      return;
    }
    if (current?.isLiveStream == true) {
      try {
        await _player.resume();
        playing = true;
      } catch (_) {}
      _updateNativeMedia();
      _controller?.setChillAudioPlaying(playing);
      notifyListeners();
      return;
    }
    if (repeatMode == RepeatMode.one) {
      await seek(Duration.zero);
      try {
        await _player.resume();
        playing = true;
      } catch (_) {}
      _updateNativeMedia();
      _controller?.setChillAudioPlaying(playing);
      notifyListeners();
      return;
    }
    if (queue.isEmpty) return;
    final List<int> order = _playbackOrder();
    final int index = currentIndex;
    final int pos = order.indexOf(index);
    if (pos >= 0 && pos + 1 < order.length) {
      await playTrack(queue[order[pos + 1]]);
      return;
    }
    if (repeatMode == RepeatMode.all && order.isNotEmpty) {
      await playTrack(queue[order[0]]);
      return;
    }
    playing = false;
    position = duration;
    _updateNativeMedia();
    _publishNowPlaying();
    notifyListeners();
  }

  void toggleRepeat() {
    switch (repeatMode) {
      case RepeatMode.off:
        repeatMode = RepeatMode.all;
        break;
      case RepeatMode.all:
        repeatMode = RepeatMode.one;
        break;
      case RepeatMode.one:
        repeatMode = RepeatMode.off;
        break;
    }
    notifyListeners();
  }

  void toggleShuffle() {
    shuffle = !shuffle;
    if (shuffle) {
      _rebuildShuffleOrder(anchorIndex: currentIndex);
    } else {
      _shuffleOrder.clear();
    }
    notifyListeners();
  }

  /// Inserts [track] right after the current track for "Play Next".
  Future<bool> playNextTrack(MusicTrack track) async {
    if (!track.isPlayable) return false;
    final int existing = queue.indexWhere((MusicTrack t) => t.id == track.id);
    if (currentIndex < 0) {
      if (existing < 0) queue.add(track);
      await playTrack(track);
      return true;
    }
    if (current?.id == track.id) return false;
    if (existing >= 0) queue.removeAt(existing);
    final int cur = currentIndex;
    final int insertAt = cur < 0 ? 0 : (cur + 1).clamp(0, queue.length);
    queue.insert(insertAt, track);
    _rebuildShuffleOrder(anchorIndex: currentIndex);
    notifyListeners();
    return true;
  }

  /// Appends [track] to the end of the queue.
  Future<bool> addToQueue(MusicTrack track) async {
    if (!track.isPlayable) return false;
    if (queue.any((MusicTrack t) => t.id == track.id)) return false;
    queue.add(track);
    _rebuildShuffleOrder(anchorIndex: currentIndex);
    notifyListeners();
    return true;
  }

  Future<void> jumpToQueueIndex(int index) async {
    if (index < 0 || index >= queue.length) return;
    await playTrack(queue[index]);
  }

  void reorderQueue(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= queue.length) return;
    final int target = newIndex.clamp(0, queue.length - 1);
    if (target == oldIndex) return;
    final MusicTrack item = queue.removeAt(oldIndex);
    queue.insert(target, item);
    _rebuildShuffleOrder(anchorIndex: currentIndex);
    notifyListeners();
  }

  Future<void> removeQueueAt(int index) async {
    if (index < 0 || index >= queue.length) return;
    final bool wasCurrent = queue[index].id == _currentId;
    queue.removeAt(index);
    if (wasCurrent) {
      if (queue.isEmpty) {
        _shuffleOrder.clear();
        await close();
        return;
      }
      final int nextIndex = index >= queue.length ? 0 : index;
      _rebuildShuffleOrder(anchorIndex: nextIndex);
      await playTrack(queue[nextIndex]);
      return;
    }
    _rebuildShuffleOrder(anchorIndex: currentIndex);
    notifyListeners();
  }

  Future<void> close() async {
    await _safeEmbed('pause', null);
    try {
      await _player.stop();
    } catch (_) {}
    playing = false;
    position = Duration.zero;
    duration = Duration.zero;
    _currentId = null;
    _shuffleOrder.clear();
    _publishNowPlaying(forceClear: true);
    try {
      await _keepAlive.invokeMethod<dynamic>('stop');
    } catch (_) {}
    notifyListeners();
  }

  void _updateNativeMedia() {
    final MusicTrack? track = current;
    if (track == null) {
      unawaited(_safeInvokeKeepAlive('stop', null));
      return;
    }
    unawaited(_safeInvokeKeepAlive('updateMedia', <String, dynamic>{
      'title': track.title,
      'artist': track.artist,
      'playing': playing,
      'durationMs': duration.inMilliseconds > 0 ? duration.inMilliseconds : track.durationMs,
    }));
  }

  Future<void> _safeInvokeKeepAlive(String method, Object? args) async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _keepAlive.invokeMethod<dynamic>(method, args);
    } catch (_) {}
  }

  void _publishNowPlaying({bool forceClear = false}) {
    _controller?.setChillAudioPlaying(playing);
    final MusicTrack? track = current;
    final String next = forceClear || track == null
        ? ''
        : (playing
            ? '${track.isRadio ? '📻 LIVE' : '🎵'} ${track.title} · ${track.artist}'
            : '');
    final String nextUrl = forceClear || track == null || !playing || track.localPath.isNotEmpty
        ? ''
        : track.audioUrl.trim();
    if (next == _lastPublished && nextUrl == _lastPublishedUrl) return;
    _lastPublished = next;
    _lastPublishedUrl = nextUrl;
    unawaited(_controller?.updateNowPlaying(next, url: nextUrl));
  }
}
