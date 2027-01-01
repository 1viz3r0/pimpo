import 'dart:async';

import 'package:flutter/material.dart' hide RepeatMode;

import '../features/v1_pack/chill_player_pro.dart';
import 'app_state.dart';
import 'music_player_service.dart';
import 'playlist_service.dart';
import 'track_cover_art.dart';
import 'v8_widgets.dart';
import 'widgets.dart';

String _fmtDuration(Duration value) {
  final int total = value.inSeconds < 0 ? 0 : value.inSeconds;
  final int minutes = total ~/ 60;
  final int seconds = total % 60;
  return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
}

/// Floating Spotify-style mini-player that sits above the capsule dock.
class PimpoMiniPlayer extends StatelessWidget {
  const PimpoMiniPlayer({super.key, required this.controller});

  final PimpoController controller;

  @override
  Widget build(BuildContext context) {
    final MusicPlayerService player = MusicPlayerService.instance;
    return ListenableBuilder(
      listenable: player,
      builder: (BuildContext context, Widget? _) {
        final MusicTrack? track = player.current;
        if (track == null) return const SizedBox.shrink();
        final bool live = track.isLiveStream;
        return Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => showNowPlayingSheet(context, controller),
              child: Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: const Color(0xFF141418),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFF26262E)),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.35),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
                      child: Row(
                        children: <Widget>[
                          TrackCoverArt(
                            url: track.artworkUrl,
                            title: track.title,
                            size: 40,
                            radius: 10,
                            isRadio: live,
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Row(
                                  children: <Widget>[
                                    if (live) ...<Widget>[
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFF43F5E),
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                        child: const Text(
                                          'LIVE',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 7,
                                            fontWeight: FontWeight.w900,
                                            letterSpacing: 0.5,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                    ],
                                    Expanded(
                                      child: Text(
                                        track.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Color(0xFFEDEAE2),
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 1),
                                Text(
                                  live ? 'Live Radio · ${track.artist}' : track.artist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0xFFA1A1AA),
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: player.playing ? 'Pause' : 'Play',
                            visualDensity: VisualDensity.compact,
                            iconSize: 24,
                            color: const Color(0xFFEDEAE2),
                            onPressed: () => unawaited(player.togglePlayPause()),
                            icon: Icon(
                              player.playing ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Next',
                            visualDensity: VisualDensity.compact,
                            iconSize: 22,
                            color: const Color(0xFFEDEAE2),
                            onPressed: () => unawaited(player.next()),
                            icon: const Icon(Icons.skip_next_rounded),
                          ),
                          IconButton(
                            tooltip: 'Close player',
                            visualDensity: VisualDensity.compact,
                            iconSize: 19,
                            color: const Color(0xFFA1A1AA),
                            onPressed: () => unawaited(player.close()),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                    ),
                    LinearProgressIndicator(
                      value: live ? null : player.progress,
                      minHeight: 2.5,
                      backgroundColor: const Color(0xFF26262E),
                      valueColor: AlwaysStoppedAnimation<Color>(
                        live ? const Color(0xFFF43F5E) : const Color(0xFF22C55E),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

Future<void> showNowPlayingSheet(BuildContext context, PimpoController controller) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext sheetContext) => _NowPlayingSheet(controller: controller),
  );
}

class _NowPlayingSheet extends StatelessWidget {
  const _NowPlayingSheet({required this.controller});

  final PimpoController controller;

  Future<void> _addLocal(BuildContext context) async {
    final MusicTrack? track = await MusicPlayerService.instance.pickLocalMp3(playNow: true);
    if (!context.mounted) return;
    if (track == null) {
      showPimpoToast(context, MusicPlayerService.instance.error ?? 'No audio file selected.', coral: true);
    } else {
      showPimpoToast(context, 'Added ${track.title} to queue.');
    }
  }

  Future<void> _uploadMp3(BuildContext context) async {
    final MusicPlayerService player = MusicPlayerService.instance;
    MusicTrack? local = player.current;
    if (local == null || !local.isLocal) {
      local = await player.pickLocalMp3(playNow: false);
    }
    if (local == null) {
      if (context.mounted) {
        showPimpoToast(context, player.error ?? 'Pick a local audio file to upload.', coral: true);
      }
      return;
    }
    if (context.mounted) showPimpoToast(context, 'Uploading ${local.title}…');
    final MusicTrack? uploaded = await player.uploadTrack(local);
    if (!context.mounted) return;
    showPimpoToast(
      context,
      uploaded == null ? (player.error ?? 'Upload failed.') : 'Uploaded ${uploaded.title} to shared tracks.',
      coral: uploaded == null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final MusicPlayerService player = MusicPlayerService.instance;
    const Color bg = Color(0xFF0B0B0E);
    const Color card = Color(0xFF141418);
    const Color line = Color(0xFF26262E);
    const Color ink = Color(0xFFEDEAE2);
    const Color muted = Color(0xFFA1A1AA);
    return SafeArea(
      top: false,
      child: Container(
        height: MediaQuery.sizeOf(context).height * 0.84,
        margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: line),
        ),
        child: ListenableBuilder(
          listenable: player,
          builder: (BuildContext context, Widget? _) {
            final MusicTrack? track = player.current;
            final bool isLive = track != null && ChillPlayerService.isLiveTrack(track);
            final bool isPreview =
                track != null && ChillPlayerService.isPreviewTrack(track);
            final Duration total = player.duration > Duration.zero
                ? player.duration
                : Duration(milliseconds: track?.durationMs ?? 0);
            final double maxMs = total.inMilliseconds <= 0 ? 1 : total.inMilliseconds.toDouble();
            final double valueMs = player.position.inMilliseconds.clamp(0, maxMs).toDouble();
            return Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 6),
                  child: Row(
                    children: <Widget>[
                      const Icon(Icons.graphic_eq_rounded, size: 18, color: Color(0xFF22C55E)),
                      const SizedBox(width: 7),
                      const Text(
                        'NOW PLAYING',
                        style: TextStyle(
                          color: ink,
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.1,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 26, color: muted),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
                    children: <Widget>[
                      Center(
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            boxShadow: <BoxShadow>[
                              BoxShadow(
                                color: const Color(0xFF8B5CF6).withValues(alpha: 0.28),
                                blurRadius: 28,
                                offset: const Offset(0, 12),
                              ),
                            ],
                          ),
                          child: TrackCoverArt(
                            url: track?.artworkUrl ?? '',
                            title: track?.title ?? 'Now Playing',
                            size: 200,
                            radius: 20,
                            isRadio: isLive,
                            iconSize: 88,
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      if (isLive) ...<Widget>[
                        Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF43F5E),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              'LIVE',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1.2,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ] else if (isPreview) ...<Widget>[
                        Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF59E0B).withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: const Color(0xFFF59E0B)),
                            ),
                            child: const Text(
                              '30s Preview',
                              style: TextStyle(
                                color: Color(0xFFF59E0B),
                                fontSize: 9,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.8,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      Text(
                        track?.title ?? 'Nothing playing',
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: ink, fontSize: 20, fontWeight: FontWeight.w900, letterSpacing: -0.3),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        track?.artist ?? 'Pick a track or add a local MP3',
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: muted, fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 16),
                      if (isLive)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: card,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: line),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: <Widget>[
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF43F5E),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: const Text(
                                  'LIVE',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 8,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 7),
                              const Text(
                                'Live Radio · 24/7 stream',
                                style: TextStyle(color: muted, fontSize: 10.5, fontWeight: FontWeight.w700),
                              ),
                            ],
                          ),
                        )
                      else ...<Widget>[
                        SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 3,
                            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                            overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                            activeTrackColor: const Color(0xFF22C55E),
                            inactiveTrackColor: line,
                            thumbColor: const Color(0xFF22C55E),
                          ),
                          child: Slider(
                            value: valueMs,
                            min: 0,
                            max: maxMs,
                            onChanged: track == null
                                ? null
                                : (double value) => unawaited(player.seek(Duration(milliseconds: value.round()))),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Row(
                            children: <Widget>[
                              Text(_fmtDuration(player.position), style: const TextStyle(color: muted, fontSize: 9.5, fontWeight: FontWeight.w700)),
                              const Spacer(),
                              Text(_fmtDuration(total), style: const TextStyle(color: muted, fontSize: 9.5, fontWeight: FontWeight.w700)),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: <Widget>[
                          IconButton(
                            tooltip: 'Previous',
                            iconSize: 30,
                            color: ink,
                            onPressed: () => unawaited(player.previous()),
                            icon: const Icon(Icons.skip_previous_rounded),
                          ),
                          IconButton(
                            tooltip: '-10s',
                            iconSize: 26,
                            color: isLive || track == null ? muted : ink,
                            onPressed: isLive || track == null
                                ? null
                                : () => unawaited(player.skipBy(-10)),
                            icon: const Icon(Icons.replay_10_rounded),
                          ),
                          GestureDetector(
                            onTap: () => unawaited(player.togglePlayPause()),
                            child: Container(
                              width: 62,
                              height: 62,
                              decoration: const BoxDecoration(
                                color: Color(0xFFEDEAE2),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                player.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                size: 34,
                                color: const Color(0xFF0B0B0E),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: '+10s',
                            iconSize: 26,
                            color: isLive || track == null ? muted : ink,
                            onPressed: isLive || track == null
                                ? null
                                : () => unawaited(player.skipBy(10)),
                            icon: const Icon(Icons.forward_10_rounded),
                          ),
                          IconButton(
                            tooltip: 'Next',
                            iconSize: 30,
                            color: ink,
                            onPressed: () => unawaited(player.next()),
                            icon: const Icon(Icons.skip_next_rounded),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: <Widget>[
                          IconButton(
                            tooltip: 'Shuffle',
                            iconSize: 22,
                            color: player.shuffle ? const Color(0xFF22C55E) : muted,
                            onPressed: player.toggleShuffle,
                            icon: const Icon(Icons.shuffle_rounded),
                          ),
                          IconButton(
                            tooltip: 'Repeat',
                            iconSize: 22,
                            color: player.repeatMode == RepeatMode.off ? muted : const Color(0xFF22C55E),
                            onPressed: player.toggleRepeat,
                            icon: Icon(
                              player.repeatMode == RepeatMode.one
                                  ? Icons.repeat_one_rounded
                                  : Icons.repeat_rounded,
                            ),
                          ),
                          const Spacer(),
                          V8PillButton(
                            label: 'Up Next · ${player.queue.length}',
                            icon: Icons.queue_music_rounded,
                            color: const Color(0xFF22C55E),
                            filled: true,
                            height: 32,
                            fontSize: 9.5,
                            onTap: () => unawaited(showChillQueueSheet(context)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: <Widget>[
                          const Text(
                            'SPEED',
                            style: TextStyle(
                              color: muted,
                              fontSize: 9,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.8,
                            ),
                          ),
                          const Spacer(),
                          for (final double rate in const <double>[0.75, 1, 1.25, 1.5])
                            Padding(
                              padding: const EdgeInsets.only(left: 5),
                              child: V8PillButton(
                                label: rate == rate.roundToDouble()
                                    ? '${rate.toInt()}x'
                                    : '${rate}x',
                                color: (player.playbackSpeed - rate).abs() < 0.01
                                    ? const Color(0xFF22C55E)
                                    : muted,
                                filled: (player.playbackSpeed - rate).abs() < 0.01,
                                height: 27,
                                fontSize: 9,
                                onTap: () =>
                                    unawaited(player.setPlaybackSpeed(rate)),
                              ),
                            ),
                        ],
                      ),
                      if (player.error != null) ...<Widget>[
                        const SizedBox(height: 8),
                        Text(
                          player.error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Color(0xFFF43F5E), fontSize: 10.5, fontWeight: FontWeight.w700),
                        ),
                      ],
                      const SizedBox(height: 14),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: V8PillButton(
                              label: 'My Device Audio',
                              icon: Icons.library_music_rounded,
                              color: const Color(0xFF2563EB),
                              filled: true,
                              height: 38,
                              fontSize: 10,
                              expand: true,
                              onTap: () => unawaited(_addLocal(context)),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: V8PillButton(
                              label: 'Upload MP3',
                              icon: Icons.cloud_upload_rounded,
                              color: const Color(0xFF8B5CF6),
                              height: 38,
                              fontSize: 10,
                              expand: true,
                              onTap: () => unawaited(_uploadMp3(context)),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      V8PillButton(
                        label: track == null ? 'Add to Playlist' : 'Add to Playlist · ${track.title}',
                        icon: Icons.playlist_add_rounded,
                        color: const Color(0xFF22C55E),
                        height: 38,
                        fontSize: 10,
                        expand: true,
                        onTap: track == null
                            ? null
                            : () => unawaited(showAddToPlaylistSheet(context, track)),
                      ),
                      if (isPreview) ...<Widget>[
                        const SizedBox(height: 8),
                        V8PillButton(
                          label: 'Open Full Song',
                          icon: Icons.open_in_new_rounded,
                          color: const Color(0xFFF59E0B),
                          filled: true,
                          height: 38,
                          fontSize: 10,
                          expand: true,
                          onTap: () => unawaited(openFullSongForTrack(track)),
                        ),
                      ],
                      const SizedBox(height: 18),
                      Row(
                        children: <Widget>[
                          const Text(
                            'QUEUE',
                            style: TextStyle(color: ink, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1.0),
                          ),
                          const SizedBox(width: 7),
                          Text(
                            '${player.queue.length}',
                            style: const TextStyle(color: muted, fontSize: 10, fontWeight: FontWeight.w700),
                          ),
                          const Spacer(),
                          GestureDetector(
                            onTap: () => unawaited(showChillQueueSheet(context)),
                            child: const Padding(
                              padding: EdgeInsets.only(right: 10),
                              child: Icon(Icons.reorder_rounded, size: 18, color: muted),
                            ),
                          ),
                          GestureDetector(
                            onTap: () => unawaited(player.refreshLibrary()),
                            child: const Icon(Icons.refresh_rounded, size: 18, color: muted),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (player.queue.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: card,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: line),
                          ),
                          child: const Text(
                            'Queue is empty. Add device audio or refresh shared tracks.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: muted, fontSize: 11),
                          ),
                        )
                      else
                        for (int i = 0; i < player.queue.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: _QueueTile(
                              track: player.queue[i],
                              active: track?.id == player.queue[i].id,
                              playing: player.playing,
                              onTap: () => unawaited(player.jumpToQueueIndex(i)),
                              onUpload: player.queue[i].isLocal
                                  ? () => unawaited(player.uploadTrack(player.queue[i]))
                                  : null,
                            ),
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

class _QueueTile extends StatelessWidget {
  const _QueueTile({
    required this.track,
    required this.active,
    required this.playing,
    required this.onTap,
    this.onUpload,
  });

  final MusicTrack track;
  final bool active;
  final bool playing;
  final VoidCallback onTap;
  final VoidCallback? onUpload;

  @override
  Widget build(BuildContext context) {
    const Color line = Color(0xFF26262E);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF1C1C22) : const Color(0xFF141418),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: active ? const Color(0xFF22C55E) : line),
        ),
        child: Row(
          children: <Widget>[
            Icon(
              active && playing
                  ? Icons.graphic_eq_rounded
                  : (track.isLiveStream ? Icons.radio_rounded : Icons.music_note_rounded),
              size: 17,
              color: track.isLiveStream
                  ? const Color(0xFFF43F5E)
                  : (active ? const Color(0xFF22C55E) : const Color(0xFFA1A1AA)),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: const Color(0xFFEDEAE2),
                      fontSize: 11.5,
                      fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                    ),
                  ),
                  Text(
                    '${track.artist}${track.isLocal ? ' · LOCAL' : (track.isLiveStream ? ' · LIVE' : '')}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Color(0xFFA1A1AA), fontSize: 9),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Add to playlist',
              visualDensity: VisualDensity.compact,
              iconSize: 18,
              color: const Color(0xFF22C55E),
              onPressed: () => unawaited(showAddToPlaylistSheet(context, track)),
              icon: const Icon(Icons.playlist_add_rounded),
            ),
            if (onUpload != null)
              IconButton(
                tooltip: 'Upload to shared tracks',
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                color: const Color(0xFF8B5CF6),
                onPressed: onUpload,
                icon: const Icon(Icons.cloud_upload_rounded),
              ),
          ],
        ),
      ),
    );
  }
}


Future<void> showAddToPlaylistSheet(BuildContext context, MusicTrack track) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext sheetContext) => _AddToPlaylistSheet(track: track),
  );
}

class _AddToPlaylistSheet extends StatelessWidget {
  const _AddToPlaylistSheet({required this.track});

  final MusicTrack track;

  Future<void> _createAndAdd(BuildContext context) async {
    final TextEditingController name = TextEditingController();
    final String? result = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF141418),
        title: const Text('Create Playlist', style: TextStyle(color: Color(0xFFEDEAE2), fontWeight: FontWeight.w900)),
        content: TextField(
          controller: name,
          autofocus: true,
          style: const TextStyle(color: Color(0xFFEDEAE2)),
          decoration: const InputDecoration(
            hintText: 'Playlist name',
            hintStyle: TextStyle(color: Color(0xFFA1A1AA)),
          ),
          onSubmitted: (String value) => Navigator.of(dialogContext).pop(value),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(name.text),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    name.dispose();
    if (result == null || !context.mounted) return;
    final PimpoPlaylist playlist = await PlaylistService.instance.create(result);
    await PlaylistService.instance.addTrack(playlist.id, track);
    if (context.mounted) {
      showPimpoToast(context, 'Added to ${playlist.name}.');
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: PlaylistService.instance,
      builder: (BuildContext context, Widget? _) {
        final List<PimpoPlaylist> playlists = PlaylistService.instance.playlists;
        return SafeArea(
          top: false,
          child: Container(
            margin: const EdgeInsets.all(12),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.68),
            decoration: BoxDecoration(
              color: const Color(0xFF141418),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: const Color(0xFF26262E)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const Icon(Icons.playlist_add_rounded, size: 20, color: Color(0xFF22C55E)),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'ADD TO PLAYLIST',
                        style: TextStyle(color: Color(0xFFEDEAE2), fontSize: 11.5, fontWeight: FontWeight.w900, letterSpacing: 1.0),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded, size: 19, color: Color(0xFFA1A1AA)),
                    ),
                  ],
                ),
                Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Color(0xFFA1A1AA), fontSize: 10.5, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 10),
                V8PillButton(
                  label: 'Create New Playlist',
                  icon: Icons.add_rounded,
                  color: const Color(0xFF22C55E),
                  filled: true,
                  height: 36,
                  fontSize: 10.5,
                  expand: true,
                  onTap: () => unawaited(_createAndAdd(context)),
                ),
                const SizedBox(height: 10),
                if (playlists.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      'No playlists yet. Create one to start collecting your comfort tracks.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Color(0xFFA1A1AA), fontSize: 11, height: 1.35),
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      padding: EdgeInsets.zero,
                      itemCount: playlists.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 6),
                      itemBuilder: (BuildContext context, int index) {
                        final PimpoPlaylist playlist = playlists[index];
                        return Material(
                          color: const Color(0xFF1C1C22),
                          borderRadius: BorderRadius.circular(14),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () async {
                              final bool added = await PlaylistService.instance.addTrack(playlist.id, track);
                              if (!context.mounted) return;
                              showPimpoToast(
                                context,
                                added ? 'Added to ${playlist.name}.' : 'Already in ${playlist.name}.',
                                coral: !added,
                              );
                              if (added) Navigator.of(context).pop();
                            },
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
                              child: Row(
                                children: <Widget>[
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: <Widget>[
                                        Text(
                                          playlist.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(color: Color(0xFFEDEAE2), fontSize: 12.5, fontWeight: FontWeight.w800),
                                        ),
                                        Text(
                                          '${playlist.tracks.length} tracks',
                                          style: const TextStyle(color: Color(0xFFA1A1AA), fontSize: 9.5, fontWeight: FontWeight.w600),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const Icon(Icons.add_circle_rounded, size: 22, color: Color(0xFF22C55E)),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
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
