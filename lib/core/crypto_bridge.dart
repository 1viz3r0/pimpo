import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Abstraction for packet signing so a future USB secure element / hardware
/// dongle can replace the local software implementation without touching the
/// mesh or UI layers.
abstract class PimpoCryptoBridge {
  /// Stable unique node identity for this install.
  String get nodeId;

  /// Base64 encoded Ed25519 public key.
  String get publicKey;

  /// Twelve-word human readable recovery phrase.
  String get recoveryPhrase;

  /// Twelve-word recovery phrase split into words.
  List<String> get recoveryWords;

  /// Loads or creates the local key material.
  Future<void> init();

  /// Returns a copy of [packet] with an Ed25519 signature envelope attached.
  Future<Map<String, dynamic>> signPacket(Map<String, dynamic> packet);

  /// Verifies a packet signature. Legacy/demo packets without a crypto
  /// envelope are allowed through safely; malformed or invalid signatures are
  /// rejected.
  Future<bool> verifyPacket(Map<String, dynamic> packet);
}

/// Local software Ed25519 implementation persisted in shared_preferences.
/// Generates and stores an Ed25519 keypair, a 12-word recovery phrase and a
/// unique nodeId on first launch.
class LocalSoftwareCryptoBridge implements PimpoCryptoBridge {
  LocalSoftwareCryptoBridge._(
    this._prefs, {
    required String nodeId,
    required List<int> privateKeyBytes,
    required List<int> publicKeyBytes,
    required List<String> recoveryWords,
  })  : _nodeId = nodeId,
        _privateKeyBytes = privateKeyBytes,
        _publicKeyBytes = publicKeyBytes,
        _recoveryWords = recoveryWords;

  static const String prefsKey = 'pimpo_crypto_identity_v1';
  static const int _version = 1;

  static const List<String> _wordList = <String>[
    'amber', 'anchor', 'apple', 'arrow', 'atlas', 'aurora', 'bamboo', 'beacon',
    'berry', 'birch', 'bloom', 'breeze', 'bridge', 'brook', 'cactus', 'canyon',
    'cedar', 'cinder', 'circle', 'cliff', 'cloud', 'clover', 'coral', 'cove',
    'crane', 'creek', 'crown', 'crystal', 'dawn', 'delta', 'dune', 'eagle',
    'earth', 'ember', 'falcon', 'fern', 'field', 'finch', 'flame', 'flint',
    'forest', 'frost', 'garden', 'glade', 'globe', 'grove', 'harbor', 'hazel',
    'hearth', 'horizon', 'island', 'ivory', 'jade', 'juniper', 'kelp', 'lagoon',
    'lantern', 'laurel', 'leaf', 'lily', 'linden', 'lotus', 'lunar', 'maple',
    'meadow', 'mesa', 'meteor', 'mist', 'moss', 'mountain', 'nebula', 'nectar',
    'north', 'oak', 'oasis', 'ocean', 'olive', 'onyx', 'orchid', 'otter',
    'palm', 'pebble', 'pine', 'plume', 'pond', 'poppy', 'prairie', 'prism',
    'quartz', 'quill', 'rain', 'raven', 'reef', 'ridge', 'river', 'robin',
    'rose', 'ruby', 'sage', 'sail', 'sand', 'seed', 'shade', 'shell',
    'shore', 'silver', 'sky', 'slate', 'snow', 'solar', 'sparrow', 'spire',
    'spring', 'spruce', 'star', 'stone', 'storm', 'stream', 'summit', 'sun',
    'swan', 'tide', 'timber', 'topaz', 'trail', 'tree', 'tulip', 'valley',
    'vapor', 'violet', 'wave', 'willow', 'wind', 'winter', 'wren', 'zenith',
    'acorn', 'alder', 'alpine', 'aspen', 'basil', 'bay', 'beech', 'blossom',
    'bough', 'bramble', 'briar', 'breeze', 'cairn', 'canopy', 'chime', 'clay',
    'cobalt', 'comet', 'coral', 'creek', 'crest', 'daisy', 'dew', 'drift',
    'dusk', 'echo', 'elder', 'elm', 'fable', 'fawn', 'fir', 'flora',
    'flute', 'fog', 'fox', 'gale', 'gem', 'ginkgo', 'glow', 'grain',
    'grass', 'hail', 'hawk', 'heather', 'heron', 'hill', 'holly', 'honey',
    'iris', 'ivy', 'jasper', 'jay', 'jewel', 'kite', 'larch', 'lark',
    'lava', 'leaf', 'lichen', 'lilac', 'lime', 'linnet', 'lizard', 'lobster',
    'luna', 'lynx', 'magnet', 'mango', 'marble', 'marsh', 'mint', 'moon',
    'myrtle', 'nettle', 'night', 'nimbus', 'north', 'nutmeg', 'oak', 'ochre',
    'opal', 'orbit', 'osprey', 'owl', 'pacific', 'panther', 'pearl', 'peat',
    'petal', 'phoenix', 'pine', 'plum', 'pollen', 'poplar', 'puma', 'quail',
    'quince', 'rabbit', 'radish', 'reed', 'ripple', 'roan', 'saffron', 'sable',
    'salmon', 'sapphire', 'satin', 'seal', 'sequoia', 'shadow', 'silk', 'sleet',
    'smoke', 'snail', 'sorrel', 'spark', 'spruce', 'squall', 'stag', 'starlight',
    'straw', 'sugar', 'swallow', 'sycamore', 'tamarind', 'thistle', 'thunder', 'tiger',
    'tide', 'treasure', 'trout', 'tundra', 'turquoise', 'umber', 'urchin', 'verdant',
    'vetch', 'vine', 'walnut', 'wasp', 'water', 'wheat', 'whale', 'wisp',
  ];

  final SharedPreferences _prefs;
  final String _nodeId;
  final List<int> _privateKeyBytes;
  final List<int> _publicKeyBytes;
  final List<String> _recoveryWords;
  final Ed25519 _algorithm = Ed25519();
  SimpleKeyPair? _cachedKeyPair;

  @override
  String get nodeId => _nodeId;

  @override
  String get publicKey => base64Encode(_publicKeyBytes);

  @override
  List<String> get recoveryWords => List<String>.unmodifiable(_recoveryWords);

  @override
  String get recoveryPhrase => _recoveryWords.join(' ');

  /// Loads persisted key material or generates a fresh identity.
  static Future<LocalSoftwareCryptoBridge> loadOrCreate(
    SharedPreferences prefs, {
    String? preferredNodeId,
  }) async {
    final String? raw = prefs.getString(prefsKey);
    if (raw != null) {
      try {
        final Object? decoded = jsonDecode(raw);
        if (decoded is Map) {
          final Map<String, dynamic> map = Map<String, dynamic>.from(decoded);
          final String storedNode = (map['nodeId'] ?? '').toString();
          final String privB64 = (map['privateKey'] ?? '').toString();
          final String pubB64 = (map['publicKey'] ?? '').toString();
          final List<String> words = (map['recoveryWords'] is List)
              ? (map['recoveryWords'] as List).map((Object? e) => e.toString()).toList()
              : <String>[];
          if (privB64.isNotEmpty && pubB64.isNotEmpty && words.length == 12) {
            final List<int> priv = base64Decode(privB64);
            final List<int> pub = base64Decode(pubB64);
            if (priv.length == 32 && pub.length == 32) {
              final String node = storedNode.isNotEmpty
                  ? storedNode
                  : (preferredNodeId ?? _generateNodeId());
              final LocalSoftwareCryptoBridge bridge = LocalSoftwareCryptoBridge._(
                prefs,
                nodeId: node,
                privateKeyBytes: priv,
                publicKeyBytes: pub,
                recoveryWords: words,
              );
              if (storedNode.isEmpty) {
                await bridge._persist();
              }
              return bridge;
            }
          }
        }
      } catch (_) {
        // Corrupt local key material is regenerated below.
      }
    }

    final List<int> seed = List<int>.generate(32, (_) => Random.secure().nextInt(256));
    final SimpleKeyPair keyPair = await Ed25519().newKeyPairFromSeed(seed);
    final SimplePublicKey publicKey = await keyPair.extractPublicKey();
    final List<int> pubBytes = List<int>.from(publicKey.bytes);
    final String node = (preferredNodeId ?? '').trim().isNotEmpty
        ? preferredNodeId!.trim()
        : _generateNodeId();
    final List<String> words = _deriveRecoveryWords(seed, pubBytes);
    final LocalSoftwareCryptoBridge bridge = LocalSoftwareCryptoBridge._(
      prefs,
      nodeId: node,
      privateKeyBytes: seed,
      publicKeyBytes: pubBytes,
      recoveryWords: words,
    );
    await bridge._persist();
    return bridge;
  }

  static String _generateNodeId() {
    final Random random = Random.secure();
    final StringBuffer buffer = StringBuffer('pimpo-');
    for (int i = 0; i < 8; i++) {
      buffer.write(random.nextInt(16).toRadixString(16));
    }
    return buffer.toString();
  }

  static List<String> _deriveRecoveryWords(List<int> seed, List<int> publicKey) {
    final List<String> words = <String>[];
    for (int i = 0; i < 12; i++) {
      final int a = seed[(i * 3) % seed.length];
      final int b = seed[(i * 3 + 1) % seed.length];
      final int c = publicKey[(i * 2) % publicKey.length];
      final int index = (a * 7 + b * 13 + c * 3 + i * 29) % _wordList.length;
      words.add(_wordList[index]);
    }
    return words;
  }

  Future<void> _persist() async {
    final Map<String, dynamic> data = <String, dynamic>{
      'version': _version,
      'nodeId': _nodeId,
      'privateKey': base64Encode(_privateKeyBytes),
      'publicKey': base64Encode(_publicKeyBytes),
      'recoveryWords': _recoveryWords,
      'createdAt': DateTime.now().millisecondsSinceEpoch,
    };
    await _prefs.setString(prefsKey, jsonEncode(data));
  }

  @override
  Future<void> init() async {
    // Material is loaded or generated in loadOrCreate; warm the cached keypair.
    await _keyPair();
  }

  Future<SimpleKeyPair> _keyPair() async {
    final SimpleKeyPair? cached = _cachedKeyPair;
    if (cached != null) return cached;
    final SimpleKeyPair pair = await _algorithm.newKeyPairFromSeed(_privateKeyBytes);
    _cachedKeyPair = pair;
    return pair;
  }

  @override
  Future<Map<String, dynamic>> signPacket(Map<String, dynamic> packet) async {
    final Map<String, dynamic> clean = Map<String, dynamic>.from(packet)..remove('crypto');
    final List<int> message = utf8.encode(_canonicalJson(clean));
    final Signature signature = await _algorithm.sign(message, keyPair: await _keyPair());
    return <String, dynamic>{
      ...clean,
      'crypto': <String, dynamic>{
        'v': _version,
        'algo': 'ed25519',
        'nodeId': _nodeId,
        'publicKey': base64Encode(_publicKeyBytes),
        'sig': base64Encode(signature.bytes),
      },
    };
  }

  @override
  Future<bool> verifyPacket(Map<String, dynamic> packet) async {
    final Object? rawCrypto = packet['crypto'];
    // Legacy/demo packets without a crypto envelope remain accepted.
    if (rawCrypto == null) return true;
    if (rawCrypto is! Map) return false;
    final Map<String, dynamic> envelope = Map<String, dynamic>.from(rawCrypto);
    final String algo = (envelope['algo'] ?? '').toString();
    final String sigB64 = (envelope['sig'] ?? '').toString();
    final String pubB64 = (envelope['publicKey'] ?? '').toString();
    if (algo != 'ed25519' || sigB64.isEmpty || pubB64.isEmpty) return false;
    final String senderId = (packet['senderId'] ?? '').toString();
    final String cryptoNode = (envelope['nodeId'] ?? '').toString();
    if (senderId.isNotEmpty && cryptoNode.isNotEmpty && senderId != cryptoNode) {
      return false;
    }
    try {
      final List<int> sigBytes = base64Decode(sigB64);
      final List<int> pubBytes = base64Decode(pubB64);
      if (sigBytes.length != 64 || pubBytes.length != 32) return false;
      final Map<String, dynamic> clean = Map<String, dynamic>.from(packet)..remove('crypto');
      final List<int> message = utf8.encode(_canonicalJson(clean));
      return await _algorithm.verify(
        message,
        signature: Signature(
          sigBytes,
          publicKey: SimplePublicKey(pubBytes, type: KeyPairType.ed25519),
        ),
      );
    } catch (_) {
      return false;
    }
  }

  static String _canonicalJson(Object? value) {
    if (value is Map) {
      final List<String> keys = value.keys.map((Object? k) => k.toString()).toList()..sort();
      final Map<String, dynamic> sorted = <String, dynamic>{};
      for (final String key in keys) {
        sorted[key] = value[key];
      }
      return jsonEncode(sorted.map((String k, dynamic v) => MapEntry<String, dynamic>(k, _canonicalize(v))));
    }
    return jsonEncode(_canonicalize(value));
  }

  static Object? _canonicalize(Object? value) {
    if (value is Map) {
      final List<String> keys = value.keys.map((Object? k) => k.toString()).toList()..sort();
      final Map<String, dynamic> sorted = <String, dynamic>{};
      for (final String key in keys) {
        sorted[key] = _canonicalize(value[key]);
      }
      return sorted;
    }
    if (value is List) return value.map(_canonicalize).toList();
    return value;
  }
}
