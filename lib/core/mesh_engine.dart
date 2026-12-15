import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:nearby_connections/nearby_connections.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

/// Platform-adaptive offline mesh engine.
///
/// Android: Nearby Connections (BLE + Wi-Fi Direct, P2P_CLUSTER) plus the LAN
/// bridge so phones and Linux machines interoperate on an offline hotspot.
/// Linux: pure-Dart UDP broadcast (:45454) discovery/transport and a TCP relay
/// server (:45455) for reliable store-and-forward delivery.
class MeshEngine {
  MeshEngine({
    required SharedPreferences prefs,
    required this.identity,
    required this.onPacket,
    required this.onDelivered,
    required this.onChanged,
  }) : _prefs = prefs {
    relayMode = _prefs.getBool(_kRelayMode) ?? true;
    bleEnabled = _prefs.getBool(_kBle) ?? true;
    wifiEnabled = _prefs.getBool(_kWifi) ?? true;
    loraEnabled = _prefs.getBool(_kLora) ?? false;
    _loadDtnQueue();
  }

  static const int lanPort = 45454;
  static const int tcpPort = 45455;
  static const String serviceId = 'com.pimpo.mesh';

  static const String _kRelayMode = 'pimpo_relay_mode';
  static const String _kBle = 'pimpo_ble_enabled';
  static const String _kWifi = 'pimpo_wifi_enabled';
  static const String _kLora = 'pimpo_lora_enabled';
  static const String _kDtn = 'pimpo_dtn_queue_v1';

  final SharedPreferences _prefs;
  final MeshIdentity identity;
  final MeshPacketHandler onPacket;
  final MeshDeliveryHandler onDelivered;
  final MeshVoidHandler onChanged;

  bool relayMode = true;
  bool bleEnabled = true;
  bool wifiEnabled = true;
  bool loraEnabled = false;

  bool _started = false;
  bool _disposed = false;
  bool _lanActive = false;
  bool _nearbyActive = false;
  bool _nearbyStarting = false;
  bool _flushing = false;
  String? lastTransportError;
  DateTime? lastBeaconAt;
  DateTime? lastPingAt;

  RawDatagramSocket? _udp;
  StreamSubscription<RawSocketEvent>? _udpSub;
  ServerSocket? _tcpServer;
  StreamSubscription<Socket>? _tcpSub;
  Timer? _beaconTimer;
  Timer? _dtnTimer;
  Timer? _sweepTimer;
  final List<String> _broadcastTargets = <String>['255.255.255.255'];

  final LinkedHashSet<String> _seen = LinkedHashSet<String>();
  final List<MeshPacket> _dtn = <MeshPacket>[];
  final Map<String, MeshPeer> _peers = <String, MeshPeer>{};
  final Map<String, String> _nearbyNames = <String, String>{};
  final Map<String, String> _nearbyConnected = <String, String>{};
  final Set<String> _nearbyConnecting = <String>{};
  final Map<String, DateTime> _lastBeaconReply = <String, DateTime>{};

  int get realPeerCount => _peers.length;
  int get queuedCount => _dtn.length;
  int get seenCount => _seen.length;
  List<MeshPeer> get peers => List<MeshPeer>.unmodifiable(_peers.values);
  List<MeshPacket> get queuedPackets => List<MeshPacket>.unmodifiable(_dtn);
  bool get lanActive => _lanActive;
  bool get nearbyActive => _nearbyActive;
  bool get isRunning => _started && !_disposed;
  String get transportLabel => Platform.isAndroid ? 'Nearby + LAN bridge' : 'UDP 45454 + TCP 45455';

  void _notify() {
    if (!_disposed) onChanged();
  }

  // ---------------------------------------------------------------------------
  // Lifecycle
  // ---------------------------------------------------------------------------

  Future<void> start() async {
    if (_started || _disposed) return;
    _started = true;
    if (wifiEnabled) {
      await _startLan();
    }
    if (Platform.isAndroid && bleEnabled) {
      await _requestAndroidPermissions();
      await _syncNearby();
    }
    _beaconTimer = Timer.periodic(const Duration(seconds: 4), (_) => _broadcastBeacon());
    _dtnTimer = Timer.periodic(const Duration(seconds: 5), (_) => unawaited(_flushDtn()));
    _sweepTimer = Timer.periodic(const Duration(seconds: 12), (_) => _sweepPeers());
    _broadcastBeacon();
    unawaited(_flushDtn());
    _notify();
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _beaconTimer?.cancel();
    _dtnTimer?.cancel();
    _sweepTimer?.cancel();
    await _stopLan();
    if (Platform.isAndroid) {
      await _stopNearby();
    }
    _persistDtnQueue();
  }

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
        lastTransportError = '$denied Nearby permission(s) not granted — LAN bridge stays active';
      }
    } catch (error) {
      lastTransportError = 'Nearby permissions unavailable: $error';
    }
  }

  // ---------------------------------------------------------------------------
  // Android Nearby Connections (BLE + Wi-Fi Direct)
  // ---------------------------------------------------------------------------

  Future<void> _syncNearby() async {
    if (!Platform.isAndroid || _disposed) return;
    if (!bleEnabled || !_started) {
      await _stopNearby();
      return;
    }
    if (_nearbyActive || _nearbyStarting) return;
    _nearbyStarting = true;
    try {
      final bool advertising = await Nearby().startAdvertising(
        identity.name,
        Strategy.P2P_CLUSTER,
        serviceId: serviceId,
        onConnectionInitiated: _onNearbyInitiated,
        onConnectionResult: _onNearbyResult,
        onDisconnected: _onNearbyDisconnected,
      );
      final bool discovering = await Nearby().startDiscovery(
        identity.name,
        Strategy.P2P_CLUSTER,
        serviceId: serviceId,
        onEndpointFound: _onNearbyFound,
        onEndpointLost: _onNearbyLost,
      );
      _nearbyActive = advertising || discovering;
      if (_nearbyActive) lastTransportError = null;
    } catch (error) {
      _nearbyActive = false;
      lastTransportError = 'Nearby Connections unavailable — LAN bridge active';
    } finally {
      _nearbyStarting = false;
      _notify();
    }
  }

  Future<void> _stopNearby() async {
    if (!Platform.isAndroid) return;
    final bool wasActive = _nearbyActive;
    _nearbyActive = false;
    _nearbyConnecting.clear();
    _nearbyConnected.clear();
    _nearbyNames.clear();
    if (wasActive) {
      try {
        await Nearby().stopAdvertising();
        await Nearby().stopDiscovery();
        await Nearby().stopAllEndpoints();
      } catch (_) {
        // Radio teardown is best-effort when the activity is going away.
      }
    }
  }

  void _onNearbyInitiated(String endpointId, ConnectionInfo info) {
    if (_disposed || !bleEnabled) return;
    _nearbyNames[endpointId] = info.endpointName;
    unawaited(_acceptNearby(endpointId));
  }

  Future<void> _acceptNearby(String endpointId) async {
    try {
      await Nearby().acceptConnection(
        endpointId,
        onPayLoadRecieved: _onNearbyPayload,
        onPayloadTransferUpdate: (String endpointId, PayloadTransferUpdate update) {},
      );
    } catch (_) {
      _nearbyConnecting.remove(endpointId);
    }
  }

  void _onNearbyFound(String endpointId, String endpointName, String foundServiceId) {
    if (_disposed || !bleEnabled) return;
    _nearbyNames[endpointId] = endpointName;
    if (_nearbyConnected.containsKey(endpointId) || _nearbyConnecting.contains(endpointId)) return;
    _nearbyConnecting.add(endpointId);
    unawaited(() async {
      try {
        final bool ok = await Nearby().requestConnection(
          identity.name,
          endpointId,
          onConnectionInitiated: _onNearbyInitiated,
          onConnectionResult: _onNearbyResult,
          onDisconnected: _onNearbyDisconnected,
        );
        if (!ok) _nearbyConnecting.remove(endpointId);
      } catch (_) {
        _nearbyConnecting.remove(endpointId);
      }
    }());
  }

  void _onNearbyLost(String? endpointId) {
    if (endpointId != null) _nearbyConnecting.remove(endpointId);
  }

  void _onNearbyResult(String endpointId, Status status) {
    _nearbyConnecting.remove(endpointId);
    if (_disposed) return;
    if (status != Status.CONNECTED) return;
    final String name = _nearbyNames[endpointId] ?? 'Nearby peer';
    _nearbyConnected[endpointId] = name;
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
        host: null,
        tcpPort: null,
      ),
      notify: true,
    );
    unawaited(_flushDtn());
  }

  void _onNearbyDisconnected(String endpointId) {
    _nearbyConnecting.remove(endpointId);
    _nearbyConnected.remove(endpointId);
    _peers.remove('nearby-$endpointId');
    _notify();
  }

  void _onNearbyPayload(String endpointId, Payload payload) {
    if (_disposed) return;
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
    _handleIncoming(
      packet,
      transport: 'BLE + Wi-Fi Direct',
      excludeEndpointId: endpointId,
      excludePeerId: 'nearby-$endpointId',
    );
  }

  // ---------------------------------------------------------------------------
  // Linux / Android LAN bridge: UDP broadcast + TCP peer relay
  // ---------------------------------------------------------------------------

  Future<void> _startLan() async {
    if (_lanActive || _disposed) return;
    _lanActive = true;
    try {
      _udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, lanPort, reuseAddress: true);
      _udp!.broadcastEnabled = true;
      _udpSub = _udp!.listen(
        _onUdpEvent,
        onError: (Object _) {},
        cancelOnError: false,
      );
    } catch (error) {
      _udp = null;
      lastTransportError = 'UDP $lanPort unavailable: $error';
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
      lastTransportError ??= 'TCP $tcpPort unavailable: $error';
    }
    await _refreshBroadcastTargets();
    _notify();
  }

  Future<void> _stopLan() async {
    if (!_lanActive) return;
    _lanActive = false;
    await _udpSub?.cancel();
    _udpSub = null;
    _udp?.close();
    _udp = null;
    await _tcpSub?.cancel();
    _tcpSub = null;
    await _tcpServer?.close();
    _tcpServer = null;
    _peers.removeWhere((String id, MeshPeer peer) => !peer.demo && peer.endpointId == null);
    _notify();
  }

  Future<void> _refreshBroadcastTargets() async {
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
    if (event != RawSocketEvent.read || _disposed) return;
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
      _handleLanFrame(raw, host: datagram.address.address, viaTcp: false);
    }
  }

  void _onTcpClient(Socket socket) {
    if (_disposed) return;
    try {
      socket.setOption(SocketOption.tcpNoDelay, true);
    } catch (_) {
      // Optional latency tuning only.
    }
    final String host = socket.remoteAddress.address;
    socket
        .cast<List<int>>().transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          (String line) {
            final String trimmed = line.trim();
            if (trimmed.isNotEmpty) {
              _handleLanFrame(trimmed, host: host, viaTcp: true);
            }
          },
          onError: (Object _) => socket.destroy(),
          onDone: socket.destroy,
          cancelOnError: true,
        );
  }

  void _handleLanFrame(String raw, {required String host, required bool viaTcp}) {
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
    _notePacketSender(packet, host: host, tcpPort: viaTcp ? tcpPort : null, transport: transport);
    _handleIncoming(
      packet,
      transport: transport,
      excludeHost: host,
      excludePeerId: envelope['from']?.toString() ?? packet.senderId,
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
      _sendBeaconTo(host);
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
      if (peer.endpointId != null && _nearbyConnected.containsKey(peer.endpointId)) return false;
      return peer.lastSeen.isBefore(cutoff);
    });
    if (_peers.length != before) _notify();
  }

  Map<String, dynamic> _beaconEnvelope() => <String, dynamic>{
        'pimpo': 1,
        'kind': 'beacon',
        'id': identity.id,
        'name': identity.name,
        'tcp': _tcpServer != null ? tcpPort : 0,
        'radios': <String>[
          if (bleEnabled) 'ble',
          if (wifiEnabled) 'wifi',
          if (loraEnabled) 'lora',
        ],
        'relay': relayMode,
        'ts': DateTime.now().millisecondsSinceEpoch,
      };

  void _broadcastBeacon() {
    if (!_started || _disposed || !wifiEnabled || _udp == null) return;
    lastBeaconAt = DateTime.now();
    _sendUdpEnvelope(_beaconEnvelope());
  }

  void _sendBeaconTo(String host) {
    if (!_started || _disposed || !wifiEnabled || _udp == null) return;
    _sendUdpEnvelope(_beaconEnvelope(), host: host);
  }

  bool _sendUdpEnvelope(Map<String, dynamic> envelope, {String? host}) {
    final RawDatagramSocket? socket = _udp;
    if (socket == null) return false;
    final List<int> bytes = utf8.encode(jsonEncode(envelope));
    final Iterable<String> targets = host != null ? <String>[host] : _broadcastTargets;
    bool sentAny = false;
    for (final String target in targets) {
      try {
        socket.send(bytes, InternetAddress(target), lanPort);
        sentAny = true;
      } catch (_) {
        // One interface may reject broadcast while another succeeds.
      }
    }
    return sentAny;
  }

  Map<String, dynamic> _packetEnvelope(MeshPacket packet) => <String, dynamic>{
        'pimpo': 1,
        'kind': 'packet',
        'from': identity.id,
        'packet': packet.toJson(),
      };

  Future<bool> _sendTcp(MeshPeer peer, MeshPacket packet) async {
    final String? host = peer.host;
    final int? port = peer.tcpPort;
    if (host == null || port == null || port <= 0) return false;
    Socket? socket;
    try {
      socket = await Socket.connect(host, port, timeout: const Duration(milliseconds: 700));
      socket.write('${jsonEncode(_packetEnvelope(packet))}\n');
      await socket.flush().timeout(const Duration(milliseconds: 450));
      return true;
    } catch (_) {
      return false;
    } finally {
      socket?.destroy();
    }
  }

  // ---------------------------------------------------------------------------
  // Sending, relaying, DTN queue and deduplication
  // ---------------------------------------------------------------------------

  Future<MeshSendResult> sendPacket(MeshPacket packet, {MeshPeer? targetPeer}) async {
    if (_disposed) return MeshSendResult(packetId: packet.id, routes: 0, queued: true);
    _remember(packet.id);
    int routes = 0;
    if (!_disposed) {
      routes = await _transmit(packet, targetPeer: targetPeer);
    }
    if (routes == 0) {
      _enqueue(packet);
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
    if (!wifiEnabled && !_nearbyActive) return;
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
          final String transport = _nearbyConnected.isNotEmpty ? 'Nearby' : 'LAN';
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
    final Uint8List bytes = Uint8List.fromList(utf8.encode(packet.wire));

    // Nearby Connections: BLE + Wi-Fi Direct payloads.
    if (Platform.isAndroid && _nearbyActive) {
      final List<String> endpoints = <String>[];
      if (targetPeer?.endpointId != null) {
        if (_nearbyConnected.containsKey(targetPeer!.endpointId)) endpoints.add(targetPeer.endpointId!);
      } else {
        for (final String endpointId in _nearbyConnected.keys) {
          if (endpointId != excludeEndpointId) endpoints.add(endpointId);
        }
      }
      for (final String endpointId in endpoints) {
        try {
          await Nearby().sendBytesPayload(endpointId, bytes);
          routes++;
        } catch (_) {
          // Endpoint may have dropped between discovery and send.
        }
      }
    }

    // LAN bridge is skipped when the packet came from Nearby and only Nearby is targeted.
    if (targetPeer != null) {
      if (targetPeer.endpointId == null) {
        final bool tcpOk = await _sendTcp(targetPeer, packet);
        if (tcpOk) {
          routes++;
        } else if (targetPeer.host != null && _udp != null) {
          if (_sendUdpEnvelope(_packetEnvelope(packet), host: targetPeer.host)) routes++;
        }
      }
      return routes;
    }

    if (wifiEnabled && _udp != null) {
      _sendUdpEnvelope(_packetEnvelope(packet));
      final List<MeshPeer> tcpPeers = _peers.values
          .where((MeshPeer p) =>
              p.host != null &&
              p.tcpPort != null &&
              p.id != excludePeerId &&
              p.endpointId == null &&
              p.host != excludeHost)
          .toList();
      for (final MeshPeer peer in tcpPeers) {
        if (await _sendTcp(peer, packet)) routes++;
      }
    }
    return routes;
  }

  void _handleIncoming(
    MeshPacket packet, {
    required String transport,
    String? excludePeerId,
    String? excludeEndpointId,
    String? excludeHost,
  }) {
    if (_disposed) return;
    if (packet.senderId == identity.id) return;
    if (!_remember(packet.id)) return; // Duplicate packet.id: drop.
    if (_peers.containsKey(packet.senderId)) {
      final MeshPeer peer = _peers[packet.senderId]!;
      _peers[peer.id] = peer.copyWith(lastSeen: DateTime.now(), relayDepth: max(peer.relayDepth, packet.hops));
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
    unawaited(_syncNearby());
    _notify();
  }

  void setWifiEnabled(bool value) {
    if (wifiEnabled == value) return;
    wifiEnabled = value;
    unawaited(_prefs.setBool(_kWifi, value));
    if (value && _started) {
      unawaited(_startLan().then((_) => _broadcastBeacon()));
    } else if (!value) {
      unawaited(_stopLan());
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
