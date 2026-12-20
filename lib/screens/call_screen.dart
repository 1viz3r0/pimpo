import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../core/call_service.dart';

/// Sleek dark 1-to-1 call screen: remote/local video, audio avatar pulse,
/// live timer and Mute / Speaker / Flip Camera / End Call controls.
class CallScreen extends StatefulWidget {
  const CallScreen({super.key, this.service});

  final CallService? service;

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
  static const Color _card = Color(0xFF121216);
  static const Color _line = Color(0xFF24242C);
  static const Color _vermilion = Color(0xFFF43F5E);
  static const Color _mint = Color(0xFF22C55E);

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
    super.dispose();
  }

  void _onCall() {
    if (!mounted) return;
    if (_service.phase == CallPhase.ended && !_popping && !_ending) {
      _popping = true;
      Future<void>.delayed(const Duration(milliseconds: 700), () {
        if (mounted) Navigator.of(context).maybePop();
      });
    }
    setState(() {});
  }

  Future<void> _hangUp() async {
    if (_ending) return;
    _ending = true;
    _popping = true;
    await _service.endCall();
    if (mounted) Navigator.of(context).maybePop();
  }

  String _fmt(Duration d) {
    final int minutes = d.inMinutes;
    final int seconds = d.inSeconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  String _initials(String name) {
    final List<String> parts = name
        .trim()
        .replaceAll('@', '')
        .split(RegExp(r'\s+'))
        .where((String p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'P';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1)).toUpperCase();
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
        return _fmt(_service.elapsed);
      case CallPhase.ended:
        return 'Call ended';
      case CallPhase.idle:
        return _service.isVideo ? 'Video call' : 'Audio call';
    }
  }

  String get _name {
    final String raw = _service.peerName.trim();
    return raw.isEmpty ? 'Pimpo call' : raw;
  }

  @override
  Widget build(BuildContext context) {
    final bool showRemoteVideo =
        _service.isVideo && _service.hasRemoteVideo && _service.phase == CallPhase.active;
    final bool showLocalPreview = _service.isVideo && _service.hasLocalVideo;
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
                _service.remoteRenderer,
                objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
              )
            else
              _AudioBackdrop(
                initials: _initials(_name),
                pulse: _pulse,
                video: _service.isVideo,
              ),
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
                                _service.isVideo ? 'PIMPO VIDEO' : 'PIMPO AUDIO',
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
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.45),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: _line),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Icon(Icons.lock_rounded, size: 12, color: _mint),
                              SizedBox(width: 5),
                              Text(
                                'DTLS-SRTP',
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.8,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Stack(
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
                                    _name,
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
                                  _name,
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
                                _service.localRenderer,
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
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 22),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(10, 14, 10, 12),
                      decoration: BoxDecoration(
                        color: _card.withValues(alpha: 0.88),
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
          ],
        ),
      ),
    );
  }
}

class _AudioBackdrop extends StatelessWidget {
  const _AudioBackdrop({
    required this.initials,
    required this.pulse,
    required this.video,
  });

  final String initials;
  final Animation<double> pulse;
  final bool video;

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
                    child: video
                        ? const Icon(Icons.videocam_rounded, size: 48, color: Colors.white70)
                        : Text(
                            initials,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 42,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -1,
                            ),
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
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: danger ? 58 : 50,
              height: danger ? 58 : 50,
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
              child: Icon(icon, size: danger ? 28 : 23, color: fg),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              style: TextStyle(
                color: danger ? const Color(0xFFFFD5DC) : Colors.white70,
                fontSize: 9.5,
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
