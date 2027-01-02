import 'dart:async';
import 'dart:io' show File, Platform;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/app_state.dart';
import '../core/download_service.dart';
import '../core/music_player_service.dart';
import '../core/theme.dart';
import '../core/track_cover_art.dart';
import '../core/user_profile_sheet.dart';
import '../core/v8_widgets.dart';
import '../core/widgets.dart';
import '../features/v1_pack/chill_player_pro.dart';
import '../features/v1_pack/chill_social_pack.dart';
import '../features/v1_pack/indian_music_engine.dart';
import '../features/v1_pack/motion_kit.dart';

/// Pimpo Chill v1.2.0: Obsidian/Paper studio music hub.
///
/// Tabs: Discover | Search | Downloads | Rooms. Indian/global chips, native
/// embedded full-song player card, 24/7 Indian live radio and Shared Pimpo
/// MP3 Vault. White-label badges: FULL, LIVE, VAULT, SAVED, ON DEVICE, 30s.
class ChillScreen extends StatefulWidget {
  const ChillScreen({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<ChillScreen> createState() => _ChillScreenState();
}

class _ChillScreenState extends State<ChillScreen> {
  static const List<String> _tabs = <String>[
    'Discover',
    'Search',
    'Downloads',
    'Rooms',
  ];

  static const List<String> _filters = <String>[
    'All',
    'Punjabi',
    'Bollywood',
    'Hindi',
    '90s Hindi',
    'Sufi',
    'Hindi Lo-Fi',
    'English',
    'Global',
  ];

  static const Set<String> _genreFilters = <String>{
    'All',
    'Punjabi',
    'Bollywood',
    'Hindi',
    '90s Hindi',
    'Sufi',
    'Hindi Lo-Fi',
    'English',
    'Global',
  };

  static const MethodChannel _mp3Picker = MethodChannel('com.pimpo.app/mp3_picker');

  final TextEditingController _search = TextEditingController();
  int _tab = 0;
  String _filter = 'All';
  String _query = '';
  List<MusicTrack> _discover = <MusicTrack>[];
  List<MusicTrack> _searchResults = <MusicTrack>[];
  List<MusicTrack> _deviceTracks = <MusicTrack>[];
  bool _includePreviews = false;
  bool _loadingDiscover = true;
  bool _loadingSearch = false;
  bool _loadingDevice = false;
  bool _deviceScanDone = false;
  bool _devicePermissionAsked = false;
  String? _discoverError;
  String? _searchError;

  @override
  void initState() {
    super.initState();
    unawaited(DownloadService.instance.load());
    unawaited(_loadDiscover());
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
      final List<MusicTrack> tracks = await ChillPlayerService.instance.discover(
        _activeChip,
        includePreviews: _includePreviews,
      );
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

  Future<void> _loadDeviceAudio({bool requestPermission = true}) async {
    if (!mounted) return;
    setState(() {
      _loadingDevice = true;
    });
    if (requestPermission) await _ensureAudioPermission();
    final List<MusicTrack> tracks = await ChillPlayerService.instance
        .scanDeviceAudio();
    if (!mounted) return;
    setState(() {
      _deviceTracks = tracks;
      _loadingDevice = false;
      _deviceScanDone = true;
    });
  }

  String get _activeChip {
    if (_filter == 'Global') return 'All';
    if (!_genreFilters.contains(_filter)) return 'All';
    return _filter;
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

  Future<List<MusicTrack>> _searchEverything(String q) async {
    final String chip = _genreFilters.contains(_filter) ? _filter : 'All';
    return ChillPlayerService.instance.search(
      q,
      chip: chip,
      includePreviews: _includePreviews,
    );
  }

  void _setTab(int index) {
    if (_tab == index) return;
    setState(() => _tab = index);
    if (index == 2) {
      unawaited(DownloadService.instance.refresh());
      if (_deviceTracks.isEmpty && !_loadingDevice) {
        unawaited(_loadDeviceAudio(requestPermission: false));
      }
    }
  }

  void _selectFilter(String filter) {
    if (_filter == filter) return;
    setState(() {
      _filter = filter;
      _discoverError = null;
    });
    if (_tab == 1 && _query.trim().isNotEmpty) {
      unawaited(_runSearch(_query));
    } else {
      unawaited(_loadDiscover());
    }
  }

  void _togglePreviews() {
    setState(() => _includePreviews = !_includePreviews);
    if (_tab == 1 && _query.trim().isNotEmpty) {
      unawaited(_runSearch(_query));
    } else {
      unawaited(_loadDiscover());
    }
  }

  /// Loads the ENTIRE visible list into the queue at the tapped index so
  /// Prev/Next/±10s/Seek/Shuffle/Repeat and onPlayerComplete auto-advance work.
  Future<void> _playFromList(List<MusicTrack> visible, MusicTrack track) async {
    if (visible.isEmpty) return;
    final MusicPlayerService player = MusicPlayerService.instance;
    final List<MusicTrack> playableList = visible
        .map(
          (MusicTrack t) =>
              DownloadService.instance.findDownloaded(t.id) ?? t,
        )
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
      showPimpoToast(context, 'Saved to Music/Pimpo');
      return;
    }
    showPimpoToast(context, 'Saving ${track.title} to Music/Pimpo…');
    final MusicTrack? saved = await DownloadService.instance.download(track);
    if (!mounted) return;
    if (saved == null) {
      showPimpoToast(
        context,
        'Download failed. Check your connection and try again.',
        coral: true,
      );
    } else {
      unawaited(
        showMotionCheckmark(
          context,
          label: 'Saved to Music/Pimpo',
          message: track.title,
        ),
      );
      showPimpoToast(context, 'Saved to Music/Pimpo');
    }
  }

  Future<void> _clearDownloads() async {
    final bool confirm = await showV8Confirm(
      context,
      title: 'Clear all saved downloads?',
      message:
          'Removes offline copies from the app cache. Tracks kept in Music/Pimpo stay on your phone.',
      confirmLabel: 'Clear All',
      destructive: true,
    );
    if (!confirm || !mounted) return;
    await DownloadService.instance.clearAll();
    if (!mounted) return;
    showPimpoToast(context, 'Saved downloads cleared.');
  }

  Future<void> _pickDeviceAudio() async {
    final MusicPlayerService player = MusicPlayerService.instance;
    final MusicTrack? track = await player.pickLocalAudio(playNow: false);
    if (!mounted) return;
    if (track == null) {
      if (player.error != null) {
        showPimpoToast(context, player.error!, coral: true);
      }
      return;
    }
    final List<MusicTrack> nextList = <MusicTrack>[
      if (!_deviceTracks.any((MusicTrack t) => t.id == track.id)) track,
      ..._deviceTracks,
    ];
    setState(() {
      _deviceTracks = nextList;
    });
    await _playFromList(nextList, track);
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
      badge: 'LIVE',
      isLive: true,
    );
    await _playFromList(<MusicTrack>[track], track);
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

  void _openNowPlaying() {
    unawaited(
      showNowPlayingSheetPro(
        context,
        widget.controller,
        onSleepTimer: () => unawaited(showSleepTimerSheet(context)),
        onDriveMode: () => unawaited(showDriveMode(context)),
      ),
    );
  }

  Future<void> _uploadVaultMp3() async {
    if (Platform.isAndroid == false) {
      showPimpoToast(context, 'Upload MP3 is available on Android.', coral: true);
      return;
    }
    try {
      final dynamic picked = await _mp3Picker.invokeMethod<dynamic>('pickMp3');
      if (picked is! Map) return;
      final String path = (picked['path'] ?? '').toString().trim();
      final String name = (picked['name'] ?? 'track.mp3').toString().trim();
      if (path.isEmpty) return;
      final Uint8List bytes = await File(path).readAsBytes();
      final String base = name
          .replaceAll(RegExp(r'\.(mp3|m4a|wav|aac|flac|ogg)$', caseSensitive: false), '')
          .trim();
      final List<String> parts = base.split(' - ');
      final String title = parts.length > 1 ? parts.sublist(1).join(' - ').trim() : (base.isEmpty ? 'Untitled' : base);
      final String artist = parts.length > 1 ? parts.first.trim() : 'Pimpo Vault';
      if (!mounted) return;
      showPimpoToast(context, 'Uploading to Pimpo Vault...');
      final MusicTrack? uploaded = await IndianMusicEngine.instance.uploadVaultMp3(
        title: title,
        artist: artist,
        bytes: bytes,
      );
      if (!mounted) return;
      if (uploaded == null) {
        showPimpoToast(context, 'Upload failed. Check your connection and try again.', coral: true);
        return;
      }
      setState(() {
        _discover = <MusicTrack>[uploaded, ..._discover.where((MusicTrack t) => t.id != uploaded.id)];
      });
      showPimpoToast(context, 'Uploaded to Pimpo Vault');
    } catch (_) {
      if (mounted) {
        showPimpoToast(context, 'Could not upload that MP3.', coral: true);
      }
    }
  }

  Future<void> _saveCurrentTrack(MusicTrack track) async {
    if (ChillPlayerService.isSavedTrack(track) ||
        DownloadService.instance.isDownloaded(track.id)) {
      showPimpoToast(context, 'Saved to Music/Pimpo');
      return;
    }
    if (track.audioUrl.trim().isEmpty) {
      showPimpoToast(context, 'This track is already on your device.');
      return;
    }
    showPimpoToast(context, 'Saving to Music/Pimpo...');
    final MusicTrack? saved = await DownloadService.instance.download(track);
    if (!mounted) return;
    if (saved == null) {
      showPimpoToast(context, 'Could not save this track.', coral: true);
      return;
    }
    showPimpoToast(context, 'Saved to Music/Pimpo');
  }

  Future<void> _showTrackMenu(MusicTrack track) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) {
        return SafeArea(
          top: false,
          child: Container(
            margin: const EdgeInsets.all(12),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
            decoration: sheetContext.pZineCard(radius: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const Icon(
                      Icons.music_note_rounded,
                      size: 18,
                      color: PimpoColors.cobalt,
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
                            style: sheetContext.pStyle(
                              size: 13,
                              weight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            track.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: sheetContext.pMono(
                              size: 9,
                              color: sheetContext.pMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(sheetContext).pop(),
                      icon: Icon(
                        Icons.close_rounded,
                        size: 20,
                        color: sheetContext.pMuted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                V8PillButton(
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
                    if (!mounted) return;
                    showPimpoToast(
                      context,
                      ok
                          ? '${track.title} plays next.'
                          : 'Could not add to Play Next.',
                      coral: !ok,
                    );
                  },
                ),
                const SizedBox(height: 8),
                V8PillButton(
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
                    if (!mounted) return;
                    showPimpoToast(
                      context,
                      ok
                          ? '${track.title} added to queue.'
                          : 'Already in the queue.',
                      coral: !ok,
                    );
                  },
                ),
                const SizedBox(height: 8),
                V8PillButton(
                  label: 'Set Anthem',
                  icon: Icons.star_rounded,
                  color: PimpoColors.marigold,
                  filled: true,
                  height: 36,
                  fontSize: 10.5,
                  expand: true,
                  onTap: () async {
                    Navigator.of(sheetContext).pop();
                    await V1ChillService.instance.setAnthem(track);
                    if (!mounted) return;
                    showPimpoToast(context, 'Profile Anthem updated.');
                  },
                ),
                const SizedBox(height: 8),
                V8PillButton(
                  label: 'Dedicate',
                  icon: Icons.favorite_rounded,
                  color: PimpoColors.vermilion,
                  height: 36,
                  fontSize: 10.5,
                  expand: true,
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    unawaited(
                      showDedicateTrackSheet(context, widget.controller, track),
                    );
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
                    unawaited(
                      showAddTrackToSharedSheet(context, widget.controller, track),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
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
    double radius = 20,
    bool active = false,
  }) {
    return BoxDecoration(
      color: active ? context.pCardAlt : context.pCard,
      borderRadius: BorderRadius.circular(radius < 20 ? 20 : radius),
      border: Border.all(
        color: active ? context.pInk : context.pLine,
        width: 1,
      ),
    );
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

  List<MusicTrack> _deviceVisible(List<MusicTrack> downloads) {
    final Set<String> savedPaths = downloads
        .map((MusicTrack t) => t.savedPath.trim())
        .where((String p) => p.isNotEmpty)
        .toSet();
    final Set<String> savedTitles = downloads
        .map(
          (MusicTrack t) =>
              '${t.title.trim().toLowerCase()}|${t.artist.trim().toLowerCase()}',
        )
        .toSet();
    return _filterTracks(_deviceTracks).where((MusicTrack t) {
      final String sp = t.savedPath.trim();
      if (sp.isNotEmpty && savedPaths.contains(sp)) return false;
      final String path = t.localPath.replaceAll('\\', '/');
      if (path.contains('/Music/Pimpo/') &&
          savedTitles.contains(
            '${t.title.trim().toLowerCase()}|${t.artist.trim().toLowerCase()}',
          )) {
        return false;
      }
      return true;
    }).toList();
  }

  Widget _nowPlayingCard(BuildContext context, MusicPlayerService player) {
    final MusicTrack? track = player.current;
    if (track == null) return const SizedBox.shrink();
    final bool live = ChillPlayerService.isLiveTrack(track);
    final bool embed = track.isEmbedFullSong;
    final bool playing = player.playing;
    final bool saved = ChillPlayerService.isSavedTrack(track) ||
        DownloadService.instance.isDownloaded(track.id);
    final double durMs = player.duration.inMilliseconds > 0
        ? player.duration.inMilliseconds.toDouble()
        : math.max(1.0, track.durationMs.toDouble());
    final double sliderMax = durMs <= 0 ? 1.0 : durMs;
    final double posMs = player.position.inMilliseconds
        .toDouble()
        .clamp(0.0, sliderMax)
        .toDouble();
    final String badge = ChillPlayerService.badgeLabel(track);
    final Widget art = (embed && Platform.isAndroid)
        ? ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              width: 56,
              height: 56,
              child: AndroidView(
                viewType: 'pimpo/embed_player',
                creationParams: const <String, dynamic>{},
                creationParamsCodec: const StandardMessageCodec(),
                onPlatformViewCreated: (int id) {
                  Future<void>.delayed(const Duration(milliseconds: 250), () {
                    unawaited(player.syncEmbed());
                  });
                },
              ),
            ),
          )
        : GestureDetector(
            onTap: _openNowPlaying,
            child: TrackCoverArt(
              url: track.artworkUrl,
              title: track.title,
              size: 56,
              radius: 14,
              isRadio: live,
            ),
          );
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
      decoration: context.pZineCard(radius: 20, shadow: false),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              art,
              const SizedBox(width: 10),
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _openNowPlaying,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.pStyle(size: 13, weight: FontWeight.w800),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        track.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.pMono(size: 9, color: context.pMuted),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: <Widget>[
                          if (badge.isNotEmpty) _MusicBadge(label: badge, color: PimpoColors.cobalt),
                          if (live) ...<Widget>[
                            const SizedBox(width: 6),
                            Text('LIVE', style: context.pMono(size: 7.5, weight: FontWeight.w800, color: PimpoColors.vermilion)),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Now Playing',
                onPressed: _openNowPlaying,
                icon: Icon(Icons.open_in_full_rounded, size: 18, color: context.pMuted),
              ),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
              activeTrackColor: context.pInk,
              inactiveTrackColor: context.pLine,
              thumbColor: context.pInk,
              overlayColor: context.pInk.withValues(alpha: 0.10),
            ),
            child: Slider(
              value: posMs,
              min: 0,
              max: sliderMax,
              onChanged: live
                  ? null
                  : (double value) => unawaited(
                      player.seek(Duration(milliseconds: value.round())),
                    ),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              IconButton(
                tooltip: 'Shuffle',
                constraints: const BoxConstraints.tightFor(width: 32, height: 34),
                padding: EdgeInsets.zero,
                onPressed: player.toggleShuffle,
                icon: Icon(
                  Icons.shuffle_rounded,
                  size: 18,
                  color: player.shuffle ? context.pInk : context.pMuted,
                ),
              ),
              IconButton(
                tooltip: 'Back 10 seconds',
                constraints: const BoxConstraints.tightFor(width: 32, height: 34),
                padding: EdgeInsets.zero,
                onPressed: live ? null : () => unawaited(player.skipBy(-10)),
                icon: Icon(
                  Icons.replay_10_rounded,
                  size: 20,
                  color: live ? context.pLine : context.pInk,
                ),
              ),
              IconButton(
                tooltip: 'Previous',
                constraints: const BoxConstraints.tightFor(width: 32, height: 34),
                padding: EdgeInsets.zero,
                onPressed: () => unawaited(player.previous()),
                icon: Icon(Icons.skip_previous_rounded, size: 23, color: context.pInk),
              ),
              IconButton(
                tooltip: playing ? 'Pause' : 'Play',
                constraints: const BoxConstraints.tightFor(width: 40, height: 38),
                padding: EdgeInsets.zero,
                onPressed: () => unawaited(player.togglePlayPause()),
                icon: Icon(
                  playing ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded,
                  size: 38,
                  color: context.pInk,
                ),
              ),
              IconButton(
                tooltip: 'Next',
                constraints: const BoxConstraints.tightFor(width: 32, height: 34),
                padding: EdgeInsets.zero,
                onPressed: () => unawaited(player.next()),
                icon: Icon(Icons.skip_next_rounded, size: 23, color: context.pInk),
              ),
              IconButton(
                tooltip: 'Forward 10 seconds',
                constraints: const BoxConstraints.tightFor(width: 32, height: 34),
                padding: EdgeInsets.zero,
                onPressed: live ? null : () => unawaited(player.skipBy(10)),
                icon: Icon(
                  Icons.forward_10_rounded,
                  size: 20,
                  color: live ? context.pLine : context.pInk,
                ),
              ),
              IconButton(
                tooltip: 'Repeat',
                constraints: const BoxConstraints.tightFor(width: 32, height: 34),
                padding: EdgeInsets.zero,
                onPressed: player.toggleRepeat,
                icon: Icon(
                  player.repeatMode == RepeatMode.one
                      ? Icons.repeat_one_rounded
                      : Icons.repeat_rounded,
                  size: 18,
                  color: player.repeatMode == RepeatMode.off ? context.pMuted : context.pInk,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          V8PillButton(
            label: 'Save to Music/Pimpo',
            icon: Icons.download_outlined,
            color: context.pMuted,
            filled: saved,
            height: 30,
            fontSize: 9.5,
            expand: true,
            onTap: () => unawaited(_saveCurrentTrack(track)),
          ),
        ],
      ),
    );
  }

  Widget _tabSwitcher(BuildContext context) {
    return Row(
      children: <Widget>[
        for (int i = 0; i < _tabs.length; i++) ...<Widget>[
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _setTab(i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOut,
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _tab == i ? context.pInk : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: context.pLine, width: 1),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    _tabs[i],
                    maxLines: 1,
                    style: context.pMono(
                      size: 9.5,
                      weight: FontWeight.w800,
                      color: _tab == i ? context.pBg : context.pMuted,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (i != _tabs.length - 1) const SizedBox(width: 6),
        ],
      ],
    );
  }

  Widget _genreChipBar(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Row(
        children: <Widget>[
          for (int i = 0; i < _filters.length; i++) ...<Widget>[
            GestureDetector(
              onTap: () => _selectFilter(_filters[i]),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: _filter == _filters[i] ? context.pInk : context.pCard,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: _filter == _filters[i] ? context.pInk : context.pLine,
                    width: 1,
                  ),
                ),
                child: Text(
                  _filters[i],
                  style: context.pMono(
                    size: 9.5,
                    weight: FontWeight.w800,
                    color: _filter == _filters[i] ? context.pBg : context.pMuted,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
          ],
          _previewChip(context),
        ],
      ),
    );
  }

  Widget _previewChip(BuildContext context) {
    return V8PillButton(
      label: 'Include 30s',
      icon: Icons.timer_outlined,
      color: _includePreviews ? PimpoColors.marigold : context.pMuted,
      filled: _includePreviews,
      height: 28,
      fontSize: 9,
      onTap: _togglePreviews,
    );
  }

  Widget _searchBar(BuildContext context) {
    return TextField(
      controller: _search,
      textInputAction: TextInputAction.search,
      onSubmitted: (String value) => unawaited(_runSearch(value)),
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        hintText: 'Search full-length songs, artists, live radio...',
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
    required List<MusicTrack> queueList,
    String? badgeOverride,
  }) {
    final DownloadService downloads = DownloadService.instance;
    final bool isSaved =
        badgeOverride == 'SAVED' ||
        downloads.isDownloaded(track.id) ||
        ChillPlayerService.isSavedTrack(track);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: _ChillTrackTile(
        track: track,
        active: player.current?.id == track.id,
        playing: player.playing,
        decoration: _chillCard(context, active: player.current?.id == track.id),
        badgeOverride: badgeOverride,
        saved: isSaved,
        downloading: downloads.isDownloading(track.id),
        downloadProgress: downloads.progressFor(track.id),
        onTap: () => unawaited(_playFromList(queueList, track)),
        onOpenFull: () => unawaited(openFullSongForTrack(track)),
        onDownload: track.downloadable
            ? () => unawaited(_downloadTrack(track))
            : null,
        onMenu: () => unawaited(_showTrackMenu(track)),
      ),
    );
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

  Widget _discoverTab(BuildContext context, MusicPlayerService player) {
    final List<MusicTrack> list = _discover;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
      children: <Widget>[
        _genreChipBar(context),
        const SizedBox(height: 10),
        if (_loadingDiscover)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 22),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          )
        else if (_discoverError != null && list.isEmpty)
          _errorCard(context, _discoverError!, _loadDiscover)
        else if (list.isEmpty)
          V8EmptyHint(
            icon: Icons.music_off_rounded,
            title: _filter == 'Radio'
                ? 'No live stations right now'
                : 'Nothing in $_filter yet',
            message: 'Pick another genre or try the Search tab.',
          )
        else ...<Widget>[
          if (_discoverError != null) ...<Widget>[
            _errorCard(context, _discoverError!, _loadDiscover),
            const SizedBox(height: 8),
          ],
          if (list.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(2, 0, 2, 8),
              child: Row(
                children: <Widget>[
                  Icon(
                    _filter == 'Radio'
                        ? Icons.radio_rounded
                        : Icons.graphic_eq_rounded,
                    size: 15,
                    color: _filter == 'Radio'
                        ? PimpoColors.vermilion
                        : PimpoColors.mint,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _filter == 'Radio'
                          ? 'LIVE STATIONS'
                          : 'FULL-LENGTH DISCOVER · ${_filter.toUpperCase()}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.pMono(
                        size: 9,
                        weight: FontWeight.w900,
                        color: context.pMuted,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                  Text(
                    '${list.length}',
                    style: context.pMono(
                      size: 9,
                      weight: FontWeight.w800,
                      color: context.pMuted,
                    ),
                  ),
                ],
              ),
            ),
          for (final MusicTrack track in list)
            _trackTile(context, track, player, queueList: list),
        ],
      ],
    );
  }

  Widget _searchTab(BuildContext context, MusicPlayerService player) {
    final bool searching = _query.trim().isNotEmpty;
    final List<MusicTrack> list = _searchResults;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
      children: <Widget>[
        _searchBar(context),
        const SizedBox(height: 8),
        Row(
          children: <Widget>[
            _previewChip(context),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _includePreviews
                    ? 'Full-length first, 30s previews included'
                    : 'Full-length songs, live stations, saved & device',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.pMono(
                  size: 8.5,
                  color: context.pMuted,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (!searching)
          V8EmptyHint(
            icon: Icons.search_rounded,
            title: 'Search full-length music',
            message:
                'Songs, artists, live stations, saved Music/Pimpo and on-device audio. 30s previews stay off unless included.',
          )
        else if (_loadingSearch)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 22),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          )
        else if (_searchError != null && list.isEmpty)
          _errorCard(context, _searchError!, () => _runSearch(_query))
        else if (list.isEmpty)
          V8EmptyHint(
            icon: Icons.music_off_rounded,
            title: 'No songs found',
            message: 'Try a different spelling or another genre filter.',
          )
        else ...<Widget>[
          if (_searchError != null) ...<Widget>[
            _errorCard(context, _searchError!, () => _runSearch(_query)),
            const SizedBox(height: 8),
          ],
          V1SaveSearchButton(
            controller: widget.controller,
            tracks: list,
            query: _query,
          ),
          const SizedBox(height: 8),
          for (final MusicTrack track in list)
            _trackTile(context, track, player, queueList: list),
        ],
      ],
    );
  }

  Widget _downloadsDeviceTab(
    BuildContext context,
    MusicPlayerService player,
  ) {
    final List<MusicTrack> downloads = _filterTracks(
      DownloadService.instance.tracks,
    );
    final List<MusicTrack> device = _deviceVisible(downloads);
    final List<MusicTrack> visible = <MusicTrack>[...downloads, ...device];
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
      children: <Widget>[
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          child: Row(
            children: <Widget>[
              V8PillButton(
                label: 'Refresh Saved',
                icon: Icons.refresh_rounded,
                color: PimpoColors.mint,
                height: 30,
                fontSize: 9.5,
                onTap: () => unawaited(DownloadService.instance.refresh()),
              ),
              const SizedBox(width: 6),
              V8PillButton(
                label: 'Rescan Device',
                icon: Icons.phone_android_rounded,
                color: PimpoColors.cobalt,
                filled: true,
                height: 30,
                fontSize: 9.5,
                onTap: () => unawaited(_loadDeviceAudio()),
              ),
              const SizedBox(width: 6),
              V8PillButton(
                label: 'Upload MP3',
                icon: Icons.upload_file_rounded,
                color: PimpoColors.cobalt,
                height: 30,
                fontSize: 9.5,
                onTap: () => unawaited(_uploadVaultMp3()),
              ),
              const SizedBox(width: 6),
              V8PillButton(
                label: 'Add File',
                icon: Icons.add_rounded,
                color: PimpoColors.violet,
                height: 30,
                fontSize: 9.5,
                onTap: () => unawaited(_pickDeviceAudio()),
              ),
              if (downloads.isNotEmpty) ...<Widget>[
                const SizedBox(width: 6),
                V8PillButton(
                  label: 'Clear All',
                  icon: Icons.delete_sweep_rounded,
                  color: PimpoColors.coral,
                  height: 30,
                  fontSize: 9.5,
                  onTap: () => unawaited(_clearDownloads()),
                ),
              ],
            ],
          ),
        ),
        if (visible.isNotEmpty) ...<Widget>[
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
                  onTap: () => unawaited(
                    _playFromList(visible, visible.first),
                  ),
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
                  onTap: () =>
                      unawaited(_playCollection(visible, shuffle: true)),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        _sectionLabel(
          context,
          icon: Icons.download_done_rounded,
          label: 'SAVED · MUSIC/PIMPO',
          count: downloads.length,
          color: PimpoColors.mint,
        ),
        const SizedBox(height: 8),
        if (downloads.isEmpty)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: _chillCard(context, radius: 14),
            child: Text(
              'No saved downloads yet. Tap the download icon on any FULL track to save it to Music/Pimpo.',
              style: context.pStyle(
                size: 10.5,
                color: context.pMuted,
                height: 1.35,
              ),
            ),
          )
        else
          for (final MusicTrack track in downloads)
            _trackTile(
              context,
              track,
              player,
              queueList: visible,
              badgeOverride: 'SAVED',
            ),
        const SizedBox(height: 12),
        _sectionLabel(
          context,
          icon: Icons.phone_android_rounded,
          label: 'ON DEVICE',
          count: device.length,
          color: PimpoColors.cobalt,
        ),
        const SizedBox(height: 8),
        if (_loadingDevice)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 18),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          )
        else if (device.isEmpty)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: _chillCard(context, radius: 14),
            child: Text(
              _deviceScanDone
                  ? 'No on-device audio found yet. Allow music access, rescan, or add a file.'
                  : 'Scanning your device for music...',
              style: context.pStyle(
                size: 10.5,
                color: context.pMuted,
                height: 1.35,
              ),
            ),
          )
        else
          for (final MusicTrack track in device)
            _trackTile(context, track, player, queueList: visible),
      ],
    );
  }

  Widget _sectionLabel(
    BuildContext context, {
    required IconData icon,
    required String label,
    required int count,
    required Color color,
  }) {
    return Row(
      children: <Widget>[
        Icon(icon, size: 15, color: color),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.pMono(
              size: 9,
              weight: FontWeight.w900,
              color: context.pMuted,
              letterSpacing: 0.7,
            ),
          ),
        ),
        Text(
          '$count',
          style: context.pMono(
            size: 9,
            weight: FontWeight.w800,
            color: context.pMuted,
          ),
        ),
      ],
    );
  }

  Widget _roomsTab(BuildContext context) {
    final List<UserProfile> online = _onlineListeners(widget.controller);
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
      children: <Widget>[
        V1ChillPills(controller: widget.controller),
        const SizedBox(height: 12),
        Row(
          children: <Widget>[
            Expanded(
              child: V8PillButton(
                label: 'Live Rooms',
                icon: Icons.podcasts_rounded,
                color: PimpoColors.cobalt,
                filled: true,
                height: 34,
                fontSize: 10,
                expand: true,
                onTap: () =>
                    unawaited(showChillRoomsSheet(context, widget.controller)),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: V8PillButton(
                label: 'Shared Playlists',
                icon: Icons.queue_music_rounded,
                color: PimpoColors.violet,
                height: 34,
                fontSize: 10,
                expand: true,
                onTap: () => unawaited(
                  showSharedPlaylistsSheet(context, widget.controller),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: <Widget>[
            const Icon(
              Icons.graphic_eq_rounded,
              size: 15,
              color: PimpoColors.mint,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'ONLINE & LISTENING NOW',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.pMono(
                  size: 9.5,
                  weight: FontWeight.w900,
                  color: context.pMuted,
                  letterSpacing: 0.7,
                ),
              ),
            ),
            Text(
              '${online.length} live',
              style: context.pMono(
                size: 9,
                weight: FontWeight.w700,
                color: PimpoColors.mint,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (online.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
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
          'CHILL',
          style: context.pMono(
            size: 13,
            weight: FontWeight.w900,
            color: context.pInk,
            letterSpacing: 1.0,
          ),
        ),
        actions: <Widget>[
          ListenableBuilder(
            listenable: player,
            builder: (BuildContext context, Widget? _) {
              if (player.current == null) return const SizedBox.shrink();
              return IconButton(
                tooltip: 'Now Playing',
                onPressed: _openNowPlaying,
                icon: const Icon(Icons.open_in_full_rounded, size: 19),
              );
            },
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge(<Listenable>[
          player,
          widget.controller,
          DownloadService.instance,
        ]),
        builder: (BuildContext context, Widget? _) {
          final Widget body = switch (_tab) {
            0 => _discoverTab(context, player),
            1 => _searchTab(context, player),
            2 => _downloadsDeviceTab(context, player),
            _ => _roomsTab(context),
          };
          return Column(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: _tabSwitcher(context),
              ),
              const SizedBox(height: 4),
              if (player.current != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  child: _nowPlayingCard(context, player),
                ),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 240),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (Widget child, Animation<double> animation) {
                    final bool incoming =
                        animation.status != AnimationStatus.reverse;
                    final Offset begin = incoming
                        ? const Offset(0.05, 0)
                        : const Offset(-0.04, 0);
                    return FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: begin,
                          end: Offset.zero,
                        ).animate(animation),
                        child: child,
                      ),
                    );
                  },
                  layoutBuilder:
                      (Widget? currentChild, List<Widget> previousChildren) {
                        return Stack(
                          alignment: Alignment.topCenter,
                          children: <Widget>[
                            ...previousChildren,
                            if (currentChild != null) currentChild,
                          ],
                        );
                      },
                  child: KeyedSubtree(
                    key: ValueKey<int>(_tab),
                    child: body,
                  ),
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
                                ? const Color(0xFF14161A)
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
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.75), width: 1),
      ),
      child: Text(
        label,
        maxLines: 1,
        style: context.pMono(size: 7.2, weight: FontWeight.w800, color: color),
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
    required this.onOpenFull,
    required this.onMenu,
    this.onDownload,
    this.badgeOverride,
    this.saved = false,
    this.downloading = false,
    this.downloadProgress = 0,
  });

  final MusicTrack track;
  final bool active;
  final bool playing;
  final BoxDecoration decoration;
  final VoidCallback onTap;
  final VoidCallback onOpenFull;
  final VoidCallback onMenu;
  final VoidCallback? onDownload;
  final String? badgeOverride;
  final bool saved;
  final bool downloading;
  final double downloadProgress;

  String get _badgeLabel {
    final String override = (badgeOverride ?? '').trim();
    if (override.isNotEmpty) {
      switch (override) {
        case 'Downloads':
        case 'Archive':
        case 'Downloaded':
          return 'SAVED';
        case 'My Phone':
        case 'On Device':
          return 'ON DEVICE';
        case 'Preview':
        case '30s Preview':
          return '30s';
        case 'Full Track':
        case 'Full Song':
          return 'FULL';
        case 'Live Radio':
          return 'LIVE';
        case 'VAULT':
        case 'Vault':
          return 'VAULT';
        default:
          return override;
      }
    }
    return ChillPlayerService.badgeLabel(track);
  }

  Color _badgeColor() {
    switch (_badgeLabel) {
      case 'FULL':
        return PimpoColors.cobalt;
      case 'LIVE':
        return PimpoColors.vermilion;
      case '30s':
        return PimpoColors.marigold;
      case 'VAULT':
        return PimpoColors.violet;
      case 'ON DEVICE':
      case 'SAVED':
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
    final Color activeColor = isLive ? PimpoColors.vermilion : PimpoColors.mint;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 2, 8),
          decoration: decoration,
          child: Row(
            children: <Widget>[
              Hero(
                tag: 'track_art_${track.id}',
                child: TrackCoverArt(
                  url: track.artworkUrl,
                  title: track.title,
                  size: 48,
                  radius: 12,
                  isRadio: isLive,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.pStyle(
                              size: 12,
                              weight: FontWeight.w800,
                            ),
                          ),
                        ),
                        if (active) ...<Widget>[
                          const SizedBox(width: 4),
                          AudioEqualizerBars(
                            playing: playing,
                            color: activeColor,
                            height: 13,
                            barWidth: 2.5,
                          ),
                        ],
                      ],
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
                          const SizedBox(width: 4),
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
              if (isPreview)
                Padding(
                  padding: const EdgeInsets.only(left: 2),
                  child: V8PillButton(
                    label: 'Open Full',
                    icon: Icons.open_in_new_rounded,
                    color: PimpoColors.marigold,
                    filled: true,
                    height: 26,
                    fontSize: 8,
                    onTap: onOpenFull,
                  ),
                )
              else if (saved)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 5),
                  child: Tooltip(
                    message: 'Saved in Music/Pimpo',
                    child: Icon(
                      Icons.check_circle_rounded,
                      size: 20,
                      color: PimpoColors.mint,
                    ),
                  ),
                )
              else if (downloading)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      value: downloadProgress > 0 ? downloadProgress : null,
                      strokeWidth: 2,
                      color: PimpoColors.mint,
                    ),
                  ),
                )
              else if (onDownload != null)
                IconButton(
                  tooltip: 'Save to Music/Pimpo',
                  constraints: const BoxConstraints.tightFor(
                    width: 32,
                    height: 36,
                  ),
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                  iconSize: 20,
                  color: context.pMuted,
                  onPressed: onDownload,
                  icon: const Icon(Icons.download_rounded),
                ),
              IconButton(
                tooltip: 'More',
                constraints: const BoxConstraints.tightFor(
                  width: 30,
                  height: 36,
                ),
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
                iconSize: 19,
                color: context.pMuted,
                onPressed: onMenu,
                icon: const Icon(Icons.more_vert_rounded),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
