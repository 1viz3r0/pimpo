import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/chill_service.dart';
import '../core/music_player_service.dart';
import '../core/music_widgets.dart';
import '../core/theme.dart';
import '../core/v8_widgets.dart';
import '../core/widgets.dart';

/// v0.9.6 Chill Lounge: ad-free Audius MP3s + 24/7 Radio Browser/SomaFM.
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
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingTracks = false;
        _tracksError = error.toString();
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
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingRadio = false;
        _radioError = error.toString();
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

  @override
  Widget build(BuildContext context) {
    final MusicPlayerService player = MusicPlayerService.instance;
    return Scaffold(
      backgroundColor: context.pBg,
      appBar: AppBar(
        backgroundColor: context.pBg,
        surfaceTintColor: Colors.transparent,
        title: Text(
          'PIMPO // CHILL LOUNGE',
          style: context.pMono(size: 13, weight: FontWeight.w900, color: context.pInk, letterSpacing: 1.0),
        ),
      ),
      body: ListenableBuilder(
        listenable: player,
        builder: (BuildContext context, Widget? _) {
          final MusicTrack? current = player.current;
          return ListView(
            physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 28),
            children: <Widget>[
              Container(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                decoration: context.pZineCard(radius: 16),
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
                          Text('CHILL SECTION', style: context.pMono(size: 11, weight: FontWeight.w900, color: context.pInk, letterSpacing: 1.0)),
                          const SizedBox(height: 2),
                          Text(
                            'Ad-free online MP3s & 24/7 radio · zero uploads · zero ads',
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
                    padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF141418),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFF26262E)),
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          current.isRadio ? Icons.radio_rounded : Icons.graphic_eq_rounded,
                          size: 18,
                          color: current.isRadio ? const Color(0xFFF43F5E) : const Color(0xFF22C55E),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            current.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Color(0xFFEDEAE2), fontSize: 11.5, fontWeight: FontWeight.w800),
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          iconSize: 24,
                          color: const Color(0xFFEDEAE2),
                          onPressed: () => unawaited(player.togglePlayPause()),
                          icon: Icon(player.playing ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          iconSize: 22,
                          color: const Color(0xFFEDEAE2),
                          onPressed: () => unawaited(player.next()),
                          icon: const Icon(Icons.skip_next_rounded),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              V8SectionHeader(
                title: 'ON-DEMAND · AD-FREE MP3s',
                subtitle: 'Audius full 320kbps streams · zero uploads',
                accent: PimpoColors.cobalt,
                icon: Icons.library_music_rounded,
              ),
              TextField(
                controller: _search,
                textInputAction: TextInputAction.search,
                onSubmitted: _submitSearch,
                decoration: InputDecoration(
                  hintText: 'Search Audius tracks…',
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
                  V8PillButton(
                    label: 'Refresh',
                    icon: Icons.refresh_rounded,
                    color: PimpoColors.violet,
                    height: 34,
                    fontSize: 10.5,
                    onTap: () => unawaited(_loadTracks()),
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
                      onTap: () => unawaited(_play(track)),
                    ),
                  ),
              const SizedBox(height: 16),
              V8SectionHeader(
                title: '24/7 CHILL RADIO',
                subtitle: 'Working MP3 stations + instant SomaFM fallbacks',
                accent: PimpoColors.vermilion,
                icon: Icons.radio_rounded,
              ),
              if (_radioError != null) ...<Widget>[
                _errorCard(context, 'Live directory unavailable — fallback stations active.\n$_radioError', _loadRadio),
                const SizedBox(height: 8),
              ],
              for (final MusicTrack station in _stations)
                Padding(
                  padding: const EdgeInsets.only(bottom: 7),
                  child: _ChillTrackTile(
                    track: station,
                    active: current?.id == station.id,
                    playing: player.playing,
                    onTap: () => unawaited(_play(station)),
                  ),
                ),
              if (_loadingRadio)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2)),
                      const SizedBox(width: 8),
                      Text('Loading more stations…', style: context.pMono(size: 9, color: context.pMuted)),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _errorCard(BuildContext context, String message, Future<void> Function() retry) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: context.pZineCard(radius: 16),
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

class _ChillTrackTile extends StatelessWidget {
  const _ChillTrackTile({
    required this.track,
    required this.active,
    required this.playing,
    required this.onTap,
  });

  final MusicTrack track;
  final bool active;
  final bool playing;
  final VoidCallback onTap;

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
        padding: const EdgeInsets.fromLTRB(9, 8, 9, 8),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF1C1C22) : context.pCard,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: active
                ? (track.isRadio ? const Color(0xFFF43F5E) : PimpoColors.mint)
                : context.pLine,
            width: context.pDark ? 1 : 1.5,
          ),
        ),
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
            const SizedBox(width: 6),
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
            const SizedBox(width: 6),
            Icon(
              active && playing ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded,
              size: 26,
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
