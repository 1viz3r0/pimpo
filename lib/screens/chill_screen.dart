import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/chill_service.dart';
import '../core/music_player_service.dart';
import '../core/music_widgets.dart';
import '../core/playlist_service.dart';
import '../core/theme.dart';
import '../core/v8_widgets.dart';
import '../core/widgets.dart';

/// Pimpo Chill: live online listeners, search & play anything, device audio,
/// 24/7 live radio and custom local playlists. Zero third-party brand names.
class ChillScreen extends StatefulWidget {
  const ChillScreen({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<ChillScreen> createState() => _ChillScreenState();
}

class _ChillScreenState extends State<ChillScreen> {
  final TextEditingController _search = TextEditingController();
  String _genre = ChillService.genres.first;
  String _query = '';
  List<MusicTrack> _tracks = <MusicTrack>[];
  List<MusicTrack> _stations = ChillService.fallbackStations;
  bool _loadingTracks = true;
  bool _loadingRadio = true;
  String? _tracksError;
  String? _radioError;

  @override
  void initState() {
    super.initState();
    unawaited(PlaylistService.instance.load());
    unawaited(_loadTracks());
    unawaited(_loadRadio());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadTracks() async {
    if (!mounted) return;
    setState(() {
      _loadingTracks = true;
      _tracksError = null;
    });
    try {
      final List<MusicTrack> tracks = _query.trim().isEmpty
          ? await ChillService.fetchTrending(_genre)
          : await ChillService.search(_query);
      if (!mounted) return;
      setState(() {
        _tracks = tracks;
        _loadingTracks = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingTracks = false;
        _tracksError = 'Could not load music right now. Check your connection and try again.';
      });
    }
  }

  Future<void> _loadRadio() async {
    if (!mounted) return;
    setState(() {
      _loadingRadio = true;
      _radioError = null;
    });
    try {
      final List<MusicTrack> stations = await ChillService.fetchRadioStations();
      if (!mounted) return;
      setState(() {
        _stations = stations;
        _loadingRadio = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingRadio = false;
        _radioError = 'Live directory unavailable — curated stations active.';
      });
    }
  }

  void _selectGenre(String genre) {
    if (_genre == genre && _query.isEmpty) return;
    _search.clear();
    setState(() {
      _genre = genre;
      _query = '';
    });
    unawaited(_loadTracks());
  }

  void _submitSearch(String raw) {
    final String value = raw.trim();
    setState(() => _query = value);
    unawaited(_loadTracks());
  }

  Future<void> _play(MusicTrack track) async {
    final MusicPlayerService player = MusicPlayerService.instance;
    await player.playTrack(track);
    if (!mounted) return;
    if (player.error != null) {
      showPimpoToast(context, player.error!, coral: true);
    } else {
      showPimpoToast(context, 'Playing ${track.title}');
    }
  }

  Future<void> _pickDeviceAudio() async {
    final MusicPlayerService player = MusicPlayerService.instance;
    final MusicTrack? track = await player.pickLocalAudio(playNow: true);
    if (!mounted) return;
    if (track == null) {
      if (player.error != null) {
        showPimpoToast(context, player.error!, coral: true);
      }
      return;
    }
    showPimpoToast(context, 'Playing ${track.title}');
  }

  Future<void> _listenAlong(UserProfile user) async {
    final String url = user.nowPlayingUrl.trim();
    if (url.isEmpty) {
      showPimpoToast(context, '${user.displayName} is not sharing a playable track right now.');
      return;
    }
    String raw = user.nowPlaying.trim();
    raw = raw.replaceFirst(RegExp(r'^[🎵📻]\s*'), '').replaceFirst(RegExp(r'^LIVE\s*'), '').trim();
    String title = raw;
    String artist = user.handle.trim().isEmpty ? user.displayName : '@${user.handle.trim()}';
    final int split = raw.indexOf(' · ');
    if (split > 0) {
      title = raw.substring(0, split).trim();
      artist = raw.substring(split + 3).trim();
    }
    if (title.isEmpty) title = 'Live track';
    final MusicTrack track = MusicTrack(
      id: 'listen_${user.id}_${url.hashCode}',
      title: title,
      artist: artist.isEmpty ? user.displayName : artist,
      audioUrl: url,
      uploadedBy: user.id,
      uploaderName: user.displayName,
      artworkUrl: user.avatarUrl,
    );
    await _play(track);
  }

  Future<void> _createPlaylist() async {
    final TextEditingController name = TextEditingController();
    final String? result = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('Create Playlist'),
        content: TextField(
          controller: name,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Playlist name'),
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
    if (result == null || result.trim().isEmpty || !mounted) return;
    final PimpoPlaylist playlist = await PlaylistService.instance.create(result);
    if (!mounted) return;
    showPimpoToast(context, 'Created ${playlist.name}.');
  }

  Future<void> _deletePlaylist(PimpoPlaylist playlist) async {
    final bool confirm = await showV8Confirm(
      context,
      title: 'Delete ${playlist.name}?',
      message: 'This removes the playlist from this device. Your audio files stay untouched.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!confirm || !mounted) return;
    await PlaylistService.instance.delete(playlist.id);
    if (!mounted) return;
    showPimpoToast(context, 'Deleted ${playlist.name}.');
  }

  List<UserProfile> _onlineListeners(PimpoController controller) {
    final DateTime now = DateTime.now();
    final List<UserProfile> online = controller.profiles.values.where((UserProfile p) {
      if (p.id == controller.selfId) return false;
      if (!p.isOnlinePresence) return false;
      final DateTime? seen = p.lastSeen ?? p.realLastSeen;
      if (seen == null) return false;
      return now.difference(seen) < const Duration(minutes: 5);
    }).toList();
    online.sort((UserProfile a, UserProfile b) {
      final bool aSong = a.nowPlaying.trim().isNotEmpty;
      final bool bSong = b.nowPlaying.trim().isNotEmpty;
      if (aSong != bSong) return aSong ? -1 : 1;
      final DateTime at = a.lastSeen ?? DateTime.fromMillisecondsSinceEpoch(0);
      final DateTime bt = b.lastSeen ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bt.compareTo(at);
    });
    return online;
  }

  BoxDecoration _chillCard(BuildContext context, {double radius = 16, bool active = false}) {
    return BoxDecoration(
      color: active
          ? (context.pDark ? const Color(0xFF1C1C22) : const Color(0xFFFFFFFF))
          : (context.pDark ? const Color(0xFF141418) : context.pCard),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: context.pDark ? const Color(0xFF26262E) : context.pLine,
        width: 1,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final MusicPlayerService player = MusicPlayerService.instance;
    return Scaffold(
      backgroundColor: context.pBg,
      appBar: AppBar(
        backgroundColor: context.pBg,
        surfaceTintColor: Colors.transparent,
        title: Text(
          'PIMPO // CHILL',
          style: context.pMono(size: 13, weight: FontWeight.w900, color: context.pInk, letterSpacing: 1.0),
        ),
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge(<Listenable>[
          player,
          widget.controller,
          PlaylistService.instance,
        ]),
        builder: (BuildContext context, Widget? _) {
          final MusicTrack? current = player.current;
          final List<UserProfile> online = _onlineListeners(widget.controller);
          final List<PimpoPlaylist> playlists = PlaylistService.instance.playlists;
          return ListView(
            physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 28),
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: _chillCard(context, radius: 16),
                child: Row(
                  children: <Widget>[
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: PimpoColors.cobalt.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.nightlife_rounded, size: 22, color: PimpoColors.cobalt),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'CHILL SECTION',
                            style: context.pMono(size: 11, weight: FontWeight.w900, color: context.pInk, letterSpacing: 1.0),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Play any song, device audio or live radio · zero ads',
                            style: context.pStyle(size: 10.5, color: context.pMuted, height: 1.3),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (current != null) ...<Widget>[
                const SizedBox(height: 10),
                InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => showNowPlayingSheet(context, widget.controller),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
                    decoration: _chillCard(context, active: true),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          current.isRadio ? Icons.radio_rounded : Icons.graphic_eq_rounded,
                          size: 18,
                          color: current.isRadio ? PimpoColors.vermilion : PimpoColors.mint,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            current.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.pStyle(size: 11.5, weight: FontWeight.w800),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Add to playlist',
                          visualDensity: VisualDensity.compact,
                          iconSize: 20,
                          color: PimpoColors.mint,
                          onPressed: () => unawaited(showAddToPlaylistSheet(context, current)),
                          icon: const Icon(Icons.playlist_add_rounded),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          iconSize: 24,
                          color: context.pInk,
                          onPressed: () => unawaited(player.togglePlayPause()),
                          icon: Icon(
                            player.playing
                                ? Icons.pause_circle_filled_rounded
                                : Icons.play_circle_fill_rounded,
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          iconSize: 22,
                          color: context.pInk,
                          onPressed: () => unawaited(player.next()),
                          icon: const Icon(Icons.skip_next_rounded),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 6),
              const V8SectionHeader(
                title: 'ONLINE & LISTENING NOW',
                subtitle: 'Tap a live listener to play their exact song',
                accent: PimpoColors.mint,
                icon: Icons.graphic_eq_rounded,
              ),
              if (online.isEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  decoration: _chillCard(context, radius: 14),
                  child: Row(
                    children: <Widget>[
                      const Icon(Icons.headphones_rounded, size: 18, color: PimpoColors.mint),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'No one is listening right now. Start a track to appear live.',
                          style: context.pStyle(size: 10.5, color: context.pMuted, height: 1.3),
                        ),
                      ),
                    ],
                  ),
                )
              else
                SizedBox(
                  height: 122,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    clipBehavior: Clip.none,
                    itemCount: online.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (BuildContext context, int index) {
                      final UserProfile user = online[index];
                      return _OnlineListenerCard(
                        user: user,
                        decoration: _chillCard(context, radius: 16),
                        onTap: () => unawaited(_listenAlong(user)),
                      );
                    },
                  ),
                ),
              const V8SectionHeader(
                title: 'SEARCH & PLAY ANYTHING',
                subtitle: 'Full 320kbps HD audio · zero uploads · zero ads',
                accent: PimpoColors.cobalt,
                icon: Icons.library_music_rounded,
              ),
              TextField(
                controller: _search,
                textInputAction: TextInputAction.search,
                onSubmitted: _submitSearch,
                decoration: InputDecoration(
                  hintText: 'Search any song, artist, or vibe...',
                  prefixIcon: const Icon(Icons.search_rounded, size: 18),
                  suffixIcon: _query.isEmpty && _search.text.trim().isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () {
                            _search.clear();
                            setState(() => _query = '');
                            unawaited(_loadTracks());
                          },
                        ),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: <Widget>[
                  for (final String genre in ChillService.genres)
                    V8PillButton(
                      label: genre,
                      color: PimpoColors.cobalt,
                      filled: _query.isEmpty && _genre == genre,
                      height: 30,
                      fontSize: 10,
                      onTap: () => _selectGenre(genre),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  Expanded(
                    child: V8PillButton(
                      label: 'Search',
                      icon: Icons.search_rounded,
                      color: PimpoColors.cobalt,
                      filled: true,
                      height: 34,
                      fontSize: 10.5,
                      expand: true,
                      onTap: () => _submitSearch(_search.text),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: V8PillButton(
                      label: 'My Device Audio',
                      icon: Icons.audio_file_rounded,
                      color: PimpoColors.violet,
                      filled: true,
                      height: 34,
                      fontSize: 10.5,
                      expand: true,
                      onTap: () => unawaited(_pickDeviceAudio()),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (_loadingTracks)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 18),
                  child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                )
              else if (_tracksError != null)
                _errorCard(context, _tracksError!, _loadTracks)
              else if (_tracks.isEmpty)
                const V8EmptyHint(
                  icon: Icons.music_off_rounded,
                  title: 'No tracks found',
                  message: 'Try another genre or search term.',
                )
              else
                for (final MusicTrack track in _tracks)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: _ChillTrackTile(
                      track: track,
                      active: current?.id == track.id,
                      playing: player.playing,
                      decoration: _chillCard(context, active: current?.id == track.id),
                      onTap: () => unawaited(_play(track)),
                      onAdd: () => unawaited(showAddToPlaylistSheet(context, track)),
                    ),
                  ),
              const SizedBox(height: 8),
              V8SectionHeader(
                title: 'LIVE CHILL RADIO',
                subtitle: '24/7 ad-free streams · clean Pimpo radio',
                accent: PimpoColors.vermilion,
                icon: Icons.radio_rounded,
                actionLabel: 'Refresh',
                onAction: () => unawaited(_loadRadio()),
              ),
              if (_radioError != null) ...<Widget>[
                _errorCard(context, _radioError!, _loadRadio),
                const SizedBox(height: 8),
              ],
              SizedBox(
                height: 118,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  clipBehavior: Clip.none,
                  itemCount: _stations.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (BuildContext context, int index) {
                    final MusicTrack station = _stations[index];
                    return _StationCard(
                      station: station,
                      active: current?.id == station.id,
                      playing: player.playing,
                      decoration: _chillCard(context, radius: 16, active: current?.id == station.id),
                      onTap: () => unawaited(_play(station)),
                      onAdd: () => unawaited(showAddToPlaylistSheet(context, station)),
                    );
                  },
                ),
              ),
              if (_loadingRadio)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2)),
                      const SizedBox(width: 8),
                      Text('Tuning live stations…', style: context.pMono(size: 9, color: context.pMuted)),
                    ],
                  ),
                ),
              V8SectionHeader(
                title: 'CUSTOM PLAYLISTS',
                subtitle: 'Your comfort collection · saved on this device',
                accent: PimpoColors.violet,
                icon: Icons.queue_music_rounded,
                actionLabel: 'Create Playlist',
                onAction: () => unawaited(_createPlaylist()),
              ),
              if (playlists.isEmpty)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: _chillCard(context, radius: 16),
                  child: Column(
                    children: <Widget>[
                      Text(
                        'No playlists yet. Create one, then tap + on any song, device audio or radio station to add it.',
                        textAlign: TextAlign.center,
                        style: context.pStyle(size: 10.5, color: context.pMuted, height: 1.35),
                      ),
                      const SizedBox(height: 10),
                      V8PillButton(
                        label: 'Create Playlist',
                        icon: Icons.add_rounded,
                        color: PimpoColors.violet,
                        filled: true,
                        height: 32,
                        fontSize: 10,
                        onTap: () => unawaited(_createPlaylist()),
                      ),
                    ],
                  ),
                )
              else
                for (final PimpoPlaylist playlist in playlists)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 9),
                    child: _PlaylistCard(
                      playlist: playlist,
                      activeTrackId: current?.id ?? '',
                      playing: player.playing,
                      decoration: _chillCard(context, radius: 16),
                      onPlayAll: () => unawaited(_playPlaylist(playlist, shuffle: false)),
                      onShuffle: () => unawaited(_playPlaylist(playlist, shuffle: true)),
                      onDelete: () => unawaited(_deletePlaylist(playlist)),
                      onPlayTrack: (MusicTrack track) => unawaited(_play(track)),
                      onRemoveTrack: (MusicTrack track) =>
                          unawaited(PlaylistService.instance.removeTrack(playlist.id, track.id)),
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _playPlaylist(PimpoPlaylist playlist, {required bool shuffle}) async {
    final MusicPlayerService player = MusicPlayerService.instance;
    if (playlist.tracks.isEmpty) {
      showPimpoToast(context, 'Add tracks to ${playlist.name} first.', coral: true);
      return;
    }
    await player.playCollection(playlist.tracks, shuffle: shuffle);
    if (!mounted) return;
    showPimpoToast(
      context,
      shuffle ? 'Shuffling ${playlist.name}' : 'Playing ${playlist.name}',
    );
  }

  Widget _errorCard(BuildContext context, String message, Future<void> Function() retry) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: _chillCard(context, radius: 16),
      child: Column(
        children: <Widget>[
          Text(
            message,
            textAlign: TextAlign.center,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: context.pStyle(size: 10.5, color: context.pMuted, height: 1.35),
          ),
          const SizedBox(height: 8),
          V8PillButton(
            label: 'Retry',
            icon: Icons.refresh_rounded,
            color: PimpoColors.cobalt,
            filled: true,
            height: 30,
            fontSize: 10,
            onTap: () => unawaited(retry()),
          ),
        ],
      ),
    );
  }
}

class _OnlineListenerCard extends StatelessWidget {
  const _OnlineListenerCard({
    required this.user,
    required this.decoration,
    required this.onTap,
  });

  final UserProfile user;
  final BoxDecoration decoration;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final String handle = user.handle.trim().isEmpty ? user.displayName : '@${user.handle.trim()}';
    final String song = user.nowPlaying.trim();
    final bool canListen = user.nowPlayingUrl.trim().isNotEmpty;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        width: 146,
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 9),
        decoration: decoration,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Stack(
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    AvatarCircle(
                      name: user.displayName,
                      size: 38,
                      imageUrl: user.avatarUrl,
                      cacheKey: user.id,
                    ),
                    Positioned(
                      right: -1,
                      bottom: -1,
                      child: Container(
                        width: 11,
                        height: 11,
                        decoration: BoxDecoration(
                          color: PimpoColors.mint,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: context.pDark ? const Color(0xFF141418) : context.pCard,
                            width: 2,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                if (canListen)
                  const Icon(Icons.play_circle_fill_rounded, size: 20, color: PimpoColors.mint),
              ],
            ),
            const SizedBox(height: 7),
            Text(
              handle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.pStyle(size: 11.5, weight: FontWeight.w800),
            ),
            const SizedBox(height: 2),
            Text(
              song.isEmpty ? 'Online now' : song,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: context.pStyle(
                size: 9.5,
                color: canListen ? PimpoColors.mint : context.pMuted,
                weight: canListen ? FontWeight.w700 : FontWeight.w500,
                height: 1.25,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StationCard extends StatelessWidget {
  const _StationCard({
    required this.station,
    required this.active,
    required this.playing,
    required this.decoration,
    required this.onTap,
    required this.onAdd,
  });

  final MusicTrack station;
  final bool active;
  final bool playing;
  final BoxDecoration decoration;
  final VoidCallback onTap;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        width: 150,
        padding: const EdgeInsets.fromLTRB(10, 9, 8, 9),
        decoration: decoration,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                  decoration: BoxDecoration(
                    color: PimpoColors.vermilion,
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: const Text(
                    'LIVE',
                    style: TextStyle(color: Colors.white, fontSize: 7, fontWeight: FontWeight.w900, letterSpacing: 0.5),
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Add to playlist',
                  visualDensity: VisualDensity.compact,
                  iconSize: 18,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                  color: PimpoColors.mint,
                  onPressed: onAdd,
                  icon: const Icon(Icons.playlist_add_rounded),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              station.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: context.pStyle(size: 11.5, weight: FontWeight.w800, height: 1.2),
            ),
            const Spacer(),
            Row(
              children: <Widget>[
                Icon(
                  active && playing ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded,
                  size: 22,
                  color: active ? PimpoColors.vermilion : context.pInk,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    active ? (playing ? 'Playing live' : 'Paused') : 'Tap to listen',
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
    );
  }
}

class _PlaylistCard extends StatelessWidget {
  const _PlaylistCard({
    required this.playlist,
    required this.activeTrackId,
    required this.playing,
    required this.decoration,
    required this.onPlayAll,
    required this.onShuffle,
    required this.onDelete,
    required this.onPlayTrack,
    required this.onRemoveTrack,
  });

  final PimpoPlaylist playlist;
  final String activeTrackId;
  final bool playing;
  final BoxDecoration decoration;
  final VoidCallback onPlayAll;
  final VoidCallback onShuffle;
  final VoidCallback onDelete;
  final ValueChanged<MusicTrack> onPlayTrack;
  final ValueChanged<MusicTrack> onRemoveTrack;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(11, 10, 11, 10),
      decoration: decoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: PimpoColors.violet.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.queue_music_rounded, size: 18, color: PimpoColors.violet),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      playlist.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.pStyle(size: 12.5, weight: FontWeight.w800),
                    ),
                    Text(
                      '${playlist.tracks.length} tracks',
                      style: context.pMono(size: 8.5, color: context.pMuted),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Delete playlist',
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                color: PimpoColors.coral,
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline_rounded),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Row(
            children: <Widget>[
              Expanded(
                child: V8PillButton(
                  label: 'Play All',
                  icon: Icons.play_arrow_rounded,
                  color: PimpoColors.mint,
                  filled: true,
                  height: 30,
                  fontSize: 9.5,
                  expand: true,
                  onTap: playlist.tracks.isEmpty ? null : onPlayAll,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: V8PillButton(
                  label: 'Shuffle',
                  icon: Icons.shuffle_rounded,
                  color: PimpoColors.violet,
                  height: 30,
                  fontSize: 9.5,
                  expand: true,
                  onTap: playlist.tracks.isEmpty ? null : onShuffle,
                ),
              ),
            ],
          ),
          if (playlist.tracks.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'No tracks yet. Tap + on any track to add it here.',
                style: context.pStyle(size: 10, color: context.pMuted),
              ),
            )
          else
            for (final MusicTrack track in playlist.tracks)
              Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => onPlayTrack(track),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(4, 5, 2, 5),
                      child: Row(
                        children: <Widget>[
                          Icon(
                            activeTrackId == track.id && playing
                                ? Icons.graphic_eq_rounded
                                : (track.isRadio ? Icons.radio_rounded : Icons.music_note_rounded),
                            size: 15,
                            color: activeTrackId == track.id ? PimpoColors.mint : context.pMuted,
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  track.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.pStyle(size: 11, weight: FontWeight.w700),
                                ),
                                Text(
                                  track.artist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.pMono(size: 8, color: context.pMuted),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Remove track',
                            visualDensity: VisualDensity.compact,
                            iconSize: 16,
                            color: PimpoColors.coral,
                            onPressed: () => onRemoveTrack(track),
                            icon: const Icon(Icons.remove_circle_outline_rounded),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

class _ChillTrackTile extends StatelessWidget {
  const _ChillTrackTile({
    required this.track,
    required this.active,
    required this.playing,
    required this.decoration,
    required this.onTap,
    required this.onAdd,
  });

  final MusicTrack track;
  final bool active;
  final bool playing;
  final BoxDecoration decoration;
  final VoidCallback onTap;
  final VoidCallback onAdd;

  String get _durationLabel {
    if (track.isRadio) return 'LIVE';
    final int total = (track.durationMs / 1000).round();
    if (total <= 0) return '';
    final int minutes = total ~/ 60;
    final int seconds = total % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final String duration = _durationLabel;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(9, 8, 5, 8),
        decoration: decoration,
        child: Row(
          children: <Widget>[
            Container(
              width: 42,
              height: 42,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                color: (track.isRadio ? PimpoColors.vermilion : PimpoColors.cobalt).withValues(alpha: 0.16),
              ),
              child: track.artworkUrl.isEmpty
                  ? Icon(
                      track.isRadio ? Icons.radio_rounded : Icons.music_note_rounded,
                      size: 20,
                      color: track.isRadio ? PimpoColors.vermilion : PimpoColors.cobalt,
                    )
                  : Image.network(
                      track.artworkUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (BuildContext _, Object __, StackTrace? ___) => Icon(
                        track.isRadio ? Icons.radio_rounded : Icons.music_note_rounded,
                        size: 20,
                        color: track.isRadio ? PimpoColors.vermilion : PimpoColors.cobalt,
                      ),
                    ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.pStyle(size: 12, weight: FontWeight.w800),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    track.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.pMono(size: 8.5, color: context.pMuted),
                  ),
                ],
              ),
            ),
            if (track.isRadio)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: BoxDecoration(
                  color: PimpoColors.vermilion,
                  borderRadius: BorderRadius.circular(5),
                ),
                child: const Text(
                  'LIVE',
                  style: TextStyle(color: Colors.white, fontSize: 7, fontWeight: FontWeight.w900, letterSpacing: 0.5),
                ),
              )
            else if (duration.isNotEmpty)
              Text(duration, style: context.pMono(size: 8.5, color: context.pMuted)),
            IconButton(
              tooltip: 'Add to playlist',
              visualDensity: VisualDensity.compact,
              iconSize: 19,
              color: PimpoColors.mint,
              onPressed: onAdd,
              icon: const Icon(Icons.playlist_add_rounded),
            ),
            Icon(
              active && playing ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded,
              size: 25,
              color: active
                  ? (track.isRadio ? PimpoColors.vermilion : PimpoColors.mint)
                  : context.pInk,
            ),
          ],
        ),
      ),
    );
  }
}
