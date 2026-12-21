import 'dart:async';
import 'dart:io' show File, Platform;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'app_state.dart';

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

  final AudioPlayer _player = AudioPlayer();
  PimpoController? _controller;
  final List<MusicTrack> queue = <MusicTrack>[];
  String? _currentId;
  bool _syncing = false;
  String _lastPublished = '';
  String _lastPublishedUrl = '';

  bool playing = false;
  Duration position = Duration.zero;
  Duration duration = Duration.zero;
  RepeatMode repeatMode = RepeatMode.off;
  bool shuffle = false;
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
      if (current?.isRadio == true) return;
      position = value;
      notifyListeners();
    });
    _player.onDurationChanged.listen((Duration value) {
      if (current?.isRadio == true) return;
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
    try {
      for (final MusicTrack track in controller.musicTracks) {
        if (!track.isPlayable) continue;
        final int index = queue.indexWhere((MusicTrack q) => q.id == track.id);
        if (index < 0) {
          queue.add(track);
          changed = true;
        } else if (track.audioUrl.isNotEmpty && queue[index].audioUrl != track.audioUrl) {
          queue[index].audioUrl = track.audioUrl;
          changed = true;
        }
      }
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
    if (!queue.any((MusicTrack t) => t.id == track.id)) queue.add(track);
    _currentId = track.id;
    position = Duration.zero;
    duration = Duration(milliseconds: track.durationMs);
    notifyListeners();
    try {
      await _player.stop();
      if (track.localPath.isNotEmpty) {
        await _player.setSource(DeviceFileSource(track.localPath));
      } else {
        await _player.setSource(UrlSource(track.audioUrl));
      }
      if (start) {
        await _player.resume();
        playing = true;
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

  Future<void> playCollection(List<MusicTrack> tracks, {bool shuffle = false}) async {
    final List<MusicTrack> playable = tracks.where((MusicTrack t) => t.isPlayable).toList();
    if (playable.isEmpty) {
      error = 'No playable tracks in this list.';
      notifyListeners();
      return;
    }
    queue
      ..clear()
      ..addAll(playable);
    this.shuffle = shuffle;
    final int index = shuffle ? math.Random().nextInt(playable.length) : 0;
    await playTrack(playable[index]);
  }

  Future<void> togglePlayPause() async {
    if (current == null) {
      if (queue.isNotEmpty) await playTrack(queue.first);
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
    final MusicTrack? track = current;
    final int index = track == null ? -1 : queue.indexWhere((MusicTrack t) => t.id == track.id);
    int nextIndex = index + 1;
    if (shuffle && queue.length > 1) {
      do {
        nextIndex = math.Random().nextInt(queue.length);
      } while (nextIndex == index);
    }
    if (nextIndex >= queue.length) nextIndex = 0;
    await playTrack(queue[nextIndex]);
  }

  Future<void> previous() async {
    if (queue.isEmpty) return;
    if (position > const Duration(seconds: 3)) {
      await seek(Duration.zero);
      return;
    }
    final MusicTrack? track = current;
    final int index = track == null ? 0 : queue.indexWhere((MusicTrack t) => t.id == track.id);
    final int prevIndex = index <= 0 ? queue.length - 1 : index - 1;
    await playTrack(queue[prevIndex]);
  }

  Future<void> seek(Duration target) async {
    if (current?.isRadio == true) return;
    Duration clamped = target;
    if (clamped.isNegative) clamped = Duration.zero;
    if (duration > Duration.zero && clamped > duration) clamped = duration;
    position = clamped;
    notifyListeners();
    try {
      await _player.seek(clamped);
    } catch (_) {}
  }

  Future<void> _handleComplete() async {
    if (current?.isRadio == true) {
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
    final MusicTrack? track = current;
    final int index = track == null ? -1 : queue.indexWhere((MusicTrack t) => t.id == track.id);
    if (index + 1 < queue.length || repeatMode == RepeatMode.all) {
      await next();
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
    notifyListeners();
  }

  Future<void> close() async {
    try {
      await _player.stop();
    } catch (_) {}
    playing = false;
    position = Duration.zero;
    duration = Duration.zero;
    _currentId = null;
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
