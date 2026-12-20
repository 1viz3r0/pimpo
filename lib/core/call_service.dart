import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';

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
  });

  final String callId;
  final String callerId;
  final String callerName;
  final String callerHandle;
  final bool video;
  final String offerSdp;
  final String signalId;

  String get displayName {
    if (callerName.trim().isNotEmpty) return callerName.trim();
    if (callerHandle.trim().isNotEmpty) return '@${callerHandle.trim()}';
    return 'Pimpo user';
  }
}

/// $0-budget 1-to-1 voice/video calling: WebRTC media + Google STUN +
/// Supabase Realtime signaling through the `call_signals` table.
class CallService extends ChangeNotifier {
  CallService._();

  static final CallService instance = CallService._();

  static const List<Map<String, dynamic>> iceServers = <Map<String, dynamic>>[
    <String, dynamic>{'urls': 'stun:stun.l.google.com:19302'},
    <String, dynamic>{'urls': 'stun:stun1.l.google.com:19302'},
  ];

  final RTCVideoRenderer localRenderer = RTCVideoRenderer();
  final RTCVideoRenderer remoteRenderer = RTCVideoRenderer();
  bool _renderersInitialized = false;

  String? _userId;
  String? _selfName;
  String? _selfHandle;
  bool _listening = false;

  RTCPeerConnection? _pc;
  MediaStream? _localStream;
  MediaStream? _remoteStream;
  final List<RTCIceCandidate> _pendingIce = <RTCIceCandidate>[];
  final Set<String> _seenSignalIds = <String>{};
  final Set<String> _handledOfferIds = <String>{};
  bool _remoteDescriptionSet = false;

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

  bool get inCall =>
      phase == CallPhase.outgoing ||
      phase == CallPhase.incoming ||
      phase == CallPhase.connecting ||
      phase == CallPhase.active;

  bool get hasLocalVideo => _localStream?.getVideoTracks().isNotEmpty ?? false;
  bool get hasRemoteVideo => _remoteStream?.getVideoTracks().isNotEmpty ?? false;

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

  /// Stops signaling and cleans up any active call (used on sign-out).
  Future<void> stopListening() async {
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
    final String from = (payload['from'] ?? row['from_user_id'] ?? '').toString().trim();
    if (from.isNotEmpty && from == me) return;
    if (callerId != me && calleeId != me) return;
    switch (type) {
      case 'offer':
        _handleOffer(signalId, rowCallId, callerId, calleeId, payload);
      case 'answer':
        _handleAnswer(rowCallId, payload);
      case 'ice':
        _handleIce(rowCallId, payload);
      case 'hangup':
        _handleRemoteEnd(rowCallId, declined: false);
      case 'decline':
        _handleRemoteEnd(rowCallId, declined: true);
    }
  }

  void _handleOffer(
    String signalId,
    String rowCallId,
    String callerId,
    String calleeId,
    Map<String, dynamic> payload,
  ) {
    final String me = _userId ?? '';
    if (me.isEmpty) return;
    final String from = (payload['from'] ?? callerId).toString().trim();
    final String effectiveCaller = callerId.isNotEmpty ? callerId : from;
    if (effectiveCaller.isEmpty || effectiveCaller == me) return;
    if (inCall) {
      unawaited(SupabaseService.insertCallSignal(
        id: newMeshId('sig'),
        callId: rowCallId,
        callerId: effectiveCaller,
        calleeId: calleeId.isNotEmpty ? calleeId : me,
        type: 'decline',
        payload: <String, dynamic>{'from': me},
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
    final IncomingCall call = IncomingCall(
      callId: rowCallId,
      callerId: effectiveCaller,
      callerName: callerName,
      callerHandle: callerHandle,
      video: video,
      offerSdp: sdp,
      signalId: signalId,
    );
    pendingIncoming = call;
    callId = rowCallId;
    peerId = effectiveCaller;
    peerName = call.displayName;
    isVideo = video;
    isCaller = false;
    muted = false;
    speakerOn = video;
    usingFrontCamera = true;
    connectedAt = null;
    lastError = null;
    phase = CallPhase.incoming;
    notifyListeners();
    onIncomingCall?.call(call);
  }

  void _handleAnswer(String rowCallId, Map<String, dynamic> payload) {
    if (phase != CallPhase.outgoing || callId != rowCallId || _pc == null) return;
    Object? rawSdp = payload['sdp'] ?? payload['answer'] ?? payload['description'];
    if (rawSdp is Map) rawSdp = rawSdp['sdp'];
    final String sdp = (rawSdp ?? '').toString();
    if (sdp.isEmpty) return;
    unawaited(() async {
      try {
        await _pc!.setRemoteDescription(RTCSessionDescription(sdp, 'answer'));
        _remoteDescriptionSet = true;
        await _flushPendingIce();
        if (phase == CallPhase.outgoing) {
          phase = CallPhase.connecting;
          notifyListeners();
        }
      } catch (_) {
        lastError = 'Call connection failed.';
        await _cleanup(ended: true);
        notifyListeners();
      }
    }());
  }

  void _handleIce(String rowCallId, Map<String, dynamic> payload) {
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
    if (_pc == null || !_remoteDescriptionSet) {
      _pendingIce.add(ice);
      return;
    }
    unawaited(() async {
      try {
        await _pc!.addCandidate(ice);
      } catch (_) {}
    }());
  }

  void _handleRemoteEnd(String rowCallId, {required bool declined}) {
    if (callId != rowCallId) return;
    if (phase == CallPhase.incoming) {
      pendingIncoming = null;
      onIncomingCancelled?.call(rowCallId);
      unawaited(_cleanup(resetPhase: true));
      notifyListeners();
      return;
    }
    if (inCall) {
      lastError = declined ? 'Call declined.' : null;
      unawaited(_cleanup(ended: true));
      notifyListeners();
    }
  }

  Future<bool> _sendSignal({
    required String type,
    required Map<String, dynamic> payload,
  }) async {
    final String? id = callId;
    final String? me = _userId;
    final String? peer = peerId;
    if (id == null || me == null || peer == null) return false;
    final String callerId = isCaller ? me : peer;
    final String calleeId = isCaller ? peer : me;
    return SupabaseService.insertCallSignal(
      id: newMeshId('sig'),
      callId: id,
      callerId: callerId,
      calleeId: calleeId,
      type: type,
      payload: payload,
    );
  }

  Future<bool> _ensureRenderers() async {
    if (_renderersInitialized) return true;
    try {
      await localRenderer.initialize();
      await remoteRenderer.initialize();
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
        if (!mic.isGranted) {
          lastError = 'Microphone permission denied.';
          return false;
        }
        if (video) {
          final PermissionStatus cam = await Permission.camera.request();
          if (!cam.isGranted) {
            lastError = 'Camera permission denied.';
            return false;
          }
        }
      }
      final Map<String, dynamic> constraints = <String, dynamic>{
        'audio': true,
        'video': video
            ? <String, dynamic>{
                'facingMode': 'user',
                'width': 1280,
                'height': 720,
              }
            : false,
      };
      _localStream = await navigator.mediaDevices.getUserMedia(constraints);
      if (_localStream == null) {
        lastError = 'Could not access camera or microphone.';
        return false;
      }
      if (video && _renderersInitialized) localRenderer.srcObject = _localStream;
      return true;
    } catch (_) {
      lastError = video ? 'Could not access camera or microphone.' : 'Could not access microphone.';
      return false;
    }
  }

  Future<void> _addLocalTracks() async {
    final MediaStream? stream = _localStream;
    final RTCPeerConnection? pc = _pc;
    if (stream == null || pc == null) return;
    for (final MediaStreamTrack track in stream.getTracks()) {
      await pc.addTrack(track, stream);
    }
  }

  void _wirePeerConnection() {
    final RTCPeerConnection? pc = _pc;
    if (pc == null) return;
    pc.onIceCandidate = (RTCIceCandidate candidate) {
      final String? value = candidate.candidate;
      if (value == null || value.isEmpty) return;
      unawaited(_sendSignal(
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
      if (event.streams.isNotEmpty) {
        _remoteStream = event.streams.first;
      }
      if (_renderersInitialized && _remoteStream != null) {
        remoteRenderer.srcObject = _remoteStream;
      }
      if (phase != CallPhase.active) {
        phase = CallPhase.active;
        connectedAt ??= DateTime.now();
      }
      unawaited(Helper.setSpeakerphoneOn(speakerOn));
      notifyListeners();
    };
    pc.onConnectionState = (RTCPeerConnectionState state) {
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        if (phase != CallPhase.active) {
          phase = CallPhase.active;
          connectedAt ??= DateTime.now();
        }
        notifyListeners();
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
        if (inCall) {
          lastError = 'Call disconnected.';
          unawaited(_cleanup(ended: true));
          notifyListeners();
        }
      }
    };
  }

  Future<void> _flushPendingIce() async {
    final RTCPeerConnection? pc = _pc;
    if (pc == null || !_remoteDescriptionSet || _pendingIce.isEmpty) return;
    final List<RTCIceCandidate> pending = List<RTCIceCandidate>.from(_pendingIce);
    _pendingIce.clear();
    for (final RTCIceCandidate candidate in pending) {
      try {
        await pc.addCandidate(candidate);
      } catch (_) {}
    }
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
    phase = CallPhase.outgoing;
    notifyListeners();
    try {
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
      _pc = await createPeerConnection(<String, dynamic>{
        'iceServers': iceServers,
        'sdpSemantics': 'unified-plan',
      });
      _wirePeerConnection();
      await _addLocalTracks();
      final RTCSessionDescription offer = await _pc!.createOffer();
      await _pc!.setLocalDescription(offer);
      final bool ok = await _sendSignal(
        type: 'offer',
        payload: <String, dynamic>{
          'sdp': offer.sdp,
          'type': offer.type,
          'video': video,
          'caller_name': _selfName ?? '',
          'caller_handle': _selfHandle ?? '',
          'from': me,
        },
      );
      if (!ok) {
        lastError = 'Could not reach the call service.';
        await _cleanup(ended: true);
        notifyListeners();
        return false;
      }
      unawaited(Helper.setSpeakerphoneOn(speakerOn));
      return true;
    } catch (_) {
      lastError = 'Could not start the call.';
      await _cleanup(ended: true);
      notifyListeners();
      return false;
    }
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
    phase = CallPhase.connecting;
    notifyListeners();
    try {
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
      _pc = await createPeerConnection(<String, dynamic>{
        'iceServers': iceServers,
        'sdpSemantics': 'unified-plan',
      });
      _wirePeerConnection();
      await _addLocalTracks();
      await _pc!.setRemoteDescription(RTCSessionDescription(call.offerSdp, 'offer'));
      _remoteDescriptionSet = true;
      await _flushPendingIce();
      final RTCSessionDescription answer = await _pc!.createAnswer();
      await _pc!.setLocalDescription(answer);
      await _sendSignal(
        type: 'answer',
        payload: <String, dynamic>{
          'sdp': answer.sdp,
          'type': answer.type,
          'from': me,
        },
      );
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

  Future<void> declineCall(IncomingCall call) async {
    final String me = _userId ?? '';
    if (me.isNotEmpty) {
      unawaited(SupabaseService.insertCallSignal(
        id: newMeshId('sig'),
        callId: call.callId,
        callerId: call.callerId,
        calleeId: me,
        type: 'decline',
        payload: <String, dynamic>{'from': me},
      ));
    }
    if (pendingIncoming?.callId == call.callId) pendingIncoming = null;
    if (callId == call.callId && phase == CallPhase.incoming) {
      await _cleanup(resetPhase: true);
    }
    onIncomingCancelled?.call(call.callId);
    notifyListeners();
  }

  Future<void> endCall() async {
    if (callId != null && peerId != null && inCall) {
      unawaited(_sendSignal(type: 'hangup', payload: <String, dynamic>{'from': _userId}));
    }
    await _cleanup(ended: true);
    notifyListeners();
  }

  void toggleMute() {
    muted = !muted;
    final MediaStream? stream = _localStream;
    if (stream != null) {
      for (final MediaStreamTrack track in stream.getAudioTracks()) {
        track.enabled = !muted;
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

  Future<void> _cleanup({bool resetPhase = true, bool ended = false}) async {
    final RTCPeerConnection? pc = _pc;
    _pc = null;
    if (pc != null) {
      pc.onIceCandidate = null;
      pc.onTrack = null;
      pc.onConnectionState = null;
      try {
        await pc.close();
      } catch (_) {}
      try {
        await pc.dispose();
      } catch (_) {}
    }
    final MediaStream? local = _localStream;
    _localStream = null;
    if (local != null) {
      for (final MediaStreamTrack track in local.getTracks()) {
        try {
          await track.stop();
        } catch (_) {}
      }
      try {
        await local.dispose();
      } catch (_) {}
    }
    final MediaStream? remote = _remoteStream;
    _remoteStream = null;
    if (remote != null) {
      for (final MediaStreamTrack track in remote.getTracks()) {
        try {
          await track.stop();
        } catch (_) {}
      }
      try {
        await remote.dispose();
      } catch (_) {}
    }
    if (_renderersInitialized) {
      try {
        localRenderer.srcObject = null;
      } catch (_) {}
      try {
        remoteRenderer.srcObject = null;
      } catch (_) {}
    }
    _pendingIce.clear();
    _remoteDescriptionSet = false;
    muted = false;
    connectedAt = null;
    pendingIncoming = null;
    if (resetPhase) {
      phase = ended ? CallPhase.ended : CallPhase.idle;
      callId = null;
      peerId = null;
      if (!ended) peerName = '';
    }
  }
}
