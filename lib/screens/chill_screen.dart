import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/app_state.dart';
import '../core/download_service.dart';
import '../core/music_player_service.dart';
import '../core/music_widgets.dart';
import '../core/playlist_service.dart';
import '../core/theme.dart';
import '../core/track_cover_art.dart';
import '../core/user_profile_sheet.dart';
import '../core/v8_widgets.dart';
import '../core/widgets.dart';
import '../features/v1_pack/chill_player_pro.dart';
import '../features/v1_pack/chill_social_pack.dart';
import '../features/v1_pack/motion_kit.dart';

/// Pimpo Chill: multi-library music hub with Discover, Live Radio, On Device,
/// Downloaded and Playlists. Zero third-party brand names in the UI.
class ChillScreen extends StatefulWidget {
  const ChillScreen({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<ChillScreen> createState() => _ChillScreenState();
}

class _ChillScreenState extends State<ChillScreen> {
  static const List<String> _filters = <String>[
    'All',
    'Hindi',
    'Punjabi',
    'English',
    'Bollywood',
    'Lo-Fi',
    'On Device',
    'Downloaded',
    'Playlists',
  ];

  static const Set<String> _genreFilters = <String>{
    'All',
    'Hindi',
    'Punjabi',
    'English',
    'Bollywood',
    'Lo-Fi',
  };

  final TextEditingController _search = TextEditingController();
  String _filter = 'All';
  String _query = '';
  List<MusicTrack> _discover = <MusicTrack>[];
  List<MusicTrack> _searchResults = <MusicTrack>[];
  List<MusicTrack> _stations = ChillPlayerService.fallbackStations;
  List<MusicTrack> _deviceTracks = <MusicTrack>[];
  bool _includePreviews = false;
  bool _loadingDiscover = true;
  bool _loadingSearch = false;
  bool _loadingRadio = true;
  bool _loadingDevice = false;
  bool _deviceScanDone = false;
  bool _devicePermissionAsked = false;
  String? _discoverError;
  String? _searchError;
  String? _radioError;

  @override
  void initState() {
    super.initState();
    unawaited(PlaylistService.instance.load());
    unawaited(DownloadService.instance.load());
    unawaited(_loadDiscover());
    unawaited(_loadRadio());
    unawaited(_loadDeviceAudio(requestPermission: false));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Permission get _audioPermission {
    final RegExpMatch? match = RegExp(
      r'SDK (\d+)',
    ).firstMatch(Platform.operatingSystemVersion);
    final int sdk = int.tryParse(match?.group(1) ?? '') ?? 33;
    return sdk >= 33 ? Permission.audio : Permission.storage;
  }

  Future<void> _ensureAudioPermission() async {
    try {
      final Permission permission = _audioPermission;
      final PermissionStatus status = await permission.status;
      if (status.isGranted || status.isLimited) return;
      if (status.isDenied && !_devicePermissionAsked) {
        _devicePermissionAsked = true;
        await permission.request();
      }
    } catch (_) {
      // The scan below returns a graceful empty list if permission is denied.
    }
  }

  Future<void> _loadDiscover() async {
    if (!mounted) return;
    setState(() {
      _loadingDiscover = true;
      _discoverError = null;
    });
    try {
      final List<MusicTrack> tracks = await ChillPlayerService.instance
          .discover(_activeChip, includePreviews: _includePreviews);
      if (!mounted) return;
      setState(() {
        _discover = tracks;
        _loadingDiscover = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingDiscover = false;
        _discoverError =
            'Could not load music right now. Check your connection and try again.';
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
      final List<MusicTrack> stations = await ChillPlayerService.instance
          .radioStations(_radioChipForFilter);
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

  Future<void> _loadDeviceAudio({bool requestPermission = true}) async {
    if (!mounted) return;
    setState(() {
      _loadingDevice = true;
    });
    if (requestPermission) await _ensureAudioPermission();
    final List<MusicTrack> tracks =
        await ChillPlayerService.instance.scanDeviceAudio();
    if (!mounted) return;
    setState(() {
      _deviceTracks = tracks;
      _loadingDevice = false;
      _deviceScanDone = true;
    });
  }

  String get _activeChip {
    if (_filter == 'All' || !_genreFilters.contains(_filter)) return 'Chill';
    return _filter;
  }

  String get _radioChipForFilter {
    switch (_filter) {
      case 'Hindi':
        return 'Hindi';
      case 'Punjabi':
        return 'Punjabi';
      case 'English':
        return 'English';
      case 'Bollywood':
        return 'Bollywood';
      case 'Lo-Fi':
        return 'Lo-Fi';
      default:
        return 'Chill';
    }
  }

  Future<void> _runSearch(String raw) async {
    final String q = raw.trim();
    if (q.isEmpty) {
      setState(() {
        _query = '';
        _searchResults = <MusicTrack>[];
        _searchError = null;
      });
      return;
    }
    setState(() {
      _query = q;
      _loadingSearch = true;
      _searchError = null;
    });
    try {
      final List<MusicTrack> tracks = await _searchEverything(q);
      if (!mounted) return;
      setState(() {
        _searchResults = tracks;
        _loadingSearch = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingSearch = false;
        _searchError =
            'Search is unavailable right now. Try again in a moment.';
      });
    }
  }

  /// Queries all full-length sources in parallel through the pro engine and
  /// returns one white-label list sorted: Downloaded/Full Tracks, Live Radio,
  /// then optional 30s Previews.
  Future<List<MusicTrack>> _searchEverything(String q) async {
    final String chip = _genreFilters.contains(_filter) ? _filter : 'All';
    return ChillPlayerService.instance.search(
      q,
      chip: chip,
      includePreviews: _includePreviews,
    );
  }

  void _selectFilter(String filter) {
    if (_filter == filter) return;
    _search.clear();
    setState(() {
      _filter = filter;
      _query = '';
      _searchResults = <MusicTrack>[];
      _searchError = null;
    });
    if (_genreFilters.contains(filter)) {
      unawaited(_loadDiscover());
      unawaited(_loadRadio());
    } else if (filter == 'On Device' &&
        _deviceTracks.isEmpty &&
        !_loadingDevice) {
      unawaited(_loadDeviceAudio());
    } else if (filter == 'Downloaded') {
      unawaited(DownloadService.instance.refresh());
    } else if (filter == 'Playlists') {
      unawaited(PlaylistService.instance.load());
    }
  }

  void _togglePreviews() {
    setState(() => _includePreviews = !_includePreviews);
    if (_query.trim().isNotEmpty) {
      unawaited(_runSearch(_query));
    } else if (_genreFilters.contains(_filter)) {
      unawaited(_loadDiscover());
    }
  }

  Future<void> _play(MusicTrack track) async {
    final MusicPlayerService player = MusicPlayerService.instance;
    final MusicTrack playable =
        DownloadService.instance.findDownloaded(track.id) ?? track;
    await player.playTrack(playable);
    if (!mounted) return;
    if (player.error != null) {
      showPimpoToast(context, player.error!, coral: true);
    } else {
      showPimpoToast(context, 'Playing ${playable.title}');
    }
  }

  /// Loads the entire visible list into the queue and jumps to [track].
  Future<void> _playFromList(List<MusicTrack> visible, MusicTrack track) async {
    if (visible.isEmpty) return;
    final MusicPlayerService player = MusicPlayerService.instance;
    final List<MusicTrack> playableList = visible
        .map((MusicTrack t) => DownloadService.instance.findDownloaded(t.id) ?? t)
        .where((MusicTrack t) => t.isPlayable)
        .toList();
    if (playableList.isEmpty) {
      showPimpoToast(context, 'No playable tracks in this list.', coral: true);
      return;
    }
    final int index = playableList.indexWhere(
      (MusicTrack t) => t.id == track.id,
    );
    await ChillQueueController.instance.playFromList(
      playableList,
      index < 0 ? 0 : index,
    );
    if (!mounted) return;
    if (player.error != null) {
      showPimpoToast(context, player.error!, coral: true);
    } else {
      final MusicTrack? current = player.current;
      showPimpoToast(
        context,
        'Playing ${current?.title ?? track.title} · ${player.queue.length} in queue',
      );
    }
  }

  Future<void> _downloadTrack(MusicTrack track) async {
    if (!track.downloadable) return;
    if (DownloadService.instance.isDownloaded(track.id)) {
      showPimpoToast(context, '${track.title} is already downloaded.');
      return;
    }
    showPimpoToast(context, 'Downloading ${track.title}…');
    final MusicTrack? saved = await DownloadService.instance.download(track);
    if (!mounted) return;
    if (saved == null) {
      showPimpoToast(
        context,
        'Download failed. Check your connection and try again.',
        coral: true,
      );
    } else {
      unawaited(showMotionCheckmark(
        context,
        label: 'Downloaded',
        message: track.title,
      ));
      showPimpoToast(
        context,
        'Downloaded ${track.title} for offline listening.',
      );
    }
  }

  Future<void> _removeDownload(MusicTrack track) async {
    await DownloadService.instance.remove(track.id);
    if (!mounted) return;
    showPimpoToast(context, 'Removed download.');
  }

  Future<void> _clearDownloads() async {
    final bool confirm = await showV8Confirm(
      context,
      title: 'Clear all downloaded tracks?',
      message:
          'This removes offline audio files from pimpo_cache/music. Streaming tracks stay available.',
      confirmLabel: 'Clear All',
      destructive: true,
    );
    if (!confirm || !mounted) return;
    await DownloadService.instance.clearAll();
    if (!mounted) return;
    showPimpoToast(context, 'Offline downloads cleared.');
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
    setState(() {
      if (!_deviceTracks.any((MusicTrack t) => t.id == track.id)) {
        _deviceTracks = <MusicTrack>[track, ..._deviceTracks];
      }
    });
    showPimpoToast(context, 'Playing ${track.title}');
  }

  Future<void> _listenAlong(UserProfile user) async {
    final String url = user.nowPlayingUrl.trim();
    if (url.isEmpty) {
      showPimpoToast(
        context,
        '${user.displayName} is not sharing a playable track right now.',
      );
      return;
    }
    String raw = user.nowPlaying.trim();
    raw = raw
        .replaceFirst(RegExp(r'^[🎵📻]\s*'), '')
        .replaceFirst(RegExp(r'^LIVE\s*'), '')
        .trim();
    String title = raw;
    String artist = user.handle.trim().isEmpty
        ? user.displayName
        : '@${user.handle.trim()}';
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

  Future<void> _playCollection(
    List<MusicTrack> tracks, {
    required bool shuffle,
  }) async {
    final MusicPlayerService player = MusicPlayerService.instance;
    if (tracks.isEmpty) {
      showPimpoToast(context, 'There are no tracks to play yet.', coral: true);
      return;
    }
    await ChillQueueController.instance.playCollection(tracks, shuffle: shuffle);
    if (!mounted) return;
    if (player.error != null) {
      showPimpoToast(context, player.error!, coral: true);
    } else {
      showPimpoToast(
        context,
        shuffle ? 'Shuffling your music' : 'Playing your music',
      );
    }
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
    final PimpoPlaylist playlist = await PlaylistService.instance.create(
      result,
    );
    if (!mounted) return;
    showPimpoToast(context, 'Created ${playlist.name}.');
  }

  Future<void> _deletePlaylist(PimpoPlaylist playlist) async {
    final bool confirm = await showV8Confirm(
      context,
      title: 'Delete ${playlist.name}?',
      message:
          'This removes the playlist from this device. Your audio files stay untouched.',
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
    final List<UserProfile> online = controller.profiles.values.where((
      UserProfile p,
    ) {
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

  BoxDecoration _chillCard(
    BuildContext context, {
    double radius = 16,
    bool active = false,
  }) {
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

  IconData _tabIcon(String filter) {
    switch (filter) {
      case 'All':
        return Icons.apps_rounded;
      case 'On Device':
        return Icons.phone_android_rounded;
      case 'Downloaded':
        return Icons.download_rounded;
      case 'Playlists':
        return Icons.queue_music_rounded;
      default:
        return Icons.music_note_rounded;
    }
  }

  Widget _tabBar(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Row(
        children: <Widget>[
          for (int i = 0; i < _filters.length; i++) ...<Widget>[
            V8PillButton(
              label: _filters[i],
              icon: _tabIcon(_filters[i]),
              color: _filter == _filters[i] ? PimpoColors.cobalt : context.pMuted,
              filled: _filter == _filters[i],
              height: 32,
              fontSize: 10,
              onTap: () => _selectFilter(_filters[i]),
            ),
            if (i != _filters.length - 1) const SizedBox(width: 6),
          ],
        ],
      ),
    );
  }

  Widget _searchBar(BuildContext context) {
    return TextField(
      controller: _search,
      textInputAction: TextInputAction.search,
      onSubmitted: (String value) => unawaited(_runSearch(value)),
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        hintText: 'Search full tracks, artists, live radio, on device & downloaded...',
        prefixIcon: const Icon(Icons.search_rounded, size: 18),
        suffixIcon: _search.text.trim().isEmpty && _query.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: () {
                  _search.clear();
                  setState(() {
                    _query = '';
                    _searchResults = <MusicTrack>[];
                    _searchError = null;
                  });
                },
              ),
      ),
    );
  }

  Widget _trackTile(
    BuildContext context,
    MusicTrack track,
    MusicPlayerService player, {
    String? badgeOverride,
    bool? downloaded,
    VoidCallback? onRemove,
    List<MusicTrack>? queueList,
  }) {
    final DownloadService downloads = DownloadService.instance;
    final bool isDownloaded = downloaded ?? downloads.isDownloaded(track.id);
    final bool canDownload = track.downloadable && onRemove == null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: _ChillTrackTile(
        track: track,
        active: player.current?.id == track.id,
        playing: player.playing,
        decoration: _chillCard(context, active: player.current?.id == track.id),
        badgeOverride: badgeOverride,
        downloaded: isDownloaded,
        downloading: downloads.isDownloading(track.id),
        downloadProgress: downloads.progressFor(track.id),
        onTap: () => unawaited(
          queueList == null
              ? _play(track)
              : _playFromList(queueList, track),
        ),
        onLongPress: () => unawaited(showChillTrackActions(context, widget.controller, track)),
        onAdd: () => unawaited(showAddToPlaylistSheet(context, track)),
        onDownload: canDownload ? () => unawaited(_downloadTrack(track)) : null,
        onRemove: onRemove,
      ),
    );
  }

  Widget _previewToggleChip(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: V8PillButton(
        label: 'Include 30s Previews',
        icon: Icons.timer_outlined,
        color: _includePreviews ? PimpoColors.marigold : context.pMuted,
        filled: _includePreviews,
        height: 30,
        fontSize: 9.5,
        onTap: _togglePreviews,
      ),
    );
  }

  List<Widget> _unifiedTab(BuildContext context, MusicPlayerService player) {
    final bool searching = _query.trim().isNotEmpty;
    final List<MusicTrack> list = ChillPlayerService.sortAndDedupe(
      searching
          ? _searchResults
          : <MusicTrack>[..._discover, ..._stations],
    );
    final bool loading = searching ? _loadingSearch : _loadingDiscover;
    final String? error = searching ? _searchError : _discoverError;
    return <Widget>[
      if (loading)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 18),
          child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
        )
      else if (error != null && list.isEmpty)
        _errorCard(
          context,
          error,
          searching ? () => _runSearch(_query) : _loadDiscover,
        )
      else if (list.isEmpty)
        V8EmptyHint(
          icon: Icons.music_off_rounded,
          title: searching ? 'No songs found' : 'Nothing in $_filter yet',
          message: searching
              ? 'Try a different spelling or another language filter.'
              : 'Pick another filter or search for a song.',
        )
      else ...<Widget>[
        if (error != null) ...<Widget>[
          _errorCard(context, error, _loadDiscover),
          const SizedBox(height: 8),
        ],
        if (searching)
          V1SaveSearchButton(
            controller: widget.controller,
            tracks: list,
            query: _query,
          ),
        for (final MusicTrack track in list)
          _trackTile(context, track, player, queueList: list),
      ],
    ];
  }

  List<Widget> _phoneTab(BuildContext context, MusicPlayerService player) {
    final List<MusicTrack> visible = _filterTracks(_deviceTracks);
    return <Widget>[
      Row(
        children: <Widget>[
          Expanded(
            child: V8PillButton(
              label: 'Rescan Device',
              icon: Icons.refresh_rounded,
              color: PimpoColors.mint,
              filled: true,
              height: 34,
              fontSize: 10.5,
              expand: true,
              onTap: () => unawaited(_loadDeviceAudio()),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: V8PillButton(
              label: 'Add File',
              icon: Icons.add_rounded,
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
      if (_loadingDevice)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 18),
          child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
        )
      else if (_deviceTracks.isEmpty)
        V8EmptyHint(
          icon: Icons.phone_android_rounded,
          title: _deviceScanDone
              ? 'No on-device audio found'
              : 'Scanning your device',
          message:
              'Allow music access or use Add File to pick an audio file manually.',
        )
      else
        for (final MusicTrack track in visible)
          _trackTile(context, track, player, queueList: visible),
      if (_deviceTracks.isEmpty && !_loadingDevice)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: V8PillButton(
            label: 'Allow Music Access',
            icon: Icons.lock_open_rounded,
            color: PimpoColors.mint,
            height: 32,
            fontSize: 10,
            onTap: () => unawaited(_loadDeviceAudio()),
          ),
        ),
    ];
  }

  List<MusicTrack> _filterTracks(List<MusicTrack> tracks) {
    final String q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return tracks;
    return tracks
        .where(
          (MusicTrack t) =>
              t.title.toLowerCase().contains(q) ||
              t.artist.toLowerCase().contains(q),
        )
        .toList();
  }

  List<Widget> _downloadsTab(BuildContext context, MusicPlayerService player) {
    final List<MusicTrack> downloads = _filterTracks(
      DownloadService.instance.tracks,
    );
    if (downloads.isEmpty) {
      return <Widget>[
        V8EmptyHint(
          icon: Icons.download_rounded,
          title: 'No downloaded tracks yet',
          message:
              'Tap the download icon on any Full Track to keep it offline and seek instantly.',
        ),
        const SizedBox(height: 8),
        Row(
          children: <Widget>[
            Expanded(
              child: V8PillButton(
                label: 'Refresh Music Folder',
                icon: Icons.refresh_rounded,
                color: PimpoColors.mint,
                height: 32,
                fontSize: 10,
                expand: true,
                onTap: () => unawaited(DownloadService.instance.refresh()),
              ),
            ),
          ],
        ),
      ];
    }
    return <Widget>[
      Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: _chillCard(context, radius: 14),
        child: Row(
          children: <Widget>[
            const Icon(
              Icons.download_done_rounded,
              size: 18,
              color: PimpoColors.mint,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Offline Download Manager · ${downloads.length} saved in pimpo_cache/music · instant seeking',
                style: context.pStyle(
                  size: 10,
                  weight: FontWeight.w600,
                  color: context.pMuted,
                  height: 1.3,
                ),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      Row(
        children: <Widget>[
          Expanded(
            child: V8PillButton(
              label: 'Play All',
              icon: Icons.play_arrow_rounded,
              color: PimpoColors.mint,
              filled: true,
              height: 32,
              fontSize: 10,
              expand: true,
              onTap: () =>
                  unawaited(_playCollection(downloads, shuffle: false)),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: V8PillButton(
              label: 'Shuffle',
              icon: Icons.shuffle_rounded,
              color: PimpoColors.violet,
              height: 32,
              fontSize: 10,
              expand: true,
              onTap: () => unawaited(_playCollection(downloads, shuffle: true)),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: V8PillButton(
              label: 'Clear All',
              icon: Icons.delete_sweep_rounded,
              color: PimpoColors.coral,
              height: 32,
              fontSize: 10,
              expand: true,
              onTap: () => unawaited(_clearDownloads()),
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),
      for (final MusicTrack track in downloads)
        _trackTile(
          context,
          track,
          player,
          badgeOverride: 'Downloaded',
          downloaded: true,
          queueList: downloads,
          onRemove: () => unawaited(_removeDownload(track)),
        ),
    ];
  }

  List<Widget> _playlistsTab(BuildContext context, MusicPlayerService player) {
    final List<PimpoPlaylist> playlists = PlaylistService.instance.playlists;
    return <Widget>[
      Row(
        children: <Widget>[
          Expanded(
            child: V8PillButton(
              label: 'Create Playlist',
              icon: Icons.add_rounded,
              color: PimpoColors.violet,
              filled: true,
              height: 34,
              fontSize: 10.5,
              expand: true,
              onTap: () => unawaited(_createPlaylist()),
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),
      if (playlists.isEmpty)
        Container(
          padding: const EdgeInsets.all(14),
          decoration: _chillCard(context, radius: 16),
          child: Column(
            children: <Widget>[
              Text(
                'No playlists yet. Create one, then tap + on any song, device audio or radio station to add it.',
                textAlign: TextAlign.center,
                style: context.pStyle(
                  size: 10.5,
                  color: context.pMuted,
                  height: 1.35,
                ),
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
              activeTrackId: player.current?.id ?? '',
              playing: player.playing,
              decoration: _chillCard(context, radius: 16),
              onPlayAll: () =>
                  unawaited(_playCollection(playlist.tracks, shuffle: false)),
              onShuffle: () =>
                  unawaited(_playCollection(playlist.tracks, shuffle: true)),
              onDelete: () => unawaited(_deletePlaylist(playlist)),
              onPlayTrack: (MusicTrack track) =>
                  unawaited(_playFromList(playlist.tracks, track)),
              onRemoveTrack: (MusicTrack track) => unawaited(
                PlaylistService.instance.removeTrack(playlist.id, track.id),
              ),
            ),
          ),
    ];
  }

  Widget _errorCard(
    BuildContext context,
    String message,
    Future<void> Function() retry,
  ) {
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
            style: context.pStyle(
              size: 10.5,
              color: context.pMuted,
              height: 1.35,
            ),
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
          style: context.pMono(
            size: 13,
            weight: FontWeight.w900,
            color: context.pInk,
            letterSpacing: 1.0,
          ),
        ),
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge(<Listenable>[
          player,
          widget.controller,
          PlaylistService.instance,
          DownloadService.instance,
        ]),
        builder: (BuildContext context, Widget? _) {
          final MusicTrack? current = player.current;
          final List<UserProfile> online = _onlineListeners(widget.controller);
          final List<Widget> tabContent = switch (_filter) {
            'On Device' => _phoneTab(context, player),
            'Downloaded' => _downloadsTab(context, player),
            'Playlists' => _playlistsTab(context, player),
            _ => _unifiedTab(context, player),
          };
          return ListView(
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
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
                      child: const Icon(
                        Icons.nightlife_rounded,
                        size: 22,
                        color: PimpoColors.cobalt,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'MULTI-LIBRARY MUSIC HUB',
                            style: context.pMono(
                              size: 11,
                              weight: FontWeight.w900,
                              color: context.pInk,
                              letterSpacing: 1.0,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Hindi · Punjabi · English · Lo-Fi · Live Radio · Downloaded · On Device',
                            style: context.pStyle(
                              size: 10.5,
                              color: context.pMuted,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              V1ChillPills(controller: widget.controller),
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
                          ChillPlayerService.isLiveTrack(current)
                              ? Icons.radio_rounded
                              : Icons.graphic_eq_rounded,
                          size: 18,
                          color: ChillPlayerService.isLiveTrack(current)
                              ? PimpoColors.vermilion
                              : PimpoColors.mint,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            current.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.pStyle(
                              size: 11.5,
                              weight: FontWeight.w800,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Add to playlist',
                          visualDensity: VisualDensity.compact,
                          iconSize: 20,
                          color: PimpoColors.mint,
                          onPressed: () => unawaited(
                            showAddToPlaylistSheet(context, current),
                          ),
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
              const SizedBox(height: 10),
              _searchBar(context),
              const SizedBox(height: 6),
              _previewToggleChip(context),
              const SizedBox(height: 8),
              _tabBar(context),
              const SizedBox(height: 10),
              ...tabContent,
              const SizedBox(height: 12),
              const V8SectionHeader(
                title: 'ONLINE & LISTENING NOW',
                subtitle: 'Tap a live listener to play their exact song',
                accent: PimpoColors.mint,
                icon: Icons.graphic_eq_rounded,
              ),
              Row(
                children: <Widget>[
                  OdometerNumber(
                    value: online.length,
                    style: context.pMono(
                      size: 10,
                      weight: FontWeight.w900,
                      color: PimpoColors.mint,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    online.length == 1 ? 'listener live now' : 'listeners live now',
                    style: context.pMono(
                      size: 8.5,
                      weight: FontWeight.w700,
                      color: context.pMuted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (online.isEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  decoration: _chillCard(context, radius: 14),
                  child: Row(
                    children: <Widget>[
                      const Icon(
                        Icons.headphones_rounded,
                        size: 18,
                        color: PimpoColors.mint,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'No one is listening right now. Start a track to appear live.',
                          style: context.pStyle(
                            size: 10.5,
                            color: context.pMuted,
                            height: 1.3,
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              else
                SizedBox(
                  height: 122,
                  child: DepthCarousel(
                    itemCount: online.length,
                    viewportFraction: 0.48,
                    height: 122,
                    itemBuilder: (BuildContext context, int index) {
                      final UserProfile user = online[index];
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: _OnlineListenerCard(
                          user: user,
                          decoration: _chillCard(context, radius: 16),
                          onTap: () => unawaited(
                            showTopUserCard(
                              context,
                              widget.controller,
                              user,
                              onListenAlong: _listenAlong,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          );
        },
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
    final String handle = user.handle.trim().isEmpty
        ? user.displayName
        : '@${user.handle.trim()}';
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
                            color: context.pDark
                                ? const Color(0xFF141418)
                                : context.pCard,
                            width: 2,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                if (canListen)
                  const Icon(
                    Icons.play_circle_fill_rounded,
                    size: 20,
                    color: PimpoColors.mint,
                  ),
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

class _MusicBadge extends StatelessWidget {
  const _MusicBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(
        label,
        style: context.pMono(size: 7.5, weight: FontWeight.w900, color: color),
      ),
    );
  }
}

class _PlaylistCard extends StatefulWidget {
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
  State<_PlaylistCard> createState() => _PlaylistCardState();
}

class _PlaylistCardState extends State<_PlaylistCard> {
  final Set<String> _collapsing = <String>{};

  @override
  Widget build(BuildContext context) {
    final PimpoPlaylist playlist = widget.playlist;
    return Container(
      padding: const EdgeInsets.fromLTRB(11, 10, 11, 10),
      decoration: widget.decoration,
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
                child: const Icon(
                  Icons.queue_music_rounded,
                  size: 18,
                  color: PimpoColors.violet,
                ),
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
                      style: context.pStyle(
                        size: 12.5,
                        weight: FontWeight.w800,
                      ),
                    ),
                    Row(
                      children: <Widget>[
                        OdometerNumber(
                          value: playlist.tracks.length,
                          style: context.pMono(
                            size: 8.5,
                            weight: FontWeight.w700,
                            color: context.pMuted,
                          ),
                        ),
                        const SizedBox(width: 3),
                        Text(
                          playlist.tracks.length == 1 ? 'track' : 'tracks',
                          style: context.pMono(
                            size: 8.5,
                            color: context.pMuted,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Delete playlist',
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                color: PimpoColors.coral,
                onPressed: widget.onDelete,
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
                  onTap: playlist.tracks.isEmpty ? null : widget.onPlayAll,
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
                  onTap: playlist.tracks.isEmpty ? null : widget.onShuffle,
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
            DragLiftList(
              itemCount: playlist.tracks.length,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              onReorder: (int oldIndex, int newIndex) {
                unawaited(PlaylistService.instance.reorderTracks(
                  playlist.id,
                  oldIndex,
                  newIndex,
                ));
              },
              itemBuilder: (BuildContext context, int index) {
                final MusicTrack track = playlist.tracks[index];
                final bool collapsing = _collapsing.contains(track.id);
                return Padding(
                  key: ValueKey<String>('${playlist.id}-${track.id}'),
                  padding: const EdgeInsets.only(top: 5),
                  child: DeleteCollapseItem(
                    collapsed: collapsing,
                    onCollapsed: () {
                      if (!mounted) return;
                      setState(() => _collapsing.remove(track.id));
                      widget.onRemoveTrack(track);
                    },
                    child: SwipeActionRow(
                      actions: <SwipeAction>[
                        SwipeAction(
                          label: 'Delete',
                          icon: Icons.delete_outline_rounded,
                          color: PimpoColors.vermilion,
                          onTap: () {
                            if (!mounted) return;
                            setState(() => _collapsing.add(track.id));
                          },
                        ),
                      ],
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => widget.onPlayTrack(track),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(4, 5, 2, 5),
                            child: Row(
                              children: <Widget>[
                                Icon(
                                  widget.activeTrackId == track.id && widget.playing
                                      ? Icons.graphic_eq_rounded
                                      : (ChillPlayerService.isLiveTrack(track)
                                            ? Icons.radio_rounded
                                            : Icons.music_note_rounded),
                                  size: 15,
                                  color: widget.activeTrackId == track.id
                                      ? PimpoColors.mint
                                      : context.pMuted,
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
                                        style: context.pStyle(
                                          size: 11,
                                          weight: FontWeight.w700,
                                        ),
                                      ),
                                      Text(
                                        track.artist,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: context.pMono(
                                          size: 8,
                                          color: context.pMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                ReorderableDragStartListener(
                                  index: index,
                                  child: Padding(
                                    padding: const EdgeInsets.all(6),
                                    child: Icon(
                                      Icons.drag_handle_rounded,
                                      size: 18,
                                      color: context.pMuted,
                                    ),
                                  ),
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
    this.onLongPress,
    this.badgeOverride,
    this.onDownload,
    this.onRemove,
    this.downloading = false,
    this.downloaded = false,
    this.downloadProgress = 0,
  });

  final MusicTrack track;
  final bool active;
  final bool playing;
  final BoxDecoration decoration;
  final VoidCallback onTap;
  final VoidCallback onAdd;
  final VoidCallback? onLongPress;
  final String? badgeOverride;
  final VoidCallback? onDownload;
  final VoidCallback? onRemove;
  final bool downloading;
  final bool downloaded;
  final double downloadProgress;

  String get _badgeLabel {
    final String override = (badgeOverride ?? '').trim();
    if (override.isNotEmpty) {
      if (override == 'Downloads' || override == 'Archive') return 'Downloaded';
      if (override == 'My Phone') return 'On Device';
      if (override == 'Preview') return '30s Preview';
      return override;
    }
    return ChillPlayerService.badgeLabel(track);
  }

  Color _badgeColor() {
    switch (_badgeLabel) {
      case 'Full Track':
        return PimpoColors.cobalt;
      case 'Live Radio':
        return PimpoColors.vermilion;
      case '30s Preview':
        return PimpoColors.marigold;
      case 'On Device':
        return PimpoColors.mint;
      case 'Downloaded':
        return PimpoColors.mint;
      default:
        return PimpoColors.muted;
    }
  }

  String get _durationLabel {
    if (ChillPlayerService.isLiveTrack(track)) return '';
    final int total = (track.durationMs / 1000).round();
    if (total <= 0) return '';
    final int minutes = total ~/ 60;
    final int seconds = total % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final String duration = _durationLabel;
    final String badge = _badgeLabel;
    final bool isLive = ChillPlayerService.isLiveTrack(track);
    final bool isPreview = ChillPlayerService.isPreviewTrack(track);
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        padding: const EdgeInsets.fromLTRB(9, 8, 5, 8),
        decoration: decoration,
        child: Row(
          children: <Widget>[
            TrackCoverArt(
              url: track.artworkUrl,
              title: track.title,
              size: 42,
              radius: 10,
              isRadio: isLive,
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
                  const SizedBox(height: 2),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          track.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.pMono(
                            size: 8.5,
                            color: context.pMuted,
                          ),
                        ),
                      ),
                      if (badge.isNotEmpty) ...<Widget>[
                        const SizedBox(width: 4),
                        _MusicBadge(label: badge, color: _badgeColor()),
                      ],
                      if (duration.isNotEmpty) ...<Widget>[
                        const SizedBox(width: 5),
                        Text(
                          duration,
                          style: context.pMono(
                            size: 8.5,
                            color: context.pMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            if (downloaded)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 7),
                child: Tooltip(
                  message: 'Downloaded',
                  child: Icon(
                    Icons.check_circle_rounded,
                    size: 20,
                    color: PimpoColors.mint,
                  ),
                ),
              )
            else if (downloading)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 7),
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    value: downloadProgress > 0 ? downloadProgress : null,
                    strokeWidth: 2,
                    color: PimpoColors.cobalt,
                  ),
                ),
              )
            else if (onDownload != null)
              IconButton(
                tooltip: 'Download',
                visualDensity: VisualDensity.compact,
                iconSize: 20,
                color: context.pMuted,
                onPressed: onDownload,
                icon: const Icon(Icons.download_rounded),
              ),
            if (isPreview)
              IconButton(
                tooltip: 'Open Full Song',
                visualDensity: VisualDensity.compact,
                iconSize: 19,
                color: PimpoColors.marigold,
                onPressed: () => unawaited(openFullSongForTrack(track)),
                icon: const Icon(Icons.open_in_new_rounded),
              ),
            if (onRemove != null)
              IconButton(
                tooltip: 'Remove download',
                visualDensity: VisualDensity.compact,
                iconSize: 19,
                color: PimpoColors.coral,
                onPressed: onRemove,
                icon: const Icon(Icons.delete_outline_rounded),
              ),
            IconButton(
              tooltip: 'Add to playlist',
              visualDensity: VisualDensity.compact,
              iconSize: 19,
              color: PimpoColors.mint,
              onPressed: onAdd,
              icon: const Icon(Icons.playlist_add_rounded),
            ),
            Icon(
              active && playing
                  ? Icons.pause_circle_filled_rounded
                  : Icons.play_circle_fill_rounded,
              size: 25,
              color: active
                  ? (isLive ? PimpoColors.vermilion : PimpoColors.mint)
                  : context.pInk,
            ),
          ],
        ),
      ),
    );
  }
}
