import 'dart:async';

import 'package:flutter/material.dart' hide RepeatMode;

import '../features/v1_pack/chill_player_pro.dart';
import '../features/v1_pack/chill_social_pack.dart';
import 'app_state.dart';
import 'music_player_service.dart';
import 'playlist_service.dart';
import 'track_cover_art.dart';
import 'v8_widgets.dart';
import 'widgets.dart';

/// Swipeable docked mini-player pinned above the bottom navigation.
///
/// Animated 3-bar equalizer, cover art, 1-line title/artist, live progress bar
/// at the bottom edge, Prev / morphing Play-Pause / Next and horizontal swipe
/// left/right to skip. Tapping opens the full-screen [NowPlayingSheet].
class PimpoMiniPlayer extends StatefulWidget {
  const PimpoMiniPlayer({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<PimpoMiniPlayer> createState() => _PimpoMiniPlayerState();
}

class _PimpoMiniPlayerState extends State<PimpoMiniPlayer> {
  double _dragDx = 0;

  void _skip(bool next) {
    final MusicPlayerService player = MusicPlayerService.instance;
    if (next) {
      unawaited(player.next());
    } else {
      unawaited(player.previous());
    }
  }

  @override
  Widget build(BuildContext context) {
    final MusicPlayerService player = MusicPlayerService.instance;
    return ListenableBuilder(
      listenable: player,
      builder: (BuildContext context, Widget? _) {
        final MusicTrack? track = player.current;
        if (track == null) return const SizedBox.shrink();
        final bool live = track.isLiveStream;
        final Color accent = live
            ? const Color(0xFFF43F5E)
            : const Color(0xFF22C55E);
        return Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragUpdate: (DragUpdateDetails details) {
              setState(() {
                _dragDx = (_dragDx + details.delta.dx).clamp(-96.0, 96.0);
              });
            },
            onHorizontalDragEnd: (DragEndDetails details) {
              final double velocity = details.primaryVelocity ?? 0;
              final bool next = velocity < -220 || _dragDx < -44;
              final bool prev = velocity > 220 || _dragDx > 44;
              final double dx = _dragDx;
              setState(() => _dragDx = 0);
              if (next) {
                _skip(true);
              } else if (prev) {
                _skip(false);
              } else if (dx.abs() > 4) {
                setState(() {});
              }
            },
            onHorizontalDragCancel: () {
              if (_dragDx != 0) setState(() => _dragDx = 0);
            },
            child: Transform.translate(
              offset: Offset(_dragDx * 0.35, 0),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => showNowPlayingSheet(context, widget.controller),
                  child: Container(
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: const Color(0xFF13131A),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFF272733)),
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
                          padding: const EdgeInsets.fromLTRB(8, 7, 4, 7),
                          child: Row(
                            children: <Widget>[
                              TrackCoverArt(
                                url: track.artworkUrl,
                                title: track.title,
                                size: 40,
                                radius: 10,
                                isRadio: live,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Row(
                                      children: <Widget>[
                                        if (live) ...<Widget>[
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 4,
                                              vertical: 1,
                                            ),
                                            decoration: BoxDecoration(
                                              color: accent,
                                              borderRadius:
                                                  BorderRadius.circular(4),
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
                                      live
                                          ? 'LIVE · ${track.artist}'
                                          : track.artist,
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
                              const SizedBox(width: 4),
                              AudioEqualizerBars(
                                playing: player.playing,
                                color: accent,
                                height: 15,
                                barWidth: 3,
                              ),
                              const SizedBox(width: 4),
                              IconButton(
                                tooltip: 'Previous',
                                constraints: const BoxConstraints.tightFor(
                                  width: 30,
                                  height: 38,
                                ),
                                padding: EdgeInsets.zero,
                                visualDensity: VisualDensity.compact,
                                onPressed: () => _skip(false),
                                icon: const Icon(
                                  Icons.skip_previous_rounded,
                                  size: 21,
                                  color: Color(0xFFEDEAE2),
                                ),
                              ),
                              IconButton(
                                tooltip: player.playing ? 'Pause' : 'Play',
                                constraints: const BoxConstraints.tightFor(
                                  width: 36,
                                  height: 38,
                                ),
                                padding: EdgeInsets.zero,
                                visualDensity: VisualDensity.compact,
                                onPressed: () =>
                                    unawaited(player.togglePlayPause()),
                                icon: AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 180),
                                  transitionBuilder:
                                      (
                                        Widget child,
                                        Animation<double> animation,
                                      ) => ScaleTransition(
                                        scale: animation,
                                        child: FadeTransition(
                                          opacity: animation,
                                          child: child,
                                        ),
                                      ),
                                  child: Icon(
                                    player.playing
                                        ? Icons.pause_circle_filled_rounded
                                        : Icons.play_circle_fill_rounded,
                                    key: ValueKey<bool>(player.playing),
                                    size: 29,
                                    color: const Color(0xFFEDEAE2),
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Next',
                                constraints: const BoxConstraints.tightFor(
                                  width: 30,
                                  height: 38,
                                ),
                                padding: EdgeInsets.zero,
                                visualDensity: VisualDensity.compact,
                                onPressed: () => _skip(true),
                                icon: const Icon(
                                  Icons.skip_next_rounded,
                                  size: 21,
                                  color: Color(0xFFEDEAE2),
                                ),
                              ),
                            ],
                          ),
                        ),
                        LinearProgressIndicator(
                          value: live ? null : player.progress,
                          minHeight: 2.5,
                          backgroundColor: const Color(0xFF272733),
                          valueColor: AlwaysStoppedAnimation<Color>(accent),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Opens the pro full-screen [NowPlayingSheet] with Sleep Timer and Drive
/// Mode wired to the existing Chill social sheets.
Future<void> showNowPlayingSheet(
  BuildContext context,
  PimpoController controller,
) async {
  await showNowPlayingSheetPro(
    context,
    controller,
    onSleepTimer: () => unawaited(showSleepTimerSheet(context)),
    onDriveMode: () => unawaited(showDriveMode(context)),
  );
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
        backgroundColor: const Color(0xFF13131A),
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
              color: const Color(0xFF13131A),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: const Color(0xFF272733)),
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
                          color: const Color(0xFF1C1C26),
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
