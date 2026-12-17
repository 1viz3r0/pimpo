import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

/// Mesh packet categories carried by every offline transport.
enum PacketType { pulse, circle, swap, huddle, sos }

const Map<String, PacketType> _packetTypeWire = <String, PacketType>{
  'pulse': PacketType.pulse,
  'circle': PacketType.circle,
  'swap': PacketType.swap,
  'huddle': PacketType.huddle,
  'sos': PacketType.sos,
};

PacketType packetTypeFromWire(Object? value) {
  return _packetTypeWire[value?.toString()] ?? PacketType.pulse;
}

String _randomHex(int length) {
  final Random random = Random.secure();
  final StringBuffer buffer = StringBuffer();
  for (int i = 0; i < length; i++) {
    buffer.write(random.nextInt(16).toRadixString(16));
  }
  return buffer.toString();
}

/// Generates a collision-resistant local id with a readable prefix.
String newMeshId(String prefix) {
  final String stamp = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  return '$prefix-$stamp-${_randomHex(6)}';
}

int _fnv1a32(String input) {
  int hash = 0x811c9dc5;
  for (final int unit in input.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
  }
  return hash;
}

/// Deterministic lightweight packet signature (integrity + sender binding).
String signMeshPacket({
  required String id,
  required String senderId,
  required int timestamp,
  required Map<String, dynamic> payload,
}) {
  String encoded;
  try {
    encoded = jsonEncode(payload);
  } catch (_) {
    encoded = payload.toString();
  }
  final int a = _fnv1a32('$id|$senderId|$timestamp|$encoded');
  final int b = _fnv1a32('$encoded|$timestamp|$senderId|$id');
  return '${a.toRadixString(16).padLeft(8, '0')}${b.toRadixString(16).padLeft(8, '0')}';
}

/// A store-and-forward mesh packet. TTL is 5 by default and 7 for SOS.
class MeshPacket {
  const MeshPacket({
    required this.id,
    required this.type,
    required this.senderName,
    required this.senderId,
    required this.payload,
    this.ttl = 5,
    this.hops = 0,
    required this.timestamp,
    required this.signature,
    this.crypto,
  });

  factory MeshPacket.create({
    required PacketType type,
    required String senderName,
    required String senderId,
    required Map<String, dynamic> payload,
    int? ttl,
    int? timestamp,
    int hops = 0,
  }) {
    final String id = newMeshId('pkt');
    final int ts = timestamp ?? DateTime.now().millisecondsSinceEpoch;
    final int effectiveTtl = (ttl ?? (type == PacketType.sos ? 7 : 5)).clamp(1, 7).toInt();
    return MeshPacket(
      id: id,
      type: type,
      senderName: senderName,
      senderId: senderId,
      payload: Map<String, dynamic>.unmodifiable(payload),
      ttl: effectiveTtl,
      hops: hops,
      timestamp: ts,
      signature: signMeshPacket(id: id, senderId: senderId, timestamp: ts, payload: payload),
    );
  }

  final String id;
  final PacketType type;
  final String senderName;
  final String senderId;
  final Map<String, dynamic> payload;
  final int ttl;
  final int hops;
  final int timestamp;
  final String signature;

  /// Optional hardware/software Ed25519 signature envelope.
  final Map<String, dynamic>? crypto;

  String get wire => jsonEncode(toJson());

  MeshPacket copyWith({int? ttl, int? hops}) {
    return MeshPacket(
      id: id,
      type: type,
      senderName: senderName,
      senderId: senderId,
      payload: payload,
      ttl: ttl ?? this.ttl,
      hops: hops ?? this.hops,
      timestamp: timestamp,
      signature: signature,
      crypto: crypto,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'type': type.name,
        'senderName': senderName,
        'senderId': senderId,
        'payload': payload,
        'ttl': ttl,
        'hops': hops,
        'timestamp': timestamp,
        'signature': signature,
        if (crypto != null) 'crypto': crypto,
      };

  factory MeshPacket.fromJson(Map<String, dynamic> json) {
    final PacketType type = packetTypeFromWire(json['type']);
    return MeshPacket(
      id: (json['id'] ?? newMeshId('pkt')).toString(),
      type: type,
      senderName: (json['senderName'] ?? 'Mesh peer').toString(),
      senderId: (json['senderId'] ?? 'unknown').toString(),
      payload: json['payload'] is Map
          ? Map<String, dynamic>.from(json['payload'] as Map)
          : <String, dynamic>{},
      ttl: ((json['ttl'] as num?)?.toInt() ?? (type == PacketType.sos ? 7 : 5)).clamp(1, 7).toInt(),
      hops: (json['hops'] as num?)?.toInt() ?? 0,
      timestamp: (json['timestamp'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch,
      signature: (json['signature'] ?? '').toString(),
      crypto: json['crypto'] is Map
          ? Map<String, dynamic>.from(json['crypto'] as Map)
          : null,
    );
  }

  static MeshPacket? tryParse(String raw) {
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map) {
        return MeshPacket.fromJson(Map<String, dynamic>.from(decoded));
      }
    } catch (_) {
      // Malformed frames from unknown senders are ignored by design.
    }
    return null;
  }

  bool get hasValidSignature =>
      signature == signMeshPacket(id: id, senderId: senderId, timestamp: timestamp, payload: payload);
}

/// Local-only identity. No login, SIM, OTP or server account is involved.
class MeshIdentity {
  const MeshIdentity({
    required this.id,
    required this.name,
    required this.device,
    required this.createdAt,
  });

  final String id;
  final String name;
  final String device;
  final int createdAt;

  static const String prefsKey = 'pimpo_identity_v1';

  String get initials {
    final List<String> parts = name.trim().split(RegExp(r'\s+')).where((String p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return 'P';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts[0].substring(0, 1) + parts[1].substring(0, 1)).toUpperCase();
  }

  String get shortId => id.length <= 10 ? id : '${id.substring(0, 10)}…';

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'device': device,
        'createdAt': createdAt,
      };

  factory MeshIdentity.fromJson(Map<String, dynamic> json) {
    return MeshIdentity(
      id: (json['id'] ?? newMeshId('pimpo')).toString(),
      name: (json['name'] ?? 'Addie').toString(),
      device: (json['device'] ?? 'offline node').toString(),
      createdAt: (json['createdAt'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch,
    );
  }

  static Future<MeshIdentity> loadOrCreate(SharedPreferences prefs) async {
    final String? raw = prefs.getString(prefsKey);
    if (raw != null) {
      try {
        final Object? decoded = jsonDecode(raw);
        if (decoded is Map) {
          final MeshIdentity identity = MeshIdentity.fromJson(Map<String, dynamic>.from(decoded));
          if (identity.id.isNotEmpty) return identity;
        }
      } catch (_) {
        // Corrupt local identity is replaced with a fresh one below.
      }
    }
    final MeshIdentity fresh = MeshIdentity(
      id: 'pimpo-${_randomHex(8)}',
      name: 'Addie',
      device: Platform.isAndroid ? 'Android node' : 'Linux desktop node',
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    await prefs.setString(prefsKey, jsonEncode(fresh.toJson()));
    return fresh;
  }
}

/// A visible mesh node shown on the radar and used for local routing hints.
class MeshPeer {
  const MeshPeer({
    required this.id,
    required this.name,
    required this.transport,
    required this.location,
    required this.distanceKm,
    required this.angleRadians,
    required this.signal,
    required this.relayDepth,
    required this.lastSeen,
    this.relaying = true,
    this.supportsVoice = true,
    this.supportsSos = true,
    this.demo = false,
    this.host,
    this.tcpPort,
    this.endpointId,
  });

  final String id;
  final String name;
  final String transport;
  final String location;
  final double distanceKm;
  final double angleRadians;
  final int signal;
  final int relayDepth;
  final DateTime lastSeen;
  final bool relaying;
  final bool supportsVoice;
  final bool supportsSos;
  final bool demo;
  final String? host;
  final int? tcpPort;
  final String? endpointId;

  String get initials {
    final List<String> parts = name.trim().split(RegExp(r'\s+')).where((String p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return 'P';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts[0].substring(0, 1) + parts[1].substring(0, 1)).toUpperCase();
  }

  bool get isNearbyTransport {
    final String lower = transport.toLowerCase();
    return lower.contains('ble') || lower.contains('wi-fi') || lower.contains('lan') || lower.contains('nearby');
  }

  MeshPeer copyWith({
    String? name,
    String? transport,
    String? location,
    double? distanceKm,
    double? angleRadians,
    int? signal,
    int? relayDepth,
    DateTime? lastSeen,
    bool? relaying,
    bool? supportsVoice,
    bool? supportsSos,
    bool? demo,
    String? host,
    int? tcpPort,
    String? endpointId,
  }) {
    return MeshPeer(
      id: id,
      name: name ?? this.name,
      transport: transport ?? this.transport,
      location: location ?? this.location,
      distanceKm: distanceKm ?? this.distanceKm,
      angleRadians: angleRadians ?? this.angleRadians,
      signal: signal ?? this.signal,
      relayDepth: relayDepth ?? this.relayDepth,
      lastSeen: lastSeen ?? this.lastSeen,
      relaying: relaying ?? this.relaying,
      supportsVoice: supportsVoice ?? this.supportsVoice,
      supportsSos: supportsSos ?? this.supportsSos,
      demo: demo ?? this.demo,
      host: host ?? this.host,
      tcpPort: tcpPort ?? this.tcpPort,
      endpointId: endpointId ?? this.endpointId,
    );
  }
}
