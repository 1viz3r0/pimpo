import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../core/app_state.dart';
import '../core/call_service.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../features/v1_pack/comms_pack.dart';

/// Dark multi-party call screen: responsive video tiles, avatar/audio pulse,
/// live timer and Mute / Speaker / Flip / Add Person / End controls.
class CallScreen extends StatefulWidget {
  const CallScreen({super.key, this.service, this.controller});

  final CallService? service;
  final PimpoController? controller;

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> with SingleTickerProviderStateMixin {
  late final CallService _service;
  late final AnimationController _pulse;
  Timer? _timer;
  bool _popping = false;
  bool _ending = false;

  static const Color _bg = Color(0xFF070709);
  static const Color _card = PimpoColors.cardDark;
  static const Color _line = PimpoColors.borderDark;
  static const Color _vermilion = PimpoColors.vermilion;
  static const Color _mint = PimpoColors.mint;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? CallService.instance;
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
    _service.addListener(_onCall);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _service.removeListener(_onCall);
    _pulse.dispose();
    if (!_ending && _service.inCall) {
      unawaited(_service.endCall());
    }
    super.dispose();
  }

  void _popCallScreen() {
    if (_popping || !mounted) return;
    _popping = true;
    final NavigatorState nav = Navigator.of(context, rootNavigator: true);
    if (!nav.canPop()) return;
    Future<void>.microtask(() {
      if (mounted && nav.canPop()) nav.pop();
    });
  }

  void _onCall() {
    if (!mounted) return;
    if ((_service.phase == CallPhase.ended || _service.phase == CallPhase.idle) &&
        !_popping &&
        !_ending) {
      _popCallScreen();
    }
    setState(() {});
  }

  Future<void> _hangUp() async {
    if (_ending) return;
    _ending = true;
    // Pop the UI first, then run the fully-guarded teardown without blocking.
    _popCallScreen();
    unawaited(_service.endCall());
  }

  String _fmt(Duration d) {
    final int minutes = d.inMinutes;
    final int seconds = d.inSeconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  String? get _primaryId {
    final List<String> ids = _service.remotePeerIds;
    if (ids.isNotEmpty) return ids.first;
    return _service.peerId;
  }

  String _avatarUrlFor(String? id) {
    if (id == null || id.isEmpty) return '';
    return widget.controller?.profiles[id]?.avatarUrl ?? '';
  }

  String get _displayName {
    final List<String> ids = _service.remotePeerIds;
    if (ids.length > 1) return 'Group call · ${ids.length + 1} people';
    final String? id = _primaryId;
    final String raw = id == null ? _service.peerName.trim() : _service.peerNameFor(id).trim();
    return raw.isEmpty ? 'Pimpo call' : raw;
  }

  String get _statusText {
    switch (_service.phase) {
      case CallPhase.outgoing:
        return 'Ringing…';
      case CallPhase.incoming:
        return 'Incoming call';
      case CallPhase.connecting:
        return 'Connecting…';
      case CallPhase.active:
        return 'Connected ${_fmt(_service.elapsed)}';
      case CallPhase.ended:
        return 'Call ended';
      case CallPhase.idle:
        return _service.isVideo ? 'Video call' : 'Audio call';
    }
  }

  Future<void> _openAddPeople() async {
    final PimpoController? controller = widget.controller;
    if (controller == null) {
      showPimpoToast(context, 'Friends list is unavailable.', coral: true);
      return;
    }
    final String me = controller.selfId;
    final Set<String> inCall = <String>{..._service.remotePeerIds};
    final String? primary = _service.peerId;
    if (primary != null && primary.isNotEmpty) inCall.add(primary);
    final List<UserProfile> candidates = controller.friends
        .where((UserProfile p) => p.id.isNotEmpty && p.id != me && !inCall.contains(p.id))
        .toList();
    if (candidates.isEmpty) {
      showPimpoToast(context, 'No connected friends are available to add right now.');
      return;
    }
    final Set<String> selected = <String>{};
    final List<UserProfile>? picked = await showModalBottomSheet<List<UserProfile>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) {
        return StatefulBuilder(
          builder: (BuildContext sheetContext, StateSetter setSheetState) {
            return SafeArea(
              top: false,
              child: Container(
                margin: const EdgeInsets.all(12),
                constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.74),
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: PimpoColors.cardDark,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: PimpoColors.borderDark),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const SizedBox(height: 10),
                    Container(
                      width: 42,
                      height: 4,
                      decoration: BoxDecoration(
                        color: PimpoColors.borderDark,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
                      child: Row(
                        children: <Widget>[
                          const Icon(Icons.group_add_rounded, size: 20, color: PimpoColors.cobalt),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Add People',
                              style: Theme.of(sheetContext).textTheme.titleMedium?.copyWith(
                                    color: PimpoColors.textDark,
                                    fontWeight: FontWeight.w800,
                                  ),
                            ),
                          ),
                          Text(
                            '${candidates.length} AVAILABLE',
                            style: const TextStyle(
                              color: Colors.white54,
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.9,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                        itemCount: candidates.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 7),
                        itemBuilder: (BuildContext context, int index) {
                          final UserProfile friend = candidates[index];
                          final bool checked = selected.contains(friend.id);
                          final String handle =
                              friend.handle.trim().isEmpty ? '' : '@${friend.handle.trim()}';
                          return Material(
                            color: checked ? const Color(0xFF1D2A3D) : const Color(0xFF1A1A20),
                            borderRadius: BorderRadius.circular(16),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: () {
                                setSheetState(() {
                                  if (checked) {
                                    selected.remove(friend.id);
                                  } else {
                                    selected.add(friend.id);
                                  }
                                });
                              },
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(8, 8, 10, 8),
                                child: Row(
                                  children: <Widget>[
                                    Checkbox(
                                      value: checked,
                                      activeColor: PimpoColors.cobalt,
                                      onChanged: (bool? value) {
                                        setSheetState(() {
                                          if (value == true) {
                                            selected.add(friend.id);
                                          } else {
                                            selected.remove(friend.id);
                                          }
                                        });
                                      },
                                    ),
                                    AvatarCircle(
                                      name: friend.displayName,
                                      size: 40,
                                      imageUrl: friend.avatarUrl,
                                      cacheKey: friend.id,
                                    ),
                                    const SizedBox(width: 9),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: <Widget>[
                                          Text(
                                            friend.displayName.trim().isEmpty
                                                ? 'Pimpo user'
                                                : friend.displayName.trim(),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          if (handle.isNotEmpty)
                                            Text(
                                              handle,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: Colors.white54,
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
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
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                      child: SizedBox(
                        width: double.infinity,
                        height: 44,
                        child: FilledButton.icon(
                          onPressed: selected.isEmpty
                              ? null
                              : () {
                                  final List<UserProfile> chosen = candidates
                                      .where((UserProfile p) => selected.contains(p.id))
                                      .toList();
                                  Navigator.of(sheetContext).pop(chosen);
                                },
                          icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                          label: Text(
                            selected.isEmpty
                                ? 'Select friends to add'
                                : 'Add ${selected.length} to Call',
                            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    final List<CallTarget> targets = picked
        .map((UserProfile p) => CallTarget(
              id: p.id,
              name: p.displayName.trim().isEmpty ? 'Pimpo user' : p.displayName.trim(),
            ))
        .toList();
    final int added = await _service.addParticipants(targets);
    if (!mounted) return;
    showPimpoToast(
      context,
      added > 0
          ? 'Adding $added ${added == 1 ? 'person' : 'people'} to the call…'
          : (_service.lastError ?? 'Could not add anyone.'),
      coral: added == 0,
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<String> ids = _service.remotePeerIds;
    final bool showGrid = ids.length >= 2;
    final String? primaryId = _primaryId;
    final RTCVideoRenderer? primaryRenderer =
        primaryId == null ? null : _service.remoteRendererFor(primaryId);
    final bool showRemoteVideo = !showGrid &&
        _service.isVideo &&
        primaryId != null &&
        _service.hasRemoteVideoFor(primaryId) &&
        _service.phase == CallPhase.active &&
        primaryRenderer != null;
    final RTCVideoRenderer? localRenderer = _service.localRenderer;
    final bool showLocalPreview =
        !showGrid && _service.isVideo && _service.hasLocalVideo && localRenderer != null;
    final bool canAdd = widget.controller != null &&
        (_service.phase == CallPhase.active || _service.phase == CallPhase.connecting);
    final int callCount = ids.isEmpty ? 1 : ids.length + 1;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (!didPop) unawaited(_hangUp());
      },
      child: Scaffold(
        backgroundColor: _bg,
        body: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            if (showRemoteVideo)
              RTCVideoView(
                primaryRenderer,
                objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
              )
            else if (!showGrid)
              _AudioBackdrop(
                name: _displayName,
                imageUrl: _avatarUrlFor(primaryId),
                cacheKey: primaryId ?? '',
                pulse: _pulse,
              ),
            if (!showGrid)
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: <Color>[
                      Colors.black.withValues(alpha: 0.72),
                      Colors.black.withValues(alpha: showRemoteVideo ? 0.05 : 0.25),
                      Colors.black.withValues(alpha: 0.86),
                    ],
                    stops: const <double>[0.0, 0.46, 1.0],
                  ),
                ),
              ),
            SafeArea(
              child: Column(
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                    child: Row(
                      children: <Widget>[
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.45),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: _line),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: _service.phase == CallPhase.active ? _mint : _vermilion,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                callCount > 2
                                    ? 'PIMPO GROUP · $callCount'
                                    : (_service.isVideo ? 'PIMPO VIDEO' : 'PIMPO AUDIO'),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1.1,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Spacer(),
                        if (canAdd) ...<Widget>[
                          Material(
                            color: Colors.transparent,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(999),
                              onTap: () => unawaited(_openAddPeople()),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  color: PimpoColors.cobalt,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(color: Colors.white24),
                                  boxShadow: <BoxShadow>[
                                    BoxShadow(
                                      color: PimpoColors.cobalt.withValues(alpha: 0.35),
                                      blurRadius: 12,
                                      offset: const Offset(0, 4),
                                    ),
                                  ],
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    Icon(Icons.person_add_alt_1_rounded, size: 14, color: Colors.white),
                                    SizedBox(width: 4),
                                    Text(
                                      'Add People',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: 0.4,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.45),
                            shape: BoxShape.circle,
                            border: Border.all(color: _line),
                          ),
                          child: const Icon(Icons.lock_rounded, size: 12, color: _mint),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: showGrid
                        ? _buildGrid(context, ids, localRenderer)
                        : Stack(
                            children: <Widget>[
                              if (!showRemoteVideo)
                                Align(
                                  alignment: Alignment.center,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 28),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: <Widget>[
                                        Text(
                                          _displayName,
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 24,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: -0.4,
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: <Widget>[
                                            Icon(
                                              _service.isVideo
                                                  ? Icons.videocam_rounded
                                                  : Icons.call_rounded,
                                              size: 15,
                                              color: Colors.white70,
                                            ),
                                            const SizedBox(width: 6),
                                            Text(
                                              _statusText,
                                              style: TextStyle(
                                                color: _service.phase == CallPhase.active
                                                    ? Colors.white
                                                    : Colors.white70,
                                                fontSize: 13,
                                                fontWeight: FontWeight.w700,
                                                letterSpacing: 0.4,
                                              ),
                                            ),
                                          ],
                                        ),
                                        if (_service.lastError != null) ...<Widget>[
                                          const SizedBox(height: 10),
                                          Text(
                                            _service.lastError!,
                                            textAlign: TextAlign.center,
                                            style: const TextStyle(
                                              color: _vermilion,
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                )
                              else
                                Positioned(
                                  left: 16,
                                  right: 16,
                                  top: 10,
                                  child: Column(
                                    children: <Widget>[
                                      Text(
                                        _displayName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 18,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        _statusText,
                                        style: const TextStyle(
                                          color: Colors.white70,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              if (showLocalPreview)
                                Positioned(
                                  right: 14,
                                  top: showRemoteVideo ? 64 : 12,
                                  child: Container(
                                    width: 108,
                                    height: 150,
                                    clipBehavior: Clip.antiAlias,
                                    decoration: BoxDecoration(
                                      color: _card,
                                      borderRadius: BorderRadius.circular(18),
                                      border: Border.all(color: Colors.white24, width: 1.2),
                                      boxShadow: <BoxShadow>[
                                        BoxShadow(
                                          color: Colors.black.withValues(alpha: 0.45),
                                          blurRadius: 18,
                                          offset: const Offset(0, 8),
                                        ),
                                      ],
                                    ),
                                    child: RTCVideoView(
                                      localRenderer,
                                      mirror: _service.usingFrontCamera,
                                      objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                                    ),
                                  ),
                                ),
                              if (_service.phase == CallPhase.outgoing ||
                                  _service.phase == CallPhase.connecting)
                                const Align(
                                  alignment: Alignment.bottomCenter,
                                  child: Padding(
                                    padding: EdgeInsets.only(bottom: 18),
                                    child: SizedBox(
                                      width: 26,
                                      height: 26,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.2,
                                        color: Colors.white70,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                  ),
                  V1CallPackControls(service: _service),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(6, 13, 6, 11),
                      decoration: BoxDecoration(
                        color: _card.withValues(alpha: 0.90),
                        borderRadius: BorderRadius.circular(28),
                        border: Border.all(color: _line),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: <Widget>[
                          _CallControl(
                            icon: _service.muted ? Icons.mic_off_rounded : Icons.mic_rounded,
                            label: _service.muted ? 'Unmute' : 'Mute',
                            active: _service.muted,
                            onTap: _service.toggleMute,
                          ),
                          _CallControl(
                            icon: _service.speakerOn
                                ? Icons.volume_up_rounded
                                : Icons.volume_off_rounded,
                            label: 'Speaker',
                            active: _service.speakerOn,
                            onTap: () => unawaited(_service.toggleSpeaker()),
                          ),
                          if (_service.isVideo)
                            _CallControl(
                              icon: Icons.flip_camera_ios_rounded,
                              label: 'Flip',
                              active: false,
                              onTap: () => unawaited(_service.flipCamera()),
                            ),
                          if (canAdd)
                            _CallControl(
                              icon: Icons.person_add_alt_1_rounded,
                              label: 'Add People',
                              active: false,
                              onTap: () => unawaited(_openAddPeople()),
                            ),
                          _CallControl(
                            icon: Icons.call_end_rounded,
                            label: 'End',
                            danger: true,
                            onTap: () => unawaited(_hangUp()),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            V1CallFxOverlay(service: _service),
          ],
        ),
      ),
    );
  }

  Widget _buildGrid(
    BuildContext context,
    List<String> ids,
    RTCVideoRenderer? localRenderer,
  ) {
    final bool localHasVideo = _service.isVideo && _service.hasLocalVideo && localRenderer != null;
    final int count = ids.length + 1;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final int rows = (count / 2).ceil().clamp(1, 4);
        final double tileWidth = (constraints.maxWidth - 24 - 10) / 2;
        final double tileHeight = (constraints.maxHeight - 16 - (rows - 1) * 10) / rows;
        final double ratio = tileHeight <= 0 ? 0.8 : tileWidth / tileHeight;
        return GridView.builder(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          physics: const NeverScrollableScrollPhysics(),
          itemCount: count,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            childAspectRatio: ratio.clamp(0.45, 1.7),
          ),
          itemBuilder: (BuildContext context, int index) {
            if (index == count - 1) {
              final String selfAvatar = widget.controller?.myProfile?.avatarUrl ?? '';
              final String selfId = widget.controller?.selfId ?? 'self';
              return _GridTile(
                name: 'You',
                muted: _service.muted,
                isLocal: true,
                child: localHasVideo
                    ? RTCVideoView(
                        localRenderer,
                        mirror: _service.usingFrontCamera,
                        objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                      )
                    : _PulsingAvatar(
                        name: 'You',
                        imageUrl: selfAvatar,
                        cacheKey: selfId,
                        pulse: _pulse,
                      ),
              );
            }
            final String id = ids[index];
            final RTCVideoRenderer? renderer = _service.remoteRendererFor(id);
            final bool hasVideo = _service.hasRemoteVideoFor(id) &&
                _service.phase == CallPhase.active &&
                renderer != null;
            final bool connecting = _service.isPeerConnecting(id);
            return _GridTile(
              name: _service.peerNameFor(id),
              muted: _service.isPeerMuted(id),
              subtitle: connecting && !hasVideo ? 'Connecting…' : '',
              child: hasVideo
                  ? RTCVideoView(
                      renderer,
                      objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                    )
                  : _PulsingAvatar(
                      name: _service.peerNameFor(id),
                      imageUrl: _avatarUrlFor(id),
                      cacheKey: id,
                      pulse: _pulse,
                    ),
            );
          },
        );
      },
    );
  }
}

class _PulsingAvatar extends StatelessWidget {
  const _PulsingAvatar({
    required this.name,
    required this.imageUrl,
    required this.cacheKey,
    required this.pulse,
  });

  final String name;
  final String imageUrl;
  final String cacheKey;
  final Animation<double> pulse;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: AnimatedBuilder(
        animation: pulse,
        builder: (BuildContext context, Widget? child) {
          final double v = pulse.value;
          return Stack(
            alignment: Alignment.center,
            children: <Widget>[
              Container(
                width: 84 + v * 18,
                height: 84 + v * 18,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: PimpoColors.cobalt.withValues(alpha: 0.10 - v * 0.05),
                  border: Border.all(
                    color: PimpoColors.cobalt.withValues(alpha: 0.34 - v * 0.14),
                    width: 1.4,
                  ),
                ),
              ),
              child!,
            ],
          );
        },
        child: AvatarCircle(
          name: name,
          size: 64,
          imageUrl: imageUrl,
          cacheKey: cacheKey,
        ),
      ),
    );
  }
}

class _GridTile extends StatelessWidget {
  const _GridTile({
    required this.name,
    required this.muted,
    required this.child,
    this.subtitle = '',
    this.isLocal = false,
  });

  final String name;
  final bool muted;
  final Widget child;
  final String subtitle;
  final bool isLocal;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: PimpoColors.cardDark,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: PimpoColors.borderDark),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[Color(0xFF18181F), Color(0xFF0D0D11)],
              ),
            ),
            child: child,
          ),
          Positioned(
            left: 8,
            right: 8,
            bottom: 8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.58),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: Colors.white12),
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (subtitle.isNotEmpty)
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white60,
                              fontSize: 9,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 5),
                  Icon(
                    muted ? Icons.mic_off_rounded : Icons.mic_rounded,
                    size: 13,
                    color: muted ? PimpoColors.vermilion : PimpoColors.mint,
                  ),
                  if (muted && !isLocal) ...<Widget>[
                    const SizedBox(width: 3),
                    const Text(
                      'Muted',
                      style: TextStyle(
                        color: PimpoColors.vermilion,
                        fontSize: 8.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AudioBackdrop extends StatelessWidget {
  const _AudioBackdrop({
    required this.name,
    required this.imageUrl,
    required this.cacheKey,
    required this.pulse,
  });

  final String name;
  final String imageUrl;
  final String cacheKey;
  final Animation<double> pulse;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0, -0.15),
          radius: 1.05,
          colors: <Color>[
            Color(0xFF24141C),
            Color(0xFF101016),
            Color(0xFF070709),
          ],
          stops: <double>[0.0, 0.48, 1.0],
        ),
      ),
      child: Center(
        child: AnimatedBuilder(
          animation: pulse,
          builder: (BuildContext context, Widget? child) {
            final double v = pulse.value;
            return SizedBox(
              width: 230,
              height: 230,
              child: Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  Container(
                    width: 190 + v * 34,
                    height: 190 + v * 34,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0xFFF43F5E).withValues(alpha: 0.10 - v * 0.05),
                      border: Border.all(
                        color: const Color(0xFFF43F5E).withValues(alpha: 0.28 - v * 0.12),
                        width: 1.4,
                      ),
                    ),
                  ),
                  Container(
                    width: 132,
                    height: 132,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: <Color>[Color(0xFF2A2A34), Color(0xFF121218)],
                      ),
                      border: Border.all(color: Colors.white24, width: 2),
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: const Color(0xFFF43F5E).withValues(alpha: 0.25 + v * 0.18),
                          blurRadius: 34 + v * 20,
                          spreadRadius: 2,
                        ),
                      ],
                    ),
                    child: AvatarCircle(
                      name: name,
                      size: 118,
                      imageUrl: imageUrl,
                      cacheKey: cacheKey,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _CallControl extends StatelessWidget {
  const _CallControl({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.danger = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final Color bg = danger
        ? const Color(0xFFF43F5E)
        : (active ? Colors.white : const Color(0xFF1D1D25));
    final Color fg = danger
        ? Colors.white
        : (active ? const Color(0xFF0A0A0C) : Colors.white);
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: danger ? 54 : 48,
              height: danger ? 54 : 48,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: bg,
                shape: BoxShape.circle,
                border: Border.all(
                  color: danger ? Colors.white24 : const Color(0xFF2A2A34),
                ),
                boxShadow: danger
                    ? <BoxShadow>[
                        BoxShadow(
                          color: const Color(0xFFF43F5E).withValues(alpha: 0.35),
                          blurRadius: 18,
                          spreadRadius: 1,
                        ),
                      ]
                    : null,
              ),
              child: Icon(icon, size: danger ? 26 : 22, color: fg),
            ),
            const SizedBox(height: 5),
            Text(
              label,
              style: TextStyle(
                color: danger ? const Color(0xFFFFD5DC) : Colors.white70,
                fontSize: 9,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.3,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
