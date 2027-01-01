import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';

import 'call_log.dart';
import 'mesh_models.dart' show newMeshId;
import 'supabase_service.dart';

enum CallPhase { idle, outgoing, incoming, connecting, active, ended }

/// Incoming call offer decoded from a `call_signals` row.
class IncomingCall {
  const IncomingCall({
    required this.callId,
    required this.callerId,
    required this.callerName,
    required this.callerHandle,
    required this.video,
    required this.offerSdp,
    required this.signalId,
    this.participants = const <String>[],
  });

  final String callId;
  final String callerId;
  final String callerName;
  final String callerHandle;
  final bool video;
  final String offerSdp;
  final String signalId;
  final List<String> participants;

  String get displayName {
    if (callerName.trim().isNotEmpty) return callerName.trim();
    if (callerHandle.trim().isNotEmpty) return '@${callerHandle.trim()}';
    return 'Pimpo user';
  }
}

/// A friend to dial into a group call.
class CallTarget {
  const CallTarget({required this.id, required this.name});

  final String id;
  final String name;
}

class RTCRtpConnectionEntry {
  const RTCRtpConnectionEntry(this.sender);
  final RTCRtpSender? sender;
}

/// v1.0.0 in-call FX: emoji reactions and generated soundboard clips shared
/// over the existing `call_signals` channel.
class CallFx {
  CallFx({
    required this.kind,
    this.emoji = '',
    this.label = '',
    this.wav,
    this.from = '',
  });

  CallFx.reaction(this.emoji, {this.from = ''})
      : kind = 'reaction',
        label = '',
        wav = null;

  CallFx.sound({required this.label, this.wav, this.from = ''})
      : kind = 'sound',
        emoji = '';

  final String kind;
  final String emoji;
  final String label;
  final Uint8List? wav;
  final String from;

  bool get isReaction => kind == 'reaction';

  Map<String, dynamic> toPayload() => <String, dynamic>{
        'kind': kind,
        if (emoji.isNotEmpty) 'emoji': emoji,
        if (label.isNotEmpty) 'label': label,
        if (wav != null && wav!.isNotEmpty) 'wav': base64Encode(wav!),
        if (from.isNotEmpty) 'name': from,
      };
}

/// $0-budget multi-party voice/video calling: WebRTC media + Google STUN +
/// Supabase Realtime signaling through the `call_signals` table. A single
/// `call_id` powers multiple peer connections (star topology from the adder)
/// and the UI switches to a responsive 2x2 grid with 2+ remote peers.
class CallService extends ChangeNotifier {
  CallService._();

  static final CallService instance = CallService._();

  static const List<Map<String, dynamic>> iceServers = <Map<String, dynamic>>[
    <String, dynamic>{'urls': 'stun:stun.l.google.com:19302'},
    <String, dynamic>{'urls': 'stun:stun1.l.google.com:19302'},
    <String, dynamic>{'urls': 'stun:stun2.l.google.com:19302'},
    <String, dynamic>{'urls': 'stun:stun.cloudflare.com:3478'},
  ];

  List<Map<String, dynamic>> _iceServers =
      List<Map<String, dynamic>>.from(iceServers);

  RTCVideoRenderer? _localRenderer;
  bool _renderersInitialized = false;
  AudioPlayer? _ringtonePlayer;
  int _ringtoneToken = 0;
  bool _ringing = false;
  final Map<String, RTCVideoRenderer> _remoteRenderers = <String, RTCVideoRenderer>{};

  String? _userId;
  String? _selfName;
  String? _selfHandle;
  bool _listening = false;

  MediaStream? _localStream;
  final Map<String, RTCPeerConnection> _peers = <String, RTCPeerConnection>{};
  final Map<RTCPeerConnection, RTCRtpSender?> _videoSenders = <RTCPeerConnection, RTCRtpSender?>{};
  final Map<String, MediaStream> _remoteStreams = <String, MediaStream>{};
  final StreamController<CallFx> _fxController = StreamController<CallFx>.broadcast();
  MediaStream? _screenStream;
  bool screenSharing = false;
  bool _mediaProjectionActive = false;
  final Map<String, List<RTCIceCandidate>> _pendingIce = <String, List<RTCIceCandidate>>{};
  final Map<String, bool> _remoteDescSet = <String, bool>{};
  final Map<String, String> _peerNames = <String, String>{};
  final Map<String, bool> _peerMuted = <String, bool>{};
  final List<String> _peerOrder = <String>[];
  final Set<String> _seenSignalIds = <String>{};
  final Set<String> _handledOfferIds = <String>{};
  Timer? _callTimer;
  bool _isEnding = false;
  String? _logCallId;
  DateTime? _logStartedAt;
  bool _logAnswered = false;
  bool _logFinalized = false;

  CallPhase phase = CallPhase.idle;
  String? callId;
  String? peerId;
  String peerName = '';
  bool isVideo = false;
  bool isCaller = false;
  bool muted = false;
  bool speakerOn = true;
  bool usingFrontCamera = true;
  DateTime? connectedAt;
  String? lastError;
  IncomingCall? pendingIncoming;

  void Function(IncomingCall call)? onIncomingCall;
  void Function(String callId)? onIncomingCancelled;
  bool Function(String userId)? isBlocked;
  void Function({
    required String callId,
    required String peerId,
    required String peerName,
    required bool video,
    required bool missed,
  })? onCallActivity;

  bool _isBlocked(String userId) {
    try {
      return isBlocked?.call(userId) ?? false;
    } catch (_) {
      return false;
    }
  }

  void _notifyCallActivity({
    required String callId,
    required String peerId,
    required String peerName,
    required bool video,
    required bool missed,
  }) {
    try {
      onCallActivity?.call(
        callId: callId,
        peerId: peerId,
        peerName: peerName,
        video: video,
        missed: missed,
      );
    } catch (_) {}
  }

  void _logCallPlaced({
    required String callId,
    required String peerId,
    required String peerName,
    required bool video,
  }) {
    final String media = video ? 'Video' : 'Audio';
    final String who = peerName.trim().isEmpty ? 'a neighbour' : peerName.trim();
    unawaited(
      SupabaseService.logActivity(
        eventType: 'call_placed',
        category: 'calls',
        summary: 'Placed $media call to $who',
        userId: _userId,
        handle: _selfHandle,
      ).catchError((Object _) {}),
    );
    _notifyCallActivity(
      callId: callId,
      peerId: peerId,
      peerName: peerName,
      video: video,
      missed: false,
    );
  }

  /// v0.9.12: loads optional TURN relay config from `public.app_config`
  /// (`key = 'webrtc_turn'`) and merges it with the free STUN servers.
  Future<void> refreshIceServers() async {
    final List<Map<String, dynamic>> merged =
        List<Map<String, dynamic>>.from(iceServers);
    try {
      final Map<String, dynamic>? cfg =
          await SupabaseService.fetchAppConfig('webrtc_turn');
      if (cfg != null) {
        final List<String> urls = <String>[];
        final Object? rawUrls = cfg['urls'] ?? cfg['url'];
        if (rawUrls is String) {
          for (final String part in rawUrls.split(',')) {
            final String u = part.trim();
            if (u.isNotEmpty && !urls.contains(u)) urls.add(u);
          }
        } else if (rawUrls is List) {
          for (final Object? item in rawUrls) {
            final String u = (item ?? '').toString().trim();
            if (u.isNotEmpty && !urls.contains(u)) urls.add(u);
          }
        }
        final String username =
            (cfg['username'] ?? cfg['user'] ?? '').toString().trim();
        final String credential = (cfg['credential'] ??
                cfg['password'] ??
                cfg['pass'] ??
                '')
            .toString()
            .trim();
        if (urls.isNotEmpty) {
          merged.add(<String, dynamic>{
            'urls': urls.length == 1 ? urls.first : urls,
            if (username.isNotEmpty) 'username': username,
            if (credential.isNotEmpty) 'credential': credential,
          });
        }
      }
    } catch (_) {}
    _iceServers = merged;
  }

  static Uint8List _ringtoneWavBytes() {
    const int sampleRate = 8000;
    const int totalMs = 1600;
    final int samples = sampleRate * totalMs ~/ 1000;
    final ByteData data = ByteData(44 + samples * 2);
    void ascii(int offset, String s) {
      for (int i = 0; i < s.length; i++) {
        data.setUint8(offset + i, s.codeUnitAt(i));
      }
    }

    ascii(0, 'RIFF');
    data.setUint32(4, 36 + samples * 2, Endian.little);
    ascii(8, 'WAVE');
    ascii(12, 'fmt ');
    data.setUint32(16, 16, Endian.little);
    data.setUint16(20, 1, Endian.little);
    data.setUint16(22, 1, Endian.little);
    data.setUint32(24, sampleRate, Endian.little);
    data.setUint32(28, sampleRate * 2, Endian.little);
    data.setUint16(32, 2, Endian.little);
    data.setUint16(34, 16, Endian.little);
    ascii(36, 'data');
    data.setUint32(40, samples * 2, Endian.little);
    for (int i = 0; i < samples; i++) {
      final double t = i / sampleRate;
      double freq = 0;
      double local = 0;
      if (t < 0.45) {
        freq = 880;
        local = t;
      } else if (t >= 0.60 && t < 1.05) {
        freq = 660;
        local = t - 0.60;
      } else if (t >= 1.20 && t < 1.60) {
        freq = 880;
        local = t - 1.20;
      }
      double amp = 0;
      if (freq > 0) {
        final double fadeIn = (local / 0.02).clamp(0.0, 1.0);
        final double fadeOut = ((0.45 - local) / 0.03).clamp(0.0, 1.0);
        amp = 0.55 * math.sin(2 * math.pi * freq * t) * fadeIn * fadeOut;
      }
      data.setInt16(44 + i * 2, (amp * 32767).round(), Endian.little);
    }
    return data.buffer.asUint8List();
  }

  Future<void> _startRingtone() async {
    await _stopRingtone();
    final int token = _ringtoneToken;
    _ringing = true;
    try {
      final AudioPlayer player = AudioPlayer();
      _ringtonePlayer = player;
      await player.setReleaseMode(ReleaseMode.loop);
      if (!_ringing || token != _ringtoneToken) return;
      await player.play(BytesSource(_ringtoneWavBytes()));
      if (!_ringing || token != _ringtoneToken) {
        try {
          await player.stop();
        } catch (_) {}
      }
    } catch (_) {}
  }

  Future<void> _stopRingtone() async {
    _ringtoneToken++;
    _ringing = false;
    final AudioPlayer? player = _ringtonePlayer;
    _ringtonePlayer = null;
    if (player != null) {
      try {
        await player.stop();
      } catch (_) {}
      try {
        await player.dispose();
      } catch (_) {}
    }
  }

  RTCVideoRenderer? get localRenderer => _localRenderer;

  bool get inCall =>
      phase == CallPhase.outgoing ||
      phase == CallPhase.incoming ||
      phase == CallPhase.connecting ||
      phase == CallPhase.active;

  bool get hasLocalVideo => _localStream?.getVideoTracks().isNotEmpty ?? false;

  bool get hasRemoteVideo =>
      _remoteStreams.values.any((MediaStream s) => s.getVideoTracks().isNotEmpty);

  Stream<CallFx> get fxStream => _fxController.stream;

  bool get canShareScreen => inCall && isVideo && _videoSenders.isNotEmpty;

  /// v0.9.6: before opening the QR camera, stop any lingering WebRTC local
  /// video track when no call is active so CameraX can start cleanly.
  Future<void> releaseIdleLocalVideo() async {
    if (inCall) return;
    final MediaStream? stream = _localStream;
    if (stream == null) return;
    for (final MediaStreamTrack track in stream.getVideoTracks()) {
      try {
        await track.stop();
      } catch (_) {}
    }
    final bool hasAudio = stream.getAudioTracks().isNotEmpty;
    if (!hasAudio) {
      _localStream = null;
      await _disposeStream(stream);
      final RTCVideoRenderer? localRenderer = _localRenderer;
      _localRenderer = null;
      _renderersInitialized = false;
      await _disposeRenderer(localRenderer);
      notifyListeners();
    }
  }

  bool hasRemoteVideoFor(String id) =>
      _remoteStreams[id]?.getVideoTracks().isNotEmpty ?? false;

  RTCVideoRenderer? remoteRendererFor(String id) => _remoteRenderers[id];

  List<String> get remotePeerIds => List<String>.unmodifiable(_peerOrder);

  int get remotePeerCount => _peerOrder.length;

  String peerNameFor(String id) =>
      _peerNames[id] ?? (id == peerId ? peerName : 'Pimpo user');

  bool isPeerMuted(String id) => _peerMuted[id] ?? false;

  bool isPeerConnecting(String id) => _remoteDescSet[id] != true;

  Duration get elapsed {
    final DateTime? start = connectedAt;
    if (start == null) return Duration.zero;
    return DateTime.now().difference(start);
  }

  /// Starts the global signaling listener for the signed-in user.
  void startListening({
    required String userId,
    String? displayName,
    String? handle,
  }) {
    if (userId.isEmpty) return;
    if (displayName != null && displayName.trim().isNotEmpty) _selfName = displayName.trim();
    if (handle != null) _selfHandle = handle;
    if (_listening && _userId == userId) return;
    _userId = userId;
    _listening = true;
    SupabaseService.subscribeCallSignals(userId: userId, onSignal: _onSignalRow);
  }

  /// REST fallback used by the 15s background poll so calls still arrive when
  /// Realtime sockets are suspended in the background.
  Future<void> pollSignals() async {
    final String me = _userId ?? '';
    if (me.isEmpty || !_listening) return;
    final List<Map<String, dynamic>> rows =
        await SupabaseService.fetchCallSignalsForUser(me, limit: 40);
    if (rows.isEmpty) return;
    for (final Map<String, dynamic> row in rows.reversed) {
      _onSignalRow(row);
    }
  }

  /// Stops signaling and cleans up any active call (used on sign-out).
  Future<void> stopListening() async {
    unawaited(_stopRingtone());
    _listening = false;
    _userId = null;
    pendingIncoming = null;
    _seenSignalIds.clear();
    _handledOfferIds.clear();
    await _cleanup(resetPhase: true);
    await SupabaseService.unsubscribeCallSignals();
    notifyListeners();
  }

  Map<String, dynamic> _decodePayload(Object? raw) {
    if (raw is Map) return Map<String, dynamic>.from(raw);
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(raw);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    return <String, dynamic>{};
  }

  List<String> _participantIds({String? extra}) {
    final String me = _userId ?? '';
    final List<String> ids = <String>[
      if (me.isNotEmpty) me,
      ..._peerOrder,
    ];
    if (extra != null && extra.isNotEmpty && !ids.contains(extra)) ids.add(extra);
    return ids;
  }

  Future<bool> _insertSignal({
    required String targetCallId,
    required String targetPeerId,
    required String type,
    required Map<String, dynamic> payload,
  }) async {
    final String me = _userId ?? '';
    if (me.isEmpty || targetCallId.isEmpty || targetPeerId.isEmpty) return false;
    final List<String> participants = _participantIds(extra: targetPeerId);
    final Map<String, dynamic> body = <String, dynamic>{
      ...payload,
      'from': (payload['from'] ?? me).toString(),
      'participants': participants,
    };
    return SupabaseService.insertCallSignal(
      id: newMeshId('sig'),
      callId: targetCallId,
      callerId: me,
      calleeId: targetPeerId,
      type: type,
      payload: body,
      participants: participants,
    );
  }

  Future<bool> _sendSignal({
    required String targetPeerId,
    required String type,
    required Map<String, dynamic> payload,
  }) {
    final String? id = callId;
    if (id == null) return Future<bool>.value(false);
    return _insertSignal(
      targetCallId: id,
      targetPeerId: targetPeerId,
      type: type,
      payload: payload,
    );
  }

  void _onSignalRow(Map<String, dynamic> row) {
    final String signalId = (row['id'] ?? '').toString().trim();
    if (signalId.isNotEmpty && !_seenSignalIds.add(signalId)) return;
    final String type =
        (row['type'] ?? row['signal_type'] ?? row['kind'] ?? '').toString().trim().toLowerCase();
    final String rowCallId = (row['call_id'] ?? row['callId'] ?? '').toString().trim();
    final String callerId = (row['caller_id'] ?? row['callerId'] ?? '').toString().trim();
    final String calleeId = (row['callee_id'] ?? row['calleeId'] ?? '').toString().trim();
    if (type.isEmpty || rowCallId.isEmpty) return;
    final Map<String, dynamic> payload = _decodePayload(row['payload'] ?? row['data']);
    final String me = _userId ?? '';
    if (me.isEmpty) return;
    if (callerId != me && calleeId != me) return;
    String from = (payload['from'] ?? row['from_user_id'] ?? '').toString().trim();
    if (from.isEmpty) from = callerId != me ? callerId : calleeId;
    if (from.isEmpty || from == me) return;
    if (_isBlocked(from) && type != 'offer') return;
    switch (type) {
      case 'offer':
        _handleOffer(signalId, rowCallId, callerId, calleeId, from, payload);
      case 'answer':
        _handleAnswer(rowCallId, from, payload);
      case 'ice':
        _handleIce(rowCallId, from, payload);
      case 'hangup':
        _handleRemoteEnd(rowCallId, from, declined: false);
      case 'decline':
        _handleRemoteEnd(rowCallId, from, declined: true);
      case 'mute':
        if (_peerOrder.contains(from)) {
          _peerMuted[from] = payload['muted'] == true;
          notifyListeners();
        }
      case 'call_fx':
        _handleCallFx(payload);
    }
  }

  void _handleCallFx(Map<String, dynamic> payload) {
    if (!inCall) return;
    final String kind = (payload['kind'] ?? 'reaction').toString();
    final String emoji = (payload['emoji'] ?? '').toString();
    final String label = (payload['label'] ?? '').toString();
    final String from = (payload['name'] ?? '').toString();
    Uint8List? wav;
    final String rawWav = (payload['wav'] ?? '').toString();
    if (rawWav.isNotEmpty) {
      try {
        wav = base64Decode(rawWav);
      } catch (_) {}
    }
    if (kind == 'sound') {
      if (label.isEmpty && wav == null) return;
      _emitFx(CallFx.sound(label: label, wav: wav, from: from));
    } else if (emoji.isNotEmpty) {
      _emitFx(CallFx.reaction(emoji, from: from));
    }
  }

  void _emitFx(CallFx fx) {
    if (!_fxController.isClosed) _fxController.add(fx);
    notifyListeners();
  }

  Future<void> sendCallFx(CallFx fx) async {
    if (!inCall) return;
    final CallFx local = CallFx(
      kind: fx.kind,
      emoji: fx.emoji,
      label: fx.label,
      wav: fx.wav,
      from: fx.from.isEmpty ? (_selfName ?? 'You') : fx.from,
    );
    _emitFx(local);
    final Map<String, dynamic> payload = fx.toPayload();
    payload['from'] = _userId ?? '';
    if (fx.from.isEmpty && (_selfName ?? '').isNotEmpty) payload['name'] = _selfName;
    final List<String> targets = List<String>.from(_peerOrder);
    if (peerId != null && peerId!.isNotEmpty && !targets.contains(peerId)) {
      targets.add(peerId!);
    }
    for (final String target in targets) {
      if (target.isEmpty || target == _userId) continue;
      unawaited(_sendSignal(targetPeerId: target, type: 'call_fx', payload: payload));
    }
  }

  Future<bool> toggleScreenShare() async {
    if (!inCall) return false;
    if (screenSharing) {
      await stopScreenShare();
      return lastError == null;
    }
    if (!canShareScreen) {
      lastError = 'Start a video call to share your screen.';
      notifyListeners();
      return false;
    }
    MediaStream? display;
    bool projectionStarted = false;
    try {
      // 1. Native MediaProjection consent dialog (capture permission).
      // 2. Start the foreground projection service only after consent.
      projectionStarted = await _startMediaProjectionService();
      if (!projectionStarted) {
        lastError = 'Screen capture permission was not granted.';
        notifyListeners();
        return false;
      }
      _mediaProjectionActive = true;
      // 3. Give Android 14-16 a beat to bind the projection service.
      await Future<void>.delayed(const Duration(milliseconds: 300));
      // 4. Acquire the display media track.
      display = await navigator.mediaDevices
          .getDisplayMedia(<String, dynamic>{'video': true, 'audio': false})
          .timeout(const Duration(seconds: 12));
      final List<MediaStreamTrack> tracks = display.getVideoTracks();
      if (tracks.isEmpty) {
        await _safeDisposeStream(display);
        _mediaProjectionActive = false;
        unawaited(_stopMediaProjectionService());
        lastError = 'Screen track was unavailable. Try sharing again.';
        notifyListeners();
        return false;
      }
      final MediaStreamTrack screenTrack = tracks.first;
      unawaited(_bindMediaProjectionCallback(screenTrack.id ?? ''));
      _screenStream = display;
      // 5. Swap every video sender to the screen track.
      for (final RTCRtpConnectionEntry entry in _videoSenderEntries()) {
        final RTCRtpSender? sender = entry.sender;
        if (sender == null) continue;
        try {
          await sender.replaceTrack(screenTrack);
        } catch (_) {}
      }
      screenSharing = true;
      lastError = null;
      unawaited(_setNativeScreenSharing(true));
      notifyListeners();
      return true;
    } catch (_) {
      if (display != null) await _safeDisposeStream(display);
      if (projectionStarted || _mediaProjectionActive) {
        _mediaProjectionActive = false;
        unawaited(_stopMediaProjectionService());
      }
      screenSharing = false;
      lastError = 'Screen share is unavailable on this device.';
      notifyListeners();
      return false;
    }
  }

  Future<void> stopScreenShare() async {
    final bool hadProjection = _mediaProjectionActive;
    _mediaProjectionActive = false;
    if (!screenSharing && _screenStream == null) {
      if (hadProjection) unawaited(_stopMediaProjectionService());
      return;
    }
    screenSharing = false;
    try {
      MediaStreamTrack? cameraTrack;
      final MediaStream? local = _localStream;
      if (local != null) {
        final List<MediaStreamTrack> vids = local.getVideoTracks();
        if (vids.isNotEmpty) cameraTrack = vids.first;
      }
      for (final RTCRtpConnectionEntry entry in _videoSenderEntries()) {
        final RTCRtpSender? sender = entry.sender;
        if (sender == null) continue;
        try {
          await sender.replaceTrack(cameraTrack);
        } catch (_) {}
      }
      final MediaStream? display = _screenStream;
      _screenStream = null;
      await _safeDisposeStream(display);
      if (hadProjection) await _stopMediaProjectionService();
      await _setNativeScreenSharing(false);
      lastError = null;
    } catch (_) {
      lastError = 'Could not stop screen share cleanly.';
      if (hadProjection) unawaited(_stopMediaProjectionService());
      unawaited(_setNativeScreenSharing(false));
    }
    notifyListeners();
  }

  Future<bool> _startMediaProjectionService() async {
    try {
      final bool? ok = await const MethodChannel('pimpo/native')
          .invokeMethod<bool>('startMediaProjectionService')
          .timeout(const Duration(seconds: 12));
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> _bindMediaProjectionCallback(String trackId) async {
    try {
      await const MethodChannel('pimpo/native').invokeMethod<bool>(
        'bindMediaProjectionCallback',
        <String, dynamic>{'trackId': trackId},
      ).timeout(const Duration(seconds: 4));
    } catch (_) {}
  }

  Future<void> _stopMediaProjectionService() async {
    try {
      await const MethodChannel('pimpo/native')
          .invokeMethod<bool>('stopMediaProjectionService')
          .timeout(const Duration(seconds: 3));
    } catch (_) {}
  }

  Future<void> _setNativeScreenSharing(bool sharing) async {
    try {
      await const MethodChannel('pimpo/native')
          .invokeMethod<bool>('setScreenSharing', <String, dynamic>{'sharing': sharing})
          .timeout(const Duration(seconds: 2));
    } catch (_) {}
  }

  List<RTCRtpConnectionEntry> _videoSenderEntries() {
    return <RTCRtpConnectionEntry>[
      for (final MapEntry<RTCPeerConnection, RTCRtpSender?> e in _videoSenders.entries)
        if (_peers.containsValue(e.key)) RTCRtpConnectionEntry(e.value),
    ];
  }

  void _handleOffer(
    String signalId,
    String rowCallId,
    String callerId,
    String calleeId,
    String from,
    Map<String, dynamic> payload,
  ) {
    final String me = _userId ?? '';
    if (me.isEmpty || from.isEmpty || from == me) return;
    if (_isBlocked(from)) {
      unawaited(_insertSignal(
        targetCallId: rowCallId,
        targetPeerId: from,
        type: 'decline',
        payload: <String, dynamic>{'from': me, 'blocked': true},
      ));
      return;
    }
    if (inCall) {
      unawaited(_insertSignal(
        targetCallId: rowCallId,
        targetPeerId: from,
        type: 'decline',
        payload: <String, dynamic>{'from': me, 'busy': true},
      ));
      return;
    }
    if (_handledOfferIds.contains(signalId)) return;
    Object? rawSdp = payload['sdp'] ?? payload['offer'] ?? payload['description'];
    if (rawSdp is Map) rawSdp = rawSdp['sdp'];
    final String sdp = (rawSdp ?? '').toString();
    if (sdp.isEmpty) return;
    _handledOfferIds.add(signalId);
    final bool video = payload['video'] == true ||
        payload['video'] == 'true' ||
        payload['media'] == 'video' ||
        payload['kind'] == 'video';
    final String callerName =
        (payload['caller_name'] ?? payload['callerName'] ?? payload['name'] ?? '').toString().trim();
    final String callerHandle = (payload['caller_handle'] ??
            payload['callerHandle'] ??
            payload['handle'] ??
            '')
        .toString()
        .trim();
    final List<String> participants = <String>[];
    final Object? rawParticipants = payload['participants'];
    if (rawParticipants is List) {
      for (final Object? p in rawParticipants) {
        final String id = (p ?? '').toString().trim();
        if (id.isNotEmpty && !participants.contains(id)) participants.add(id);
      }
    }
    if (!participants.contains(from)) participants.insert(0, from);
    final IncomingCall call = IncomingCall(
      callId: rowCallId,
      callerId: from,
      callerName: callerName,
      callerHandle: callerHandle,
      video: video,
      offerSdp: sdp,
      signalId: signalId,
      participants: participants,
    );
    pendingIncoming = call;
    callId = rowCallId;
    peerId = from;
    peerName = call.displayName;
    isVideo = video;
    isCaller = false;
    muted = false;
    speakerOn = video;
    usingFrontCamera = true;
    connectedAt = null;
    lastError = null;
    _logCallId = rowCallId;
    _logStartedAt = DateTime.now();
    _logAnswered = false;
    _logFinalized = false;
    unawaited(CallLogService.instance.recordIncoming(
      callId: rowCallId,
      callerId: from,
      callerName: callerName,
      calleeId: me,
      calleeName: _selfName ?? '',
      callType: video ? 'video' : 'audio',
      participants: participants,
    ));
    phase = CallPhase.incoming;
    unawaited(_startRingtone());
    notifyListeners();
    onIncomingCall?.call(call);
  }

  void _handleAnswer(String rowCallId, String from, Map<String, dynamic> payload) {
    if (callId != rowCallId) return;
    final RTCPeerConnection? pc = _peers[from];
    if (pc == null) return;
    Object? rawSdp = payload['sdp'] ?? payload['answer'] ?? payload['description'];
    if (rawSdp is Map) rawSdp = rawSdp['sdp'];
    final String sdp = (rawSdp ?? '').toString();
    if (sdp.isEmpty) return;
    unawaited(() async {
      try {
        await pc.setRemoteDescription(RTCSessionDescription(sdp, 'answer'));
        _remoteDescSet[from] = true;
        _logAnswered = true;
        await _flushPendingIce(from);
        if (phase == CallPhase.outgoing || phase == CallPhase.connecting) {
          phase = CallPhase.connecting;
          notifyListeners();
        }
      } catch (_) {
        lastError = 'Call connection failed.';
        await _removePeer(from, reason: 'Call connection failed.');
      }
    }());
  }

  void _handleIce(String rowCallId, String from, Map<String, dynamic> payload) {
    if (callId != rowCallId) return;
    Object? rawCandidate = payload['candidate'];
    String? sdpMid = payload['sdpMid']?.toString() ?? payload['sdp_mid']?.toString();
    Object? rawIndex = payload['sdpMLineIndex'] ?? payload['sdp_mline_index'];
    String candidate = '';
    if (rawCandidate is Map) {
      candidate = (rawCandidate['candidate'] ?? '').toString();
      sdpMid ??= rawCandidate['sdpMid']?.toString() ?? rawCandidate['sdp_mid']?.toString();
      rawIndex ??= rawCandidate['sdpMLineIndex'] ?? rawCandidate['sdp_mline_index'];
    } else {
      candidate = (rawCandidate ?? '').toString();
    }
    if (candidate.isEmpty) return;
    final int? index = rawIndex is num ? rawIndex.toInt() : int.tryParse(rawIndex?.toString() ?? '');
    final RTCIceCandidate ice = RTCIceCandidate(candidate, sdpMid, index);
    final RTCPeerConnection? pc = _peers[from];
    if (pc == null || _remoteDescSet[from] != true) {
      (_pendingIce[from] ??= <RTCIceCandidate>[]).add(ice);
      return;
    }
    unawaited(() async {
      try {
        await pc.addCandidate(ice);
      } catch (_) {}
    }());
  }

  void _handleRemoteEnd(String rowCallId, String from, {required bool declined}) {
    if (callId != rowCallId) return;
    if (phase == CallPhase.incoming) {
      unawaited(_stopRingtone());
      pendingIncoming = null;
      onIncomingCancelled?.call(rowCallId);
      if (_logCallId == rowCallId) {
        _finalizeCallLog(status: declined ? 'declined' : 'missed');
      }
      unawaited(_cleanup(resetPhase: true, ended: true));
      notifyListeners();
      return;
    }
    if (!_peerOrder.contains(from) && !_peers.containsKey(from)) {
      if (phase == CallPhase.outgoing || phase == CallPhase.connecting) {
        lastError = declined ? 'Call declined.' : 'Call ended.';
        final bool answered = _logAnswered || connectedAt != null;
        _finalizeCallLog(status: answered ? 'completed' : (declined ? 'declined' : 'missed'));
        unawaited(_cleanup(ended: true));
        notifyListeners();
      }
      return;
    }
    unawaited(_removePeer(
      from,
      reason: declined ? 'Call declined.' : 'Call ended.',
    ));
  }

  Future<bool> _ensureRenderers() async {
    if (_localRenderer != null && _renderersInitialized) return true;
    try {
      final RTCVideoRenderer renderer = RTCVideoRenderer();
      await renderer.initialize();
      _localRenderer = renderer;
      _renderersInitialized = true;
      return true;
    } catch (_) {
      lastError = 'Video engine unavailable.';
      return false;
    }
  }

  Future<bool> _acquireMedia(bool video) async {
    try {
      if (!kIsWeb && Platform.isAndroid) {
        final PermissionStatus mic = await Permission.microphone.request();
        if (!mic.isGranted && !mic.isLimited) {
          lastError = 'Microphone permission denied.';
          return false;
        }
        if (video) {
          final PermissionStatus cam = await Permission.camera.request();
          if (!cam.isGranted && !cam.isLimited) {
            lastError = 'Camera permission denied.';
            return false;
          }
        }
      }
      final Map<String, dynamic> constraints = <String, dynamic>{
        'audio': true,
        'video': video ? <String, dynamic>{'facingMode': 'user'} : false,
      };
      _localStream = await navigator.mediaDevices
          .getUserMedia(constraints)
          .timeout(const Duration(seconds: 15));
      if (_localStream == null) {
        lastError = 'Could not access camera or microphone.';
        return false;
      }
      try {
        if (_localRenderer == null || !_renderersInitialized) {
          final RTCVideoRenderer renderer = RTCVideoRenderer();
          await renderer.initialize();
          _localRenderer = renderer;
          _renderersInitialized = true;
        }
        _localRenderer!.srcObject = _localStream;
      } catch (_) {
        if (video) {
          lastError = 'Video engine unavailable.';
          return false;
        }
      }
      return true;
    } catch (_) {
      lastError = video ? 'Could not access camera or microphone.' : 'Could not access microphone.';
      return false;
    }
  }

  Future<void> _addLocalTracks(RTCPeerConnection pc) async {
    final MediaStream? stream = _localStream;
    if (stream == null) return;
    final List<MediaStreamTrack> screenTracks =
        screenSharing ? (_screenStream?.getVideoTracks() ?? const <MediaStreamTrack>[]) : const <MediaStreamTrack>[];
    for (final MediaStreamTrack track in stream.getTracks()) {
      final RTCRtpSender sender = await pc.addTrack(track, stream);
      if (track.kind == 'video') {
        _videoSenders[pc] = sender;
        if (screenTracks.isNotEmpty) {
          try {
            await sender.replaceTrack(screenTracks.first);
          } catch (_) {}
        }
      }
    }
  }

  Future<void> _attachRemoteVideo(String peerId, MediaStream stream) async {
    RTCVideoRenderer? renderer = _remoteRenderers[peerId];
    if (renderer == null) {
      final RTCVideoRenderer next = RTCVideoRenderer();
      try {
        await next.initialize();
      } catch (_) {
        try {
          await next.dispose();
        } catch (_) {}
        return;
      }
      if (!_peers.containsKey(peerId)) {
        try {
          await next.dispose();
        } catch (_) {}
        return;
      }
      _remoteRenderers[peerId] = next;
      renderer = next;
    }
    try {
      renderer.srcObject = stream;
    } catch (_) {}
    notifyListeners();
  }

  void _wirePeerConnection(String remotePeerId, RTCPeerConnection pc) {
    pc.onIceCandidate = (RTCIceCandidate candidate) {
      final String? value = candidate.candidate;
      if (value == null || value.isEmpty) return;
      unawaited(_sendSignal(
        targetPeerId: remotePeerId,
        type: 'ice',
        payload: <String, dynamic>{
          'candidate': value,
          'sdpMid': candidate.sdpMid,
          'sdpMLineIndex': candidate.sdpMLineIndex,
          'from': _userId,
        },
      ));
    };
    pc.onTrack = (RTCTrackEvent event) {
      final MediaStream? stream = event.streams.isNotEmpty ? event.streams.first : null;
      unawaited(_handleRemoteTrack(remotePeerId, event, stream));
    };
    pc.onConnectionState = (RTCPeerConnectionState state) {
      if (!_peers.containsKey(remotePeerId)) return;
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        unawaited(_stopRingtone());
        if (phase != CallPhase.active) {
          phase = CallPhase.active;
          connectedAt ??= DateTime.now();
          _logAnswered = true;
          _callTimer?.cancel();
          _callTimer = null;
        }
        notifyListeners();
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
        unawaited(_removePeer(remotePeerId, reason: 'Call disconnected.'));
      }
    };
  }

  Future<void> _handleRemoteTrack(
    String remotePeerId,
    RTCTrackEvent event,
    MediaStream? stream,
  ) async {
    if (stream != null) _remoteStreams[remotePeerId] = stream;
    final bool hasVideoTrack =
        event.track.kind == 'video' || (stream?.getVideoTracks().isNotEmpty ?? false);
    if (stream != null && hasVideoTrack) {
      // Initializes the remote renderer BEFORE assigning srcObject.
      await _attachRemoteVideo(remotePeerId, stream);
    }
    if (!_peers.containsKey(remotePeerId)) return;
    _remoteDescSet[remotePeerId] = true;
    unawaited(_stopRingtone());
    if (phase != CallPhase.active) {
      phase = CallPhase.active;
      connectedAt ??= DateTime.now();
      _logAnswered = true;
      _callTimer?.cancel();
      _callTimer = null;
    }
    try {
      await Helper.setSpeakerphoneOn(isVideo);
    } catch (_) {}
    notifyListeners();
  }

  Future<void> _flushPendingIce(String remotePeerId) async {
    final RTCPeerConnection? pc = _peers[remotePeerId];
    final List<RTCIceCandidate>? pending = _pendingIce[remotePeerId];
    if (pc == null || _remoteDescSet[remotePeerId] != true || pending == null || pending.isEmpty) {
      return;
    }
    final List<RTCIceCandidate> queued = List<RTCIceCandidate>.from(pending);
    pending.clear();
    for (final RTCIceCandidate candidate in queued) {
      try {
        await pc.addCandidate(candidate);
      } catch (_) {}
    }
  }

  void _startCallTimer() {
    _callTimer?.cancel();
    _callTimer = Timer(const Duration(seconds: 35), () {
      if (_disposed) return;
      if (inCall && phase != CallPhase.active) {
        lastError = 'Call timed out.';
        final String? activeCallId = callId;
        final String me = _userId ?? '';
        if (activeCallId != null && activeCallId.isNotEmpty && me.isNotEmpty) {
          final List<String> targets = <String>[
            ..._peerOrder,
            if (peerId != null && peerId!.isNotEmpty && !_peerOrder.contains(peerId)) peerId!,
          ];
          for (final String target in targets) {
            if (target.isEmpty || target == me) continue;
            unawaited(_insertSignal(
              targetCallId: activeCallId,
              targetPeerId: target,
              type: 'hangup',
              payload: <String, dynamic>{
                'from': me,
                'missed': true,
                'participants': _participantIds(),
              },
            ).timeout(const Duration(seconds: 2), onTimeout: () => false).catchError((Object _) => false));
          }
        }
        _finalizeCallLog(status: 'missed');
        unawaited(_cleanup(ended: true));
        notifyListeners();
      }
    });
  }

  /// Captures the active call log fields synchronously, then updates the
  /// `call_logs` row (local cache + cloud) without ever blocking call teardown.
  void _finalizeCallLog({required String status, int? durationOverride}) {
    final String? id = _logCallId;
    if (id == null || id.isEmpty || _logFinalized) return;
    _logFinalized = true;
    final DateTime? connected = connectedAt;
    final DateTime? started = _logStartedAt;
    final int duration = durationOverride ??
        (connected != null
            ? DateTime.now().difference(connected).inSeconds
            : (_logAnswered && started != null
                ? DateTime.now().difference(started).inSeconds
                : 0));
    final String logPeerId = peerId ?? '';
    final String logPeerName = peerName.trim().isEmpty
        ? (pendingIncoming?.displayName ?? '')
        : peerName;
    final bool logVideo = isVideo;
    _logCallId = null;
    _logStartedAt = null;
    _logAnswered = false;
    if (status == 'missed' || status == 'declined') {
      final String media = logVideo ? 'Video' : 'Audio';
      final String who = logPeerName.trim().isEmpty ? 'a neighbour' : logPeerName.trim();
      unawaited(
        SupabaseService.logActivity(
          eventType: 'call_missed',
          category: 'calls',
          summary: 'Missed $media call from $who',
          userId: _userId,
          handle: _selfHandle,
        ).catchError((Object _) {}),
      );
      _notifyCallActivity(
        callId: id,
        peerId: logPeerId,
        peerName: logPeerName,
        video: logVideo,
        missed: true,
      );
    }
    unawaited(CallLogService.instance.markStatus(
      callId: id,
      status: status,
      durationSec: duration < 0 ? 0 : duration,
    ).catchError((Object _) {}));
  }

  bool get _disposed => false;

  Future<RTCPeerConnection> _createPeer(String remotePeerId) async {
    final RTCPeerConnection pc = await createPeerConnection(<String, dynamic>{
      'iceServers': _iceServers,
      'sdpSemantics': 'unified-plan',
      'iceCandidatePoolSize': 4,
    });
    _peers[remotePeerId] = pc;
    _pendingIce.putIfAbsent(remotePeerId, () => <RTCIceCandidate>[]);
    _remoteDescSet[remotePeerId] = false;
    _wirePeerConnection(remotePeerId, pc);
    return pc;
  }

  Future<bool> startCall({
    required String peerId,
    required String peerName,
    required bool video,
    String? selfName,
    String? selfHandle,
  }) async {
    final String me = _userId ?? '';
    if (me.isEmpty) {
      lastError = 'Not signed in.';
      return false;
    }
    if (inCall) {
      lastError = 'Already in a call.';
      return false;
    }
    if (selfName != null && selfName.trim().isNotEmpty) _selfName = selfName.trim();
    if (selfHandle != null) _selfHandle = selfHandle;
    await _cleanup(resetPhase: true);
    final String id = newMeshId('call');
    callId = id;
    this.peerId = peerId;
    this.peerName = peerName;
    isVideo = video;
    isCaller = true;
    muted = false;
    speakerOn = video;
    usingFrontCamera = true;
    connectedAt = null;
    pendingIncoming = null;
    lastError = null;
    _logCallId = id;
    _logStartedAt = DateTime.now();
    _logAnswered = false;
    _logFinalized = false;
    _peerOrder
      ..clear()
      ..add(peerId);
    _peerNames[peerId] = peerName;
    _peerMuted[peerId] = false;
    phase = CallPhase.outgoing;
    _startCallTimer();
    notifyListeners();
    try {
      await refreshIceServers();
      if (video && !await _ensureRenderers()) {
        await _cleanup(ended: true);
        notifyListeners();
        return false;
      }
      if (!await _acquireMedia(video)) {
        await _cleanup(ended: true);
        notifyListeners();
        return false;
      }
      final RTCPeerConnection pc = await _createPeer(peerId);
      await _addLocalTracks(pc);
      final RTCSessionDescription offer = await pc.createOffer();
      await pc.setLocalDescription(offer);
      final bool ok = await _sendSignal(
        targetPeerId: peerId,
        type: 'offer',
        payload: <String, dynamic>{
          'sdp': offer.sdp,
          'type': offer.type,
          'video': video,
          'caller_name': _selfName ?? '',
          'caller_handle': _selfHandle ?? '',
          'participants': _participantIds(),
          'from': me,
        },
      );
      if (!ok) {
        lastError = 'Could not reach the call service.';
        await _cleanup(ended: true);
        notifyListeners();
        return false;
      }
      unawaited(CallLogService.instance.recordDial(
        id: newMeshId('log'),
        callId: id,
        callerId: me,
        callerName: _selfName ?? '',
        calleeId: peerId,
        calleeName: peerName,
        callType: video ? 'video' : 'audio',
        participants: _participantIds(),
      ));
      _logCallPlaced(
        callId: id,
        peerId: peerId,
        peerName: peerName,
        video: video,
      );
      unawaited(Helper.setSpeakerphoneOn(speakerOn));
      return true;
    } catch (_) {
      lastError = 'Could not start the call.';
      await _cleanup(ended: true);
      notifyListeners();
      return false;
    }
  }

  /// Starts a group call: ONE shared `call_id`, one RTCPeerConnection per
  /// selected friend, and an offer inserted for ALL selected friends with the
  /// full `participants` array.
  Future<bool> startGroupCall({
    required List<CallTarget> peers,
    required bool video,
    String? selfName,
    String? selfHandle,
  }) async {
    final String me = _userId ?? '';
    if (me.isEmpty) {
      lastError = 'Not signed in.';
      return false;
    }
    if (inCall) {
      lastError = 'Already in a call.';
      return false;
    }
    final List<CallTarget> targets = <CallTarget>[];
    final Set<String> seen = <String>{};
    for (final CallTarget target in peers) {
      final String id = target.id.trim();
      if (id.isEmpty || id == me || !seen.add(id)) continue;
      final String name = target.name.trim().isEmpty ? 'Pimpo user' : target.name.trim();
      targets.add(CallTarget(id: id, name: name));
    }
    if (targets.isEmpty) {
      lastError = 'Pick at least one friend to call.';
      return false;
    }
    if (selfName != null && selfName.trim().isNotEmpty) _selfName = selfName.trim();
    if (selfHandle != null) _selfHandle = selfHandle;
    await _cleanup(resetPhase: true);
    final String id = newMeshId('call');
    callId = id;
    isVideo = video;
    isCaller = true;
    muted = false;
    speakerOn = video;
    usingFrontCamera = true;
    connectedAt = null;
    pendingIncoming = null;
    lastError = null;
    _logCallId = id;
    _logStartedAt = DateTime.now();
    _logAnswered = false;
    _logFinalized = false;
    _peerOrder.clear();
    for (final CallTarget target in targets) {
      _peerOrder.add(target.id);
      _peerNames[target.id] = target.name;
      _peerMuted[target.id] = false;
    }
    _syncPrimaryPeer();
    phase = CallPhase.outgoing;
    _startCallTimer();
    notifyListeners();
    try {
      await refreshIceServers();
      if (video && !await _ensureRenderers()) {
        await _cleanup(ended: true);
        notifyListeners();
        return false;
      }
      if (!await _acquireMedia(video)) {
        await _cleanup(ended: true);
        notifyListeners();
        return false;
      }
      int sent = 0;
      int failed = 0;
      for (final CallTarget target in targets) {
        try {
          final RTCPeerConnection pc = await _createPeer(target.id);
          await _addLocalTracks(pc);
          final RTCSessionDescription offer = await pc.createOffer();
          await pc.setLocalDescription(offer);
          final bool ok = await _insertSignal(
            targetCallId: id,
            targetPeerId: target.id,
            type: 'offer',
            payload: <String, dynamic>{
              'sdp': offer.sdp,
              'type': offer.type,
              'video': video,
              'caller_name': _selfName ?? '',
              'caller_handle': _selfHandle ?? '',
              'participants': _participantIds(),
              'group_call': true,
              'from': me,
            },
          );
          if (ok) {
            sent++;
          } else {
            failed++;
            await _removePeer(target.id, notifyOnEmpty: false);
          }
        } catch (_) {
          failed++;
          await _removePeer(target.id, notifyOnEmpty: false);
        }
      }
      if (sent == 0) {
        lastError = 'Could not reach the call service.';
        await _cleanup(ended: true);
        notifyListeners();
        return false;
      }
      final CallTarget primary = targets.first;
      unawaited(CallLogService.instance.recordDial(
        id: newMeshId('log'),
        callId: id,
        callerId: me,
        callerName: _selfName ?? '',
        calleeId: primary.id,
        calleeName: primary.name,
        callType: video ? 'video' : 'audio',
        participants: _participantIds(),
      ));
      _logCallPlaced(
        callId: id,
        peerId: primary.id,
        peerName: primary.name,
        video: video,
      );
      if (failed > 0) lastError = 'Could not reach $failed friend${failed == 1 ? '' : 's'}.';
      unawaited(Helper.setSpeakerphoneOn(speakerOn));
      notifyListeners();
      return true;
    } catch (_) {
      lastError = 'Could not start the group call.';
      await _cleanup(ended: true);
      notifyListeners();
      return false;
    }
  }

  /// Dials all newly picked friends into the active call's shared `call_id`.
  Future<int> addParticipants(List<CallTarget> peers) async {
    int added = 0;
    for (final CallTarget target in peers) {
      final bool ok = await addParticipant(peerId: target.id, peerName: target.name);
      if (ok) added++;
    }
    return added;
  }

  Future<bool> acceptCall(IncomingCall call) async {
    final String me = _userId ?? '';
    if (me.isEmpty) return false;
    if (phase != CallPhase.incoming || pendingIncoming?.callId != call.callId) return false;
    pendingIncoming = null;
    callId = call.callId;
    peerId = call.callerId;
    peerName = call.displayName;
    isVideo = call.video;
    isCaller = false;
    muted = false;
    speakerOn = call.video;
    usingFrontCamera = true;
    connectedAt = null;
    lastError = null;
    _logCallId ??= call.callId;
    phase = CallPhase.connecting;
    _peerOrder
      ..clear()
      ..add(call.callerId);
    _peerNames[call.callerId] = call.displayName;
    _peerMuted[call.callerId] = false;
    _startCallTimer();
    unawaited(_stopRingtone());
    notifyListeners();
    try {
      await refreshIceServers();
      if (call.video && !await _ensureRenderers()) {
        await _cleanup(ended: true);
        notifyListeners();
        return false;
      }
      if (!await _acquireMedia(call.video)) {
        await _cleanup(ended: true);
        notifyListeners();
        return false;
      }
      final RTCPeerConnection pc = await _createPeer(call.callerId);
      await _addLocalTracks(pc);
      await pc.setRemoteDescription(RTCSessionDescription(call.offerSdp, 'offer'));
      _remoteDescSet[call.callerId] = true;
      await _flushPendingIce(call.callerId);
      final RTCSessionDescription answer = await pc.createAnswer();
      await pc.setLocalDescription(answer);
      await _sendSignal(
        targetPeerId: call.callerId,
        type: 'answer',
        payload: <String, dynamic>{
          'sdp': answer.sdp,
          'type': answer.type,
          'participants': _participantIds(),
          'from': me,
        },
      );
      _logAnswered = true;
      unawaited(Helper.setSpeakerphoneOn(speakerOn));
      notifyListeners();
      return true;
    } catch (_) {
      lastError = 'Could not accept the call.';
      await _cleanup(ended: true);
      notifyListeners();
      return false;
    }
  }

  /// Adds another remote participant to the active call using the same
  /// `call_id`. Inserts a fresh offer with the updated `participants` list.
  Future<bool> addParticipant({required String peerId, required String peerName}) async {
    final String me = _userId ?? '';
    final String? activeCallId = callId;
    if (me.isEmpty || activeCallId == null || !inCall) return false;
    final String target = peerId.trim();
    if (target.isEmpty || target == me || _peerOrder.contains(target)) return false;
    if (_localStream == null) {
      lastError = 'Call media is not ready.';
      return false;
    }
    _peerNames[target] = peerName.trim().isEmpty ? 'Pimpo user' : peerName.trim();
    _peerMuted[target] = false;
    _peerOrder.add(target);
    try {
      await refreshIceServers();
      final RTCPeerConnection pc = await _createPeer(target);
      await _addLocalTracks(pc);
      final RTCSessionDescription offer = await pc.createOffer();
      await pc.setLocalDescription(offer);
      final bool ok = await _insertSignal(
        targetCallId: activeCallId,
        targetPeerId: target,
        type: 'offer',
        payload: <String, dynamic>{
          'sdp': offer.sdp,
          'type': offer.type,
          'video': isVideo,
          'caller_name': _selfName ?? '',
          'caller_handle': _selfHandle ?? '',
          'participants': _participantIds(),
          'group_call': true,
          'from': me,
        },
      );
      if (!ok) {
        lastError = 'Could not add $peerName to the call.';
        await _removePeer(target, notifyOnEmpty: false);
        return false;
      }
      notifyListeners();
      return true;
    } catch (_) {
      lastError = 'Could not add $peerName to the call.';
      await _removePeer(target, notifyOnEmpty: false);
      return false;
    }
  }

  Future<void> declineCall(IncomingCall call) async {
    if (_isEnding) return;
    unawaited(_stopRingtone());
    final String me = _userId ?? '';
    if (me.isNotEmpty) {
      unawaited(_insertSignal(
        targetCallId: call.callId,
        targetPeerId: call.callerId,
        type: 'decline',
        payload: <String, dynamic>{'from': me},
      ).timeout(const Duration(seconds: 2), onTimeout: () => false).catchError((Object _) => false));
    }
    if (pendingIncoming?.callId == call.callId) pendingIncoming = null;
    onIncomingCancelled?.call(call.callId);
    if (_logCallId == call.callId) _finalizeCallLog(status: 'declined');
    if (callId == call.callId && phase == CallPhase.incoming) {
      _isEnding = true;
      try {
        await _teardown(ended: true);
      } catch (_) {
      } finally {
        _isEnding = false;
      }
    }
    notifyListeners();
  }

  Future<void> endCall() async {
    if (_isEnding) return;
    _isEnding = true;
    unawaited(_stopRingtone());
    try {
      final String? activeCallId = callId;
      final String me = _userId ?? '';
      if (activeCallId != null && activeCallId.isNotEmpty && me.isNotEmpty) {
        final List<String> targets = <String>[
          ..._peerOrder,
          if (peerId != null && peerId!.isNotEmpty && !_peerOrder.contains(peerId)) peerId!,
        ];
        final List<String> participants = _participantIds();
        for (final String target in targets) {
          if (target.isEmpty || target == me) continue;
          unawaited(_insertSignal(
            targetCallId: activeCallId,
            targetPeerId: target,
            type: 'hangup',
            payload: <String, dynamic>{
              'from': me,
              'participants': participants,
            },
          ).timeout(const Duration(seconds: 2), onTimeout: () => false).catchError((Object _) => false));
        }
      }
      if (pendingIncoming != null) {
        pendingIncoming = null;
        onIncomingCancelled?.call(activeCallId ?? '');
      }
      final bool answered = _logAnswered || connectedAt != null;
      _finalizeCallLog(status: answered ? 'completed' : 'missed');
      // Clear visible call state immediately so the UI can leave right away.
      phase = CallPhase.ended;
      callId = null;
      peerId = null;
      notifyListeners();
      await _teardown(ended: true);
    } catch (_) {
    } finally {
      _isEnding = false;
    }
  }

  /// Non-blocking hard teardown: clears call state, then tears down every
  /// native WebRTC handle in its own try/catch so a stuck or already-closed
  /// handle can never freeze the UI or leave the call screen stuck.
  Future<void> forceCleanup() async {
    if (_isEnding) return;
    _isEnding = true;
    unawaited(_stopRingtone());
    try {
      final bool answered = _logAnswered || connectedAt != null;
      _finalizeCallLog(status: answered ? 'completed' : 'missed');
      await _teardown(ended: true);
    } catch (_) {
    } finally {
      _isEnding = false;
    }
  }

  Future<void> _safeClosePeer(RTCPeerConnection pc) async {
    try {
      pc.onIceCandidate = null;
    } catch (_) {}
    try {
      pc.onTrack = null;
    } catch (_) {}
    try {
      pc.onConnectionState = null;
    } catch (_) {}
    try {
      await pc.close().timeout(const Duration(seconds: 2));
    } catch (_) {}
    try {
      await pc.dispose().timeout(const Duration(seconds: 2));
    } catch (_) {}
  }

  Future<void> _safeDisposeRenderer(RTCVideoRenderer? renderer) async {
    if (renderer == null) return;
    try {
      renderer.srcObject = null;
    } catch (_) {}
    try {
      await renderer.dispose().timeout(const Duration(seconds: 2));
    } catch (_) {}
  }

  Future<void> _safeDisposeStream(MediaStream? stream) async {
    if (stream == null) return;
    List<MediaStreamTrack> tracks = const <MediaStreamTrack>[];
    try {
      tracks = stream.getTracks();
    } catch (_) {}
    for (final MediaStreamTrack track in tracks) {
      try {
        await track.stop().timeout(const Duration(seconds: 2));
      } catch (_) {}
    }
    try {
      await stream.dispose().timeout(const Duration(seconds: 2));
    } catch (_) {}
  }

  Future<void> _teardown({bool ended = true}) async {
    unawaited(_stopRingtone());
    try {
      _callTimer?.cancel();
    } catch (_) {}
    _callTimer = null;
    final Map<String, RTCPeerConnection> peers = Map<String, RTCPeerConnection>.from(_peers);
    _peers.clear();
    final List<RTCVideoRenderer> remoteRenderers =
        List<RTCVideoRenderer>.from(_remoteRenderers.values);
    _remoteRenderers.clear();
    final List<MediaStream> remoteStreams = List<MediaStream>.from(_remoteStreams.values);
    _remoteStreams.clear();
    final MediaStream? local = _localStream;
    _localStream = null;
    final RTCVideoRenderer? localRenderer = _localRenderer;
    _localRenderer = null;
    _renderersInitialized = false;
    await stopScreenShare();
    _screenStream = null;
    screenSharing = false;
    _videoSenders.clear();
    _pendingIce.clear();
    _remoteDescSet.clear();
    _peerNames.clear();
    _peerMuted.clear();
    _peerOrder.clear();
    muted = false;
    connectedAt = null;
    pendingIncoming = null;
    _logCallId = null;
    _logStartedAt = null;
    _logAnswered = false;
    _logFinalized = false;
    phase = ended ? CallPhase.ended : CallPhase.idle;
    callId = null;
    peerId = null;
    if (!ended) peerName = '';
    for (final RTCPeerConnection pc in peers.values) {
      await _safeClosePeer(pc);
    }
    for (final RTCVideoRenderer renderer in remoteRenderers) {
      await _safeDisposeRenderer(renderer);
    }
    for (final MediaStream stream in remoteStreams) {
      await _safeDisposeStream(stream);
    }
    await _safeDisposeStream(local);
    await _safeDisposeRenderer(localRenderer);
    try {
      await SupabaseService.unsubscribeCallSignals().timeout(const Duration(seconds: 2));
    } catch (_) {}
    try {
      if (_listening && (_userId ?? '').isNotEmpty) {
        SupabaseService.subscribeCallSignals(userId: _userId!, onSignal: _onSignalRow);
      }
    } catch (_) {}
  }

  void toggleMute() {
    muted = !muted;
    final MediaStream? stream = _localStream;
    if (stream != null) {
      for (final MediaStreamTrack track in stream.getAudioTracks()) {
        track.enabled = !muted;
      }
    }
    if (callId != null && _peerOrder.isNotEmpty) {
      for (final String target in List<String>.from(_peerOrder)) {
        unawaited(_sendSignal(
          targetPeerId: target,
          type: 'mute',
          payload: <String, dynamic>{'from': _userId, 'muted': muted},
        ));
      }
    }
    notifyListeners();
  }

  Future<void> toggleSpeaker() async {
    speakerOn = !speakerOn;
    try {
      await Helper.setSpeakerphoneOn(speakerOn);
    } catch (_) {}
    notifyListeners();
  }

  Future<void> flipCamera() async {
    final MediaStream? stream = _localStream;
    if (stream == null) return;
    final List<MediaStreamTrack> videoTracks = stream.getVideoTracks();
    if (videoTracks.isEmpty) return;
    try {
      await Helper.switchCamera(videoTracks.first);
      usingFrontCamera = !usingFrontCamera;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _disposeRenderer(RTCVideoRenderer? renderer) async {
    if (renderer == null) return;
    try {
      renderer.srcObject = null;
    } catch (_) {}
    try {
      await renderer.dispose().timeout(const Duration(seconds: 2));
    } catch (_) {}
  }

  Future<void> _disposeStream(MediaStream? stream) async {
    if (stream == null) return;
    for (final MediaStreamTrack track in stream.getTracks()) {
      try {
        await track.stop().timeout(const Duration(seconds: 2));
      } catch (_) {}
    }
    try {
      await stream.dispose().timeout(const Duration(seconds: 2));
    } catch (_) {}
  }

  Future<void> _closePeer(RTCPeerConnection pc) async {
    _videoSenders.remove(pc);
    pc.onIceCandidate = null;
    pc.onTrack = null;
    pc.onConnectionState = null;
    try {
      await pc.close().timeout(const Duration(seconds: 2));
    } catch (_) {}
    try {
      await pc.dispose().timeout(const Duration(seconds: 2));
    } catch (_) {}
  }

  Future<void> _removePeer(
    String remotePeerId, {
    String? reason,
    bool notifyOnEmpty = true,
  }) async {
    final RTCPeerConnection? pc = _peers.remove(remotePeerId);
    _pendingIce.remove(remotePeerId);
    _remoteDescSet.remove(remotePeerId);
    final MediaStream? remote = _remoteStreams.remove(remotePeerId);
    final RTCVideoRenderer? renderer = _remoteRenderers.remove(remotePeerId);
    _peerNames.remove(remotePeerId);
    _peerMuted.remove(remotePeerId);
    _peerOrder.remove(remotePeerId);
    if (pc != null) await _closePeer(pc);
    await _disposeStream(remote);
    await _disposeRenderer(renderer);
    if (_peerOrder.isEmpty) {
      if (reason != null && reason.isNotEmpty) lastError = reason;
      final bool answered = _logAnswered || connectedAt != null;
      final String status = answered
          ? 'completed'
          : (reason == 'Call declined.' ? 'declined' : 'missed');
      _finalizeCallLog(status: status);
      await _cleanup(ended: true);
      if (notifyOnEmpty) notifyListeners();
      return;
    }
    _syncPrimaryPeer();
    notifyListeners();
  }

  void _syncPrimaryPeer() {
    if (_peerOrder.isNotEmpty) {
      peerId = _peerOrder.first;
      peerName = _peerNames[peerId] ?? '';
    } else {
      peerId = null;
      peerName = '';
    }
  }

  Future<void> _cleanup({bool resetPhase = true, bool ended = false}) async {
    unawaited(_stopRingtone());
    try {
      _callTimer?.cancel();
    } catch (_) {}
    _callTimer = null;
    final Map<String, RTCPeerConnection> peers = Map<String, RTCPeerConnection>.from(_peers);
    _peers.clear();
    final List<RTCVideoRenderer> remoteRenderers =
        List<RTCVideoRenderer>.from(_remoteRenderers.values);
    _remoteRenderers.clear();
    final List<MediaStream> remoteStreams = List<MediaStream>.from(_remoteStreams.values);
    _remoteStreams.clear();
    final MediaStream? local = _localStream;
    _localStream = null;
    final RTCVideoRenderer? localRenderer = _localRenderer;
    _localRenderer = null;
    _renderersInitialized = false;
    await stopScreenShare();
    _screenStream = null;
    screenSharing = false;
    _videoSenders.clear();
    _pendingIce.clear();
    _remoteDescSet.clear();
    _peerNames.clear();
    _peerMuted.clear();
    _peerOrder.clear();
    muted = false;
    connectedAt = null;
    pendingIncoming = null;
    _logCallId = null;
    _logStartedAt = null;
    _logAnswered = false;
    _logFinalized = false;
    if (resetPhase) {
      phase = ended ? CallPhase.ended : CallPhase.idle;
      callId = null;
      peerId = null;
      if (!ended) peerName = '';
      notifyListeners();
    }
    for (final RTCPeerConnection pc in peers.values) {
      await _safeClosePeer(pc);
    }
    for (final RTCVideoRenderer renderer in remoteRenderers) {
      await _safeDisposeRenderer(renderer);
    }
    for (final MediaStream stream in remoteStreams) {
      await _safeDisposeStream(stream);
    }
    await _safeDisposeStream(local);
    await _safeDisposeRenderer(localRenderer);
    try {
      await SupabaseService.unsubscribeCallSignals().timeout(const Duration(seconds: 2));
    } catch (_) {}
    if (_listening && (_userId ?? '').isNotEmpty) {
      SupabaseService.subscribeCallSignals(userId: _userId!, onSignal: _onSignalRow);
    }
  }
}
