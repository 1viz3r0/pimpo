import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';
import 'package:nearby_connections/nearby_connections.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'crypto_bridge.dart';
import 'mesh_models.dart';

/// Result of handing a packet to the offline mesh.
class MeshSendResult {
  const MeshSendResult({required this.packetId, required this.routes, required this.queued});

  final String packetId;
  final int routes;
  final bool queued;
}

typedef MeshPacketHandler = void Function(MeshPacket packet, String transport);
typedef MeshDeliveryHandler = void Function(String packetId, int hops, String transport);
typedef MeshVoidHandler = void Function();

/// Common contract for every transport carried by the mesh engine. All
/// transports share the same JSON packet schema and packetId deduplication
/// lives centrally in [MeshEngine].
abstract class PimpoTransportBridge {
  String get id;
  String get label;
  bool get isActive;

  Future<void> start();
  Future<void> stop();

  Future<int> send(
    MeshPacket packet, {
    MeshPeer? targetPeer,
    String? excludePeerId,
    String? excludeEndpointId,
    String? excludeHost,
  });
}

/// Platform-adaptive mesh engine running three transports simultaneously:
///
/// 1. Worldwide free 24/7 Internet relay: MQTT over TLS to broker.emqx.io
///    (fallback broker.hivemq.com) on pimpo/mesh/v1/global and .../sos.
/// 2. Android offline mesh: Nearby Connections P2P_CLUSTER (BLE + Wi-Fi Direct).
/// 3. LAN offline mesh: UDP broadcast :45454 + TCP :45455 for Android <-> Linux.
class MeshEngine {
  MeshEngine({
    required SharedPreferences prefs,
    required this.identity,
    required this.onPacket,
    required this.onDelivered,
    required this.onChanged,
    this.crypto,
  }) : _prefs = prefs {
    relayMode = _prefs.getBool(_kRelayMode) ?? true;
    bleEnabled = _prefs.getBool(_kBle) ?? true;
    wifiEnabled = _prefs.getBool(_kWifi) ?? true;
    loraEnabled = _prefs.getBool(_kLora) ?? false;
    _loadDtnQueue();
    _lan = LanTransportBridge(
      beaconEnvelope: _beaconEnvelope,
      packetEnvelope: _packetEnvelope,
      peersProvider: () => _peers.values.toList(),
      onFrame: _handleLanFrame,
      onChanged: _onTransportChanged,
    );
    _nearby = NearbyTransportBridge(
      displayName: () => identity.name,
      onPacket: _handleNearbyPacket,
      onPeerConnected: _handleNearbyConnected,
      onPeerDisconnected: _handleNearbyDisconnected,
      onChanged: _onTransportChanged,
    );
    _internet = InternetRelayTransport(
      identityId: () => identity.id,
      onPacket: _handleInternetPacket,
      onChanged: _onTransportChanged,
    );
    _transports = <PimpoTransportBridge>[_internet, _nearby, _lan];
  }

  static const int lanPort = LanTransportBridge.udpPort;
  static const int tcpPort = LanTransportBridge.tcpPort;
  static const String serviceId = NearbyTransportBridge.serviceId;

  static const String _kRelayMode = 'pimpo_relay_mode';
  static const String _kBle = 'pimpo_ble_enabled';
  static const String _kWifi = 'pimpo_wifi_enabled';
  static const String _kLora = 'pimpo_lora_enabled';
  static const String _kDtn = 'pimpo_dtn_queue_v1';

  final SharedPreferences _prefs;
  MeshIdentity identity;
  final PimpoCryptoBridge? crypto;
  final MeshPacketHandler onPacket;
  final MeshDeliveryHandler onDelivered;
  final MeshVoidHandler onChanged;

  late final LanTransportBridge _lan;
  late final NearbyTransportBridge _nearby;
  late final InternetRelayTransport _internet;
  late final List<PimpoTransportBridge> _transports;

  bool relayMode = true;
  bool bleEnabled = true;
  bool wifiEnabled = true;
  bool loraEnabled = false;

  bool _started = false;
  bool _disposed = false;
  bool _flushing = false;
  String? lastTransportError;
  DateTime? lastBeaconAt;
  DateTime? lastPingAt;

  Timer? _beaconTimer;
  Timer? _dtnTimer;
  Timer? _sweepTimer;

  final LinkedHashSet<String> _seen = LinkedHashSet<String>();
  final List<MeshPacket> _dtn = <MeshPacket>[];
  final Map<String, MeshPeer> _peers = <String, MeshPeer>{};
  final Map<String, DateTime> _lastBeaconReply = <String, DateTime>{};

  int get realPeerCount => _peers.length;
  int get queuedCount => _dtn.length;
  int get seenCount => _seen.length;
  List<MeshPeer> get peers => List<MeshPeer>.unmodifiable(_peers.values);
  List<MeshPacket> get queuedPackets => List<MeshPacket>.unmodifiable(_dtn);
  bool get lanActive => _lan.isActive;
  bool get nearbyActive => _nearby.isActive;
  bool get internetActive => _internet.isActive;
  String? get internetBroker => _internet.broker;
  bool get meshActive => lanActive || nearbyActive;
  bool get isRunning => _started && !_disposed;
  String get transportLabel => Platform.isAndroid
      ? 'Internet relay + Nearby + LAN bridge'
      : 'Internet relay + UDP $lanPort + TCP $tcpPort';

  void _notify() {
    if (!_disposed) onChanged();
  }

  void updateIdentity(MeshIdentity next) {
    identity = next;
    _notify();
  }

  void _onTransportChanged() {
    if (_disposed) return;
    unawaited(_flushDtn());
    _notify();
  }

  // ---------------------------------------------------------------------------
  // Lifecycle
  // ---------------------------------------------------------------------------

  Future<void> start() async {
    if (_started || _disposed) return;
    _started = true;
    if (wifiEnabled) {
      await _lan.start();
    }
    if (Platform.isAndroid && bleEnabled) {
      await _nearby.start();
    }
    unawaited(_internet.start());
    _beaconTimer = Timer.periodic(const Duration(seconds: 4), (_) => _broadcastBeacon());
    _dtnTimer = Timer.periodic(const Duration(seconds: 5), (_) => unawaited(_flushDtn()));
    _sweepTimer = Timer.periodic(const Duration(seconds: 12), (_) {
      _sweepPeers();
      unawaited(_lan.refreshTargets());
    });
    if (wifiEnabled) _broadcastBeacon();
    unawaited(_flushDtn());
    _notify();
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _beaconTimer?.cancel();
    _dtnTimer?.cancel();
    _sweepTimer?.cancel();
    await _lan.stop();
    if (Platform.isAndroid) {
      await _nearby.stop();
    }
    await _internet.stop();
    _persistDtnQueue();
  }

  // ---------------------------------------------------------------------------
  // Incoming entry points from the three transport bridges
  // ---------------------------------------------------------------------------

  void _handleNearbyPacket(MeshPacket packet, String endpointId) {
    unawaited(
      handleIncomingPacket(
        packet,
        transport: 'BLE + Wi-Fi Direct',
        excludeEndpointId: endpointId,
        excludePeerId: 'nearby-$endpointId',
      ),
    );
  }

  void _handleNearbyConnected(String endpointId, String name) {
    if (_disposed) return;
    final String peerId = 'nearby-$endpointId';
    _upsertPeer(
      MeshPeer(
        id: peerId,
        name: name,
        transport: 'BLE + Wi-Fi Direct',
        location: 'Nearby',
        distanceKm: _estimateDistanceKm(peerId),
        angleRadians: _estimateAngle(peerId),
        signal: 70 + (_stableHash(peerId) % 28),
        relayDepth: 1,
        lastSeen: DateTime.now(),
        endpointId: endpointId,
      ),
      notify: true,
    );
    unawaited(_flushDtn());
  }

  void _handleNearbyDisconnected(String endpointId) {
    _peers.remove('nearby-$endpointId');
    _notify();
  }

  void _handleInternetPacket(MeshPacket packet, String transport) {
    unawaited(handleIncomingPacket(packet, transport: transport));
  }

  void _handleLanFrame(String raw, String host, bool viaTcp) {
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      return;
    }
    if (decoded is! Map) return;
    final Map<String, dynamic> envelope = Map<String, dynamic>.from(decoded);
    if (envelope['pimpo'] != 1) return;
    final String kind = (envelope['kind'] ?? '').toString();

    if (kind == 'beacon') {
      _handleBeacon(envelope, host);
      return;
    }
    if (kind != 'packet') return;
    final Object? rawPacket = envelope['packet'];
    if (rawPacket is! Map) return;
    final MeshPacket packet = MeshPacket.fromJson(Map<String, dynamic>.from(rawPacket));
    if (packet.senderId == identity.id) return;
    final String transport = viaTcp ? 'TCP relay' : 'LAN UDP';
    unawaited(
      handleIncomingPacket(
        packet,
        transport: transport,
        excludeHost: host,
        excludePeerId: envelope['from']?.toString() ?? packet.senderId,
        sourceHost: host,
        sourceTcpPort: viaTcp ? tcpPort : null,
      ),
    );
  }

  void _handleBeacon(Map<String, dynamic> envelope, String host) {
    final String id = (envelope['id'] ?? '').toString();
    if (id.isEmpty || id == identity.id) return;
    final String name = (envelope['name'] ?? 'LAN peer').toString();
    final int? peerTcp = (envelope['tcp'] as num?)?.toInt();
    final DateTime now = DateTime.now();
    final MeshPeer? existing = _peers[id];
    final bool isNew = existing == null;
    if (existing != null) {
      final bool endpointPeer = existing.endpointId != null && existing.host == null;
      if (endpointPeer) {
        _lastBeaconReply[id] = now;
        return;
      }
    }
    final bool changed = isNew || existing.host != host || existing.tcpPort != peerTcp || existing.name != name;
    _upsertPeer(
      MeshPeer(
        id: id,
        name: name,
        transport: 'LAN UDP + TCP',
        location: 'Local network',
        distanceKm: _estimateDistanceKm(id),
        angleRadians: _estimateAngle(id),
        signal: 62 + (_stableHash(id) % 35),
        relayDepth: 1,
        lastSeen: now,
        host: host,
        tcpPort: peerTcp != null && peerTcp > 0 ? peerTcp : tcpPort,
      ),
      notify: changed,
    );

    final DateTime? lastReply = _lastBeaconReply[id];
    if (lastReply == null || now.difference(lastReply) > const Duration(milliseconds: 2500)) {
      _lastBeaconReply[id] = now;
      _lan.sendBeaconTo(host);
    }
    if (isNew || changed) {
      unawaited(_flushDtn());
    }
  }

  void _notePacketSender(MeshPacket packet, {required String host, int? tcpPort, required String transport}) {
    if (_peers.containsKey(packet.senderId) || packet.senderId == identity.id) return;
    _upsertPeer(
      MeshPeer(
        id: packet.senderId,
        name: packet.senderName,
        transport: transport,
        location: 'Local network',
        distanceKm: _estimateDistanceKm(packet.senderId),
        angleRadians: _estimateAngle(packet.senderId),
        signal: 60 + (_stableHash(packet.senderId) % 36),
        relayDepth: max(1, packet.hops),
        lastSeen: DateTime.now(),
        host: host,
        tcpPort: tcpPort ?? MeshEngine.tcpPort,
      ),
      notify: true,
    );
  }

  void _noteInternetSender(MeshPacket packet) {
    final MeshPeer? existing = _peers[packet.senderId];
    if (existing != null) {
      _peers[existing.id] = existing.copyWith(
        lastSeen: DateTime.now(),
        relayDepth: max(existing.relayDepth, max(1, packet.hops)),
      );
      return;
    }
    final int hash = _stableHash(packet.senderId);
    _upsertPeer(
      MeshPeer(
        id: packet.senderId,
        name: packet.senderName,
        transport: 'Internet relay',
        location: 'Worldwide relay',
        distanceKm: 12.0 + (hash % 40) / 10.0,
        angleRadians: _estimateAngle(packet.senderId),
        signal: 72 + (hash % 26),
        relayDepth: max(1, packet.hops),
        lastSeen: DateTime.now(),
        supportsVoice: false,
        supportsSos: true,
      ),
      notify: false,
    );
  }

  double _estimateDistanceKm(String id) => 0.30 + (_stableHash(id) % 55) / 100.0;

  double _estimateAngle(String id) => (_stableHash(id) % 360) * pi / 180.0;

  int _stableHash(String value) {
    int hash = 17;
    for (final int unit in value.codeUnits) {
      hash = (hash * 31 + unit) & 0x7FFFFFFF;
    }
    return hash;
  }

  void _upsertPeer(MeshPeer peer, {required bool notify}) {
    _peers[peer.id] = peer;
    if (notify) _notify();
  }

  void _sweepPeers() {
    if (_disposed) return;
    final DateTime cutoff = DateTime.now().subtract(const Duration(seconds: 35));
    final int before = _peers.length;
    _peers.removeWhere((String id, MeshPeer peer) {
      if (peer.endpointId != null && _nearby.isConnected(peer.endpointId!)) return false;
      return peer.lastSeen.isBefore(cutoff);
    });
    if (_peers.length != before) _notify();
  }

  Map<String, dynamic> _beaconEnvelope() => <String, dynamic>{
        'pimpo': 1,
        'kind': 'beacon',
        'id': identity.id,
        'name': identity.name,
        'tcp': _lan.tcpActive ? tcpPort : 0,
        'radios': <String>[
          if (bleEnabled) 'ble',
          if (wifiEnabled) 'wifi',
          if (loraEnabled) 'lora',
        ],
        'relay': relayMode,
        'ts': DateTime.now().millisecondsSinceEpoch,
      };

  Map<String, dynamic> _packetEnvelope(MeshPacket packet) => <String, dynamic>{
        'pimpo': 1,
        'kind': 'packet',
        'from': identity.id,
        'packet': packet.toJson(),
      };

  void _broadcastBeacon() {
    if (!_started || _disposed || !wifiEnabled) return;
    if (!_lan.udpActive) return;
    lastBeaconAt = DateTime.now();
    _lan.broadcastBeacon();
  }

  // ---------------------------------------------------------------------------
  // Sending, relaying, DTN queue and deduplication
  // ---------------------------------------------------------------------------

  Future<MeshSendResult> sendPacket(MeshPacket packet, {MeshPeer? targetPeer}) async {
    if (_disposed) return MeshSendResult(packetId: packet.id, routes: 0, queued: true);
    MeshPacket outgoing = packet;
    final PimpoCryptoBridge? bridge = crypto;
    if (bridge != null) {
      try {
        final Map<String, dynamic> signed = await bridge.signPacket(packet.toJson());
        outgoing = MeshPacket.fromJson(signed);
      } catch (_) {
        outgoing = packet;
      }
    }
    if (_disposed) return MeshSendResult(packetId: packet.id, routes: 0, queued: true);
    _remember(outgoing.id);
    int routes = 0;
    if (!_disposed) {
      routes = await _transmit(outgoing, targetPeer: targetPeer);
    }
    if (routes == 0) {
      _enqueue(outgoing);
    }
    _notify();
    return MeshSendResult(packetId: packet.id, routes: routes, queued: routes == 0);
  }

  /// Removes a packet from DTN once an ambient local relay has confirmed it.
  void confirmLocalRelay(String packetId) {
    final int before = _dtn.length;
    _dtn.removeWhere((MeshPacket p) => p.id == packetId);
    if (_dtn.length != before) {
      _persistDtnQueue();
      _notify();
    }
  }

  Future<int> pingMesh() async {
    lastPingAt = DateTime.now();
    _broadcastBeacon();
    await _flushDtn();
    _notify();
    return _peers.length;
  }

  Future<void> _flushDtn() async {
    if (_flushing || _disposed || _dtn.isEmpty) return;
    if (!wifiEnabled && !nearbyActive && !internetActive) return;
    _flushing = true;
    try {
      final List<MeshPacket> pending = List<MeshPacket>.of(_dtn)
        ..sort((MeshPacket a, MeshPacket b) {
          final int pa = a.type == PacketType.sos ? 0 : 1;
          final int pb = b.type == PacketType.sos ? 0 : 1;
          if (pa != pb) return pa.compareTo(pb);
          return a.timestamp.compareTo(b.timestamp);
        });
      for (final MeshPacket packet in pending) {
        if (_disposed) break;
        final int routes = await _transmit(packet);
        if (routes > 0) {
          _dtn.removeWhere((MeshPacket p) => p.id == packet.id);
          final String transport = internetActive
              ? 'Internet relay'
              : (nearbyActive ? 'Nearby' : 'LAN');
          onDelivered(packet.id, 1, transport);
          _persistDtnQueue();
        }
      }
    } finally {
      _flushing = false;
      _notify();
    }
  }

  Future<int> _transmit(
    MeshPacket packet, {
    MeshPeer? targetPeer,
    String? excludePeerId,
    String? excludeEndpointId,
    String? excludeHost,
  }) async {
    int routes = 0;
    for (final PimpoTransportBridge bridge in _transports) {
      if (!bridge.isActive) continue;
      try {
        final int sent = await bridge.send(
          packet,
          targetPeer: targetPeer,
          excludePeerId: excludePeerId,
          excludeEndpointId: excludeEndpointId,
          excludeHost: excludeHost,
        );
        routes += sent;
      } catch (_) {
        // A single radio failing never blocks the other active transports.
      }
    }
    return routes;
  }

  Future<bool> handleIncomingPacket(
    MeshPacket packet, {
    required String transport,
    String? excludePeerId,
    String? excludeEndpointId,
    String? excludeHost,
    String? sourceHost,
    int? sourceTcpPort,
  }) async {
    if (_disposed) return false;
    if (packet.senderId == identity.id) return false;
    final PimpoCryptoBridge? bridge = crypto;
    if (bridge != null) {
      bool valid = false;
      try {
        valid = await bridge.verifyPacket(packet.toJson());
      } catch (_) {
        valid = false;
      }
      if (!valid) return false;
    }
    if (_disposed) return false;
    if (!_remember(packet.id)) return false;
    if (sourceHost != null) {
      _notePacketSender(packet, host: sourceHost, tcpPort: sourceTcpPort, transport: transport);
    } else if (transport == 'Internet relay') {
      _noteInternetSender(packet);
    } else if (_peers.containsKey(packet.senderId)) {
      final MeshPeer peer = _peers[packet.senderId]!;
      _peers[peer.id] = peer.copyWith(
        lastSeen: DateTime.now(),
        relayDepth: max(peer.relayDepth, packet.hops),
      );
    }

    onPacket(packet, transport);

    final bool priorityOverride = packet.type == PacketType.sos;
    if (packet.ttl > 1 && (relayMode || priorityOverride)) {
      final MeshPacket relayed = packet.copyWith(ttl: packet.ttl - 1, hops: packet.hops + 1);
      unawaited(
        _transmit(
          relayed,
          excludePeerId: excludePeerId,
          excludeEndpointId: excludeEndpointId,
          excludeHost: excludeHost,
        ),
      );
    }
    _notify();
    return true;
  }

  bool _remember(String packetId) {
    final bool added = _seen.add(packetId);
    while (_seen.length > 2048) {
      _seen.remove(_seen.first);
    }
    return added;
  }

  void _enqueue(MeshPacket packet) {
    _dtn.removeWhere((MeshPacket p) => p.id == packet.id);
    _dtn.add(packet);
    if (_dtn.length > 120) {
      _dtn.removeRange(0, _dtn.length - 120);
    }
    _persistDtnQueue();
  }

  void _loadDtnQueue() {
    final String? raw = _prefs.getString(_kDtn);
    if (raw == null) return;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is List) {
        for (final Object? entry in decoded) {
          if (entry is Map) {
            _dtn.add(MeshPacket.fromJson(Map<String, dynamic>.from(entry)));
          }
        }
      }
    } catch (_) {
      // Ignore a corrupt queue and continue with an empty store.
    }
  }

  void _persistDtnQueue() {
    try {
      unawaited(_prefs.setString(_kDtn, jsonEncode(_dtn.map((MeshPacket p) => p.toJson()).toList())));
    } catch (_) {
      // Persistence is best-effort after the controller is detached.
    }
  }

  // ---------------------------------------------------------------------------
  // Radio + relay switches
  // ---------------------------------------------------------------------------

  void setRelayMode(bool value) {
    relayMode = value;
    unawaited(_prefs.setBool(_kRelayMode, value));
    _notify();
  }

  void setBleEnabled(bool value) {
    bleEnabled = value;
    unawaited(_prefs.setBool(_kBle, value));
    if (Platform.isAndroid) {
      if (value && _started) {
        unawaited(_nearby.start());
      } else if (!value) {
        unawaited(_nearby.stop());
        _peers.removeWhere((String id, MeshPeer peer) => peer.endpointId != null);
      }
    }
    _notify();
  }

  void setWifiEnabled(bool value) {
    if (wifiEnabled == value) return;
    wifiEnabled = value;
    unawaited(_prefs.setBool(_kWifi, value));
    if (value && _started) {
      unawaited(_lan.start().then((_) => _broadcastBeacon()));
    } else if (!value) {
      unawaited(_lan.stop());
      _peers.removeWhere((String id, MeshPeer peer) {
        if (peer.endpointId != null) return false;
        final String lower = peer.transport.toLowerCase();
        return lower.contains('lan') || lower.contains('udp') || lower.contains('tcp');
      });
    }
    _notify();
  }

  void setLoraEnabled(bool value) {
    loraEnabled = value;
    unawaited(_prefs.setBool(_kLora, value));
    _broadcastBeacon();
    _notify();
  }

  /// Stable per-peer angle for transport peers without seeded positions.
  double angleForPeer(String id) => _estimateAngle(id);
}

// -----------------------------------------------------------------------------
// World-wide free Internet relay: MQTT over TLS (EMQX primary, HiveMQ fallback)
// -----------------------------------------------------------------------------

class InternetRelayTransport implements PimpoTransportBridge {
  InternetRelayTransport({
    required this.identityId,
    required this.onPacket,
    required this.onChanged,
  });

  static const String globalTopic = 'pimpo/mesh/v1/global';
  static const String sosTopic = 'pimpo/mesh/v1/sos';
  static const int port = 8883;
  static const List<String> brokers = <String>['broker.emqx.io', 'broker.hivemq.com'];

  final String Function() identityId;
  final void Function(MeshPacket packet, String transport) onPacket;
  final void Function() onChanged;

  MqttServerClient? _client;
  MqttServerClient? _listeningClient;
  MqttServerClient? _subscribedClient;
  StreamSubscription<List<MqttReceivedMessage<MqttMessage>>>? _updatesSub;
  Timer? _retryTimer;
  Timer? _failoverTimer;
  bool _active = false;
  bool _connecting = false;
  bool _stopped = true;
  String? _broker;
  String? lastError;

  String? get broker => _broker;

  @override
  String get id => 'internet-relay';

  @override
  String get label => 'Internet relay (MQTT/TLS)';

  @override
  bool get isActive => _active;

  String _clientId() {
    final String clean = identityId().replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    final String tail = clean.length > 14 ? clean.substring(clean.length - 14) : clean;
    return 'pimpo$tail';
  }

  MqttServerClient _buildClient(String broker) {
    final MqttServerClient client = MqttServerClient.withPort(broker, _clientId(), port);
    client.secure = true;
    client.autoReconnect = true;
    client.resubscribeOnAutoReconnect = true;
    client.logging(on: false);
    client.keepAlivePeriod = 30;
    client.connectTimeoutPeriod = 5000;
    client.socketTimeout = 6000;
    client.connectionTimeout = 8000;
    client.onConnected = () => _markConnected(client, broker);
    client.onDisconnected = () {
      if (!identical(_client, client) || _stopped) return;
      _active = false;
      _subscribedClient = null;
      onChanged();
      _scheduleFailover(client);
    };
    return client;
  }

  void _markConnected(MqttServerClient client, String broker) {
    if (_stopped || !identical(_client, client)) return;
    final bool wasActive = _active;
    _broker = broker;
    _active = true;
    lastError = null;
    _listenClient(client);
    if (!identical(_subscribedClient, client)) {
      _subscribe(client);
      _subscribedClient = client;
    }
    if (!wasActive) onChanged();
  }

  void _listenClient(MqttServerClient client) {
    if (identical(_listeningClient, client) && _updatesSub != null) return;
    unawaited(_updatesSub?.cancel());
    _listeningClient = client;
    _updatesSub = client.updates?.listen((List<MqttReceivedMessage<MqttMessage>> messages) {
      for (final MqttReceivedMessage<MqttMessage> received in messages) {
        final MqttMessage message = received.payload;
        if (message is! MqttPublishMessage) continue;
        String raw;
        try {
          raw = utf8.decode(message.payload.message.toList(), allowMalformed: true).trim();
        } catch (_) {
          continue;
        }
        if (raw.isEmpty) continue;
        final MeshPacket? packet = MeshPacket.tryParse(raw);
        if (packet != null) onPacket(packet, 'Internet relay');
      }
    });
  }

  void _subscribe(MqttServerClient client) {
    try {
      if (client.connectionStatus?.state != MqttConnectionState.connected) return;
      client.subscribe(globalTopic, MqttQos.atLeastOnce);
      client.subscribe(sosTopic, MqttQos.atLeastOnce);
    } catch (_) {
      // Subscription is retried on the next reconnect / connection callback.
    }
  }

  void _scheduleFailover(MqttServerClient client) {
    _failoverTimer?.cancel();
    _failoverTimer = Timer(const Duration(seconds: 4), () {
      if (_stopped || _active || !identical(_client, client)) return;
      _teardownClient();
      unawaited(_ensureConnected());
    });
  }

  void _teardownClient() {
    _failoverTimer?.cancel();
    _failoverTimer = null;
    unawaited(_updatesSub?.cancel());
    _updatesSub = null;
    final MqttServerClient? client = _client;
    _client = null;
    _listeningClient = null;
    _subscribedClient = null;
    _active = false;
    _broker = null;
    try {
      client?.disconnect();
    } catch (_) {
      // Best-effort socket teardown.
    }
  }

  Future<void> _ensureConnected() async {
    if (_stopped || _active || _connecting) return;
    if (_client != null) {
      final MqttConnectionState? state = _client!.connectionStatus?.state;
      if (state == MqttConnectionState.connected) {
        _markConnected(_client!, _broker ?? brokers.first);
      } else {
        _scheduleFailover(_client!);
      }
      return;
    }
    _connecting = true;
    try {
      for (final String broker in brokers) {
        if (_stopped) break;
        final MqttServerClient client = _buildClient(broker);
        _client = client;
        try {
          await client.connect().timeout(const Duration(seconds: 9));
        } catch (_) {
          // No internet / broker unreachable: retry silently later.
        }
        if (_stopped) break;
        if (identical(_client, client) &&
            client.connectionStatus?.state == MqttConnectionState.connected) {
          _markConnected(client, broker);
          break;
        }
        if (identical(_client, client)) _client = null;
        _listeningClient = null;
        _subscribedClient = null;
        unawaited(_updatesSub?.cancel());
        _updatesSub = null;
        try {
          client.disconnect();
        } catch (_) {}
      }
      if (!_active) {
        _broker = null;
        onChanged();
      }
    } finally {
      _connecting = false;
    }
  }

  @override
  Future<void> start() async {
    if (!_stopped) return;
    _stopped = false;
    _retryTimer = Timer.periodic(const Duration(seconds: 20), (_) => unawaited(_ensureConnected()));
    unawaited(_ensureConnected());
  }

  @override
  Future<void> stop() async {
    _stopped = true;
    _retryTimer?.cancel();
    _retryTimer = null;
    _teardownClient();
    onChanged();
  }

  @override
  Future<int> send(
    MeshPacket packet, {
    MeshPeer? targetPeer,
    String? excludePeerId,
    String? excludeEndpointId,
    String? excludeHost,
  }) async {
    if (!_active) return 0;
    if (targetPeer != null && targetPeer.host != null && targetPeer.endpointId == null) {
      return 0;
    }
    final MqttServerClient? client = _client;
    if (client == null || client.connectionStatus?.state != MqttConnectionState.connected) {
      _active = false;
      return 0;
    }
    try {
      _publish(client, globalTopic, packet.wire);
      if (packet.type == PacketType.sos) {
        _publish(client, sosTopic, packet.wire);
      }
      return 1;
    } catch (_) {
      _active = false;
      onChanged();
      return 0;
    }
  }

  void _publish(MqttServerClient client, String topic, String wire) {
    final MqttClientPayloadBuilder builder = MqttClientPayloadBuilder()..addUTF8String(wire);
    client.publishMessage(topic, MqttQos.atLeastOnce, builder.payload!);
  }
}

// -----------------------------------------------------------------------------
// Android offline mesh: Nearby Connections (BLE + Wi-Fi Direct, P2P_CLUSTER)
// -----------------------------------------------------------------------------

class NearbyTransportBridge implements PimpoTransportBridge {
  NearbyTransportBridge({
    required this.displayName,
    required this.onPacket,
    required this.onPeerConnected,
    required this.onPeerDisconnected,
    required this.onChanged,
  });

  static const String serviceId = 'com.pimpo.mesh';

  final String Function() displayName;
  final void Function(MeshPacket packet, String endpointId) onPacket;
  final void Function(String endpointId, String name) onPeerConnected;
  final void Function(String endpointId) onPeerDisconnected;
  final void Function() onChanged;

  bool _active = false;
  bool _starting = false;
  bool _stopped = true;
  String? lastError;
  final Map<String, String> _names = <String, String>{};
  final Map<String, String> _connected = <String, String>{};
  final Set<String> _connecting = <String>{};

  @override
  String get id => 'nearby';

  @override
  String get label => 'BLE + Wi-Fi Direct';

  @override
  bool get isActive => _active;

  bool isConnected(String endpointId) => _connected.containsKey(endpointId);

  Future<void> _requestAndroidPermissions() async {
    if (!Platform.isAndroid) return;
    try {
      final Map<Permission, PermissionStatus> statuses = await <Permission>[
        Permission.locationWhenInUse,
        Permission.bluetoothScan,
        Permission.bluetoothAdvertise,
        Permission.bluetoothConnect,
        Permission.nearbyWifiDevices,
      ].request();
      final int denied = statuses.values.where((PermissionStatus s) => !s.isGranted).length;
      if (denied > 0) {
        lastError = '$denied Nearby permission(s) not granted — LAN bridge stays active';
      }
    } catch (error) {
      lastError = 'Nearby permissions unavailable: $error';
    }
  }

  @override
  Future<void> start() async {
    if (!Platform.isAndroid) return;
    _stopped = false;
    if (_active || _starting) return;
    _starting = true;
    try {
      await _requestAndroidPermissions();
      if (_stopped) return;
      final bool advertising = await Nearby().startAdvertising(
        displayName(),
        Strategy.P2P_CLUSTER,
        serviceId: serviceId,
        onConnectionInitiated: _onInitiated,
        onConnectionResult: _onResult,
        onDisconnected: _onDisconnected,
      );
      final bool discovering = await Nearby().startDiscovery(
        displayName(),
        Strategy.P2P_CLUSTER,
        serviceId: serviceId,
        onEndpointFound: _onFound,
        onEndpointLost: _onLost,
      );
      _active = advertising || discovering;
      if (_active) lastError = null;
    } catch (error) {
      _active = false;
      lastError = 'Nearby Connections unavailable — LAN bridge active';
    } finally {
      _starting = false;
      onChanged();
    }
  }

  @override
  Future<void> stop() async {
    if (!Platform.isAndroid) return;
    _stopped = true;
    final bool wasActive = _active;
    _active = false;
    _connecting.clear();
    _connected.clear();
    _names.clear();
    if (wasActive) {
      try {
        await Nearby().stopAdvertising();
        await Nearby().stopDiscovery();
        await Nearby().stopAllEndpoints();
      } catch (_) {
        // Radio teardown is best-effort when the activity is going away.
      }
    }
    onChanged();
  }

  void _onInitiated(String endpointId, ConnectionInfo info) {
    if (_stopped) return;
    _names[endpointId] = info.endpointName;
    unawaited(_accept(endpointId));
  }

  Future<void> _accept(String endpointId) async {
    try {
      await Nearby().acceptConnection(
        endpointId,
        onPayLoadRecieved: _onPayload,
        onPayloadTransferUpdate: (String endpointId, PayloadTransferUpdate update) {},
      );
    } catch (_) {
      _connecting.remove(endpointId);
    }
  }

  void _onFound(String endpointId, String endpointName, String foundServiceId) {
    if (_stopped) return;
    _names[endpointId] = endpointName;
    if (_connected.containsKey(endpointId) || _connecting.contains(endpointId)) return;
    _connecting.add(endpointId);
    unawaited(() async {
      try {
        final bool ok = await Nearby().requestConnection(
          displayName(),
          endpointId,
          onConnectionInitiated: _onInitiated,
          onConnectionResult: _onResult,
          onDisconnected: _onDisconnected,
        );
        if (!ok) _connecting.remove(endpointId);
      } catch (_) {
        _connecting.remove(endpointId);
      }
    }());
  }

  void _onLost(String? endpointId) {
    if (endpointId != null) _connecting.remove(endpointId);
  }

  void _onResult(String endpointId, Status status) {
    _connecting.remove(endpointId);
    if (_stopped) return;
    if (status != Status.CONNECTED) return;
    final String name = _names[endpointId] ?? 'Nearby peer';
    _connected[endpointId] = name;
    onPeerConnected(endpointId, name);
  }

  void _onDisconnected(String endpointId) {
    _connecting.remove(endpointId);
    _connected.remove(endpointId);
    onPeerDisconnected(endpointId);
  }

  void _onPayload(String endpointId, Payload payload) {
    if (_stopped) return;
    final Uint8List? bytes = payload.bytes;
    if (bytes == null || bytes.isEmpty) return;
    String raw;
    try {
      raw = utf8.decode(bytes);
    } catch (_) {
      return;
    }
    final MeshPacket? packet = MeshPacket.tryParse(raw.trim());
    if (packet == null) return;
    onPacket(packet, endpointId);
  }

  @override
  Future<int> send(
    MeshPacket packet, {
    MeshPeer? targetPeer,
    String? excludePeerId,
    String? excludeEndpointId,
    String? excludeHost,
  }) async {
    if (!Platform.isAndroid || !_active) return 0;
    final Uint8List bytes = Uint8List.fromList(utf8.encode(packet.wire));
    final List<String> endpoints = <String>[];
    if (targetPeer != null) {
      final String? endpointId = targetPeer.endpointId;
      if (endpointId != null && _connected.containsKey(endpointId)) {
        endpoints.add(endpointId);
      }
      if (endpoints.isEmpty) return 0;
    } else {
      for (final String endpointId in _connected.keys) {
        if (endpointId != excludeEndpointId) endpoints.add(endpointId);
      }
    }
    int routes = 0;
    for (final String endpointId in endpoints) {
      try {
        await Nearby().sendBytesPayload(endpointId, bytes);
        routes++;
      } catch (_) {
        // Endpoint may have dropped between discovery and send.
      }
    }
    return routes;
  }
}

// -----------------------------------------------------------------------------
// LAN offline mesh: UDP broadcast :45454 discovery + TCP :45455 relay
// -----------------------------------------------------------------------------

class LanTransportBridge implements PimpoTransportBridge {
  LanTransportBridge({
    required this.beaconEnvelope,
    required this.packetEnvelope,
    required this.peersProvider,
    required this.onFrame,
    required this.onChanged,
  });

  static const int udpPort = 45454;
  static const int tcpPort = 45455;

  final Map<String, dynamic> Function() beaconEnvelope;
  final Map<String, dynamic> Function(MeshPacket packet) packetEnvelope;
  final List<MeshPeer> Function() peersProvider;
  final void Function(String raw, String host, bool viaTcp) onFrame;
  final void Function() onChanged;

  bool _active = false;
  RawDatagramSocket? _udp;
  StreamSubscription<RawSocketEvent>? _udpSub;
  ServerSocket? _tcpServer;
  StreamSubscription<Socket>? _tcpSub;
  final List<String> _broadcastTargets = <String>['255.255.255.255'];
  String? lastError;

  @override
  String get id => 'lan';

  @override
  String get label => 'UDP $udpPort + TCP $tcpPort';

  @override
  bool get isActive => _active && (_udp != null || _tcpServer != null);

  bool get udpActive => _udp != null;

  bool get tcpActive => _tcpServer != null;

  @override
  Future<void> start() async {
    if (_active) return;
    _active = true;
    try {
      _udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, udpPort, reuseAddress: true);
      _udp!.broadcastEnabled = true;
      _udpSub = _udp!.listen(
        _onUdpEvent,
        onError: (Object _) {},
        cancelOnError: false,
      );
    } catch (error) {
      _udp = null;
      lastError = 'UDP $udpPort unavailable: $error';
    }
    try {
      _tcpServer = await ServerSocket.bind(InternetAddress.anyIPv4, tcpPort, shared: true);
      _tcpSub = _tcpServer!.listen(
        _onTcpClient,
        onError: (Object _) {},
        cancelOnError: false,
      );
    } catch (error) {
      _tcpServer = null;
      lastError ??= 'TCP $tcpPort unavailable: $error';
    }
    await refreshTargets();
    onChanged();
  }

  @override
  Future<void> stop() async {
    if (!_active) return;
    _active = false;
    await _udpSub?.cancel();
    _udpSub = null;
    _udp?.close();
    _udp = null;
    await _tcpSub?.cancel();
    _tcpSub = null;
    await _tcpServer?.close();
    _tcpServer = null;
    onChanged();
  }

  Future<void> refreshTargets() async {
    final LinkedHashSet<String> targets = LinkedHashSet<String>()..add('255.255.255.255');
    try {
      final List<NetworkInterface> interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
        includeLinkLocal: false,
      );
      for (final NetworkInterface interface in interfaces) {
        for (final InternetAddress address in interface.addresses) {
          final List<String> parts = address.address.split('.');
          if (parts.length == 4) {
            targets.add('${parts[0]}.${parts[1]}.${parts[2]}.255');
          }
        }
      }
    } catch (_) {
      // Limited broadcast stays available when interface enumeration is blocked.
    }
    _broadcastTargets
      ..clear()
      ..addAll(targets);
  }

  void _onUdpEvent(RawSocketEvent event) {
    if (event != RawSocketEvent.read) return;
    final RawDatagramSocket? socket = _udp;
    if (socket == null) return;
    while (true) {
      final Datagram? datagram = socket.receive();
      if (datagram == null) break;
      String raw;
      try {
        raw = utf8.decode(datagram.data, allowMalformed: true).trim();
      } catch (_) {
        continue;
      }
      if (raw.isEmpty) continue;
      onFrame(raw, datagram.address.address, false);
    }
  }

  void _onTcpClient(Socket socket) {
    try {
      socket.setOption(SocketOption.tcpNoDelay, true);
    } catch (_) {
      // Optional latency tuning only.
    }
    final String host = socket.remoteAddress.address;
    socket
        .cast<List<int>>()
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          (String line) {
            final String trimmed = line.trim();
            if (trimmed.isNotEmpty) onFrame(trimmed, host, true);
          },
          onError: (Object _) => socket.destroy(),
          onDone: socket.destroy,
          cancelOnError: true,
        );
  }

  bool _sendUdpEnvelope(Map<String, dynamic> envelope, {String? host}) {
    final RawDatagramSocket? socket = _udp;
    if (socket == null) return false;
    final List<int> bytes = utf8.encode(jsonEncode(envelope));
    final Iterable<String> targets = host != null ? <String>[host] : _broadcastTargets;
    bool sentAny = false;
    for (final String target in targets) {
      try {
        socket.send(bytes, InternetAddress(target), udpPort);
        sentAny = true;
      } catch (_) {
        // One interface may reject broadcast while another succeeds.
      }
    }
    return sentAny;
  }

  void broadcastBeacon() {
    if (!_active || _udp == null) return;
    _sendUdpEnvelope(beaconEnvelope());
  }

  void sendBeaconTo(String host) {
    if (!_active || _udp == null) return;
    _sendUdpEnvelope(beaconEnvelope(), host: host);
  }

  Future<bool> _sendTcpEnvelope(String host, int port, Map<String, dynamic> envelope) async {
    if (host.isEmpty || port <= 0) return false;
    Socket? socket;
    try {
      socket = await Socket.connect(host, port, timeout: const Duration(milliseconds: 700));
      socket.write('${jsonEncode(envelope)}\n');
      await socket.flush().timeout(const Duration(milliseconds: 450));
      return true;
    } catch (_) {
      return false;
    } finally {
      socket?.destroy();
    }
  }

  @override
  Future<int> send(
    MeshPacket packet, {
    MeshPeer? targetPeer,
    String? excludePeerId,
    String? excludeEndpointId,
    String? excludeHost,
  }) async {
    if (!_active) return 0;
    int routes = 0;
    if (targetPeer != null) {
      if (targetPeer.endpointId != null) return 0;
      final String? host = targetPeer.host;
      final int? port = targetPeer.tcpPort;
      if (host != null && port != null && port > 0) {
        if (await _sendTcpEnvelope(host, port, packetEnvelope(packet))) {
          routes++;
        } else if (_udp != null && _sendUdpEnvelope(packetEnvelope(packet), host: host)) {
          routes++;
        }
      }
      return routes;
    }
    if (_udp != null) {
      _sendUdpEnvelope(packetEnvelope(packet));
    }
    final List<MeshPeer> tcpPeers = peersProvider()
        .where((MeshPeer p) =>
            p.host != null &&
            p.tcpPort != null &&
            p.id != excludePeerId &&
            p.endpointId == null &&
            p.host != excludeHost)
        .toList();
    for (final MeshPeer peer in tcpPeers) {
      if (await _sendTcpEnvelope(peer.host!, peer.tcpPort!, packetEnvelope(packet))) {
        routes++;
      }
    }
    return routes;
  }
}
