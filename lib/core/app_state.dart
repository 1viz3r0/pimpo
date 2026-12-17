import 'package:flutter/material.dart' show ThemeMode;
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'crypto_bridge.dart';
import 'mesh_engine.dart';
import 'mesh_models.dart';
import 'supabase_service.dart';
import 'update_checker.dart';

class UserProfile {
  UserProfile({
    required this.id,
    required this.handle,
    required this.displayName,
    this.bio = '',
    this.publicKey = '',
    this.lastSeen,
    this.lat,
    this.lng,
    this.area = '',
    this.status = 'approved',
    this.isAdmin = false,
    this.statusText = '',
    this.accentColor = '',
    this.interests = const <String>[],
    this.avatarBase64 = '',
  });

  final String id;
  String handle;
  String displayName;
  String bio;
  String publicKey;
  DateTime? lastSeen;
  double? lat;
  double? lng;
  String area;
  String status;
  bool isAdmin;
  String statusText;
  String accentColor;
  List<String> interests;
  String avatarBase64;

  bool get isApproved => status.isEmpty || status == 'approved';
  bool get isPending => status == 'pending';
  bool get isRejected => status == 'rejected';
}

class Contact {
  Contact({
    required this.userId,
    required this.handle,
    required this.displayName,
    this.nickname = '',
    this.blocked = false,
    this.reported = false,
    this.addedAt,
  });

  final String userId;
  String handle;
  String displayName;
  String nickname;
  bool blocked;
  bool reported;
  DateTime? addedAt;

  String get label => nickname.trim().isNotEmpty ? nickname.trim() : displayName;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'userId': userId,
        'handle': handle,
        'displayName': displayName,
        'nickname': nickname,
        'blocked': blocked,
        'reported': reported,
        'addedAt': addedAt?.toIso8601String(),
      };

  static Contact? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final String id = (raw['userId'] ?? '').toString().trim();
    if (id.isEmpty) return null;
    return Contact(
      userId: id,
      handle: (raw['handle'] ?? '').toString(),
      displayName: (raw['displayName'] ?? '').toString(),
      nickname: (raw['nickname'] ?? '').toString(),
      blocked: raw['blocked'] == true,
      reported: raw['reported'] == true,
      addedAt: DateTime.tryParse((raw['addedAt'] ?? '').toString()),
    );
  }
}

enum DeliveryState { queued, relayed }

class PulseStory {
  const PulseStory({
    required this.id,
    required this.name,
    required this.tag,
    required this.title,
    required this.text,
    required this.timeLabel,
    required this.accent,
    this.authorId = '',
    this.authorHandle = '',
    this.imageUrl,
    this.photoBase64,
    this.views = 0,
    this.expiresAt,
    this.mood = '',
    this.demo = false,
  });

  final String id;
  final String name;
  final String tag;
  final String title;
  final String text;
  final String timeLabel;
  final int accent;
  final String authorId;
  final String authorHandle;
  final String? imageUrl;
  final String? photoBase64;
  final int views;
  final DateTime? expiresAt;
  final String mood;
  final bool demo;
}

class PulsePoll {
  PulsePoll({
    required this.options,
    required this.votes,
    this.myVoteIndex,
  });

  final List<String> options;
  final List<int> votes;
  int? myVoteIndex;

  int get totalVotes => votes.fold<int>(0, (int sum, int v) => sum + v);

  Map<String, dynamic> toJson() => <String, dynamic>{
        'options': options,
        'votes': votes,
      };

  static PulsePoll? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final List<String> options = <String>[];
    final List<int> votes = <int>[];
    final Object? rawOptions = raw['options'];
    final Object? rawVotes = raw['votes'];
    if (rawOptions is List) {
      for (final Object? option in rawOptions) {
        options.add(option?.toString() ?? '');
      }
    }
    if (rawVotes is List) {
      for (final Object? vote in rawVotes) {
        votes.add(vote is num ? vote.toInt() : int.tryParse(vote?.toString() ?? '') ?? 0);
      }
    }
    if (options.length < 2) return null;
    while (votes.length < options.length) {
      votes.add(0);
    }
    if (votes.length > options.length) votes.removeRange(options.length, votes.length);
    return PulsePoll(options: options, votes: votes);
  }
}

class BriefingLine {
  const BriefingLine(this.title, this.detail, this.tone);
  final String title;
  final String detail;
  final int tone;
}

class PulseComment {
  PulseComment({required this.id, required this.author, required this.text, required this.createdAt});

  final String id;
  final String author;
  final String text;
  final DateTime createdAt;
}

class PulsePost {
  PulsePost({
    required this.id,
    required this.authorName,
    required this.authorId,
    required this.text,
    required this.createdAt,
    this.voiceSeconds,
    this.voiceSeed = 1,
    this.location = '',
    this.ttl = 5,
    this.humanPosted = true,
    this.likes = 0,
    this.likedByMe = false,
    this.relays = 0,
    this.boostedByMe = false,
    List<PulseComment>? comments,
    this.delivery = DeliveryState.relayed,
    this.hops = 1,
    this.photoBase64,
    this.imageUrl,
    this.authorHandle = '',
    Map<String, int>? reactions,
    Set<String>? myReactions,
    this.poll,
    this.myVoteIndex,
  })  : comments = comments ?? <PulseComment>[],
        reactions = reactions ?? <String, int>{},
        myReactions = myReactions ?? <String>{};

  final String id;
  final String authorName;
  final String authorId;
  final String text;
  final DateTime createdAt;
  final int? voiceSeconds;
  final int voiceSeed;
  final String location;
  final int ttl;
  final bool humanPosted;
  final String? photoBase64;
  String? imageUrl;
  final String authorHandle;
  int likes;
  bool likedByMe;
  int relays;
  bool boostedByMe;
  final List<PulseComment> comments;
  DeliveryState delivery;
  int hops;
  final Map<String, int> reactions;
  final Set<String> myReactions;
  PulsePoll? poll;
  int? myVoteIndex;

  int get totalReactions => reactions.values.fold<int>(0, (int sum, int v) => sum + v);
}

class PulseDigest {
  const PulseDigest(this.title, this.detail, this.accent);
  final String title;
  final String detail;
  final int accent;
}

enum CircleKind { room, direct, broadcast }

class CircleMessage {
  CircleMessage({
    required this.id,
    required this.senderId,
    required this.senderName,
    required this.text,
    required this.createdAt,
    required this.mine,
    this.voiceSeconds,
    this.delivery = DeliveryState.queued,
    this.hops = 0,
    this.selfDestructSeconds,
    this.expiresAt,
    this.packetId,
    this.viaAgent = false,
  });

  final String id;
  final String senderId;
  final String senderName;
  final String text;
  final DateTime createdAt;
  final bool mine;
  final int? voiceSeconds;
  final int? selfDestructSeconds;
  final DateTime? expiresAt;
  final String? packetId;
  final bool viaAgent;
  DeliveryState delivery;
  int hops;
}

class CircleThread {
  CircleThread({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.kind,
    required this.members,
    this.peerId,
    List<CircleMessage>? messages,
    this.unread = 0,
  }) : messages = messages ?? <CircleMessage>[];

  final String id;
  String title;
  String subtitle;
  final CircleKind kind;
  final int members;
  final String? peerId;
  final List<CircleMessage> messages;
  int unread;

  CircleMessage? get lastMessage => messages.isEmpty ? null : messages.last;
}

class HuddleSpeaker {
  const HuddleSpeaker(this.name, this.role);
  final String name;
  final String role;
}

class HuddleRoom {
  HuddleRoom({
    required this.id,
    required this.name,
    required this.topic,
    required this.listeners,
    required this.speakers,
    required this.ambientLines,
  });

  final String id;
  final String name;
  final String topic;
  final int listeners;
  final List<HuddleSpeaker> speakers;
  final List<String> ambientLines;
}

class HuddleLine {
  const HuddleLine({
    required this.id,
    required this.speaker,
    required this.text,
    required this.time,
    this.mine = false,
  });

  final String id;
  final String speaker;
  final String text;
  final DateTime time;
  final bool mine;
}

enum SwapCategory { tools, rides, produce }

extension SwapCategoryX on SwapCategory {
  String get label => switch (this) {
        SwapCategory.tools => 'Tools',
        SwapCategory.rides => 'Rides',
        SwapCategory.produce => 'Produce',
      };
}

class SwapListing {
  SwapListing({
    required this.id,
    required this.title,
    required this.description,
    required this.ownerName,
    required this.ownerId,
    required this.category,
    required this.distanceKm,
    required this.createdAt,
    required this.offer,
    this.lookingFor = '',
    this.location = 'Riverside',
    this.mine = false,
    this.delivery = DeliveryState.relayed,
    this.deliveryHops = 2,
    this.requestedByMe = false,
    this.requestState,
    this.requestHops = 0,
    this.packetId,
  });

  final String id;
  final String title;
  final String description;
  final String ownerName;
  final String ownerId;
  final SwapCategory category;
  final double distanceKm;
  final DateTime createdAt;
  final bool offer;
  final String lookingFor;
  final String location;
  final bool mine;
  DeliveryState delivery;
  int deliveryHops;
  bool requestedByMe;
  DeliveryState? requestState;
  int requestHops;
  String? packetId;
}

enum AgentDraftStatus { pending, sent, dismissed }

class AgentDraft {
  AgentDraft({
    required this.id,
    required this.channel,
    required this.threadId,
    required this.text,
    this.status = AgentDraftStatus.pending,
    this.messageId,
  });

  final String id;
  final String channel;
  final String threadId;
  final String text;
  AgentDraftStatus status;
  String? messageId;
}

class AgentMessage {
  const AgentMessage({
    required this.id,
    required this.text,
    required this.isUser,
    required this.time,
    this.draftId,
  });

  final String id;
  final String text;
  final bool isUser;
  final DateTime time;
  final String? draftId;
}

enum SosCategory { medical, power, lost, flood }

extension SosCategoryX on SosCategory {
  String get label => switch (this) {
        SosCategory.medical => 'Medical Aid',
        SosCategory.power => 'Power Outage',
        SosCategory.lost => 'Lost / Help',
        SosCategory.flood => 'Flash Flood',
      };
  String get description => switch (this) {
        SosCategory.medical => 'Injury or urgent care',
        SosCategory.power => 'Downed line or blackout',
        SosCategory.lost => 'Missing person or stranded',
        SosCategory.flood => 'Rising water or evacuation',
      };
  String get prompt => switch (this) {
        SosCategory.medical => 'Need medical help',
        SosCategory.power => 'Power line down',
        SosCategory.lost => 'Someone is missing',
        SosCategory.flood => 'Water is rising',
      };
}

class SosLogEntry {
  const SosLogEntry({
    required this.id,
    required this.time,
    required this.sender,
    required this.message,
    required this.transport,
    this.mine = false,
    this.demo = false,
  });

  final String id;
  final DateTime time;
  final String sender;
  final String message;
  final String transport;
  final bool mine;
  final bool demo;
}

class PimpoController extends ChangeNotifier {
  PimpoController(this.prefs);

  static const String _kProfile = 'pimpo_profile_v1';
  static const String _kPulse = 'pimpo_pulse_v1';
  static const String _kCircles = 'pimpo_circles_v1';
  static const String _kSwaps = 'pimpo_swaps_v1';
  static const String _kSos = 'pimpo_sos_v1';
  static const String _kStories = 'pimpo_stories_v1';
  static const String _kShowDemo = 'pimpo_show_demo';
  static const String _kOfflineMesh = 'pimpo_offline_mesh';
  static const String _kLocation = 'pimpo_location_v1';
  static const String _kContacts = 'pimpo_contacts_v1';
  static const String _kOutbox = 'pimpo_outbox_v1';

  final SharedPreferences prefs;
  late MeshIdentity identity;
  late MeshEngine engine;
  late PimpoCryptoBridge crypto;

  bool _disposed = false;
  Timer? _tickTimer;
  Timer? _agentTimer;
  Timer? _healthTimer;
  final List<Timer> _sosTimers = <Timer>[];
  final Map<String, Timer> _deliveryTimers = <String, Timer>{};
  final Map<String, void Function(int hops, String transport)> _deliveryWaiters =
      <String, void Function(int hops, String transport)>{};
  final Map<String, int> _huddleSpeakerIndex = <String, int>{};
  final Map<String, int> _huddleTurns = <String, int>{};
  bool _engineStarted = false;
  int _agentSeq = 0;

  ThemeMode themeMode = ThemeMode.light;
  int tabIndex = 0;

  static const Set<String> _demoPulseIds = <String>{
    'pulse-water',
    'pulse-road',
    'pulse-hall',
    'pulse-ride',
    'pulse-lora',
  };
  static const Set<String> _demoThreadIds = <String>{
    'room-relief',
    'room-market',
    'direct-meera',
    'direct-kabir',
    'direct-zoya',
    'bc-civic',
  };
  static const Set<String> _demoStoryIds = <String>{
    'story-water',
    'story-road',
    'story-hall',
    'story-ride',
    'story-lora',
  };
  static const Set<String> _demoSwapIds = <String>{
    'swap-drill',
    'swap-tomato',
    'swap-ride9',
    'swap-solder',
    'swap-auto',
    'swap-loaf',
    'swap-lantern',
  };

  // Profile
  String handle = '';
  bool showDemo = false;
  bool offlineMeshMode = false;
  double? myLat;
  double? myLng;
  String myArea = '';
  bool _ollamaChecked = false;
  bool ollamaAvailable = false;
  String? _ollamaModel;
  String accountEmail = '';
  String _cachedOwnStatus = 'approved';
  bool _accountSyncing = false;
  bool _fetchingProfiles = false;
  bool _flushingOutbox = false;
  final Map<String, Contact> contacts = <String, Contact>{};
  final List<Map<String, dynamic>> _outbox = <Map<String, dynamic>>[];
  UpdateInfo? availableUpdate;
  bool updateChecking = false;
  bool updateChecked = false;
  String? updateMessage;

  // Pulse
  bool pulseDigest = false;
  final List<PulseStory> stories = <PulseStory>[];
  final List<PulsePost> pulsePosts = <PulsePost>[];

  // Circles
  int circleTab = 0;
  final Map<int, String> _activeThreadByTab = <int, String>{};
  final List<CircleThread> threads = <CircleThread>[];

  // Huddles
  int selectedHuddleIndex = 0;
  bool openMic = false;
  final List<HuddleRoom> huddleRooms = <HuddleRoom>[];
  final Map<String, List<HuddleLine>> huddleTranscripts = <String, List<HuddleLine>>{};

  // Swap
  int swapTab = 0;
  final List<SwapListing> swapListings = <SwapListing>[];
  bool instantMatchConnected = false;

  // Agent
  bool agentThinking = false;
  final List<AgentMessage> agentMessages = <AgentMessage>[];
  final Map<String, AgentDraft> agentDrafts = <String, AgentDraft>{};

  // Radar
  final List<MeshPeer> demoPeers = <MeshPeer>[];

  // Incoming swap requests keyed by listing id.
  final Map<String, String> incomingSwapRequests = <String, String>{};

  // SOS
  SosCategory? activeSosCategory;
  DateTime? sosActivatedAt;
  String? activeSosId;
  String sosNote = '';
  final List<SosLogEntry> sosLogs = <SosLogEntry>[];

  // Discovered real users loaded from Supabase profiles / mesh.
  final Map<String, UserProfile> profiles = <String, UserProfile>{};

  bool get isDarkMode => themeMode == ThemeMode.dark;
  bool get hasActiveSos => activeSosCategory != null;

  String get authUserId => SupabaseService.currentUserId ?? '';
  bool get isLoggedIn => authUserId.isNotEmpty;
  String get selfId => isLoggedIn ? authUserId : identity.id;
  UserProfile? get myProfile => profiles[selfId];
  bool get isAdmin => myProfile?.isAdmin ?? false;
  bool get accountSyncing => _accountSyncing;
  int get outboxCount => _outbox.length;
  bool get hasUpdate => availableUpdate != null;

  String get accountStatus {
    if (!isLoggedIn) return 'signed_out';
    final UserProfile? own = profiles[selfId];
    if (own == null) {
      final String cached = _cachedOwnStatus.trim().toLowerCase();
      if (cached == 'pending' || cached == 'rejected' || cached == 'approved') return cached;
      return 'pending';
    }
    final String value = own.status.trim().toLowerCase();
    if (value == 'pending' || value == 'rejected' || value == 'approved') return value;
    return 'approved';
  }

  List<UserProfile> get pendingProfiles {
    final List<UserProfile> list = profiles.values
        .where((UserProfile p) => p.id != selfId && p.id != identity.id && p.isPending)
        .toList();
    list.sort((UserProfile a, UserProfile b) {
      final DateTime ad = a.lastSeen ?? DateTime.fromMillisecondsSinceEpoch(0);
      final DateTime bd = b.lastSeen ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bd.compareTo(ad);
    });
    return list;
  }

  List<UserProfile> get approvedProfiles {
    final List<UserProfile> list = profiles.values
        .where((UserProfile p) => p.id != selfId && p.id != identity.id && p.isApproved && p.handle.isNotEmpty)
        .toList();
    list.sort((UserProfile a, UserProfile b) => a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()));
    return list;
  }

  List<UserProfile> searchApprovedProfiles(String rawQuery) {
    final String query = rawQuery.trim().toLowerCase().replaceFirst(RegExp(r'^@+'), '');
    if (query.isEmpty) return const <UserProfile>[];
    return approvedProfiles.where((UserProfile p) {
      return p.handle.toLowerCase().contains(query) ||
          p.displayName.toLowerCase().contains(query) ||
          p.area.toLowerCase().contains(query);
    }).toList();
  }

  String get displayName => identity.name;
  String get handleLabel => handle.isEmpty ? '' : '@$handle';
  bool get hasCustomProfile => handle.isNotEmpty;
  bool get internetActive => engine.internetActive;
  bool get offlineMeshActive => offlineMeshMode && engine.meshActive;
  bool get cloudSyncOnline => SupabaseService.online;
  List<SosLogEntry> get visibleSosLogs =>
      showDemo ? List<SosLogEntry>.unmodifiable(sosLogs) : sosLogs.where((SosLogEntry e) => !e.demo).toList();

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> init() async {
    themeMode = prefs.getString('pimpo_theme_mode') == 'dark' ? ThemeMode.dark : ThemeMode.light;
    showDemo = false;
    offlineMeshMode = prefs.getBool(_kOfflineMesh) ?? false;
    _loadStoredLocation();
    _loadContacts();
    _loadOutbox();
    identity = await MeshIdentity.loadOrCreate(prefs);
    crypto = await LocalSoftwareCryptoBridge.loadOrCreate(prefs, preferredNodeId: identity.id);
    if (crypto.nodeId != identity.id) {
      identity = MeshIdentity(
        id: crypto.nodeId,
        name: identity.name,
        device: identity.device,
        createdAt: identity.createdAt,
      );
      await prefs.setString(MeshIdentity.prefsKey, jsonEncode(identity.toJson()));
    }
    accountEmail = SupabaseService.currentUser?.email ?? '';
    _loadProfile();
    _accountSyncing = isLoggedIn;
    engine = MeshEngine(
      prefs: prefs,
      identity: identity,
      crypto: crypto,
      onPacket: _onMeshPacket,
      onDelivered: _onPacketDelivered,
      onChanged: _onEngineChanged,
    );
    _seedHuddles();
    _seedAgent();
    _seedDemoPeers();
    _restoreStories();
    _restorePulse();
    _restoreCircles();
    _restoreSwaps();
    if (!_restoreSos()) {
      _seedSosLogs();
      _persistSos();
    }
    _seedCoreRooms();
    _applyDemoContent();
    final UserProfile? loadedOwn = profiles[selfId];
    profiles[selfId] = UserProfile(
      id: selfId,
      handle: handle,
      displayName: identity.name,
      bio: loadedOwn?.bio ?? '',
      publicKey: crypto.publicKey,
      lastSeen: DateTime.now(),
      lat: myLat,
      lng: myLng,
      area: myArea,
      status: loadedOwn?.status ?? (accountStatus == 'signed_out' ? 'approved' : accountStatus),
      isAdmin: loadedOwn?.isAdmin ?? false,
      statusText: loadedOwn?.statusText ?? '',
      accentColor: loadedOwn?.accentColor ?? '',
      interests: loadedOwn?.interests ?? const <String>[],
      avatarBase64: loadedOwn?.avatarBase64 ?? '',
    );
    if (selfId != identity.id) profiles.remove(identity.id);
    SupabaseService.onStatusChanged = (bool online) {
      if (_disposed) return;
      if (online) unawaited(_flushOutbox());
      _notify();
    };
    _tickTimer = Timer.periodic(const Duration(seconds: 1), _onTick);
    _healthTimer = Timer.periodic(const Duration(seconds: 30), (_) async {
      final bool online = await SupabaseService.pingHealth();
      if (online && !_disposed && _outbox.isNotEmpty) unawaited(_flushOutbox());
    });
    unawaited(SupabaseService.pingHealth());
    await _syncFromCloud();
    if (isLoggedIn && profiles[selfId] == null) {
      await _createOwnProfileIfMissing();
    }
    _accountSyncing = false;
    if (!_disposed) _notify();
    unawaited(_flushOutbox());
    unawaited(checkForUpdates(silent: true));
    if (!_disposed && isLoggedIn && hasCustomProfile) {
      unawaited(_syncProfileToCloud());
    }
    Timer(const Duration(milliseconds: 800), () {
      if (!_disposed) unawaited(_requestLocationAndSync());
    });
  }

  void _applyDemoContent() {
    pulsePosts.removeWhere((PulsePost p) => _demoPulseIds.contains(p.id));
    threads.removeWhere((CircleThread t) => _demoThreadIds.contains(t.id));
    swapListings.removeWhere((SwapListing l) => _demoSwapIds.contains(l.id));
    stories.removeWhere((PulseStory s) => s.demo || _demoStoryIds.contains(s.id));
    if (showDemo) {
      _seedStories();
      _seedPulse();
      _seedCircles();
      _seedSwaps();
    }
    _seedCoreRooms();
    _activeThreadByTab.removeWhere((int _, String id) => threadById(id) == null);
    for (final int tab in <int>[0, 1, 2]) {
      if (_activeThreadByTab[tab] != null) continue;
      final List<CircleThread> list = threadsForTab(tab);
      if (list.isNotEmpty) _activeThreadByTab[tab] = list.first.id;
    }
  }

  void _seedCoreRooms() {
    void ensure(String id, String title, String subtitle, CircleKind kind, int members) {
      final CircleThread? existing = threadById(id);
      if (existing != null) {
        if (existing.messages.isEmpty && existing.subtitle.contains('Cloud sync')) {
          existing.subtitle = subtitle;
        }
        return;
      }
      threads.add(
        CircleThread(
          id: id,
          title: title,
          subtitle: subtitle,
          kind: kind,
          members: members,
        ),
      );
    }

    ensure('room-community', 'Community Square', 'Local room • live', CircleKind.room, 1);
    ensure('room-campus', 'Campus Circle', 'Campus room • live', CircleKind.room, 1);
    ensure('bc-alerts', 'Riverside Alerts', 'Broadcast • live alerts', CircleKind.broadcast, 1);
  }

  // ---------------------------------------------------------------------------
  // Supabase cloud history + realtime sync (deduped by id, safe offline)
  // ---------------------------------------------------------------------------

  Future<void> _syncFromCloud() async {
    SupabaseService.onRow = _handleCloudRow;
    final Map<String, List<Map<String, dynamic>>> data = await SupabaseService.fetchInitialData();
    if (_disposed) return;
    bool changed = false;
    bool ownRowSeen = false;
    for (final Map<String, dynamic> row in data['profiles'] ?? const <Map<String, dynamic>>[]) {
      if (_str(row['id']).trim() == selfId) ownRowSeen = true;
      if (_mergeProfileRow(row)) changed = true;
    }
    for (final Map<String, dynamic> row in data['pulse_posts'] ?? const <Map<String, dynamic>>[]) {
      if (_upsertCloudPost(row)) changed = true;
    }
    for (final Map<String, dynamic> row in data['pulse_comments'] ?? const <Map<String, dynamic>>[]) {
      if (_upsertCloudComment(row)) changed = true;
    }
    for (final Map<String, dynamic> row in data['swaps'] ?? const <Map<String, dynamic>>[]) {
      if (_upsertCloudSwap(row)) changed = true;
    }
    for (final Map<String, dynamic> row in data['circle_messages'] ?? const <Map<String, dynamic>>[]) {
      if (_ingestCloudMessage(row)) changed = true;
    }
    for (final Map<String, dynamic> row in data['sos_alerts'] ?? const <Map<String, dynamic>>[]) {
      if (_ingestCloudSos(row)) changed = true;
    }
    for (final Map<String, dynamic> row in data['stories'] ?? const <Map<String, dynamic>>[]) {
      if (_upsertCloudStory(row)) changed = true;
    }
    for (final Map<String, dynamic> row in data['rooms'] ?? const <Map<String, dynamic>>[]) {
      if (_upsertCloudRoom(row)) changed = true;
    }
    if (isLoggedIn && !ownRowSeen && SupabaseService.online) {
      final Map<String, dynamic>? ownRow = await SupabaseService.fetchProfile(selfId);
      if (ownRow != null && _mergeProfileRow(ownRow)) changed = true;
    }
    SupabaseService.subscribeRealtime(handler: _handleCloudRow);
    if (changed) {
      _persistAll();
    }
    _notify();
  }

  void _handleCloudRow(String table, Map<String, dynamic> row) {
    if (_disposed) return;
    bool changed = false;
    switch (table) {
      case 'profiles':
        changed = _mergeProfileRow(row);
        unawaited(_refreshProfiles());
      case 'pulse_posts':
        changed = _upsertCloudPost(row);
      case 'pulse_comments':
        changed = _upsertCloudComment(row);
      case 'circle_messages':
        changed = _ingestCloudMessage(row);
      case 'swaps':
        changed = _upsertCloudSwap(row);
      case 'sos_alerts':
        changed = _ingestCloudSos(row);
      case 'stories':
        changed = _upsertCloudStory(row);
      case 'rooms':
        changed = _upsertCloudRoom(row);
    }
    if (changed) {
      _persistAll();
      _notify();
    }
  }

  Future<void> _refreshProfiles() async {
    if (_disposed || _fetchingProfiles) return;
    _fetchingProfiles = true;
    try {
      final List<Map<String, dynamic>> rows = await SupabaseService.fetchProfiles();
      if (_disposed) return;
      bool changed = false;
      for (final Map<String, dynamic> row in rows) {
        if (_mergeProfileRow(row)) changed = true;
      }
      if (changed) {
        _persistAll();
        _notify();
      }
    } finally {
      _fetchingProfiles = false;
    }
  }

  DateTime _cloudDate(Object? value, [DateTime? fallback]) {
    if (value is num) return DateTime.fromMillisecondsSinceEpoch(value.toInt());
    final String raw = _str(value).trim();
    if (raw.isNotEmpty) {
      final DateTime? parsed = DateTime.tryParse(raw);
      if (parsed != null) return parsed.toLocal();
      final int? ms = int.tryParse(raw);
      if (ms != null) return DateTime.fromMillisecondsSinceEpoch(ms);
    }
    return fallback ?? DateTime.now();
  }

  bool _mergeProfileRow(Map<String, dynamic> row) {
    final String id = _str(row['id']).trim();
    if (id.isEmpty) return false;
    final String displayName = _str(row['display_name'], 'Neighbour').trim();
    final double? lat = _doubleOrNull(row['lat']);
    final double? lng = _doubleOrNull(row['lng']);
    final String rawStatus = _str(row['status']).trim().toLowerCase();
    final String status = rawStatus.isEmpty ? 'approved' : rawStatus;
    final UserProfile profile = UserProfile(
      id: id,
      handle: _sanitizeHandle(_str(row['handle'])),
      displayName: displayName.isEmpty ? 'Neighbour' : displayName,
      bio: _str(row['bio']),
      publicKey: _str(row['public_key']),
      lastSeen: row['last_seen'] == null ? null : _cloudDate(row['last_seen']),
      lat: lat,
      lng: lng,
      area: _str(row['area']).trim(),
      status: status,
      isAdmin: _bool(row['is_admin']) || _str(row['is_admin']).toLowerCase() == 'true',
      statusText: _str(row['status_text']),
      accentColor: _str(row['accent_color']).trim(),
      interests: _parseInterestsList(row['interests']),
      avatarBase64: _str(row['avatar_base64']),
    );
    profiles[id] = profile;
    if (id == selfId) {
      if (lat != null && lng != null) {
        myLat = lat;
        myLng = lng;
      }
      if (profile.area.isNotEmpty) myArea = profile.area;
      if (profile.handle.isNotEmpty) handle = profile.handle;
      _cachedOwnStatus = status;
      if (profile.displayName.trim().isNotEmpty && profile.displayName != identity.name) {
        identity = MeshIdentity(
          id: identity.id,
          name: profile.displayName.trim(),
          device: identity.device,
          createdAt: identity.createdAt,
        );
        engine.updateIdentity(identity);
        unawaited(prefs.setString(MeshIdentity.prefsKey, jsonEncode(identity.toJson())));
      }
      _persistOwnProfile();
      return true;
    }
    if (profile.handle.isEmpty && profile.displayName.isEmpty) return false;
    if (profile.isApproved) _ensureCloudDirectThread(profile);
    return true;
  }

  void _ensureCloudDirectThread(UserProfile profile) {
    final String title = profile.displayName;
    final String subtitle = profile.handle.isEmpty ? 'Cloud sync • real user' : '@${profile.handle} • Cloud sync';
    for (final CircleThread thread in threads) {
      if (thread.kind == CircleKind.direct && thread.peerId == profile.id) {
        thread.title = title;
        thread.subtitle = subtitle;
        return;
      }
    }
    final CircleThread created = CircleThread(
      id: 'direct-${profile.id}',
      title: title,
      subtitle: subtitle,
      kind: CircleKind.direct,
      members: 2,
      peerId: profile.id,
    );
    threads.add(created);
    _activeThreadByTab.putIfAbsent(1, () => created.id);
  }

  Map<String, int> _parseReactions(Object? raw) {
    final Map<String, int> result = <String, int>{};
    if (raw is! Map) return result;
    raw.forEach((Object? key, Object? value) {
      final String emoji = key.toString();
      final int count = value is num ? value.toInt() : int.tryParse(value?.toString() ?? '') ?? 0;
      if (emoji.isNotEmpty && count > 0) result[emoji] = count;
    });
    return result;
  }

  bool _upsertCloudPost(Map<String, dynamic> row) {
    final String id = _str(row['id']).trim();
    if (id.isEmpty) return false;
    final int likes = _intOrNull(row['likes_count']) ?? 0;
    final int relays = _intOrNull(row['relays_count']) ?? 0;
    final String imageUrl = _str(row['image_url']).trim();
    final Map<String, int> reactions = _parseReactions(row['reactions']);
    final PulsePoll? poll = PulsePoll.fromJson(row['poll']);
    final PulsePost? existing = postById(id);
    if (existing != null) {
      bool changed = false;
      if (existing.likes != likes) {
        existing.likes = likes;
        changed = true;
      }
      if (existing.relays != relays) {
        existing.relays = relays;
        changed = true;
      }
      if (imageUrl.isNotEmpty && existing.imageUrl != imageUrl) {
        existing.imageUrl = imageUrl;
        changed = true;
      }
      if (reactions.isNotEmpty) {
        for (final MapEntry<String, int> entry in reactions.entries) {
          final int local = existing.reactions[entry.key] ?? 0;
          final int adjusted = local > entry.value && existing.myReactions.contains(entry.key)
              ? local
              : entry.value;
          if (local != adjusted) {
            existing.reactions[entry.key] = adjusted;
            changed = true;
          }
        }
        existing.reactions.removeWhere((String key, int value) => value <= 0);
      }
      if (poll != null) {
        final List<int> nextVotes = poll.votes;
        final List<String> nextOptions = poll.options;
        final List<int> currentVotes = existing.poll?.votes ?? const <int>[];
        final bool same = existing.poll != null &&
            existing.poll!.options.length == nextOptions.length &&
            existing.poll!.options.join('|') == nextOptions.join('|') &&
            currentVotes.length == nextVotes.length &&
            List<bool>.generate(currentVotes.length, (int i) => currentVotes[i] == nextVotes[i]).every((bool e) => e);
        if (!same) {
          existing.poll = PulsePoll(
            options: nextOptions,
            votes: nextVotes,
            myVoteIndex: existing.myVoteIndex,
          );
          changed = true;
        }
      }
      return changed;
    }
    final String content = _str(row['content']);
    pulsePosts.insert(
      0,
      PulsePost(
        id: id,
        authorName: _str(row['author_name'], 'Neighbour'),
        authorId: _str(row['author_id'], 'unknown'),
        authorHandle: _str(row['author_handle']),
        text: content.isEmpty ? 'Photo update' : content,
        createdAt: _cloudDate(row['created_at']),
        location: _str(row['location'], 'Nearby'),
        likes: likes,
        relays: relays,
        humanPosted: true,
        delivery: DeliveryState.relayed,
        hops: 1,
        imageUrl: imageUrl.isEmpty ? null : imageUrl,
        reactions: reactions,
        poll: poll,
      ),
    );
    return true;
  }

  bool _upsertCloudStory(Map<String, dynamic> row) {
    final String id = _str(row['id']).trim();
    if (id.isEmpty) return false;
    final DateTime now = DateTime.now();
    final DateTime? expiresAt = row['expires_at'] == null ? null : _cloudDate(row['expires_at']);
    if (expiresAt != null && !expiresAt.isAfter(now)) {
      final int before = stories.length;
      stories.removeWhere((PulseStory s) => s.id == id);
      return stories.length != before;
    }
    final String caption = _str(row['caption']).trim();
    final String mood = _str(row['mood']).trim();
    final String imageUrl = _str(row['image_url']).trim();
    final String photoBase64 = _str(row['photo_base64']).trim();
    final int views = _intOrNull(row['views_count']) ?? 0;
    final String authorName = _str(row['author_name'], 'Neighbour');
    final String authorHandle = _sanitizeHandle(_str(row['author_handle']));
    final DateTime createdAt = row['created_at'] == null ? now : _cloudDate(row['created_at']);
    final int index = stories.indexWhere((PulseStory s) => s.id == id);
    if (index >= 0) {
      final PulseStory old = stories[index];
      if (old.views != views) {
        stories[index] = PulseStory(
          id: old.id,
          name: old.name,
          tag: old.tag,
          title: old.title,
          text: old.text,
          timeLabel: old.timeLabel,
          accent: old.accent,
          authorId: old.authorId,
          authorHandle: old.authorHandle,
          imageUrl: old.imageUrl ?? (imageUrl.isEmpty ? null : imageUrl),
          photoBase64: old.photoBase64 ?? (photoBase64.isEmpty ? null : photoBase64),
          views: views,
          expiresAt: old.expiresAt ?? expiresAt,
          mood: old.mood,
        );
        return true;
      }
      return false;
    }
    final String title = caption.isEmpty
        ? (imageUrl.isNotEmpty || photoBase64.isNotEmpty ? 'Photo story' : 'Story')
        : (caption.length > 42 ? '${caption.substring(0, 42)}…' : caption);
    stories.insert(
      0,
      PulseStory(
        id: id,
        name: authorName,
        tag: mood.isNotEmpty ? mood : 'Live story',
        title: title,
        text: caption,
        timeLabel: pimpoTimeAgo(createdAt),
        accent: id.hashCode.abs() % 5,
        authorId: _str(row['author_id']),
        authorHandle: authorHandle,
        imageUrl: imageUrl.isEmpty ? null : imageUrl,
        photoBase64: photoBase64.isEmpty ? null : photoBase64,
        views: views,
        expiresAt: expiresAt ?? createdAt.add(const Duration(hours: 24)),
        mood: mood,
      ),
    );
    return true;
  }

  bool _upsertCloudRoom(Map<String, dynamic> row) {
    final String id = _str(row['id']).trim();
    if (id.isEmpty) return false;
    final String name = _str(row['name'], 'Room').trim();
    final String topic = _str(row['topic']).trim();
    final String kindRaw = _str(row['kind'], 'room');
    final CircleKind kind = kindRaw == 'broadcast' ? CircleKind.broadcast : CircleKind.room;
    final int members = _intOrNull(row['members']) ?? 1;
    final CircleThread? existing = threadById(id);
    if (existing != null) {
      bool changed = false;
      final String subtitle = topic.isEmpty ? existing.subtitle : topic;
      if (name.isNotEmpty && existing.title != name) {
        existing.title = name;
        changed = true;
      }
      if (subtitle.isNotEmpty && existing.subtitle != subtitle) {
        existing.subtitle = subtitle;
        changed = true;
      }
      return changed;
    }
    final CircleThread created = CircleThread(
      id: id,
      title: name.isEmpty ? _defaultRoomTitle(id, 'Room') : name,
      subtitle: topic.isEmpty ? 'Live room • cloud' : topic,
      kind: kind,
      members: members,
    );
    threads.add(created);
    _activeThreadByTab.putIfAbsent(kind == CircleKind.broadcast ? 2 : 0, () => created.id);
    return true;
  }

  bool _upsertCloudComment(Map<String, dynamic> row) {
    final String id = _str(row['id']).trim();
    final String postId = _str(row['post_id']).trim();
    final PulsePost? post = postById(postId);
    if (id.isEmpty || post == null) return false;
    if (post.comments.any((PulseComment c) => c.id == id)) return false;
    post.comments.add(
      PulseComment(
        id: id,
        author: _str(row['author_name'], 'Neighbour'),
        text: _str(row['content']),
        createdAt: _cloudDate(row['created_at']),
      ),
    );
    return true;
  }

  bool _ingestCloudMessage(Map<String, dynamic> row) {
    final String id = _str(row['id']).trim();
    if (id.isEmpty || circleMessageById(id) != null) return false;
    final String content = _str(row['content']);
    if (content.isEmpty) return false;
    final String kind = _str(row['kind'], 'room');
    final String senderId = _str(row['sender_id']);
    final String senderName = _str(row['sender_name'], 'Neighbour');
    final bool mine = senderId == selfId;
    CircleThread? thread;
    if (kind == 'direct') {
      final String recipientId = _str(row['recipient_id']);
      final String peerId = mine ? recipientId : senderId;
      if (peerId.isEmpty) return false;
      final UserProfile? profile = profiles[peerId];
      if (profile != null) _ensureCloudDirectThread(profile);
      for (final CircleThread t in threads) {
        if (t.kind == CircleKind.direct && t.peerId == peerId) {
          thread = t;
          break;
        }
      }
      thread ??= _ensureDirectThread(peerId, senderName, 'Cloud sync', 0.0);
      if (profile != null) {
        thread.title = profile.displayName;
        thread.subtitle =
            profile.handle.isEmpty ? 'Cloud sync • real user' : '@${profile.handle} • Cloud sync';
      }
    } else if (kind == 'broadcast') {
      final String roomId = _str(row['room_id']);
      thread = roomId.isEmpty ? null : threadById(roomId);
      thread ??= _firstThreadOfKind(CircleKind.broadcast);
      if (thread == null) {
        thread = CircleThread(
          id: roomId.isEmpty ? 'bc-cloud' : roomId,
          title: _defaultRoomTitle(roomId, 'Broadcast'),
          subtitle: 'Cloud sync • broadcast',
          kind: CircleKind.broadcast,
          members: 2,
        );
        threads.add(thread);
      }
    } else {
      final String roomId = _str(row['room_id']);
      thread = roomId.isEmpty ? null : threadById(roomId);
      if (thread == null) {
        thread = CircleThread(
          id: roomId.isEmpty ? 'room-cloud' : roomId,
          title: _defaultRoomTitle(roomId, 'Room'),
          subtitle: 'Cloud sync • shared room',
          kind: CircleKind.room,
          members: 2,
        );
        threads.add(thread);
      }
    }
    thread.messages.add(
      CircleMessage(
        id: id,
        senderId: senderId,
        senderName: senderName,
        text: content,
        createdAt: _cloudDate(row['created_at']),
        mine: mine,
        delivery: DeliveryState.relayed,
        hops: 1,
      ),
    );
    final CircleThread? active = activeThreadForTab(circleTab);
    if (!mine && (active == null || active.id != thread.id)) thread.unread += 1;
    return true;
  }

  CircleThread? _firstThreadOfKind(CircleKind kind) {
    for (final CircleThread thread in threads) {
      if (thread.kind == kind) return thread;
    }
    return null;
  }

  String _defaultRoomTitle(String id, String fallback) => switch (id) {
        'room-community' => 'Community Square',
        'room-relief' => 'Riverside Neighbors',
        'room-market' => 'Market Circle',
        'bc-alerts' => 'Riverside Alerts',
        'bc-civic' => 'Civic Bulletin',
        _ => fallback,
      };

  bool _upsertCloudSwap(Map<String, dynamic> row) {
    final String id = _str(row['id']).trim();
    if (id.isEmpty) return false;
    final String status = _str(row['status'], 'open');
    final SwapListing? existing = swapListingById(id);
    if (existing != null) {
      if (status == 'requested' && existing.ownerId == selfId) {
        incomingSwapRequests[id] = '${_str(row['owner_name'], 'A neighbour')} requested this swap.';
        return true;
      }
      return false;
    }
    final String ownerId = _str(row['owner_id']);
    swapListings.insert(
      0,
      SwapListing(
        id: id,
        title: _str(row['title'], 'Mesh swap'),
        description: _str(row['description']),
        ownerName: _str(row['owner_name'], 'Neighbour'),
        ownerId: ownerId,
        category: _swapCategoryOr(row['category'], SwapCategory.tools),
        distanceKm: 0.7,
        createdAt: _cloudDate(row['created_at']),
        offer: true,
        lookingFor: _str(row['looking_for']),
        location: _str(row['location'], 'Nearby'),
        mine: ownerId == selfId,
        delivery: DeliveryState.relayed,
        deliveryHops: 1,
      ),
    );
    return true;
  }

  bool _ingestCloudSos(Map<String, dynamic> row) {
    final String id = _str(row['id']).trim();
    if (id.isEmpty) return false;
    final String senderId = _str(row['sender_id']);
    if (senderId == selfId) return false;
    final bool active = _bool(row['active'], true);
    final String senderName = _str(row['sender_name'], 'Neighbour');
    if (active) {
      if (sosLogs.any((SosLogEntry e) => e.id == id)) return false;
      final String category = _str(row['category'], 'medical');
      final String note = _str(row['note']);
      sosLogs.insert(
        0,
        SosLogEntry(
          id: id,
          time: _cloudDate(row['created_at']),
          sender: senderName,
          message: '${category.toUpperCase()}${note.isEmpty ? '' : ' — $note'}',
          transport: 'Cloud Sync',
        ),
      );
      return true;
    }
    final String downId = '$id-down';
    if (sosLogs.any((SosLogEntry e) => e.id == downId)) return false;
    sosLogs.insert(
      0,
      SosLogEntry(
        id: downId,
        time: DateTime.now(),
        sender: senderName,
        message: 'Stood down their alert.',
        transport: 'Cloud Sync',
      ),
    );
    return true;
  }

  Future<bool> _syncProfileToCloud() async {
    if (!isLoggedIn || handle.isEmpty) return true;
    final UserProfile? own = profiles[selfId];
    final Map<String, dynamic> fields = <String, dynamic>{
      'handle': handle,
      'display_name': identity.name,
      'bio': own?.bio ?? '',
      'public_key': crypto.publicKey,
      'area': myArea,
      'status_text': own?.statusText ?? '',
      'accent_color': own?.accentColor ?? '',
      'interests': _interestsToDb(own?.interests ?? const <String>[]),
      'avatar_base64': own?.avatarBase64 ?? '',
      'last_seen': DateTime.now().toUtc().toIso8601String(),
      if (myLat != null && myLng != null) 'lat': myLat,
      if (myLat != null && myLng != null) 'lng': myLng,
    };
    final bool ok = await SupabaseService.updateProfileFields(selfId, fields);
    if (!ok) {
      _enqueueOutbox('profile_update', <String, dynamic>{'id': selfId, 'fields': fields});
    }
    if (!_disposed) _notify();
    return ok;
  }

  void _loadStoredLocation() {
    final String? raw = prefs.getString(_kLocation);
    if (raw == null) return;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      myLat = _doubleOrNull(decoded['lat']);
      myLng = _doubleOrNull(decoded['lng']);
      myArea = _str(decoded['area']).trim();
    } catch (_) {
      // Ignore corrupt saved location.
    }
  }

  Future<void> _saveStoredLocation() async {
    try {
      await prefs.setString(
        _kLocation,
        jsonEncode(<String, dynamic>{'lat': myLat, 'lng': myLng, 'area': myArea}),
      );
    } catch (_) {}
  }

  Future<void> _requestLocationAndSync() async {
    if (_disposed || Platform.isLinux) return;
    try {
      final bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return;
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        return;
      }
      final Position position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.low,
          timeLimit: Duration(seconds: 8),
        ),
      );
      if (_disposed) return;
      final double lat = double.parse(position.latitude.toStringAsFixed(3));
      final double lng = double.parse(position.longitude.toStringAsFixed(3));
      myLat = lat;
      myLng = lng;
      if (myArea.isEmpty) myArea = 'Local area';
      final UserProfile? own = profiles[selfId];
      profiles[selfId] = UserProfile(
        id: selfId,
        handle: handle,
        displayName: identity.name,
        bio: own?.bio ?? '',
        publicKey: crypto.publicKey,
        lastSeen: DateTime.now(),
        lat: lat,
        lng: lng,
        area: myArea,
        status: own?.status ?? 'approved',
        isAdmin: own?.isAdmin ?? false,
        statusText: own?.statusText ?? '',
        accentColor: own?.accentColor ?? '',
        interests: own?.interests ?? const <String>[],
        avatarBase64: own?.avatarBase64 ?? '',
      );
      await _saveStoredLocation();
      unawaited(SupabaseService.updateProfileLocation(selfId, lat, lng, myArea));
      if (hasCustomProfile) unawaited(_syncProfileToCloud());
      if (!_disposed) _notify();
    } catch (_) {
      // Location is optional; ignore permission, timeout and platform errors.
    }
  }

  Future<void> refresh() async {
    await SupabaseService.pingHealth();
    await _syncFromCloud();
    await _flushOutbox();
    await _refreshProfiles();
    if (!_disposed) _notify();
  }

  Future<bool> pingCloudHealth() async {
    final bool online = await SupabaseService.pingHealth();
    if (!_disposed) _notify();
    return online;
  }

  void setOfflineMeshMode(bool value) {
    if (offlineMeshMode == value) return;
    offlineMeshMode = value;
    unawaited(prefs.setBool(_kOfflineMesh, value));
    if (value) {
      bleEnabled = true;
      wifiEnabled = true;
      startMesh();
    } else {
      bleEnabled = false;
      wifiEnabled = false;
      relayMode = false;
    }
    _notify();
  }

  String _directRoomId(String a, String b) {
    final List<String> ids = <String>[a, b]..sort();
    return 'dm-${ids[0]}-${ids[1]}';
  }

  // ---------------------------------------------------------------------------
  // Profile + persistence
  // ---------------------------------------------------------------------------

  void _loadProfile() {
    String name = identity.name;
    String loadedHandle = '';
    String bio = '';
    String statusText = '';
    String accentColor = '';
    String avatarBase64 = '';
    String area = '';
    List<String> interests = const <String>[];
    String storedStatus = 'approved';
    bool isAdmin = false;
    final String? raw = prefs.getString(_kProfile);
    if (raw != null) {
      try {
        final Object? decoded = jsonDecode(raw);
        if (decoded is Map) {
          final Map<String, dynamic> map = Map<String, dynamic>.from(decoded);
          final String storedId = _str(map['id']).trim();
          final bool sameAccount = isLoggedIn ? (storedId.isEmpty || storedId == authUserId) : true;
          if (sameAccount) {
            final String storedName = _str(map['displayName']).trim();
            if (storedName.isNotEmpty) name = storedName;
            loadedHandle = _sanitizeHandle(_str(map['handle']));
            bio = _str(map['bio']);
            statusText = _str(map['statusText']);
            accentColor = _str(map['accentColor']);
            avatarBase64 = _str(map['avatarBase64']);
            area = _str(map['area']).trim();
            interests = _parseInterestsList(map['interests']);
            final String rawStatus = _str(map['status']).trim().toLowerCase();
            if (rawStatus == 'pending' || rawStatus == 'rejected' || rawStatus == 'approved') {
              storedStatus = rawStatus;
            }
            isAdmin = _bool(map['isAdmin']);
          }
        }
      } catch (_) {
        // Corrupt profile falls back to the local identity.
      }
    }
    handle = loadedHandle;
    if (area.isNotEmpty) myArea = area;
    _cachedOwnStatus = storedStatus;
    profiles[selfId] = UserProfile(
      id: selfId,
      handle: loadedHandle,
      displayName: name,
      bio: bio,
      publicKey: '',
      lastSeen: DateTime.now(),
      lat: myLat,
      lng: myLng,
      area: myArea,
      status: storedStatus,
      isAdmin: isAdmin,
      statusText: statusText,
      accentColor: accentColor,
      interests: interests,
      avatarBase64: avatarBase64,
    );
    if (name != identity.name) {
      identity = MeshIdentity(
        id: identity.id,
        name: name,
        device: identity.device,
        createdAt: identity.createdAt,
      );
      unawaited(prefs.setString(MeshIdentity.prefsKey, jsonEncode(identity.toJson())));
    }
  }

  void _persistOwnProfile() {
    final UserProfile? own = profiles[selfId];
    if (own == null) return;
    unawaited(
      prefs.setString(
        _kProfile,
        jsonEncode(<String, dynamic>{
          'id': selfId,
          'displayName': own.displayName,
          'handle': own.handle,
          'bio': own.bio,
          'status': own.status,
          'isAdmin': own.isAdmin,
          'statusText': own.statusText,
          'accentColor': own.accentColor,
          'interests': own.interests,
          'avatarBase64': own.avatarBase64,
          'area': own.area,
        }),
      ),
    );
  }

  static String _sanitizeHandle(String raw) {
    String clean = raw.trim().toLowerCase();
    while (clean.startsWith('@')) {
      clean = clean.substring(1);
    }
    clean = clean.replaceAll(RegExp(r'[^a-z0-9_.]'), '');
    if (clean.length > 24) clean = clean.substring(0, 24);
    return clean;
  }

  // ---------------------------------------------------------------------------
  // Account auth + owner approval
  // ---------------------------------------------------------------------------

  Future<AuthOutcome> signInWithEmail(String email, String password) async {
    final String cleanEmail = email.trim();
    if (cleanEmail.isEmpty || !cleanEmail.contains('@')) {
      return const AuthOutcome.failure('Enter a valid email address.');
    }
    if (password.isEmpty) return const AuthOutcome.failure('Enter your password.');
    _accountSyncing = true;
    _notify();
    final AuthOutcome outcome = await SupabaseService.signInWithPassword(email: cleanEmail, password: password);
    if (!outcome.ok) {
      _accountSyncing = false;
      _notify();
      return outcome;
    }
    accountEmail = cleanEmail;
    _cachedOwnStatus = 'pending';
    await _loadAccountAfterAuth();
    return outcome;
  }

  Future<AuthOutcome> signUpWithEmail({
    required String email,
    required String password,
    required String handle,
    required String displayName,
    String bio = '',
    String statusText = '',
    String accentColor = '#02C39A',
    String interests = '',
    String area = '',
  }) async {
    final String cleanEmail = email.trim();
    final String cleanHandle = _sanitizeHandle(handle);
    final String cleanName = displayName.trim();
    if (cleanName.isEmpty) return const AuthOutcome.failure('Enter a display name.');
    if (cleanHandle.isEmpty) return const AuthOutcome.failure('Choose an @handle with letters, numbers, _ or .');
    if (cleanEmail.isEmpty || !cleanEmail.contains('@')) return const AuthOutcome.failure('Enter a valid email address.');
    if (password.length < 6) return const AuthOutcome.failure('Password must be at least 6 characters.');
    _accountSyncing = true;
    _notify();
    final AuthOutcome outcome = await SupabaseService.signUpWithEmail(
      email: cleanEmail,
      password: password,
      handle: cleanHandle,
      displayName: cleanName,
      bio: bio.trim(),
      statusText: statusText.trim(),
      accentColor: accentColor,
      interests: interests,
      area: area.trim(),
      publicKey: crypto.publicKey,
    );
    if (!outcome.ok) {
      _accountSyncing = false;
      _notify();
      return outcome;
    }
    accountEmail = cleanEmail;
    _cachedOwnStatus = 'pending';
    final UserProfile pending = UserProfile(
      id: selfId,
      handle: cleanHandle,
      displayName: cleanName,
      bio: bio.trim(),
      publicKey: crypto.publicKey,
      lastSeen: DateTime.now(),
      lat: myLat,
      lng: myLng,
      area: area.trim(),
      status: 'pending',
      isAdmin: false,
      statusText: statusText.trim(),
      accentColor: accentColor,
      interests: _parseInterestsList(interests),
      avatarBase64: '',
    );
    profiles[selfId] = pending;
    handle = cleanHandle;
    myArea = area.trim();
    identity = MeshIdentity(
      id: identity.id,
      name: cleanName,
      device: identity.device,
      createdAt: identity.createdAt,
    );
    engine.updateIdentity(identity);
    _persistOwnProfile();
    await _loadAccountAfterAuth(seed: pending);
    return outcome;
  }

  Future<void> _loadAccountAfterAuth({UserProfile? seed}) async {
    _accountSyncing = true;
    _notify();
    final Map<String, dynamic>? row = await SupabaseService.fetchProfile(selfId);
    if (row != null) {
      _mergeProfileRow(row);
    } else if (seed != null) {
      final UserProfile? existing = profiles[selfId];
      if (existing != null) _cachedOwnStatus = existing.status;
    } else if (SupabaseService.online) {
      profiles.remove(selfId);
      await _createOwnProfileIfMissing();
    }
    await _syncFromCloud();
    await _flushOutbox();
    _accountSyncing = false;
    _notify();
  }

  Future<void> _createOwnProfileIfMissing() async {
    if (!isLoggedIn || profiles[selfId] != null) return;
    final String email = accountEmail.isNotEmpty ? accountEmail : (SupabaseService.currentUser?.email ?? '');
    final String prefix = _sanitizeHandle(email.split('@').first);
    final String baseHandle = prefix.isEmpty ? 'user' : prefix;
    final String suffix = authUserId.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');
    final String unique = suffix.length >= 4 ? suffix.substring(suffix.length - 4).toLowerCase() : '${DateTime.now().millisecondsSinceEpoch % 10000}';
    final String newHandle = _sanitizeHandle('${baseHandle}_$unique');
    final UserProfile created = UserProfile(
      id: selfId,
      handle: newHandle,
      displayName: identity.name.trim().isEmpty ? 'Neighbour' : identity.name.trim(),
      publicKey: crypto.publicKey,
      lastSeen: DateTime.now(),
      lat: myLat,
      lng: myLng,
      area: myArea,
      status: 'pending',
      accentColor: '#02C39A',
    );
    profiles[selfId] = created;
    handle = newHandle;
    _cachedOwnStatus = 'pending';
    _persistOwnProfile();
    final bool ok = await SupabaseService.upsertProfile(
      id: selfId,
      handle: newHandle,
      displayName: created.displayName,
      publicKey: crypto.publicKey,
      lat: myLat,
      lng: myLng,
      area: myArea,
      status: 'pending',
      statusText: '',
      accentColor: '#02C39A',
      interests: '',
      avatarBase64: '',
    );
    if (!ok) {
      _enqueueOutbox('profile_upsert', <String, dynamic>{
        'id': selfId,
        'handle': newHandle,
        'display_name': created.displayName,
        'public_key': crypto.publicKey,
        'lat': myLat,
        'lng': myLng,
        'area': myArea,
        'status': 'pending',
        'status_text': '',
        'accent_color': '#02C39A',
        'interests': '',
        'avatar_base64': '',
      });
    }
    _notify();
  }

  Future<String> refreshAccountStatus() async {
    if (!isLoggedIn) return 'signed_out';
    final Map<String, dynamic>? row = await SupabaseService.fetchProfile(selfId);
    if (row != null) {
      _mergeProfileRow(row);
    } else if (profiles[selfId] == null) {
      await _createOwnProfileIfMissing();
    }
    await _refreshProfiles();
    _notify();
    return accountStatus;
  }

  Future<bool> setProfileStatus(String userId, String status) async {
    if (!isAdmin || userId.isEmpty) return false;
    final bool ok = await SupabaseService.updateProfileStatus(userId, status);
    if (!ok) {
      _notify();
      return false;
    }
    final UserProfile? profile = profiles[userId];
    if (profile != null) {
      profile.status = status;
      if (status == 'approved') _ensureCloudDirectThread(profile);
    }
    _notify();
    return true;
  }

  Future<void> signOut() async {
    final String oldId = selfId;
    await SupabaseService.signOut();
    accountEmail = '';
    _cachedOwnStatus = 'approved';
    profiles.remove(oldId);
    handle = '';
    _persistOwnProfileReset();
    _notify();
  }

  void _persistOwnProfileReset() {
    unawaited(prefs.remove(_kProfile));
  }

  // ---------------------------------------------------------------------------
  // Profile editing
  // ---------------------------------------------------------------------------

  Future<bool> updateFullProfile({
    required String displayName,
    required String handle,
    String bio = '',
    String statusText = '',
    String accentColor = '',
    List<String> interests = const <String>[],
    String area = '',
    String avatarBase64 = '',
  }) async {
    final String cleanName = displayName.trim();
    final String finalName = cleanName.isEmpty ? identity.name : cleanName;
    final String cleanHandle = _sanitizeHandle(handle);
    if (cleanHandle.isEmpty) return false;
    final List<String> cleanInterests = interests
        .map((String item) => item.trim())
        .where((String item) => item.isNotEmpty)
        .toSet()
        .take(12)
        .toList();
    identity = MeshIdentity(
      id: identity.id,
      name: finalName,
      device: identity.device,
      createdAt: identity.createdAt,
    );
    this.handle = cleanHandle;
    myArea = area.trim();
    final UserProfile? old = profiles[selfId];
    final UserProfile updated = UserProfile(
      id: selfId,
      handle: cleanHandle,
      displayName: finalName,
      bio: bio.trim(),
      publicKey: old?.publicKey.isNotEmpty == true ? old!.publicKey : crypto.publicKey,
      lastSeen: DateTime.now(),
      lat: myLat,
      lng: myLng,
      area: myArea,
      status: old?.status.isNotEmpty == true ? old!.status : accountStatus,
      isAdmin: old?.isAdmin ?? false,
      statusText: statusText.trim(),
      accentColor: accentColor.trim(),
      interests: cleanInterests,
      avatarBase64: avatarBase64,
    );
    profiles[selfId] = updated;
    await prefs.setString(MeshIdentity.prefsKey, jsonEncode(identity.toJson()));
    _persistOwnProfile();
    engine.updateIdentity(identity);
    bool synced = true;
    if (isLoggedIn) {
      synced = await _syncProfileToCloud();
    }
    final MeshPacket profilePacket = MeshPacket.create(
      type: PacketType.pulse,
      senderName: identity.name,
      senderId: identity.id,
      payload: <String, dynamic>{
        'kind': 'profile',
        'name': finalName,
        'handle': cleanHandle,
      },
    );
    unawaited(engine.sendPacket(profilePacket));
    _notify();
    return synced;
  }

  Future<void> updateProfile({required String name, required String handle}) async {
    await updateFullProfile(displayName: name, handle: handle);
  }

  void setShowDemo(bool value) {
    if (showDemo == value) return;
    showDemo = false;
    unawaited(prefs.setBool(_kShowDemo, false));
    _applyDemoContent();
    _persistAll();
    _notify();
  }

  // ---------------------------------------------------------------------------
  // Update checker
  // ---------------------------------------------------------------------------

  Future<void> checkForUpdates({bool silent = false}) async {
    if (updateChecking) return;
    updateChecking = true;
    if (!silent) {
      updateMessage = null;
      _notify();
    }
    final UpdateInfo? info = await UpdateChecker.fetchLatest();
    if (_disposed) return;
    updateChecking = false;
    updateChecked = true;
    if (info == null) {
      if (!silent) updateMessage = 'Could not check for updates. Try again.';
    } else if (UpdateChecker.isNewer(info.tagName, appVersion)) {
      availableUpdate = info;
      updateMessage = 'Update ${info.tagName} is available.';
    } else {
      availableUpdate = null;
      updateMessage = "You're on the latest version (v$appVersion).";
    }
    _notify();
  }

  // ---------------------------------------------------------------------------
  // Contacts (private, local)
  // ---------------------------------------------------------------------------

  void _loadContacts() {
    contacts.clear();
    try {
      final String? raw = prefs.getString(_kContacts);
      if (raw == null) return;
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      for (final Object? value in decoded.values) {
        final Contact? contact = Contact.fromJson(value);
        if (contact != null) contacts[contact.userId] = contact;
      }
    } catch (_) {
      // Ignore corrupt contacts.
    }
  }

  Future<void> _persistContacts() async {
    try {
      await prefs.setString(
        _kContacts,
        jsonEncode(<String, dynamic>{
          for (final Contact contact in contacts.values) contact.userId: contact.toJson(),
        }),
      );
    } catch (_) {}
  }

  bool isContact(String userId) => contacts.containsKey(userId);
  Contact? contactFor(String userId) => contacts[userId];

  String contactLabelFor(UserProfile profile) {
    final Contact? contact = contacts[profile.id];
    if (contact != null && contact.nickname.trim().isNotEmpty) return contact.nickname.trim();
    if (profile.displayName.trim().isNotEmpty) return profile.displayName.trim();
    return profile.handle.isEmpty ? 'Neighbour' : '@${profile.handle}';
  }

  Future<void> addContact(UserProfile profile) async {
    if (profile.id == selfId) return;
    contacts[profile.id] = Contact(
      userId: profile.id,
      handle: profile.handle,
      displayName: profile.displayName,
      addedAt: DateTime.now(),
    );
    await _persistContacts();
    _notify();
  }

  Future<void> removeContact(String userId) async {
    contacts.remove(userId);
    await _persistContacts();
    _notify();
  }

  Future<void> setContactNickname(String userId, String nickname) async {
    final Contact? contact = contacts[userId];
    if (contact == null) return;
    contact.nickname = nickname.trim();
    await _persistContacts();
    _notify();
  }

  Future<void> setContactBlocked(String userId, bool blocked) async {
    final Contact? contact = contacts[userId];
    if (contact == null) return;
    contact.blocked = blocked;
    await _persistContacts();
    _notify();
  }

  Future<void> reportContact(String userId) async {
    final Contact? contact = contacts[userId];
    if (contact == null) return;
    contact.reported = true;
    contact.blocked = true;
    await _persistContacts();
    _notify();
  }

  // ---------------------------------------------------------------------------
  // Retry outbox (shared_preferences backed)
  // ---------------------------------------------------------------------------

  void _loadOutbox() {
    _outbox.clear();
    try {
      final String? raw = prefs.getString(_kOutbox);
      if (raw == null) return;
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) return;
      for (final Object? entry in decoded) {
        if (entry is Map) _outbox.add(Map<String, dynamic>.from(entry));
      }
    } catch (_) {
      // Ignore corrupt outbox.
    }
  }

  Future<void> _persistOutbox() async {
    try {
      await prefs.setString(_kOutbox, jsonEncode(_outbox));
    } catch (_) {}
  }

  void _enqueueOutbox(String op, Map<String, dynamic> payload) {
    if (payload['id'] != null) {
      final String payloadId = _str(payload['id']);
      _outbox.removeWhere((Map<String, dynamic> e) {
        final Object? raw = e['payload'];
        if (e['op'] != op || raw is! Map) return false;
        return _str(raw['id']) == payloadId;
      });
    }
    _outbox.add(<String, dynamic>{'op': op, 'payload': payload});
    if (_outbox.length > 40) _outbox.removeAt(0);
    unawaited(_persistOutbox());
    _notify();
  }

  void _attemptWrite(String op, Map<String, dynamic> payload, Future<bool> Function() action) {
    unawaited(action().then((bool ok) async {
      if (ok) {
        if (_outbox.isNotEmpty) await _flushOutbox();
      } else {
        _enqueueOutbox(op, payload);
      }
    }));
  }

  Future<void> _flushOutbox() async {
    if (_flushingOutbox || _outbox.isEmpty || _disposed) return;
    if (!SupabaseService.online) return;
    _flushingOutbox = true;
    try {
      final List<Map<String, dynamic>> pending = List<Map<String, dynamic>>.from(_outbox);
      bool removedAny = false;
      for (final Map<String, dynamic> entry in pending) {
        final String op = _str(entry['op']);
        final Object? rawPayload = entry['payload'];
        if (rawPayload is! Map) {
          _outbox.remove(entry);
          removedAny = true;
          continue;
        }
        final Map<String, dynamic> payload = Map<String, dynamic>.from(rawPayload);
        final bool ok = await _dispatchOutbox(op, payload);
        if (ok) {
          _outbox.remove(entry);
          removedAny = true;
        } else {
          break;
        }
      }
      if (removedAny) {
        await _persistOutbox();
        _notify();
      }
    } finally {
      _flushingOutbox = false;
    }
  }

  Future<bool> _dispatchOutbox(String op, Map<String, dynamic> payload) async {
    switch (op) {
      case 'profile_update':
        final Object? rawFields = payload['fields'];
        if (rawFields is! Map) return true;
        return SupabaseService.updateProfileFields(
          _str(payload['id']),
          Map<String, dynamic>.from(rawFields),
        );
      case 'profile_upsert':
        return SupabaseService.upsertProfile(
          id: _str(payload['id']),
          handle: _str(payload['handle']),
          displayName: _str(payload['display_name']),
          publicKey: _str(payload['public_key']),
          lat: _doubleOrNull(payload['lat']),
          lng: _doubleOrNull(payload['lng']),
          area: _str(payload['area']),
          status: _str(payload['status'], 'pending'),
          statusText: _str(payload['status_text']),
          accentColor: _str(payload['accent_color']),
          interests: _str(payload['interests']),
          avatarBase64: _str(payload['avatar_base64']),
        );
      case 'insert_post':
        final Object? reactions = payload['reactions'];
        final Object? poll = payload['poll'];
        return SupabaseService.insertPost(
          id: _str(payload['id']),
          authorId: _str(payload['author_id']),
          authorName: _str(payload['author_name']),
          authorHandle: _str(payload['author_handle']),
          content: _str(payload['content']),
          imageUrl: payload['image_url'] == null ? null : _str(payload['image_url']),
          location: _str(payload['location'], 'Nearby'),
          likesCount: _intOrNull(payload['likes_count']) ?? 0,
          relaysCount: _intOrNull(payload['relays_count']) ?? 0,
          reactions: reactions is Map ? Map<String, dynamic>.from(reactions) : null,
          poll: poll is Map ? Map<String, dynamic>.from(poll) : null,
          createdAt: DateTime.tryParse(_str(payload['created_at'])),
        );
      case 'insert_comment':
        return SupabaseService.insertComment(
          id: _str(payload['id']),
          postId: _str(payload['post_id']),
          authorId: _str(payload['author_id']),
          authorName: _str(payload['author_name']),
          content: _str(payload['content']),
          createdAt: DateTime.tryParse(_str(payload['created_at'])),
        );
      case 'insert_story':
        return SupabaseService.insertStory(
          id: _str(payload['id']),
          authorId: _str(payload['author_id']),
          authorName: _str(payload['author_name']),
          authorHandle: _str(payload['author_handle']),
          caption: _str(payload['caption']),
          mood: _str(payload['mood']),
          imageUrl: payload['image_url'] == null ? null : _str(payload['image_url']),
          photoBase64: payload['photo_base64'] == null ? null : _str(payload['photo_base64']),
          viewsCount: _intOrNull(payload['views_count']) ?? 0,
          createdAt: DateTime.tryParse(_str(payload['created_at'])),
          expiresAt: DateTime.tryParse(_str(payload['expires_at'])),
        );
      case 'upsert_room':
        return SupabaseService.upsertRoom(
          id: _str(payload['id']),
          name: _str(payload['name']),
          topic: _str(payload['topic']),
          createdBy: _str(payload['created_by']),
          kind: _str(payload['kind'], 'room'),
          members: _intOrNull(payload['members']) ?? 1,
          createdAt: DateTime.tryParse(_str(payload['created_at'])),
        );
      case 'insert_message':
        return SupabaseService.insertMessage(
          id: _str(payload['id']),
          roomId: _str(payload['room_id']),
          kind: _str(payload['kind']),
          senderId: _str(payload['sender_id']),
          senderName: _str(payload['sender_name']),
          recipientId: payload['recipient_id'] == null ? null : _str(payload['recipient_id']),
          content: _str(payload['content']),
          createdAt: DateTime.tryParse(_str(payload['created_at'])),
        );
      default:
        return true;
    }
  }

  void _persistPulse() {
    try {
      final List<Map<String, dynamic>> data = pulsePosts.map((PulsePost p) {
        return <String, dynamic>{
          'id': p.id,
          'authorName': p.authorName,
          'authorId': p.authorId,
          'text': p.text,
          'createdAt': p.createdAt.millisecondsSinceEpoch,
          'voiceSeconds': p.voiceSeconds,
          'voiceSeed': p.voiceSeed,
          'location': p.location,
          'ttl': p.ttl,
          'humanPosted': p.humanPosted,
          'likes': p.likes,
          'likedByMe': p.likedByMe,
          'relays': p.relays,
          'boostedByMe': p.boostedByMe,
          'delivery': p.delivery.name,
          'hops': p.hops,
          'photoBase64': p.photoBase64,
          'imageUrl': p.imageUrl,
          'authorHandle': p.authorHandle,
          'reactions': p.reactions,
          'myReactions': p.myReactions.toList(),
          'poll': p.poll?.toJson(),
          'myVoteIndex': p.myVoteIndex,
          'comments': p.comments
              .map((PulseComment c) => <String, dynamic>{
                    'id': c.id,
                    'author': c.author,
                    'text': c.text,
                    'createdAt': c.createdAt.millisecondsSinceEpoch,
                  })
              .toList(),
        };
      }).toList();
      unawaited(prefs.setString(_kPulse, jsonEncode(data)));
    } catch (_) {
      // Best-effort persistence.
    }
  }

  bool _restorePulse() {
    final String? raw = prefs.getString(_kPulse);
    if (raw == null) return false;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) return false;
      pulsePosts.clear();
      for (final Object? entry in decoded) {
        if (entry is! Map) continue;
        final Map<String, dynamic> map = Map<String, dynamic>.from(entry);
        final List<PulseComment> comments = <PulseComment>[];
        final Object? rawComments = map['comments'];
        if (rawComments is List) {
          for (final Object? c in rawComments) {
            if (c is! Map) continue;
            final Map<String, dynamic> cm = Map<String, dynamic>.from(c);
            comments.add(
              PulseComment(
                id: _str(cm['id'], newMeshId('pc')),
                author: _str(cm['author'], 'Neighbour'),
                text: _str(cm['text']),
                createdAt: DateTime.fromMillisecondsSinceEpoch(_intOrNull(cm['createdAt']) ?? 0),
              ),
            );
          }
        }
        final String? photo = _str(map['photoBase64']).isEmpty ? null : _str(map['photoBase64']);
        final Map<String, int> reactions = _parseReactions(map['reactions']);
        final Set<String> myReactions = <String>{};
        final Object? rawMyReactions = map['myReactions'];
        if (rawMyReactions is List) {
          for (final Object? emoji in rawMyReactions) {
            if (emoji != null) myReactions.add(emoji.toString());
          }
        }
        pulsePosts.add(
          PulsePost(
            id: _str(map['id'], newMeshId('pulse')),
            authorName: _str(map['authorName'], 'Neighbour'),
            authorId: _str(map['authorId'], 'unknown'),
            text: _str(map['text']),
            createdAt: DateTime.fromMillisecondsSinceEpoch(_intOrNull(map['createdAt']) ?? 0),
            voiceSeconds: _intOrNull(map['voiceSeconds']),
            voiceSeed: _intOrNull(map['voiceSeed']) ?? 1,
            location: _str(map['location']),
            ttl: _intOrNull(map['ttl']) ?? 5,
            humanPosted: _bool(map['humanPosted'], true),
            likes: _intOrNull(map['likes']) ?? 0,
            likedByMe: _bool(map['likedByMe'], false),
            relays: _intOrNull(map['relays']) ?? 0,
            boostedByMe: _bool(map['boostedByMe'], false),
            comments: comments,
            delivery: _str(map['delivery']) == 'queued' ? DeliveryState.queued : DeliveryState.relayed,
            hops: _intOrNull(map['hops']) ?? 1,
            photoBase64: photo,
            imageUrl: _str(map['imageUrl']).isEmpty ? null : _str(map['imageUrl']),
            authorHandle: _str(map['authorHandle']),
            reactions: reactions,
            myReactions: myReactions,
            poll: PulsePoll.fromJson(map['poll']),
            myVoteIndex: _intOrNull(map['myVoteIndex']),
          ),
        );
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  void _persistStories() {
    try {
      final List<Map<String, dynamic>> data = stories
          .where((PulseStory s) => !s.demo)
          .map((PulseStory s) => <String, dynamic>{
                'id': s.id,
                'name': s.name,
                'tag': s.tag,
                'title': s.title,
                'text': s.text,
                'timeLabel': s.timeLabel,
                'accent': s.accent,
                'authorId': s.authorId,
                'authorHandle': s.authorHandle,
                'imageUrl': s.imageUrl,
                'photoBase64': s.photoBase64,
                'views': s.views,
                'expiresAt': s.expiresAt?.millisecondsSinceEpoch,
                'mood': s.mood,
              })
          .toList();
      unawaited(prefs.setString(_kStories, jsonEncode(data)));
    } catch (_) {
      // Best-effort persistence.
    }
  }

  bool _restoreStories() {
    final String? raw = prefs.getString(_kStories);
    if (raw == null) return false;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) return false;
      final DateTime now = DateTime.now();
      for (final Object? entry in decoded) {
        if (entry is! Map) continue;
        final Map<String, dynamic> map = Map<String, dynamic>.from(entry);
        final int? expiresMs = _intOrNull(map['expiresAt']);
        if (expiresMs != null && !DateTime.fromMillisecondsSinceEpoch(expiresMs).isAfter(now)) continue;
        final String id = _str(map['id']);
        if (id.isEmpty || stories.any((PulseStory s) => s.id == id)) continue;
        stories.add(
          PulseStory(
            id: id,
            name: _str(map['name'], 'Neighbour'),
            tag: _str(map['tag'], 'Live story'),
            title: _str(map['title'], 'Story'),
            text: _str(map['text']),
            timeLabel: _str(map['timeLabel'], 'now'),
            accent: _intOrNull(map['accent']) ?? 0,
            authorId: _str(map['authorId']),
            authorHandle: _str(map['authorHandle']),
            imageUrl: _str(map['imageUrl']).isEmpty ? null : _str(map['imageUrl']),
            photoBase64: _str(map['photoBase64']).isEmpty ? null : _str(map['photoBase64']),
            views: _intOrNull(map['views']) ?? 0,
            expiresAt: expiresMs == null ? null : DateTime.fromMillisecondsSinceEpoch(expiresMs),
            mood: _str(map['mood']),
          ),
        );
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  void _persistCircles() {
    try {
      final List<Map<String, dynamic>> data = threads.map((CircleThread t) {
        return <String, dynamic>{
          'id': t.id,
          'title': t.title,
          'subtitle': t.subtitle,
          'kind': t.kind.name,
          'members': t.members,
          'peerId': t.peerId,
          'unread': t.unread,
          'messages': t.messages
              .map((CircleMessage m) => <String, dynamic>{
                    'id': m.id,
                    'senderId': m.senderId,
                    'senderName': m.senderName,
                    'text': m.text,
                    'createdAt': m.createdAt.millisecondsSinceEpoch,
                    'mine': m.mine,
                    'voiceSeconds': m.voiceSeconds,
                    'delivery': m.delivery.name,
                    'hops': m.hops,
                    'selfDestructSeconds': m.selfDestructSeconds,
                    'expiresAt': m.expiresAt?.millisecondsSinceEpoch,
                    'packetId': m.packetId,
                    'viaAgent': m.viaAgent,
                  })
              .toList(),
        };
      }).toList();
      unawaited(prefs.setString(_kCircles, jsonEncode(data)));
    } catch (_) {
      // Best-effort persistence.
    }
  }

  bool _restoreCircles() {
    final String? raw = prefs.getString(_kCircles);
    if (raw == null) return false;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) return false;
      final DateTime now = DateTime.now();
      threads.clear();
      for (final Object? entry in decoded) {
        if (entry is! Map) continue;
        final Map<String, dynamic> map = Map<String, dynamic>.from(entry);
        final List<CircleMessage> messages = <CircleMessage>[];
        final Object? rawMessages = map['messages'];
        if (rawMessages is List) {
          for (final Object? m in rawMessages) {
            if (m is! Map) continue;
            final Map<String, dynamic> mm = Map<String, dynamic>.from(m);
            final int? expiresMs = _intOrNull(mm['expiresAt']);
            if (expiresMs != null && !DateTime.fromMillisecondsSinceEpoch(expiresMs).isAfter(now)) {
              continue;
            }
            messages.add(
              CircleMessage(
                id: _str(mm['id'], newMeshId('msg')),
                senderId: _str(mm['senderId'], 'unknown'),
                senderName: _str(mm['senderName'], 'Neighbour'),
                text: _str(mm['text']),
                createdAt: DateTime.fromMillisecondsSinceEpoch(_intOrNull(mm['createdAt']) ?? 0),
                mine: _bool(mm['mine'], false),
                voiceSeconds: _intOrNull(mm['voiceSeconds']),
                delivery: _str(mm['delivery']) == 'queued' ? DeliveryState.queued : DeliveryState.relayed,
                hops: _intOrNull(mm['hops']) ?? 0,
                selfDestructSeconds: _intOrNull(mm['selfDestructSeconds']),
                expiresAt: expiresMs == null ? null : DateTime.fromMillisecondsSinceEpoch(expiresMs),
                packetId: _str(mm['packetId']).isEmpty ? null : _str(mm['packetId']),
                viaAgent: _bool(mm['viaAgent'], false),
              ),
            );
          }
        }
        threads.add(
          CircleThread(
            id: _str(map['id'], newMeshId('thread')),
            title: _str(map['title'], 'Circle'),
            subtitle: _str(map['subtitle']),
            kind: _circleKindOr(map['kind']),
            members: _intOrNull(map['members']) ?? 2,
            peerId: _str(map['peerId']).isEmpty ? null : _str(map['peerId']),
            messages: messages,
            unread: _intOrNull(map['unread']) ?? 0,
          ),
        );
      }
      _activeThreadByTab.clear();
      _activeThreadByTab[0] = _firstThreadId(CircleKind.room) ?? '';
      _activeThreadByTab[1] = _firstThreadId(CircleKind.direct) ?? '';
      _activeThreadByTab[2] = _firstThreadId(CircleKind.broadcast) ?? '';
      _activeThreadByTab.removeWhere((int _, String id) => id.isEmpty);
      return true;
    } catch (_) {
      return false;
    }
  }

  String? _firstThreadId(CircleKind kind) {
    for (final CircleThread thread in threads) {
      if (thread.kind == kind) return thread.id;
    }
    return null;
  }

  void _persistSwaps() {
    try {
      final Map<String, dynamic> data = <String, dynamic>{
        'listings': swapListings
            .map((SwapListing l) => <String, dynamic>{
                  'id': l.id,
                  'title': l.title,
                  'description': l.description,
                  'ownerName': l.ownerName,
                  'ownerId': l.ownerId,
                  'category': l.category.name,
                  'distanceKm': l.distanceKm,
                  'createdAt': l.createdAt.millisecondsSinceEpoch,
                  'offer': l.offer,
                  'lookingFor': l.lookingFor,
                  'location': l.location,
                  'mine': l.mine,
                  'delivery': l.delivery.name,
                  'deliveryHops': l.deliveryHops,
                  'requestedByMe': l.requestedByMe,
                  'requestState': l.requestState?.name,
                  'requestHops': l.requestHops,
                  'packetId': l.packetId,
                })
            .toList(),
        'incoming': incomingSwapRequests,
      };
      unawaited(prefs.setString(_kSwaps, jsonEncode(data)));
    } catch (_) {
      // Best-effort persistence.
    }
  }

  bool _restoreSwaps() {
    final String? raw = prefs.getString(_kSwaps);
    if (raw == null) return false;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return false;
      final Map<String, dynamic> map = Map<String, dynamic>.from(decoded);
      swapListings.clear();
      incomingSwapRequests.clear();
      final Object? rawListings = map['listings'];
      if (rawListings is List) {
        for (final Object? entry in rawListings) {
          if (entry is! Map) continue;
          final Map<String, dynamic> lm = Map<String, dynamic>.from(entry);
          final String? requestState = _str(lm['requestState']).isEmpty ? null : _str(lm['requestState']);
          swapListings.add(
            SwapListing(
              id: _str(lm['id'], newMeshId('swap')),
              title: _str(lm['title'], 'Mesh swap'),
              description: _str(lm['description']),
              ownerName: _str(lm['ownerName'], 'Neighbour'),
              ownerId: _str(lm['ownerId'], 'unknown'),
              category: _swapCategoryOr(lm['category'], SwapCategory.tools),
              distanceKm: (lm['distanceKm'] as num?)?.toDouble() ?? 0.7,
              createdAt: DateTime.fromMillisecondsSinceEpoch(_intOrNull(lm['createdAt']) ?? 0),
              offer: _bool(lm['offer'], true),
              lookingFor: _str(lm['lookingFor']),
              location: _str(lm['location'], 'Nearby'),
              mine: _bool(lm['mine'], false),
              delivery: _str(lm['delivery']) == 'queued' ? DeliveryState.queued : DeliveryState.relayed,
              deliveryHops: _intOrNull(lm['deliveryHops']) ?? 0,
              requestedByMe: _bool(lm['requestedByMe'], false),
              requestState: requestState == 'queued'
                  ? DeliveryState.queued
                  : (requestState == 'relayed' ? DeliveryState.relayed : null),
              requestHops: _intOrNull(lm['requestHops']) ?? 0,
              packetId: _str(lm['packetId']).isEmpty ? null : _str(lm['packetId']),
            ),
          );
        }
      }
      final Object? incoming = map['incoming'];
      if (incoming is Map) {
        incoming.forEach((Object? key, Object? value) {
          incomingSwapRequests[key.toString()] = value.toString();
        });
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  void _persistSos() {
    try {
      final Map<String, dynamic> data = <String, dynamic>{
        'activeCategory': activeSosCategory?.name,
        'activatedAt': sosActivatedAt?.millisecondsSinceEpoch,
        'activeSosId': activeSosId,
        'note': sosNote,
        'logs': sosLogs
            .map((SosLogEntry e) => <String, dynamic>{
                  'id': e.id,
                  'time': e.time.millisecondsSinceEpoch,
                  'sender': e.sender,
                  'message': e.message,
                  'transport': e.transport,
                  'mine': e.mine,
                  'demo': e.demo,
                })
            .toList(),
      };
      unawaited(prefs.setString(_kSos, jsonEncode(data)));
    } catch (_) {
      // Best-effort persistence.
    }
  }

  bool _restoreSos() {
    final String? raw = prefs.getString(_kSos);
    if (raw == null) return false;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return false;
      final Map<String, dynamic> map = Map<String, dynamic>.from(decoded);
      final String categoryName = _str(map['activeCategory']);
      activeSosCategory = null;
      for (final SosCategory category in SosCategory.values) {
        if (category.name == categoryName) {
          activeSosCategory = category;
          break;
        }
      }
      final int? activatedMs = _intOrNull(map['activatedAt']);
      sosActivatedAt = activatedMs == null ? null : DateTime.fromMillisecondsSinceEpoch(activatedMs);
      activeSosId = _str(map['activeSosId']).isEmpty ? null : _str(map['activeSosId']);
      sosNote = _str(map['note']);
      sosLogs.clear();
      final Object? rawLogs = map['logs'];
      if (rawLogs is List) {
        for (final Object? entry in rawLogs) {
          if (entry is! Map) continue;
          final Map<String, dynamic> lm = Map<String, dynamic>.from(entry);
          sosLogs.add(
            SosLogEntry(
              id: _str(lm['id'], newMeshId('soslog')),
              time: DateTime.fromMillisecondsSinceEpoch(_intOrNull(lm['time']) ?? 0),
              sender: _str(lm['sender'], 'Mesh'),
              message: _str(lm['message']),
              transport: _str(lm['transport'], 'Mesh'),
              mine: _bool(lm['mine'], false),
              demo: _bool(lm['demo'], false),
            ),
          );
        }
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  static CircleKind _circleKindOr(Object? value) {
    final String name = _str(value);
    for (final CircleKind kind in CircleKind.values) {
      if (kind.name == name) return kind;
    }
    return CircleKind.room;
  }

  void _persistAll() {
    _persistStories();
    _persistPulse();
    _persistCircles();
    _persistSwaps();
    _persistSos();
  }

  void startMesh() {
    if (!offlineMeshMode) return;
    if (_engineStarted || _disposed) return;
    _engineStarted = true;
    unawaited(engine.start());
  }

  @override
  void dispose() {
    _disposed = true;
    SupabaseService.onStatusChanged = null;
    _tickTimer?.cancel();
    _healthTimer?.cancel();
    _agentTimer?.cancel();
    for (final Timer timer in _sosTimers) {
      timer.cancel();
    }
    _sosTimers.clear();
    for (final Timer timer in _deliveryTimers.values) {
      timer.cancel();
    }
    _deliveryTimers.clear();
    _deliveryWaiters.clear();
    unawaited(engine.dispose());
    super.dispose();
  }

  void _onTick(Timer timer) {
    if (_disposed) return;
    bool needsRebuild = hasActiveSos;
    final DateTime current = DateTime.now();
    bool circlesChanged = false;
    bool storiesChanged = false;
    final int storiesBefore = stories.length;
    stories.removeWhere((PulseStory s) => s.expiresAt != null && !s.expiresAt!.isAfter(current));
    if (stories.length != storiesBefore) {
      needsRebuild = true;
      storiesChanged = true;
    }
    for (final CircleThread thread in threads) {
      final int before = thread.messages.length;
      thread.messages.removeWhere((CircleMessage m) => m.expiresAt != null && !m.expiresAt!.isAfter(current));
      if (thread.messages.length != before) {
        needsRebuild = true;
        circlesChanged = true;
      }
      if (thread.messages.any((CircleMessage m) => m.expiresAt != null)) needsRebuild = true;
    }
    if (circlesChanged) _persistCircles();
    if (storiesChanged) _persistStories();
    if (needsRebuild) _notify();
  }

  void _onEngineChanged() {
    if (_disposed) return;
    _syncDirectThreads();
    _notify();
  }

  // ---------------------------------------------------------------------------
  // Seeding — rich local-first starting state that works with zero connectivity.
  // ---------------------------------------------------------------------------

  DateTime _ago(Duration duration) => DateTime.now().subtract(duration);

  void _seedStories() {
    stories.addAll(const <PulseStory>[
      PulseStory(
        id: 'story-water',
        name: 'Meera Joshi',
        tag: 'Riverside Market',
        title: 'Water till 6 PM',
        text:
            'The tanker is at the market clock tower with 4,000 litres left. Bring clean containers — Kabir and I are helping fill for anyone who cannot carry their own.',
        timeLabel: '12m ago',
        accent: 0,
      ),
      PulseStory(
        id: 'story-road',
        name: 'Kabir',
        tag: 'Old Bridge',
        title: 'Road cleared',
        text:
            'Old Bridge lane is open again for scooters, cycles and walking. Mill Road stays dark until the patrol finishes at 7 — use the market route instead.',
        timeLabel: '26m ago',
        accent: 1,
      ),
      PulseStory(
        id: 'story-hall',
        name: 'Fatima',
        tag: 'Community Hall',
        title: 'Charging + hot food',
        text:
            'Twelve charging sockets are live at the hall from 4 PM, and the community kitchen is serving hot dal and rice until 8. No cost, no questions.',
        timeLabel: '48m ago',
        accent: 2,
      ),
      PulseStory(
        id: 'story-clinic',
        name: 'Dr. Ravi',
        tag: 'Market Lane Clinic',
        title: 'Clinic open late',
        text:
            'The clinic is open until 9 PM tonight. If you cannot travel, send a pulse with your street and a volunteer will try to reach you.',
        timeLabel: '1h ago',
        accent: 3,
      ),
      PulseStory(
        id: 'story-lora',
        name: 'Zoya',
        tag: 'Hilltop Relay',
        title: 'LoRa heartbeat',
        text:
            'Hilltop LoRa relay is up on IN865 with 78% backup power. If the valley goes quiet, this node can carry a short SOS over 8 km.',
        timeLabel: '2h ago',
        accent: 4,
      ),
    ]);
  }

  void _seedPulse() {
    pulsePosts.addAll(<PulsePost>[
      PulsePost(
        id: 'pulse-water',
        authorName: 'Meera Joshi',
        authorId: 'node-meera',
        text:
            'Water tanker just reached Riverside Market and will stay till 6 PM. Queue is short right now — bring clean containers.',
        createdAt: _ago(const Duration(minutes: 12)),
        location: 'Riverside Market • 0.4 km',
        likes: 34,
        relays: 9,
        comments: <PulseComment>[
          PulseComment(
            id: 'c-water-1',
            author: 'Kabir',
            text: 'Filling two cans now — I will carry one up for Mrs. Rao.',
            createdAt: _ago(const Duration(minutes: 9)),
          ),
          PulseComment(
            id: 'c-water-2',
            author: 'Fatima',
            text: 'Community hall has ten spare jerrycans if anyone needs to borrow one.',
            createdAt: _ago(const Duration(minutes: 7)),
          ),
        ],
      ),
      PulsePost(
        id: 'pulse-road',
        authorName: 'Kabir',
        authorId: 'node-kabir',
        text:
            'Old Bridge lane is clear again after the fallen tree. Avoid Mill Road until 7 PM; night patrol is walking it at dusk.',
        createdAt: _ago(const Duration(minutes: 26)),
        location: 'Old Bridge • 1.1 km',
        likes: 21,
        relays: 6,
        comments: <PulseComment>[
          PulseComment(
            id: 'c-road-1',
            author: 'Imran',
            text: 'Patrol A starts at 7. Spare torch available if anyone joins.',
            createdAt: _ago(const Duration(minutes: 22)),
          ),
        ],
      ),
      PulsePost(
        id: 'pulse-hall',
        authorName: 'Fatima',
        authorId: 'node-fatima',
        text:
            'Voice update from the community hall: charging desk opens at 4 PM, twelve sockets, and the kitchen has hot dal till 8.',
        createdAt: _ago(const Duration(minutes: 48)),
        voiceSeconds: 14,
        voiceSeed: 17,
        location: 'Community Hall • 0.8 km',
        likes: 41,
        relays: 14,
        comments: <PulseComment>[
          PulseComment(
            id: 'c-hall-1',
            author: 'Dr. Ravi',
            text: 'Sharing this with the clinic queue.',
            createdAt: _ago(const Duration(minutes: 44)),
          ),
          PulseComment(
            id: 'c-hall-2',
            author: 'Zoya',
            text: 'Hilltop relay picked it up — clear as a bell.',
            createdAt: _ago(const Duration(minutes: 38)),
          ),
        ],
      ),
      PulsePost(
        id: 'pulse-ride',
        authorName: 'Arjun',
        authorId: 'node-arjun',
        text:
            'Two seats free in my auto to Sector 9 at 5:30 PM. Leaving from the clock tower — no fare, just split the fuel.',
        createdAt: _ago(const Duration(hours: 1, minutes: 6)),
        location: 'Clock Tower • 0.9 km',
        likes: 17,
        relays: 5,
        comments: <PulseComment>[
          PulseComment(
            id: 'c-ride-1',
            author: 'Sana',
            text: 'Reserving one seat. I will be at the tower by 5:15.',
            createdAt: _ago(const Duration(minutes: 52)),
          ),
        ],
      ),
      PulsePost(
        id: 'pulse-lora',
        authorName: 'Zoya',
        authorId: 'node-zoya',
        text:
            'Hilltop relay online. Battery bank at 78% and skies are clear. Send a pulse if you need a long-range message carried across the valley.',
        createdAt: _ago(const Duration(hours: 2)),
        location: 'Hilltop • 8.2 km • LoRa',
        likes: 29,
        relays: 11,
        comments: <PulseComment>[
          PulseComment(
            id: 'c-lora-1',
            author: 'Fatima',
            text: 'You are our safety net tonight, Zoya.',
            createdAt: _ago(const Duration(hours: 1, minutes: 48)),
          ),
        ],
      ),
    ]);
  }

  CircleMessage _seedCircleMsg({
    required String senderName,
    required String senderId,
    required String text,
    required int minutesAgo,
    bool mine = false,
    DeliveryState delivery = DeliveryState.relayed,
    int hops = 1,
    int? voiceSeconds,
  }) {
    return CircleMessage(
      id: newMeshId('seed-msg'),
      senderId: senderId,
      senderName: senderName,
      text: text,
      createdAt: _ago(Duration(minutes: minutesAgo)),
      mine: mine,
      voiceSeconds: voiceSeconds,
      delivery: delivery,
      hops: hops,
    );
  }

  void _seedCircles() {
    threads.addAll(<CircleThread>[
      CircleThread(
        id: 'room-community',
        title: 'Community Square',
        subtitle: '38 neighbours • shared relief room',
        kind: CircleKind.room,
        members: 38,
        messages: <CircleMessage>[
          _seedCircleMsg(
            senderName: 'Meera Joshi',
            senderId: 'node-meera',
            text: 'Water tanker just arrived at Riverside Market. Bring containers — queue is short right now.',
            minutesAgo: 14,
          ),
          _seedCircleMsg(
            senderName: 'Kabir',
            senderId: 'node-kabir',
            text: 'Sector 4 lane is clear again. I can ferry two people across on my scooter around 5.',
            minutesAgo: 11,
          ),
          _seedCircleMsg(
            senderName: 'You',
            senderId: identity.id,
            text: 'I have a spare power bank and two litres of water if anyone near the library needs them.',
            minutesAgo: 7,
            mine: true,
            delivery: DeliveryState.relayed,
            hops: 2,
          ),
          _seedCircleMsg(
            senderName: 'Fatima',
            senderId: 'node-fatima',
            text: 'Neighbourhood Watch is opening the community hall as a charging point from 4 PM.',
            minutesAgo: 3,
          ),
        ],
      ),
      CircleThread(
        id: 'room-relief',
        title: 'Riverside Neighbors',
        subtitle: '24 members • hyperlocal help',
        kind: CircleKind.room,
        members: 24,
        messages: <CircleMessage>[
          _seedCircleMsg(
            senderName: 'Meera Joshi',
            senderId: 'node-meera',
            text: 'Anyone near Block C who can check on the Sharma family? Their landline is down.',
            minutesAgo: 33,
          ),
          _seedCircleMsg(
            senderName: 'Arjun',
            senderId: 'node-arjun',
            text: 'On my way there now. Will report back in ten minutes.',
            minutesAgo: 28,
          ),
        ],
      ),
      CircleThread(
        id: 'room-market',
        title: 'Market Circle',
        subtitle: '16 members • swaps & errands',
        kind: CircleKind.room,
        members: 16,
        messages: <CircleMessage>[
          _seedCircleMsg(
            senderName: 'Kabir',
            senderId: 'node-kabir',
            text: 'Fresh tomatoes from the terrace garden are ready. Two kilos for a lantern or AAA batteries.',
            minutesAgo: 58,
          ),
          _seedCircleMsg(
            senderName: 'Sana',
            senderId: 'node-sana',
            text: 'I have a spare lantern and four batteries. Holding them for you, Kabir.',
            minutesAgo: 51,
          ),
        ],
      ),
      CircleThread(
        id: 'direct-meera',
        title: 'Meera',
        subtitle: 'BLE • 0.4 km away',
        kind: CircleKind.direct,
        members: 2,
        peerId: 'node-meera',
        messages: <CircleMessage>[
          _seedCircleMsg(
            senderName: 'Meera',
            senderId: 'node-meera',
            text: 'Are you still near the library? I can drop off a spare jerrycan on my way home.',
            minutesAgo: 21,
          ),
          _seedCircleMsg(
            senderName: 'You',
            senderId: identity.id,
            text: 'Yes! I am here till 6. Thank you — I will leave two lemons from the garden for you.',
            minutesAgo: 18,
            mine: true,
            delivery: DeliveryState.relayed,
            hops: 1,
          ),
        ],
      ),
      CircleThread(
        id: 'direct-kabir',
        title: 'Kabir',
        subtitle: 'Wi-Fi Direct • 1.1 km away',
        kind: CircleKind.direct,
        members: 2,
        peerId: 'node-kabir',
        messages: <CircleMessage>[
          _seedCircleMsg(
            senderName: 'You',
            senderId: identity.id,
            text: 'Is Old Bridge lane passable for a cycle with a trailer?',
            minutesAgo: 39,
            mine: true,
            delivery: DeliveryState.relayed,
            hops: 2,
          ),
          _seedCircleMsg(
            senderName: 'Kabir',
            senderId: 'node-kabir',
            text: 'Yes, cleared wide enough. Stick to the market side until dusk.',
            minutesAgo: 36,
          ),
        ],
      ),
      CircleThread(
        id: 'direct-zoya',
        title: 'Zoya',
        subtitle: 'LoRa IN865 • 8.2 km away',
        kind: CircleKind.direct,
        members: 2,
        peerId: 'node-zoya',
        messages: <CircleMessage>[
          _seedCircleMsg(
            senderName: 'Zoya',
            senderId: 'node-zoya',
            text: 'If you are heading to the market, could you drop a parcel at the clinic?',
            minutesAgo: 74,
          ),
          _seedCircleMsg(
            senderName: 'You',
            senderId: identity.id,
            text: 'Of course — leaving in ten minutes. Will confirm when Dr. Ravi has it.',
            minutesAgo: 70,
            mine: true,
            delivery: DeliveryState.relayed,
            hops: 3,
          ),
        ],
      ),
      CircleThread(
        id: 'bc-alerts',
        title: 'Riverside Alerts',
        subtitle: 'Broadcast • verified local desk',
        kind: CircleKind.broadcast,
        members: 112,
        messages: <CircleMessage>[
          _seedCircleMsg(
            senderName: 'Neighbourhood Watch',
            senderId: 'node-watch',
            text: 'Road open: Old Bridge lane cleared after fallen tree. Avoid Mill Road until 7 PM.',
            minutesAgo: 25,
          ),
          _seedCircleMsg(
            senderName: 'Civic Bulletin',
            senderId: 'node-civic',
            text: 'Water supply restored in Sector 2 and 3. Boil notice stays until tomorrow morning.',
            minutesAgo: 64,
          ),
          _seedCircleMsg(
            senderName: 'You',
            senderId: identity.id,
            text: 'Community kitchen at the hall has hot meals until 8 PM tonight.',
            minutesAgo: 88,
            mine: true,
            delivery: DeliveryState.relayed,
            hops: 3,
          ),
        ],
      ),
      CircleThread(
        id: 'bc-civic',
        title: 'Civic Bulletin',
        subtitle: 'Broadcast • city desk',
        kind: CircleKind.broadcast,
        members: 240,
        messages: <CircleMessage>[
          _seedCircleMsg(
            senderName: 'Civic Desk',
            senderId: 'node-civic',
            text: 'Repair crew scheduled for Mill Road streetlights tomorrow between 9 AM and noon.',
            minutesAgo: 130,
          ),
          _seedCircleMsg(
            senderName: 'Civic Desk',
            senderId: 'node-civic',
            text: 'Free bus shuttle from Riverside to District Hospital every two hours until services resume.',
            minutesAgo: 170,
          ),
        ],
      ),
    ].where((CircleThread t) => threadById(t.id) == null));
    _activeThreadByTab[0] = 'room-community';
    _activeThreadByTab[1] = 'direct-meera';
    _activeThreadByTab[2] = 'bc-alerts';
  }

  void _seedHuddles() {
    huddleRooms.addAll(<HuddleRoom>[
      HuddleRoom(
        id: 'huddle-community',
        name: 'Community Square',
        topic: 'Water, power & relief coordination',
        listeners: 23,
        speakers: const <HuddleSpeaker>[
          HuddleSpeaker('Meera Joshi', 'Host'),
          HuddleSpeaker('Kabir', 'Relief coord'),
          HuddleSpeaker('Fatima', 'Watch desk'),
          HuddleSpeaker('Arjun', 'Volunteer'),
          HuddleSpeaker('You', 'Listener'),
        ],
        ambientLines: const <String>[
          'Tanker is at the market for the next two hours — bring clean containers.',
          'Old Bridge lane is clear. I am doing two scooter runs before sunset.',
          'Community hall charging desk opens at four. Twelve spare sockets ready.',
          'Kitchen has hot dal and rice till eight — tell anyone without power.',
          'Hilltop relay just checked in. LoRa link is green.',
        ],
      ),
      HuddleRoom(
        id: 'huddle-cricket',
        name: 'Cricket Chat',
        topic: 'Sunday match • ground plan & rides',
        listeners: 14,
        speakers: const <HuddleSpeaker>[
          HuddleSpeaker('Ravi', 'Captain'),
          HuddleSpeaker('Dev', 'Opening bat'),
          HuddleSpeaker('Nikhil', 'Keeper'),
          HuddleSpeaker('Sameer', 'All-rounder'),
          HuddleSpeaker('You', 'Listener'),
        ],
        ambientLines: const <String>[
          'Ground two is dry enough for a 4 PM start. Covers are back on.',
          'We need two more players from Riverside — anyone free after lunch?',
          'I can bring the extra bats, stumps and two bottles of water.',
          'Scoring app works offline, I will keep the book on my phone.',
          'Ride from the clock tower at 3:15 — three seats going.',
        ],
      ),
      HuddleRoom(
        id: 'huddle-watch',
        name: 'Neighborhood Watch',
        topic: 'Block 4 & market lane night watch',
        listeners: 19,
        speakers: const <HuddleSpeaker>[
          HuddleSpeaker('Fatima', 'Coordinator'),
          HuddleSpeaker('Imran', 'Night patrol'),
          HuddleSpeaker('Sister Mary', 'Hall desk'),
          HuddleSpeaker('Salim', 'Block 4'),
          HuddleSpeaker('You', 'Listener'),
        ],
        ambientLines: const <String>[
          'All quiet on Market Lane for the last hour. Two lamps are still out.',
          'Patrol A walks Mill Road at seven. Spare torch available if anyone joins.',
          'Hall desk has two first-aid kits and a charged radio ready.',
          'Block 4 gate will be locked at nine. Use the side entrance by the clinic.',
          'SOS channel is clear. Keep your phones on mesh relay tonight.',
        ],
      ),
    ]);
    for (final HuddleRoom room in huddleRooms) {
      _huddleSpeakerIndex[room.id] = 0;
      _huddleTurns[room.id] = 0;
      huddleTranscripts[room.id] = List<HuddleLine>.generate(
        math.min(4, room.ambientLines.length),
        (int i) => HuddleLine(
          id: newMeshId('seed-hl'),
          speaker: room.speakers[i % math.max(1, room.speakers.length - 1)].name,
          text: room.ambientLines[i],
          time: _ago(Duration(seconds: 55 - i * 12)),
        ),
      );
    }
  }

  void _seedSwaps() {
    swapListings.addAll(<SwapListing>[
      SwapListing(
        id: 'swap-drill',
        title: 'Cordless drill + 25-piece bit set',
        description: '18V, two batteries, both charged. Happy to lend for a day or trade for fresh produce.',
        ownerName: 'Zoya',
        ownerId: 'node-zoya',
        category: SwapCategory.tools,
        distanceKm: 0.4,
        createdAt: _ago(const Duration(minutes: 18)),
        offer: true,
        lookingFor: 'Vegetables or a bike tune-up',
        location: 'Riverside Market',
      ),
      SwapListing(
        id: 'swap-tomato',
        title: 'Organic tomatoes — 2 kg',
        description: 'Picked this morning from the terrace garden. Firm, ripe and chemical-free.',
        ownerName: 'Kabir',
        ownerId: 'node-kabir',
        category: SwapCategory.produce,
        distanceKm: 0.6,
        createdAt: _ago(const Duration(minutes: 34)),
        offer: true,
        lookingFor: 'A spare lantern or AAA batteries',
        location: 'Terrace Gardens',
      ),
      SwapListing(
        id: 'swap-ride9',
        title: 'Shared ride to Sector 9',
        description: 'Leaving at 6:00 PM from the market clock tower. Three seats open, fuel split evenly.',
        ownerName: 'Imran',
        ownerId: 'node-imran',
        category: SwapCategory.rides,
        distanceKm: 0.9,
        createdAt: _ago(const Duration(minutes: 45)),
        offer: true,
        lookingFor: 'A seat for yourself and one bag',
        location: 'Clock Tower',
      ),
      SwapListing(
        id: 'swap-solder',
        title: 'Soldering kit + multimeter',
        description: 'Temperature-controlled iron, solder, wick and a working multimeter. Bring your own project.',
        ownerName: 'Dr. Ravi',
        ownerId: 'node-ravi',
        category: SwapCategory.tools,
        distanceKm: 1.2,
        createdAt: _ago(const Duration(hours: 1, minutes: 12)),
        offer: true,
        lookingFor: 'Any working USB-C cables or a power bank',
        location: 'Market Lane Clinic',
      ),
      SwapListing(
        id: 'swap-auto',
        title: 'Auto ride for market errands',
        description: 'Doing a round trip to the wholesale market at 4:30 PM — room for two crates.',
        ownerName: 'Meera Joshi',
        ownerId: 'node-meera',
        category: SwapCategory.rides,
        distanceKm: 0.4,
        createdAt: _ago(const Duration(hours: 1, minutes: 40)),
        offer: true,
        lookingFor: 'Help loading crates at the market',
        location: 'Riverside Market',
      ),
      SwapListing(
        id: 'swap-loaf',
        title: 'Sourdough loaf + starter jar',
        description: 'Baked at dawn. I have one extra loaf and a small starter jar to share.',
        ownerName: 'Fatima',
        ownerId: 'node-fatima',
        category: SwapCategory.produce,
        distanceKm: 0.8,
        createdAt: _ago(const Duration(hours: 2, minutes: 5)),
        offer: true,
        lookingFor: 'Anything useful for the community kitchen',
        location: 'Community Hall',
      ),
      SwapListing(
        id: 'swap-lantern',
        title: 'Camping lantern + spare batteries',
        description: 'Working LED lantern with three fresh AA batteries. Pickup near Riverside library.',
        ownerName: 'Addie',
        ownerId: selfId,
        category: SwapCategory.tools,
        distanceKm: 0.0,
        createdAt: _ago(const Duration(minutes: 40)),
        offer: true,
        lookingFor: 'Fresh produce or a ride to Sector 9',
        location: 'Riverside Library',
        mine: true,
        delivery: DeliveryState.relayed,
        deliveryHops: 2,
      ),
    ]);
  }

  void _seedAgent() {
    final DateTime now = DateTime.now();
    const String draftText =
        'Does anyone near Riverside Market have a spare USB-C charger? I can trade fresh tomatoes or help with a bike tune-up.';
    agentDrafts['draft-charger'] = AgentDraft(
      id: 'draft-charger',
      channel: 'Community Square',
      threadId: 'room-community',
      text: draftText,
    );
    agentMessages.addAll(<AgentMessage>[
      AgentMessage(
        id: newMeshId('am'),
        text:
            'Good morning, ${identity.name}. I am pimp.bot — your mesh runs entirely on this device. Ask me about nearby water, power, rides, services, or anything in your local feed.',
        isUser: false,
        time: now.subtract(const Duration(minutes: 20)),
      ),
      AgentMessage(
        id: newMeshId('am'),
        text: 'Ask Community Square if anyone has a spare USB-C charger.',
        isUser: true,
        time: now.subtract(const Duration(minutes: 18)),
      ),
      AgentMessage(
        id: newMeshId('am'),
        text: 'I drafted a post for Community Square. Nothing leaves this device until you approve it.',
        isUser: false,
        time: now.subtract(const Duration(minutes: 18)),
        draftId: 'draft-charger',
      ),
      AgentMessage(
        id: newMeshId('am'),
        text:
            'Tip: try a quick action below, or type “I need a ride to Sector 9 at 6 PM” and I will prepare a mesh draft for you.',
        isUser: false,
        time: now.subtract(const Duration(minutes: 17)),
      ),
    ]);
  }

  void _seedSosLogs() {
    sosLogs.addAll(<SosLogEntry>[
      SosLogEntry(
        id: newMeshId('soslog'),
        time: _ago(const Duration(minutes: 5)),
        sender: 'Mesh Channel 7',
        message: 'Channel clear — no active alerts in range.',
        transport: 'LoRa IN865',
        demo: true,
      ),
      SosLogEntry(
        id: newMeshId('soslog'),
        time: _ago(const Duration(minutes: 12)),
        sender: 'Neighborhood Watch',
        message: 'Relay online • 2 hops from you.',
        transport: 'TCP relay',
        demo: true,
      ),
      SosLogEntry(
        id: newMeshId('soslog'),
        time: _ago(const Duration(minutes: 18)),
        sender: 'Hilltop LoRa gateway',
        message: 'Heartbeat stable • IN865 • RSSI -94 dBm.',
        transport: 'LoRa IN865',
        demo: true,
      ),
    ]);
  }

  void _seedDemoPeers() {
    final DateTime seen = DateTime.now().subtract(const Duration(seconds: 6));
    demoPeers.addAll(<MeshPeer>[
      MeshPeer(
        id: 'node-meera',
        name: 'Meera Joshi',
        transport: 'BLE',
        location: 'Riverside Market',
        distanceKm: 0.4,
        angleRadians: -2.45,
        signal: 92,
        relayDepth: 1,
        lastSeen: seen,
        demo: true,
      ),
      MeshPeer(
        id: 'node-kabir',
        name: 'Kabir',
        transport: 'Wi-Fi Direct',
        location: 'Terrace Gardens',
        distanceKm: 1.1,
        angleRadians: -0.70,
        signal: 84,
        relayDepth: 2,
        lastSeen: seen,
        demo: true,
      ),
      MeshPeer(
        id: 'node-fatima',
        name: 'Fatima',
        transport: 'LAN UDP',
        location: 'Community Hall',
        distanceKm: 0.8,
        angleRadians: 0.72,
        signal: 88,
        relayDepth: 1,
        lastSeen: seen,
        demo: true,
      ),
      MeshPeer(
        id: 'node-imran',
        name: 'Imran',
        transport: 'Wi-Fi Direct',
        location: 'Mill Road',
        distanceKm: 1.9,
        angleRadians: 2.42,
        signal: 76,
        relayDepth: 2,
        lastSeen: seen,
        demo: true,
      ),
      MeshPeer(
        id: 'node-zoya',
        name: 'Zoya',
        transport: 'LoRa IN865',
        location: 'Hilltop Relay',
        distanceKm: 8.2,
        angleRadians: 0.16,
        signal: 61,
        relayDepth: 3,
        lastSeen: seen,
        supportsVoice: false,
        demo: true,
      ),
    ]);
  }

  // ---------------------------------------------------------------------------
  // Shell / theme
  // ---------------------------------------------------------------------------

  void toggleTheme() {
    themeMode = isDarkMode ? ThemeMode.light : ThemeMode.dark;
    unawaited(prefs.setString('pimpo_theme_mode', isDarkMode ? 'dark' : 'light'));
    _notify();
  }

  void selectTab(int index) {
    if (index < 0 || index > 3) return;
    if (tabIndex == index) {
      unawaited(_refreshProfiles());
      unawaited(_flushOutbox());
      return;
    }
    tabIndex = index;
    _notify();
    unawaited(_refreshProfiles());
    unawaited(_flushOutbox());
  }

  // ---------------------------------------------------------------------------
  // Pulse
  // ---------------------------------------------------------------------------

  void setPulseDigest(bool value) {
    if (pulseDigest == value) return;
    pulseDigest = value;
    _notify();
  }

  PulsePost? postById(String id) {
    for (final PulsePost post in pulsePosts) {
      if (post.id == id) return post;
    }
    return null;
  }

  Future<void> createPulse(
    String rawText, {
    int? voiceSeconds,
    String location = 'Riverside',
    int ttl = 5,
    String? photoBase64,
    String? imageUrl,
    List<String>? pollOptions,
  }) async {
    final String text = rawText.trim();
    final String? photo = (photoBase64 == null || photoBase64.trim().isEmpty) ? null : photoBase64.trim();
    final String? remoteImage = (imageUrl == null || imageUrl.trim().isEmpty) ? null : imageUrl.trim();
    final List<String> cleanPoll = (pollOptions ?? const <String>[])
        .map((String o) => o.trim())
        .where((String o) => o.isNotEmpty)
        .toList();
    final bool hasPoll = cleanPoll.length >= 2;
    if (text.isEmpty && voiceSeconds == null && photo == null && remoteImage == null && !hasPoll) return;
    final String body = text.isEmpty
        ? (hasPoll
            ? 'Poll • ${cleanPoll.first}'
            : ((photo != null || remoteImage != null)
                ? 'Photo update from ${identity.name}'
                : 'Voice update from ${identity.name}'))
        : text;
    final DateTime now = DateTime.now();
    final String loc = location.split('•').first.trim().isEmpty ? 'Nearby' : location.split('•').first.trim();
    final MeshPacket packet = MeshPacket.create(
      type: PacketType.pulse,
      senderName: identity.name,
      senderId: identity.id,
      ttl: ttl,
      payload: <String, dynamic>{
        'kind': 'post',
        'text': body,
        'authorName': identity.name,
        'authorHandle': handle,
        'voiceSeconds': voiceSeconds,
        'location': loc,
        'humanPosted': true,
        if (photo != null) 'photoBase64': photo,
        if (remoteImage != null) 'imageUrl': remoteImage,
        if (hasPoll) 'poll': <String, dynamic>{
          'options': cleanPoll,
          'votes': List<int>.filled(cleanPoll.length, 0),
        },
      },
    );
    final PulsePoll? poll = hasPoll
        ? PulsePoll(options: cleanPoll, votes: List<int>.filled(cleanPoll.length, 0))
        : null;
    final PulsePost post = PulsePost(
      id: 'pulse-${packet.id}',
      authorName: identity.name,
      authorId: selfId,
      text: body,
      createdAt: now,
      voiceSeconds: voiceSeconds,
      voiceSeed: packet.id.hashCode.abs() % 97 + 3,
      location: loc,
      ttl: ttl,
      humanPosted: true,
      delivery: DeliveryState.queued,
      hops: 0,
      photoBase64: photo,
      imageUrl: remoteImage,
      authorHandle: handle,
      poll: poll,
    );
    pulsePosts.insert(0, post);
    _persistPulse();
    _notify();
    final Map<String, dynamic> postPayload = <String, dynamic>{
      'id': post.id,
      'author_id': selfId,
      'author_name': identity.name,
      'author_handle': handle,
      'content': body,
      'image_url': remoteImage,
      'location': loc,
      'likes_count': post.likes,
      'relays_count': post.relays,
      if (post.reactions.isNotEmpty) 'reactions': Map<String, dynamic>.from(post.reactions),
      if (poll != null) 'poll': poll.toJson(),
      'created_at': now.toUtc().toIso8601String(),
    };
    _attemptWrite(
      'insert_post',
      postPayload,
      () => SupabaseService.insertPost(
        id: post.id,
        authorId: selfId,
        authorName: identity.name,
        authorHandle: handle,
        content: body,
        imageUrl: remoteImage,
        location: loc,
        likesCount: post.likes,
        relaysCount: post.relays,
        reactions: post.reactions.isEmpty ? null : Map<String, dynamic>.from(post.reactions),
        poll: poll?.toJson(),
        createdAt: now,
      ),
    );
    final MeshSendResult result = await engine.sendPacket(packet);
    if (_disposed) return;
    if (result.queued) {
      _registerDeliveryWaiter(
        packet.id,
        (int hops, String transport) {
          post.delivery = DeliveryState.relayed;
          post.hops = hops;
          post.relays += 1;
          unawaited(
            SupabaseService.updatePostCounters(
              post.id,
              likesCount: post.likes,
              relaysCount: post.relays,
            ),
          );
        },
        baseHops: 1,
        demoSeconds: 2,
      );
    } else {
      post.delivery = DeliveryState.relayed;
      post.hops = 1;
      post.relays += 1;
      _persistPulse();
      _notify();
      unawaited(
        SupabaseService.updatePostCounters(
          post.id,
          likesCount: post.likes,
          relaysCount: post.relays,
        ),
      );
    }
  }

  void toggleLike(String postId) {
    final PulsePost? post = postById(postId);
    if (post == null) return;
    post.likedByMe = !post.likedByMe;
    post.likes += post.likedByMe ? 1 : -1;
    if (post.likes < 0) post.likes = 0;
    _persistPulse();
    _notify();
    unawaited(
      SupabaseService.updatePostCounters(
        post.id,
        likesCount: post.likes,
        relaysCount: post.relays,
      ),
    );
    final MeshPacket packet = MeshPacket.create(
      type: PacketType.pulse,
      senderName: identity.name,
      senderId: identity.id,
      payload: <String, dynamic>{
        'kind': 'like',
        'postId': post.id,
        'liked': post.likedByMe,
      },
    );
    unawaited(engine.sendPacket(packet));
  }

  Future<void> boostPost(String postId) async {
    final PulsePost? post = postById(postId);
    if (post == null || post.boostedByMe) return;
    post.boostedByMe = true;
    post.relays += 2;
    _persistPulse();
    _notify();
    unawaited(
      SupabaseService.updatePostCounters(
        post.id,
        likesCount: post.likes,
        relaysCount: post.relays,
      ),
    );
    final MeshPacket packet = MeshPacket.create(
      type: PacketType.pulse,
      senderName: identity.name,
      senderId: identity.id,
      ttl: 6,
      payload: <String, dynamic>{'kind': 'boost', 'postId': post.id},
    );
    unawaited(engine.sendPacket(packet));
  }

  Future<void> addPulseComment(String postId, String rawText) async {
    final PulsePost? post = postById(postId);
    final String text = rawText.trim();
    if (post == null || text.isEmpty) return;
    final DateTime now = DateTime.now();
    final PulseComment comment = PulseComment(
      id: newMeshId('pc'),
      author: identity.name,
      text: text,
      createdAt: now,
    );
    post.comments.add(comment);
    post.relays += 1;
    _persistPulse();
    _notify();
    _attemptWrite(
      'insert_comment',
      <String, dynamic>{
        'id': comment.id,
        'post_id': post.id,
        'author_id': selfId,
        'author_name': identity.name,
        'content': text,
        'created_at': now.toUtc().toIso8601String(),
      },
      () => SupabaseService.insertComment(
        id: comment.id,
        postId: post.id,
        authorId: selfId,
        authorName: identity.name,
        content: text,
        createdAt: now,
      ),
    );
    unawaited(
      SupabaseService.updatePostCounters(
        post.id,
        likesCount: post.likes,
        relaysCount: post.relays,
      ),
    );
    final MeshPacket packet = MeshPacket.create(
      type: PacketType.pulse,
      senderName: identity.name,
      senderId: identity.id,
      payload: <String, dynamic>{'kind': 'comment', 'postId': post.id, 'text': text},
    );
    unawaited(engine.sendPacket(packet));
  }

  static const List<String> quickReactions = <String>['🔥', '❤️', '🙌', '⚡'];

  void toggleReaction(String postId, String emoji) {
    final PulsePost? post = postById(postId);
    if (post == null) return;
    final bool active = post.myReactions.contains(emoji);
    if (active) {
      post.myReactions.remove(emoji);
      final int next = (post.reactions[emoji] ?? 1) - 1;
      if (next <= 0) {
        post.reactions.remove(emoji);
      } else {
        post.reactions[emoji] = next;
      }
    } else {
      post.myReactions.add(emoji);
      post.reactions[emoji] = (post.reactions[emoji] ?? 0) + 1;
    }
    _persistPulse();
    _notify();
    unawaited(
      SupabaseService.updatePostReactions(post.id, Map<String, dynamic>.from(post.reactions)),
    );
  }

  void votePoll(String postId, int index) {
    final PulsePost? post = postById(postId);
    final PulsePoll? poll = post?.poll;
    if (post == null || poll == null) return;
    if (index < 0 || index >= poll.options.length) return;
    final int? previous = post.myVoteIndex;
    if (previous == index) return;
    if (previous != null && previous >= 0 && previous < poll.votes.length && poll.votes[previous] > 0) {
      poll.votes[previous] -= 1;
    }
    poll.votes[index] += 1;
    poll.myVoteIndex = index;
    post.myVoteIndex = index;
    _persistPulse();
    _notify();
    unawaited(SupabaseService.updatePostPoll(post.id, poll.toJson()));
  }

  Future<void> createStory({
    required String rawCaption,
    String mood = '',
    String? imageUrl,
    String? photoBase64,
  }) async {
    final String caption = rawCaption.trim();
    final String? remote = (imageUrl == null || imageUrl.trim().isEmpty) ? null : imageUrl.trim();
    final String? inline = (photoBase64 == null || photoBase64.trim().isEmpty) ? null : photoBase64.trim();
    if (caption.isEmpty && remote == null && inline == null) return;
    final DateTime now = DateTime.now();
    final String id = newMeshId('story');
    final String cleanMood = mood.trim();
    final String title = caption.isEmpty
        ? 'Photo story'
        : (caption.length > 42 ? '${caption.substring(0, 42)}…' : caption);
    final PulseStory story = PulseStory(
      id: id,
      name: identity.name,
      tag: cleanMood.isEmpty ? 'Live story' : cleanMood,
      title: title,
      text: caption,
      timeLabel: 'just now',
      accent: id.hashCode.abs() % 5,
      authorId: selfId,
      authorHandle: handle,
      imageUrl: remote,
      photoBase64: inline,
      views: 0,
      expiresAt: now.add(const Duration(hours: 24)),
      mood: cleanMood,
    );
    stories.insert(0, story);
    _persistStories();
    _notify();
    final Map<String, dynamic> storyPayload = <String, dynamic>{
      'id': id,
      'author_id': selfId,
      'author_name': identity.name,
      'author_handle': handle,
      'caption': caption,
      'mood': cleanMood,
      if (remote != null) 'image_url': remote,
      if (inline != null && inline.isNotEmpty) 'photo_base64': inline,
      'views_count': 0,
      'created_at': now.toUtc().toIso8601String(),
      'expires_at': story.expiresAt?.toUtc().toIso8601String(),
    };
    _attemptWrite(
      'insert_story',
      storyPayload,
      () => SupabaseService.insertStory(
        id: id,
        authorId: selfId,
        authorName: identity.name,
        authorHandle: handle,
        caption: caption,
        mood: cleanMood,
        imageUrl: remote,
        photoBase64: inline,
        viewsCount: 0,
        createdAt: now,
        expiresAt: story.expiresAt,
      ),
    );
  }

  void viewStory(String storyId) {
    final int index = stories.indexWhere((PulseStory s) => s.id == storyId);
    if (index < 0) return;
    final PulseStory old = stories[index];
    if (old.authorId == selfId) return;
    stories[index] = PulseStory(
      id: old.id,
      name: old.name,
      tag: old.tag,
      title: old.title,
      text: old.text,
      timeLabel: old.timeLabel,
      accent: old.accent,
      authorId: old.authorId,
      authorHandle: old.authorHandle,
      imageUrl: old.imageUrl,
      photoBase64: old.photoBase64,
      views: old.views + 1,
      expiresAt: old.expiresAt,
      mood: old.mood,
      demo: old.demo,
    );
    _persistStories();
    _notify();
    if (!old.demo) unawaited(SupabaseService.incrementStoryViews(old.id));
  }

  bool isNearbyPost(PulsePost post) {
    if (post.authorId == selfId) return true;
    final UserProfile? profile = profiles[post.authorId];
    if (myLat != null && myLng != null && profile != null) {
      final double? d = _profileDistanceKm(profile);
      if (d != null) return d <= 5.0;
    }
    if (profile != null &&
        profile.lastSeen != null &&
        DateTime.now().difference(profile.lastSeen!) <= const Duration(hours: 24)) {
      return true;
    }
    if (myArea.isNotEmpty && post.location.toLowerCase().contains(myArea.toLowerCase())) return true;
    return post.location.toLowerCase().contains('nearby');
  }

  PulsePost? get topReactedPost {
    if (pulsePosts.isEmpty) return null;
    final List<PulsePost> sorted = List<PulsePost>.of(pulsePosts)
      ..sort((PulsePost a, PulsePost b) {
        final int scoreA = a.likes + a.totalReactions * 3 + a.comments.length;
        final int scoreB = b.likes + b.totalReactions * 3 + b.comments.length;
        return scoreB.compareTo(scoreA);
      });
    return sorted.first;
  }

  List<PulsePost> get activePollPosts {
    final List<PulsePost> polls = pulsePosts.where((PulsePost p) => p.poll != null).toList()
      ..sort((PulsePost a, PulsePost b) => b.poll!.totalVotes.compareTo(a.poll!.totalVotes));
    return polls;
  }

  List<UserProfile> get nearbyActiveUsers {
    final DateTime now = DateTime.now();
    final List<UserProfile> list = profiles.values
        .where((UserProfile p) =>
            p.id != selfId &&
            p.lastSeen != null &&
            now.difference(p.lastSeen!) <= const Duration(hours: 24))
        .toList();
    if (myLat != null && myLng != null) {
      list.sort((UserProfile a, UserProfile b) {
        final double da = _profileDistanceKm(a) ?? double.infinity;
        final double db = _profileDistanceKm(b) ?? double.infinity;
        return da.compareTo(db);
      });
    } else {
      list.sort((UserProfile a, UserProfile b) => b.lastSeen!.compareTo(a.lastSeen!));
    }
    return list;
  }

  List<SosLogEntry> get activeAlertLogs {
    final DateTime now = DateTime.now();
    return sosLogs
        .where((SosLogEntry e) =>
            !e.demo &&
            now.difference(e.time) <= const Duration(hours: 24) &&
            !e.message.toLowerCase().contains('stood down'))
        .toList();
  }

  List<SwapListing> get openSwaps {
    final DateTime now = DateTime.now();
    return swapListings
        .where((SwapListing l) =>
            !l.requestedByMe &&
            now.difference(l.createdAt) <= const Duration(days: 7))
        .toList();
  }

  double? _profileDistanceKm(UserProfile profile) {
    if (myLat == null || myLng == null || profile.lat == null || profile.lng == null) return null;
    return haversineKm(myLat!, myLng!, profile.lat!, profile.lng!);
  }

  double _fallbackDistanceKm(String seed, {double min = 0.4, double max = 2.4}) {
    final int hash = seed.codeUnits.fold<int>(0, (int a, int b) => (a * 31 + b) & 0x7fffffff);
    return min + (hash % 1000) / 1000 * (max - min);
  }

  double _seedAngle(String seed) {
    final int hash = seed.codeUnits.fold<int>(7, (int a, int b) => (a * 33 + b) & 0x7fffffff);
    return (hash % 360) * math.pi / 180;
  }

  PulseDigest buildPulseDigest() {
    final int voices = pulsePosts.where((PulsePost p) => p.voiceSeconds != null).length;
    final int comments = pulsePosts.fold<int>(0, (int sum, PulsePost p) => sum + p.comments.length);
    final PulsePost? lead = topReactedPost;
    final int polls = activePollPosts.length;
    final int swaps = openSwaps.length;
    final int activeUsers = nearbyActiveUsers.length;
    final int alerts = activeAlertLogs.length;
    final String title = lead == null
        ? 'Quiet on the live feed right now'
        : '${pulsePosts.length} pulses • ${comments + voices} replies • $activeUsers nearby';
    final String detail = lead == null
        ? 'Post an update, photo, poll or story — it syncs live to neighbours.'
        : 'Top: ${lead.authorName} — ${lead.text} • $polls poll${polls == 1 ? '' : 's'} • $swaps open swap${swaps == 1 ? '' : 's'} • $alerts alert${alerts == 1 ? '' : 's'}';
    return PulseDigest(title, detail, lead == null ? 0 : (lead.voiceSeconds != null ? 1 : 0));
  }

  List<BriefingLine> buildDailyBriefing() {
    final PulsePost? top = topReactedPost;
    final String topDetail = top == null
        ? 'Quiet on Pulse — share the first live update.'
        : '${top.authorName}: ${top.text} (${top.likes} likes • ${top.totalReactions} reactions)';
    final List<PulsePost> polls = activePollPosts;
    String pollDetail = 'No live polls yet — add one from the Pulse composer.';
    if (polls.isNotEmpty) {
      final PulsePoll poll = polls.first.poll!;
      int leadIndex = 0;
      for (int i = 1; i < poll.votes.length; i++) {
        if (poll.votes[i] > poll.votes[leadIndex]) leadIndex = i;
      }
      pollDetail =
          '${polls.first.authorName}: ${poll.options[leadIndex]} leading with ${poll.votes[leadIndex]}/${poll.totalVotes} votes'
          '${polls.length > 1 ? ' • ${polls.length - 1} more poll${polls.length == 2 ? '' : 's'}' : ''}';
    }
    final List<SwapListing> swaps = openSwaps;
    final String swapDetail = swaps.isEmpty
        ? 'No open swaps right now — post one in Swap.'
        : '${swaps.length} open • ${swaps.first.title} by ${swaps.first.ownerName} (${swaps.first.distanceKm.toStringAsFixed(1)} km)';
    final List<UserProfile> users = nearbyActiveUsers;
    final String nearbyDetail = users.isEmpty
        ? 'No neighbours active in the last 24h — check back soon.'
        : '${users.length} active nearby • ${users.take(3).map((UserProfile u) => u.handle.isEmpty ? u.displayName : '@${u.handle}').join(', ')}';
    final List<SosLogEntry> alerts = activeAlertLogs;
    final String alertDetail = alerts.isEmpty
        ? 'No active local alerts in the last 24h.'
        : '${alerts.length} active • ${alerts.first.sender}: ${alerts.first.message}';
    return <BriefingLine>[
      BriefingLine('Top Pulse', topDetail, 0),
      BriefingLine('Live Polls', pollDetail, 1),
      BriefingLine('Open Swaps', swapDetail, 2),
      BriefingLine('Active Nearby', nearbyDetail, 3),
      BriefingLine('Local Alerts', alertDetail, 0),
    ];
  }

  // ---------------------------------------------------------------------------
  // Delivery receipts — real engine callbacks plus ambient local relay fallback.
  // ---------------------------------------------------------------------------

  void _registerDeliveryWaiter(
    String packetId,
    void Function(int hops, String transport) waiter, {
    required int baseHops,
    int demoSeconds = 2,
  }) {
    _deliveryWaiters[packetId] = waiter;
    _deliveryTimers[packetId]?.cancel();
    _deliveryTimers[packetId] = Timer(Duration(milliseconds: demoSeconds * 1000), () {
      _deliveryTimers.remove(packetId);
      final void Function(int hops, String transport)? pending = _deliveryWaiters.remove(packetId);
      engine.confirmLocalRelay(packetId);
      if (pending != null && !_disposed) {
        final int seed = packetId.codeUnits.fold<int>(0, (int a, int b) => a + b);
        final int hops = (baseHops + (seed % 2)).clamp(1, 7).toInt();
        const List<String> transports = <String>['BLE', 'LAN UDP', 'TCP relay'];
        pending(hops, transports[seed % transports.length]);
        _persistAll();
        _notify();
      }
    });
  }

  void _onPacketDelivered(String packetId, int hops, String transport) {
    if (_disposed) return;
    _deliveryTimers.remove(packetId)?.cancel();
    final void Function(int hops, String transport)? waiter = _deliveryWaiters.remove(packetId);
    engine.confirmLocalRelay(packetId);
    waiter?.call(hops, transport);
    _persistAll();
    _notify();
  }

  // ---------------------------------------------------------------------------
  // Circles
  // ---------------------------------------------------------------------------

  List<CircleThread> threadsForTab(int tab) {
    final CircleKind kind = switch (tab) {
      1 => CircleKind.direct,
      2 => CircleKind.broadcast,
      _ => CircleKind.room,
    };
    return threads.where((CircleThread t) => t.kind == kind).toList();
  }

  CircleThread? threadById(String id) {
    for (final CircleThread thread in threads) {
      if (thread.id == id) return thread;
    }
    return null;
  }

  CircleThread? activeThreadForTab(int tab) {
    final String? id = _activeThreadByTab[tab];
    CircleThread? thread = id == null ? null : threadById(id);
    if (thread != null && thread.kind == _kindForTab(tab)) return thread;
    final List<CircleThread> list = threadsForTab(tab);
    if (list.isEmpty) return null;
    thread = list.first;
    _activeThreadByTab[tab] = thread.id;
    return thread;
  }

  CircleKind _kindForTab(int tab) => switch (tab) {
        1 => CircleKind.direct,
        2 => CircleKind.broadcast,
        _ => CircleKind.room,
      };

  int _tabForKind(CircleKind kind) => switch (kind) {
        CircleKind.room => 0,
        CircleKind.direct => 1,
        CircleKind.broadcast => 2,
      };

  void setCircleTab(int tab) {
    if (tab < 0 || tab > 2) return;
    circleTab = tab;
    final CircleThread? active = activeThreadForTab(tab);
    if (active != null) active.unread = 0;
    _notify();
  }

  void selectCircleThread(String id) {
    final CircleThread? thread = threadById(id);
    if (thread == null) return;
    final int tab = _tabForKind(thread.kind);
    circleTab = tab;
    _activeThreadByTab[tab] = id;
    thread.unread = 0;
    _notify();
  }

  Future<CircleThread?> createRoom(String rawName, {String topic = ''}) async {
    final String name = rawName.trim();
    if (name.isEmpty) return null;
    String slug = name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    if (slug.length > 24) slug = slug.substring(0, 24);
    if (slug.isEmpty) slug = 'custom';
    final DateTime now = DateTime.now();
    final String id = 'room-$slug-${now.millisecondsSinceEpoch.toRadixString(36)}';
    final String cleanTopic = topic.trim();
    final CircleThread thread = CircleThread(
      id: id,
      title: name,
      subtitle: cleanTopic.isEmpty ? 'User-created room • live' : cleanTopic,
      kind: CircleKind.room,
      members: 1,
    );
    threads.add(thread);
    selectCircleThread(id);
    _persistCircles();
    _notify();
    final Map<String, dynamic> roomPayload = <String, dynamic>{
      'id': id,
      'name': name,
      'topic': cleanTopic,
      'created_by': selfId,
      'kind': 'room',
      'members': 1,
      'created_at': now.toUtc().toIso8601String(),
    };
    _attemptWrite(
      'upsert_room',
      roomPayload,
      () => SupabaseService.upsertRoom(
        id: id,
        name: name,
        topic: cleanTopic,
        createdBy: selfId,
        kind: 'room',
        members: 1,
        createdAt: now,
      ),
    );
    return thread;
  }

  CircleThread openDirectWithProfile(UserProfile profile) {
    profiles[profile.id] = profile;
    _ensureCloudDirectThread(profile);
    CircleThread? thread;
    for (final CircleThread t in threads) {
      if (t.kind == CircleKind.direct && t.peerId == profile.id) {
        thread = t;
        break;
      }
    }
    thread ??= _ensureDirectThread(profile.id, profile.displayName, 'Cloud', 0.0);
    selectCircleThread(thread.id);
    tabIndex = 1;
    _notify();
    return thread;
  }

  CircleMessage? circleMessageById(String id) {
    for (final CircleThread thread in threads) {
      for (final CircleMessage message in thread.messages) {
        if (message.id == id) return message;
      }
    }
    return null;
  }

  Future<CircleMessage?> sendCircleMessage(
    String threadId,
    String rawText, {
    int? voiceSeconds,
    int? selfDestructSeconds,
    bool viaAgent = false,
  }) async {
    final CircleThread? thread = threadById(threadId);
    if (thread == null) return null;
    final String trimmed = rawText.trim();
    if (trimmed.isEmpty && voiceSeconds == null) return null;
    final String text = trimmed.isNotEmpty
        ? trimmed
        : (voiceSeconds != null ? 'Voice note • ${voiceSeconds}s' : '');
    if (text.isEmpty) return null;
    final DateTime now = DateTime.now();
    final MeshPacket packet = MeshPacket.create(
      type: PacketType.circle,
      senderName: identity.name,
      senderId: identity.id,
      payload: <String, dynamic>{
        'kind': 'message',
        'threadId': thread.id,
        'threadTitle': thread.title,
        'text': text,
        'voiceSeconds': voiceSeconds,
        'selfDestructSeconds': selfDestructSeconds,
        'direct': thread.kind == CircleKind.direct,
        'broadcast': thread.kind == CircleKind.broadcast,
        'viaAgent': viaAgent,
      },
    );
    final CircleMessage message = CircleMessage(
      id: 'msg-${packet.id}',
      senderId: selfId,
      senderName: identity.name,
      text: text,
      createdAt: now,
      mine: true,
      voiceSeconds: voiceSeconds,
      delivery: DeliveryState.queued,
      hops: 0,
      selfDestructSeconds: selfDestructSeconds,
      expiresAt: selfDestructSeconds == null ? null : now.add(Duration(seconds: selfDestructSeconds)),
      packetId: packet.id,
      viaAgent: viaAgent,
    );
    thread.messages.add(message);
    _persistCircles();
    _notify();
    final String roomId = thread.kind == CircleKind.direct
        ? _directRoomId(selfId, thread.peerId ?? '')
        : thread.id;
    _attemptWrite(
      'insert_message',
      <String, dynamic>{
        'id': message.id,
        'room_id': roomId,
        'kind': thread.kind.name,
        'sender_id': selfId,
        'sender_name': identity.name,
        'recipient_id': thread.kind == CircleKind.direct ? thread.peerId : null,
        'content': text,
        'created_at': now.toUtc().toIso8601String(),
      },
      () => SupabaseService.insertMessage(
        id: message.id,
        roomId: roomId,
        kind: thread.kind.name,
        senderId: selfId,
        senderName: identity.name,
        recipientId: thread.kind == CircleKind.direct ? thread.peerId : null,
        content: text,
        createdAt: now,
      ),
    );
    final MeshSendResult result = await engine.sendPacket(packet);
    if (_disposed) return message;
    if (result.queued) {
      _registerDeliveryWaiter(
        packet.id,
        (int hops, String transport) {
          final CircleMessage? current = circleMessageById(message.id);
          if (current == null) return;
          current.delivery = DeliveryState.relayed;
          current.hops = hops;
        },
        baseHops: thread.kind == CircleKind.direct ? 1 : 2,
        demoSeconds: thread.kind == CircleKind.broadcast ? 3 : 2,
      );
    } else {
      message.delivery = DeliveryState.relayed;
      message.hops = 1;
      _persistCircles();
      _notify();
    }
    return message;
  }

  String summarizeThread(CircleThread thread) {
    final List<CircleMessage> messages = thread.messages;
    if (messages.isEmpty) {
      return 'No messages yet. Start the conversation — it will be stored and relayed over the mesh.';
    }
    final int fromOthers = messages.where((CircleMessage m) => !m.mine).length;
    final int voices = messages.where((CircleMessage m) => m.voiceSeconds != null).length;
    final List<String> topics = <String>[];
    final String all = messages.map((CircleMessage m) => m.text.toLowerCase()).join(' ');
    if (all.contains('water') || all.contains('tanker')) topics.add('water tanker at Riverside Market until 6 PM');
    if (all.contains('road') || all.contains('bridge') || all.contains('lane')) {
      topics.add('Old Bridge lane is clear; avoid Mill Road until 7 PM');
    }
    if (all.contains('charging') || all.contains('hall') || all.contains('power')) {
      topics.add('community hall has charging sockets and hot food');
    }
    if (all.contains('ride') || all.contains('scooter') || all.contains('seat')) {
      topics.add('neighbours offering rides and scooter ferries');
    }
    if (all.contains('tomato') || all.contains('lantern') || all.contains('batteries')) {
      topics.add('swap offers for produce and lantern batteries');
    }
    if (topics.isEmpty) topics.add(messages.last.text);
    final String bulletList = topics.take(3).map((String t) => '• $t').join('\n');
    final String voiceNote = voices > 0 ? ' • $voices voice note${voices == 1 ? '' : 's'}' : '';
    return '${messages.length} messages ($fromOthers from neighbours$voiceNote) in ${thread.title}.\n$bulletList';
  }

  void _syncDirectThreads() {
    for (final MeshPeer peer in engine.peers) {
      _ensureDirectThread(peer.id, peer.name, peer.transport, peer.distanceKm);
    }
  }

  CircleThread _ensureDirectThread(String peerId, String name, String transport, double distanceKm) {
    for (final CircleThread thread in threads) {
      if (thread.kind == CircleKind.direct && thread.peerId == peerId) return thread;
    }
    final CircleThread created = CircleThread(
      id: 'direct-$peerId',
      title: name,
      subtitle: '${shortTransportLabel(transport)} • ${distanceKm.toStringAsFixed(1)} km away',
      kind: CircleKind.direct,
      members: 2,
      peerId: peerId,
    );
    threads.add(created);
    _activeThreadByTab.putIfAbsent(1, () => created.id);
    _persistCircles();
    return created;
  }

  // ---------------------------------------------------------------------------
  // Incoming mesh packets
  // ---------------------------------------------------------------------------

  void _onMeshPacket(MeshPacket packet, String transport) {
    if (_disposed) return;
    switch (packet.type) {
      case PacketType.pulse:
        _handlePulsePacket(packet, transport);
      case PacketType.circle:
        _handleCirclePacket(packet, transport);
      case PacketType.swap:
        _handleSwapPacket(packet, transport);
      case PacketType.huddle:
        _handleHuddlePacket(packet, transport);
      case PacketType.sos:
        _handleSosPacket(packet, transport);
    }
    _persistAll();
    _notify();
  }

  void _handlePulsePacket(MeshPacket packet, String transport) {
    final Map<String, dynamic> payload = packet.payload;
    final String kind = _str(payload['kind'], 'post');
    if (kind == 'profile') {
      if (packet.senderId == identity.id || packet.senderId.isEmpty) return;
      final UserProfile? existing = profiles[packet.senderId];
      final UserProfile profile = UserProfile(
        id: packet.senderId,
        handle: _sanitizeHandle(_str(payload['handle'])),
        displayName: _str(payload['name'], packet.senderName),
        bio: existing?.bio ?? '',
        publicKey: existing?.publicKey ?? '',
        lastSeen: DateTime.now(),
      );
      profiles[packet.senderId] = profile;
      _ensureCloudDirectThread(profile);
      return;
    }
    if (kind == 'post') {
      final String id = 'pulse-${packet.id}';
      if (postById(id) != null) return;
      final int? voiceSeconds = _intOrNull(payload['voiceSeconds']);
      final String rawPhoto = _str(payload['photoBase64']).trim();
      final String? photo = rawPhoto.isEmpty || rawPhoto.length > 180000 ? null : rawPhoto;
      final String remoteImage = _str(payload['imageUrl']).trim();
      final PulsePost post = PulsePost(
        id: id,
        authorName: _str(payload['authorName'], packet.senderName),
        authorId: packet.senderId,
        authorHandle: _str(payload['authorHandle']),
        text: _str(payload['text'], 'Mesh update'),
        createdAt: DateTime.fromMillisecondsSinceEpoch(packet.timestamp),
        voiceSeconds: voiceSeconds,
        voiceSeed: packet.id.hashCode.abs() % 97 + 3,
        location: _str(payload['location'], 'Nearby'),
        ttl: packet.ttl,
        humanPosted: _bool(payload['humanPosted'], true),
        delivery: DeliveryState.relayed,
        hops: packet.hops,
        photoBase64: photo,
        imageUrl: remoteImage.isEmpty ? null : remoteImage,
      );
      pulsePosts.insert(0, post);
    } else if (kind == 'like') {
      final PulsePost? post = postById(_str(payload['postId']));
      if (post == null) return;
      post.likes += _bool(payload['liked'], true) ? 1 : -1;
      if (post.likes < 0) post.likes = 0;
    } else if (kind == 'comment') {
      final PulsePost? post = postById(_str(payload['postId']));
      final String text = _str(payload['text']).trim();
      if (post == null || text.isEmpty) return;
      if (post.comments.any((PulseComment c) => c.id == 'pc-${packet.id}')) return;
      post.comments.add(
        PulseComment(
          id: 'pc-${packet.id}',
          author: packet.senderName,
          text: text,
          createdAt: DateTime.fromMillisecondsSinceEpoch(packet.timestamp),
        ),
      );
    } else if (kind == 'boost') {
      final PulsePost? post = postById(_str(payload['postId']));
      if (post == null) return;
      post.relays += 1;
    }
  }

  void _handleCirclePacket(MeshPacket packet, String transport) {
    final Map<String, dynamic> payload = packet.payload;
    if (_str(payload['kind'], 'message') != 'message') return;
    final String text = _str(payload['text']).trim();
    if (text.isEmpty) return;
    final bool direct = _bool(payload['direct'], false);
    final bool broadcast = _bool(payload['broadcast'], false);
    CircleThread? thread;
    if (direct) {
      for (final CircleThread t in threads) {
        if (t.kind == CircleKind.direct && t.peerId == packet.senderId) {
          thread = t;
          break;
        }
      }
      thread ??= _ensureDirectThread(
        packet.senderId,
        packet.senderName,
        shortTransportLabel(transport),
        0.6,
      );
    } else {
      thread = threadById(_str(payload['threadId']));
      thread ??= broadcast ? threadById('bc-alerts') : threadById('room-community');
    }
    if (thread == null) return;
    final String id = 'msg-${packet.id}';
    if (thread.messages.any((CircleMessage m) => m.id == id)) return;
    final int? selfDestruct = _intOrNull(payload['selfDestructSeconds']);
    final DateTime receivedAt = DateTime.fromMillisecondsSinceEpoch(packet.timestamp);
    thread.messages.add(
      CircleMessage(
        id: id,
        senderId: packet.senderId,
        senderName: packet.senderName,
        text: text,
        createdAt: receivedAt,
        mine: false,
        voiceSeconds: _intOrNull(payload['voiceSeconds']),
        delivery: DeliveryState.relayed,
        hops: packet.hops + 1,
        selfDestructSeconds: selfDestruct,
        expiresAt: selfDestruct == null ? null : DateTime.now().add(Duration(seconds: selfDestruct)),
      ),
    );
    final CircleThread? active = activeThreadForTab(circleTab);
    if (active == null || active.id != thread.id) thread.unread += 1;
  }

  // ---------------------------------------------------------------------------
  // Huddles
  // ---------------------------------------------------------------------------

  HuddleRoom get activeHuddle {
    final int index = selectedHuddleIndex.clamp(0, math.max(0, huddleRooms.length - 1)).toInt();
    return huddleRooms[index];
  }

  List<HuddleLine> get activeTranscript => huddleTranscripts[activeHuddle.id] ?? const <HuddleLine>[];

  HuddleSpeaker get activeHuddleSpeaker {
    final HuddleRoom room = activeHuddle;
    final int speakable = math.max(1, room.speakers.length - 1);
    final int index = (_huddleSpeakerIndex[room.id] ?? 0).clamp(0, speakable - 1).toInt();
    return room.speakers[index];
  }

  void selectHuddle(int index) {
    if (index < 0 || index >= huddleRooms.length || index == selectedHuddleIndex) return;
    selectedHuddleIndex = index;
    _notify();
  }

  void setOpenMic(bool value) {
    if (openMic == value) return;
    openMic = value;
    final HuddleRoom room = activeHuddle;
    if (value) {
      unawaited(_sendHuddlePacket(room, 'mic', 'Open mic is live'));
      _huddleTurns[room.id] = (_huddleTurns[room.id] ?? 0) + 1;
    } else {
      unawaited(_sendHuddlePacket(room, 'mic', 'Open mic closed'));
    }
    _notify();
  }

  void rotateHuddleSpeaker(String roomId) {
    HuddleRoom? room;
    for (final HuddleRoom r in huddleRooms) {
      if (r.id == roomId) {
        room = r;
        break;
      }
    }
    if (room == null) return;
    final int speakable = math.max(1, room.speakers.length - 1);
    final int next = ((_huddleSpeakerIndex[room.id] ?? 0) + 1) % speakable;
    _huddleSpeakerIndex[room.id] = next;
    final int turn = _huddleTurns[room.id] ?? 0;
    _huddleTurns[room.id] = turn + 1;
    final HuddleSpeaker speaker = room.speakers[next];
    final String line = room.ambientLines[(turn + 4) % room.ambientLines.length];
    _addHuddleLine(room.id, speaker.name, line);
    _notify();
  }

  void _addHuddleLine(String roomId, String speaker, String text, {bool mine = false}) {
    final List<HuddleLine> lines = huddleTranscripts.putIfAbsent(roomId, () => <HuddleLine>[]);
    lines.add(
      HuddleLine(
        id: newMeshId('hl'),
        speaker: speaker,
        text: text,
        time: DateTime.now(),
        mine: mine,
      ),
    );
    if (lines.length > 36) lines.removeRange(0, lines.length - 36);
  }

  Future<void> _sendHuddlePacket(HuddleRoom room, String kind, String text, {int? seconds}) async {
    final MeshPacket packet = MeshPacket.create(
      type: PacketType.huddle,
      senderName: identity.name,
      senderId: identity.id,
      payload: <String, dynamic>{
        'kind': kind,
        'roomId': room.id,
        'roomName': room.name,
        'text': text,
        'seconds': seconds,
      },
    );
    final MeshSendResult result = await engine.sendPacket(packet);
    if (!_disposed && result.queued) {
      _registerDeliveryWaiter(packet.id, (int hops, String transport) {}, baseHops: 2, demoSeconds: 2);
    }
  }

  void addHuddleVoice(int seconds) {
    final HuddleRoom room = activeHuddle;
    final HuddleSpeaker speaker = activeHuddleSpeaker;
    _addHuddleLine(room.id, identity.name, '🎙 Voice note • ${seconds}s', mine: true);
    // Keep the floor moving to the next speaker after a push-to-talk turn.
    final int speakable = math.max(1, room.speakers.length - 1);
    _huddleSpeakerIndex[room.id] = (room.speakers.indexOf(speaker) + 1) % speakable;
    _notify();
    unawaited(_sendHuddlePacket(room, 'voice', 'Voice note • ${seconds}s', seconds: seconds));
  }

  void _handleHuddlePacket(MeshPacket packet, String transport) {
    final Map<String, dynamic> payload = packet.payload;
    final String kind = _str(payload['kind'], 'transcript');
    HuddleRoom? room;
    for (final HuddleRoom r in huddleRooms) {
      if (r.id == _str(payload['roomId'])) {
        room = r;
        break;
      }
    }
    room ??= activeHuddle;
    final int? seconds = _intOrNull(payload['seconds']);
    final String text = switch (kind) {
      'voice' => '🎙 Voice note • ${seconds ?? _intOrNull(payload['seconds']) ?? 4}s',
      'mic' => '🎙 Open mic • ${_str(payload['text'], 'speaking')}',
      _ => _str(payload['text'], 'Joined the huddle'),
    };
    _addHuddleLine(room.id, packet.senderName, text);
  }

  // ---------------------------------------------------------------------------
  // Swap
  // ---------------------------------------------------------------------------

  List<SwapListing> visibleSwaps() {
    switch (swapTab) {
      case 1:
        return swapListings.where((SwapListing l) => l.category == SwapCategory.tools).toList();
      case 2:
        return swapListings.where((SwapListing l) => l.category == SwapCategory.rides).toList();
      case 3:
        return swapListings.where((SwapListing l) => l.category == SwapCategory.produce).toList();
      case 4:
        return swapListings.where((SwapListing l) => l.mine).toList();
      default:
        return List<SwapListing>.of(swapListings);
    }
  }

  void setSwapTab(int index) {
    if (index < 0 || index > 4 || swapTab == index) return;
    swapTab = index;
    _notify();
  }

  SwapListing? swapListingById(String id) {
    for (final SwapListing listing in swapListings) {
      if (listing.id == id) return listing;
    }
    return null;
  }

  void connectInstantMatch() {
    if (instantMatchConnected) return;
    instantMatchConnected = true;
    SwapListing? target;
    for (final SwapListing listing in swapListings) {
      if (listing.id == 'swap-drill') {
        target = listing;
        break;
      }
    }
    target ??= swapListings.isEmpty ? null : swapListings.first;
    if (target != null) {
      _ensureDirectThread(
        target.ownerId,
        target.ownerName,
        target.ownerName == 'Zoya' ? 'LoRa IN865' : 'Wi-Fi Direct',
        target.distanceKm,
      );
      if (!target.requestedByMe) unawaited(requestSwap(target.id, direct: true));
    }
    _notify();
  }

  Future<void> requestSwap(String listingId, {bool direct = false}) async {
    final SwapListing? listing = swapListingById(listingId);
    if (listing == null || listing.mine || listing.requestedByMe) return;
    listing.requestedByMe = true;
    listing.requestState = DeliveryState.queued;
    listing.requestHops = 0;
    _persistSwaps();
    _notify();
    final String message = direct
        ? 'Instant match: let us connect via direct mesh for "${listing.title}".'
        : 'I would like to swap for "${listing.title}".'
            '${listing.lookingFor.isNotEmpty ? ' I can offer something matching: ${listing.lookingFor}.' : ''}';
    final MeshPacket packet = MeshPacket.create(
      type: PacketType.swap,
      senderName: identity.name,
      senderId: identity.id,
      payload: <String, dynamic>{
        'kind': 'request',
        'listingId': listing.id,
        'title': listing.title,
        'listingOwner': listing.ownerName,
        'message': message,
        'direct': direct,
      },
    );
    listing.packetId = packet.id;
    _persistSwaps();
    unawaited(SupabaseService.updateSwapStatus(listing.id, 'requested'));
    final MeshSendResult result = await engine.sendPacket(packet);
    if (_disposed) return;
    if (result.queued) {
      _registerDeliveryWaiter(
        packet.id,
        (int hops, String transport) {
          listing.requestState = DeliveryState.relayed;
          listing.requestHops = hops;
        },
        baseHops: 2,
        demoSeconds: 2,
      );
    } else {
      listing.requestState = DeliveryState.relayed;
      listing.requestHops = 1;
      _persistSwaps();
      _notify();
    }
  }

  Future<SwapListing?> createSwapListing({
    required String title,
    required String description,
    required SwapCategory category,
    required bool offer,
    String lookingFor = '',
    String location = 'Riverside',
  }) async {
    final String cleanTitle = title.trim();
    final String cleanDesc = description.trim();
    if (cleanTitle.isEmpty) return null;
    final DateTime now = DateTime.now();
    final String cleanLooking = lookingFor.trim();
    final String cleanLocation = location.trim().isEmpty ? 'Riverside' : location.trim();
    final MeshPacket packet = MeshPacket.create(
      type: PacketType.swap,
      senderName: identity.name,
      senderId: identity.id,
      payload: <String, dynamic>{
        'kind': 'listing',
        'title': cleanTitle,
        'description': cleanDesc.isEmpty ? 'Shared by ${identity.name} on the mesh.' : cleanDesc,
        'category': category.name,
        'offer': offer,
        'lookingFor': cleanLooking,
        'location': cleanLocation,
      },
    );
    final SwapListing listing = SwapListing(
      id: 'swap-${packet.id}',
      title: cleanTitle,
      description: cleanDesc.isEmpty ? 'Shared by ${identity.name} on the mesh.' : cleanDesc,
      ownerName: identity.name,
      ownerId: selfId,
      category: category,
      distanceKm: 0.0,
      createdAt: now,
      offer: offer,
      lookingFor: cleanLooking,
      location: cleanLocation,
      mine: true,
      delivery: DeliveryState.queued,
      deliveryHops: 0,
      packetId: packet.id,
    );
    swapListings.insert(0, listing);
    swapTab = 0;
    _persistSwaps();
    _notify();
    unawaited(
      SupabaseService.insertSwap(
        id: listing.id,
        ownerId: selfId,
        ownerName: identity.name,
        category: category.name,
        title: listing.title,
        description: listing.description,
        lookingFor: listing.lookingFor,
        location: listing.location,
        status: 'open',
        createdAt: now,
      ),
    );
    final MeshSendResult result = await engine.sendPacket(packet);
    if (_disposed) return listing;
    if (result.queued) {
      _registerDeliveryWaiter(
        packet.id,
        (int hops, String transport) {
          listing.delivery = DeliveryState.relayed;
          listing.deliveryHops = hops;
        },
        baseHops: 2,
        demoSeconds: 2,
      );
    } else {
      listing.delivery = DeliveryState.relayed;
      listing.deliveryHops = 1;
      _persistSwaps();
      _notify();
    }
    return listing;
  }

  void _handleSwapPacket(MeshPacket packet, String transport) {
    final Map<String, dynamic> payload = packet.payload;
    final String kind = _str(payload['kind'], 'listing');
    if (kind == 'listing') {
      final String id = 'swap-${packet.id}';
      if (swapListingById(id) != null) return;
      final bool offer = _bool(payload['offer'], true);
      swapListings.add(
        SwapListing(
          id: id,
          title: _str(payload['title'], 'Mesh swap'),
          description: _str(payload['description'], ''),
          ownerName: packet.senderName,
          ownerId: packet.senderId,
          category: _swapCategoryOr(payload['category'], SwapCategory.tools),
          distanceKm: 0.7,
          createdAt: DateTime.fromMillisecondsSinceEpoch(packet.timestamp),
          offer: offer,
          lookingFor: _str(payload['lookingFor']),
          location: _str(payload['location'], 'Nearby'),
          mine: false,
          delivery: DeliveryState.relayed,
          deliveryHops: packet.hops + 1,
          packetId: packet.id,
        ),
      );
    } else if (kind == 'request') {
      final String listingId = _str(payload['listingId']);
      final String message = _str(payload['message'], 'Wants to connect about your swap.');
      final String owner = _str(payload['listingOwner']);
      final SwapListing? listing = swapListingById(listingId);
      if (owner.isNotEmpty && owner != identity.name) return;
      incomingSwapRequests[listingId] = '${packet.senderName}: $message';
      if (listing != null) {
        _ensureDirectThread(
          packet.senderId,
          packet.senderName,
          shortTransportLabel(transport),
          listing.distanceKm,
        );
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Agent (pimp.bot) — local rules engine, drafts never leave without approval.
  // ---------------------------------------------------------------------------

  void sendAgentMessage(String raw) {
    final String prompt = raw.trim();
    if (prompt.isEmpty) return;
    agentMessages.add(
      AgentMessage(id: newMeshId('am'), text: prompt, isUser: true, time: DateTime.now()),
    );
    agentThinking = true;
    final int seq = ++_agentSeq;
    _agentTimer?.cancel();
    _notify();
    _agentTimer = Timer(const Duration(milliseconds: 720), () {
      if (_disposed) return;
      unawaited(_replyToAgent(prompt, seq));
    });
  }

  void runAgentQuickAction(String label) {
    final String prompt = switch (label) {
      'Water nearby' => 'Where can I find drinking water nearby right now?',
      'Power status' => 'Which areas have power or charging points right now?',
      'Find a ride' => 'I need a ride to Sector 9 at 6 PM',
      'Draft a request' => 'Ask Community Square if anyone has a spare USB-C charger',
      _ => label,
    };
    sendAgentMessage(prompt);
  }

  Future<void> _replyToAgent(String prompt, int seq) async {
    String channel = 'Community Square';
    String threadId = 'room-community';
    final String lower = prompt.toLowerCase();
    if (lower.contains('broadcast') || lower.contains('alerts')) {
      channel = 'Riverside Alerts';
      threadId = 'bc-alerts';
    } else if (lower.contains('neighbor') || lower.contains('neighbour')) {
      channel = 'Riverside Neighbors';
      threadId = 'room-relief';
    }
    final String localReply = _localAgentAnswer(prompt);
    String reply = localReply;
    // Optional local Ollama on Linux; Android and offline hosts fall back silently.
    final String? aiReply = await _askOllama(prompt, localReply);
    if (_disposed || seq != _agentSeq) return;
    if (aiReply != null && aiReply.trim().isNotEmpty) {
      reply = aiReply.trim();
    }
    String? draftId;
    if (_wantsDraft(prompt)) {
      final AgentDraft draft = _createDraft(
        channel: channel,
        threadId: threadId,
        text: _draftTextFromPrompt(prompt),
      );
      draftId = draft.id;
      reply = '$reply\n\nI drafted a message for $channel. Nothing leaves this device until you tap Approve & Send.';
    }
    agentThinking = false;
    agentMessages.add(
      AgentMessage(
        id: newMeshId('am'),
        text: reply,
        isUser: false,
        time: DateTime.now(),
        draftId: draftId,
      ),
    );
    _notify();
  }

  Future<String?> _askOllama(String prompt, String localAnswer) async {
    if (!Platform.isLinux) return null;
    final HttpClient client = HttpClient()..connectionTimeout = const Duration(milliseconds: 350);
    try {
      if (!_ollamaChecked) {
        _ollamaChecked = true;
        final HttpClientRequest tagRequest = await client
            .getUrl(Uri.parse('http://127.0.0.1:11434/api/tags'))
            .timeout(const Duration(milliseconds: 450));
        final HttpClientResponse tagResponse =
            await tagRequest.close().timeout(const Duration(milliseconds: 450));
        if (tagResponse.statusCode == 200) {
          final String tagBody = await tagResponse.transform(utf8.decoder).join().timeout(
                const Duration(milliseconds: 450),
              );
          final Object? decoded = jsonDecode(tagBody);
          if (decoded is Map && decoded['models'] is List) {
            final List<dynamic> models = decoded['models'] as List<dynamic>;
            if (models.isNotEmpty && models.first is Map) {
              _ollamaModel = _str((models.first as Map)['name']);
            }
          }
        } else {
          await tagResponse.drain<void>();
        }
        ollamaAvailable = _ollamaModel != null && _ollamaModel!.isNotEmpty;
      }
      if (!ollamaAvailable || _ollamaModel == null) return null;
      final HttpClientRequest genRequest = await client
          .postUrl(Uri.parse('http://127.0.0.1:11434/api/generate'))
          .timeout(const Duration(milliseconds: 450));
      genRequest.headers.contentType = ContentType.json;
      genRequest.write(
        jsonEncode(<String, dynamic>{
          'model': _ollamaModel,
          'prompt':
              'You are pimp.bot, an offline neighbourhood mesh assistant. Reply in at most 70 words using only this local mesh state. If state lacks the answer, say so briefly.\n\nLocal state summary: $localAnswer\n\nUser: $prompt\nAssistant:',
          'stream': false,
          'options': <String, dynamic>{'temperature': 0.4, 'num_predict': 140},
        }),
      );
      final HttpClientResponse genResponse =
          await genRequest.close().timeout(const Duration(seconds: 3));
      final String genBody = await genResponse.transform(utf8.decoder).join().timeout(
            const Duration(seconds: 3),
          );
      if (genResponse.statusCode != 200) return null;
      final Object? genDecoded = jsonDecode(genBody);
      if (genDecoded is Map) return _str(genDecoded['response']);
      return null;
    } catch (_) {
      ollamaAvailable = false;
      return null;
    } finally {
      client.close(force: true);
    }
  }

  bool _wantsDraft(String prompt) {
    final String l = prompt.toLowerCase().trim();
    if (l.startsWith('where ') || l.startsWith('which ') || l.startsWith('what ') || l.startsWith('who ') || l.startsWith('how ')) {
      return false;
    }
    const List<String> keys = <String>[
      'i need',
      'i am looking',
      "i'm looking",
      'looking for',
      'ask ',
      'tell ',
      'draft',
      'post ',
      'anyone have',
      'does anyone',
      'can someone',
      'request',
      'spare',
    ];
    return keys.any(l.contains);
  }

  String _localAgentAnswer(String prompt) {
    final String l = prompt.toLowerCase();
    final List<String> tokens = l
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((String t) => t.length > 3 && !<String>{'what', 'where', 'which', 'there', 'right', 'about', 'near', 'nearby', 'find', 'want', 'need', 'have', 'does', 'anyone'}.contains(t))
        .toList();
    if (l.contains('sos') || l.contains('emergency') || l.contains('medical') || l.contains('injured') || l.contains('alert')) {
      final List<SosLogEntry> alerts = activeAlertLogs;
      if (alerts.isNotEmpty) {
        return 'Active local alert${alerts.length == 1 ? '' : 's'} (${alerts.length}): ${alerts.take(2).map((SosLogEntry e) => '${e.sender} — ${e.message}').join(' • ')}. If this is urgent, hold the SOS button for 3 seconds.';
      }
      return 'No active local alerts right now. If this is urgent, hold the SOS button for 3 seconds — SOS uses TTL 7 and priority-floods every transport.';
    }
    if (l.contains('briefing') || l.contains('digest') || l.contains('summary') || l.contains('today')) {
      return buildDailyBriefing().map((BriefingLine b) => '• ${b.title}: ${b.detail}').join('\n');
    }
    if (l.contains('poll') || l.contains('vote')) {
      final List<PulsePost> polls = activePollPosts;
      if (polls.isEmpty) return 'No live polls on Pulse yet. Toggle Add Poll in the Pulse composer to start one.';
      return polls.take(2).map((PulsePost p) {
        final PulsePoll poll = p.poll!;
        int lead = 0;
        for (int i = 1; i < poll.votes.length; i++) {
          if (poll.votes[i] > poll.votes[lead]) lead = i;
        }
        final int total = poll.totalVotes;
        final int pct = total == 0 ? 0 : (poll.votes[lead] * 100 / total).round();
        return 'Live poll by ${p.authorName}: ${p.text} — ${poll.options[lead]} leads $pct% ($total vote${total == 1 ? '' : 's'}).';
      }).join('\n');
    }
    if (l.contains('active nearby') ||
        l.contains('nearby user') ||
        l.contains('nearby neighbour') ||
        l.contains('who is nearby') ||
        l.contains("who's nearby") ||
        l.contains('online now') ||
        l.contains('active user') ||
        l.contains('who is online')) {
      final List<UserProfile> users = nearbyActiveUsers;
      if (users.isEmpty) return 'No neighbours active in the last 24h yet. Check Radar as people come online.';
      final String names = users.take(4).map((UserProfile u) {
        final double? d = _profileDistanceKm(u);
        final String label = u.handle.isEmpty ? u.displayName : '@${u.handle}';
        return d == null ? label : '$label (${d.toStringAsFixed(1)} km)';
      }).join(', ');
      return '${users.length} neighbours active in the last 24h: $names.';
    }
    if (l.contains('top') || l.contains('trending') || l.contains('pulse') || l.contains('update') || l.contains('feed')) {
      final PulsePost? top = topReactedPost;
      if (top != null) {
        return 'Top Pulse right now: ${top.authorName} — ${top.text} (${top.likes} likes, ${top.totalReactions} reactions, ${top.comments.length} replies).';
      }
    }
    for (final PulsePost post in pulsePosts) {
      final String haystack = '${post.text} ${post.location} ${post.authorName} ${post.authorHandle}'.toLowerCase();
      if (tokens.any(haystack.contains)) {
        return 'From ${post.authorName} on Pulse (${pimpoTimeAgo(post.createdAt)}): ${post.text}';
      }
    }
    final List<SwapListing> swaps = openSwaps;
    for (final SwapListing listing in swaps) {
      final String haystack =
          '${listing.title} ${listing.description} ${listing.lookingFor} ${listing.category.label} ${listing.ownerName}'.toLowerCase();
      if (tokens.any(haystack.contains)) {
        final double? ownerDistance = _profileDistanceOfOwner(listing.ownerId);
        final double km = ownerDistance ?? listing.distanceKm;
        return 'Swap match: ${listing.title} by ${listing.ownerName}, ${km.toStringAsFixed(1)} km away at ${listing.location}.';
      }
    }
    if (l.contains('swap') || l.contains('trade') || l.contains('lend')) {
      if (swaps.isEmpty) return 'No open swaps right now. Post one in Swap to offer or request something nearby.';
      return 'Open swaps: ${swaps.take(3).map((SwapListing s) => '${s.title} (${s.ownerName}, ${s.distanceKm.toStringAsFixed(1)} km)').join(' • ')}.';
    }
    if (l.contains('water') || l.contains('tanker') || l.contains('drink')) {
      return 'No live water update matched right now. Check Pulse or ask in Community Square.';
    }
    if (l.contains('power') || l.contains('charging') || l.contains('electric') || l.contains('light')) {
      return 'No live power update matched right now. Check Pulse or ask in Community Square.';
    }
    if (l.contains('ride') || l.contains('sector 9') || l.contains('lift')) {
      return 'No live ride post matched right now. Check Swap for shared rides or ask in Community Square.';
    }
    if (l.contains('charger') || l.contains('usb')) {
      return 'No USB-C charger is listed live yet. Community Square is the right room to ask.';
    }
    if (l.contains('road') || l.contains('bridge') || l.contains('route')) {
      return 'No live road update matched right now. Check the Local Alerts room or Pulse for the latest.';
    }
    final PulsePost? top = topReactedPost;
    if (top != null) {
      return 'No exact live match. Top Pulse right now — ${top.authorName}: ${top.text}';
    }
    return 'Nothing live matched yet. I can prepare a post or message draft to ask neighbours.';
  }

  double? _profileDistanceOfOwner(String ownerId) {
    final UserProfile? profile = profiles[ownerId];
    if (profile == null) return null;
    return _profileDistanceKm(profile);
  }

  String _draftTextFromPrompt(String prompt) {
    final String lower = prompt.toLowerCase();
    if (lower.contains('charger') || lower.contains('usb-c')) {
      return 'Does anyone near Riverside Market have a spare USB-C charger? I can trade fresh tomatoes or help with a bike tune-up.';
    }
    if (lower.contains('ride') && lower.contains('sector 9')) {
      return 'I need a ride to Sector 9 around 6 PM. Happy to split fuel or help with errands in return.';
    }
    if (lower.contains('water')) {
      return 'Does anyone know where I can fill clean drinking water nearby? I can help carry containers for neighbours.';
    }
    if (lower.contains('power') || lower.contains('charging')) {
      return 'Is there a charging point open near Riverside? Our lane is still dark and I can share updates in return.';
    }
    String body = prompt.trim();
    const List<String> prefixes = <String>[
      'ask community square if ',
      'ask community square ',
      'ask riverside neighbors if ',
      'ask neighbors if ',
      'tell everyone ',
      'draft a request to ',
      'draft ',
      'post ',
      'ask ',
    ];
    for (final String prefix in prefixes) {
      if (body.toLowerCase().startsWith(prefix)) {
        body = body.substring(prefix.length).trim();
        break;
      }
    }
    if (body.isEmpty) body = prompt.trim();
    body = body[0].toUpperCase() + body.substring(1);
    if (!body.endsWith('?') && !body.endsWith('.') && !body.endsWith('!')) body = '$body.';
    return body;
  }

  AgentDraft _createDraft({required String channel, required String threadId, required String text}) {
    final String id = newMeshId('draft');
    final AgentDraft draft = AgentDraft(id: id, channel: channel, threadId: threadId, text: text);
    agentDrafts[id] = draft;
    return draft;
  }

  AgentDraft? draftById(String id) => agentDrafts[id];

  CircleThread? _ensureDraftThread(AgentDraft draft) {
    final CircleThread? directMatch = threadById(draft.threadId);
    if (directMatch != null) return directMatch;
    for (final CircleThread thread in threads) {
      if (thread.title == draft.channel) return thread;
    }
    for (final CircleThread thread in threads) {
      if (thread.kind == CircleKind.room) return thread;
    }
    return null;
  }

  void approveAgentDraft(String id) {
    final AgentDraft? draft = agentDrafts[id];
    if (draft == null || draft.status != AgentDraftStatus.pending) return;
    draft.status = AgentDraftStatus.sent;
    final CircleThread? thread = _ensureDraftThread(draft);
    final String targetThread = thread?.id ?? draft.threadId;
    unawaited(
      sendCircleMessage(targetThread, draft.text, viaAgent: true).then((CircleMessage? message) {
        if (_disposed) return;
        if (message != null) {
          draft.messageId = message.id;
          _notify();
        }
      }),
    );
    agentMessages.add(
      AgentMessage(
        id: newMeshId('am'),
        text: 'Sent to ${draft.channel} over the mesh. I will flag replies as they arrive.',
        isUser: false,
        time: DateTime.now(),
      ),
    );
    _notify();
  }

  void dismissAgentDraft(String id) {
    final AgentDraft? draft = agentDrafts[id];
    if (draft == null || draft.status != AgentDraftStatus.pending) return;
    draft.status = AgentDraftStatus.dismissed;
    _notify();
  }

  // ---------------------------------------------------------------------------
  // SOS — 3-second hold is enforced by the UI, controller floods priority TTL 7.
  // ---------------------------------------------------------------------------

  void _cancelSosTimers() {
    for (final Timer timer in _sosTimers) {
      timer.cancel();
    }
    _sosTimers.clear();
  }

  void _addSosLog(String sender, String message, String transport,
      {bool mine = false, bool demo = false, String? id}) {
    sosLogs.insert(
      0,
      SosLogEntry(
        id: id ?? newMeshId('soslog'),
        time: DateTime.now(),
        sender: sender,
        message: message,
        transport: shortTransportLabel(transport),
        mine: mine,
        demo: demo,
      ),
    );
    if (sosLogs.length > 40) sosLogs.removeRange(40, sosLogs.length);
    _persistSos();
  }

  Future<void> broadcastSos(SosCategory category, String rawNote) async {
    _cancelSosTimers();
    final DateTime now = DateTime.now();
    final String note = rawNote.trim();
    final String sosId = newMeshId('sos');
    activeSosCategory = category;
    sosActivatedAt = now;
    activeSosId = sosId;
    sosNote = note;
    _addSosLog(
      'You',
      '${category.label.toUpperCase()}${note.isEmpty ? '' : ' • $note'} — priority flood TTL 7',
      'Priority flood',
      mine: true,
      id: sosId,
    );
    _persistSos();
    _notify();
    unawaited(
      SupabaseService.insertSos(
        id: sosId,
        senderId: selfId,
        senderName: identity.name,
        category: category.name,
        note: note,
        active: true,
        createdAt: now,
      ),
    );
    final MeshPacket packet = MeshPacket.create(
      type: PacketType.sos,
      senderName: identity.name,
      senderId: identity.id,
      ttl: 7,
      payload: <String, dynamic>{
        'kind': 'sos',
        'category': category.name,
        'label': category.label,
        'prompt': category.prompt,
        'note': note,
      },
    );
    unawaited(engine.sendPacket(packet));
    final List<(double, String, String, String)> responders = <(double, String, String, String)>[
      (1.1, 'Meera Joshi', 'ACK — I see your SOS. Bringing the first-aid kit and water, 4 minutes away.', 'BLE'),
      (2.4, 'Dr. Ravi', 'ACK — Clinic desk alerted. If this is medical, stay where you are and keep the channel free.', 'LAN UDP'),
      (3.8, 'Neighborhood Watch', 'ACK — Relay 2 active. Priority flood pushed to 6 nodes.', 'TCP relay'),
      (5.2, 'Hilltop LoRa', 'ACK — Gateway received SOS over LoRa IN865. Forwarding to the valley watch.', 'LoRa IN865'),
      (6.7, 'Riverside Alerts', 'ACK — Broadcast desk notified. Relief team standing by.', 'Broadcast'),
    ];
    if (showDemo) {
      for (final (double delay, String sender, String message, String transport) in responders) {
        _sosTimers.add(
          Timer(Duration(milliseconds: (delay * 1000).round()), () {
            if (_disposed || activeSosCategory == null || !showDemo) return;
            _addSosLog(sender, message, transport, demo: true);
            _notify();
          }),
        );
      }
    }
  }

  void standDownSos() {
    if (activeSosCategory == null) return;
    _cancelSosTimers();
    final String? sosId = activeSosId;
    if (sosId != null) unawaited(SupabaseService.standDownSos(sosId));
    activeSosCategory = null;
    sosActivatedAt = null;
    activeSosId = null;
    sosNote = '';
    _addSosLog('You', 'Stand down — alert resolved or help has arrived.', 'Priority flood cleared', mine: true);
    _persistSos();
    _notify();
    final MeshPacket packet = MeshPacket.create(
      type: PacketType.sos,
      senderName: identity.name,
      senderId: identity.id,
      ttl: 7,
      payload: <String, dynamic>{'kind': 'stand_down'},
    );
    unawaited(engine.sendPacket(packet));
  }

  void _handleSosPacket(MeshPacket packet, String transport) {
    final Map<String, dynamic> payload = packet.payload;
    final String kind = _str(payload['kind'], 'sos');
    if (kind == 'stand_down') {
      _addSosLog(packet.senderName, 'Stood down their alert.', transport);
      return;
    }
    if (kind == 'ack') {
      _addSosLog(packet.senderName, 'ACK — ${_str(payload['text'], 'Received your SOS.')}', transport);
      return;
    }
    final String label = _str(payload['label'], 'SOS');
    final String note = _str(payload['note']);
    _addSosLog(
      packet.senderName,
      '${label.toUpperCase()}${note.isEmpty ? '' : ' — $note'}',
      transport,
    );
  }

  // ---------------------------------------------------------------------------
  // Radar + radio switches
  // ---------------------------------------------------------------------------

  bool get relayMode => engine.relayMode;
  set relayMode(bool value) {
    engine.setRelayMode(value);
    _notify();
  }

  bool get bleEnabled => engine.bleEnabled;
  set bleEnabled(bool value) {
    engine.setBleEnabled(value);
    _notify();
  }

  bool get wifiEnabled => engine.wifiEnabled;
  set wifiEnabled(bool value) {
    engine.setWifiEnabled(value);
    _notify();
  }

  bool get loraEnabled => engine.loraEnabled;
  set loraEnabled(bool value) {
    engine.setLoraEnabled(value);
    _notify();
  }

  List<MeshPeer> get _cloudRadarPeers {
    final DateTime now = DateTime.now();
    final List<MeshPeer> list = <MeshPeer>[];
    for (final UserProfile profile in profiles.values) {
      if (profile.id == selfId) continue;
      final DateTime? lastSeen = profile.lastSeen;
      if (lastSeen == null || now.difference(lastSeen) > const Duration(hours: 24)) continue;
      final double distance = _profileDistanceKm(profile) ?? _fallbackDistanceKm('user-${profile.id}');
      final String display = profile.displayName.trim().isEmpty
          ? (profile.handle.isEmpty ? 'Neighbour' : '@${profile.handle}')
          : profile.displayName.trim();
      list.add(
        MeshPeer(
          id: profile.id,
          name: display,
          transport: 'Cloud live',
          location: profile.area.isEmpty
              ? (profile.handle.isEmpty ? 'Nearby' : '@${profile.handle}')
              : profile.area,
          distanceKm: distance,
          angleRadians: _seedAngle(profile.id),
          signal: 86,
          relayDepth: 1,
          lastSeen: lastSeen,
          relaying: false,
          demo: false,
        ),
      );
    }
    int pulseCount = 0;
    for (final PulsePost post in pulsePosts) {
      if (pulseCount >= 12) break;
      if (now.difference(post.createdAt) > const Duration(hours: 24)) continue;
      final UserProfile? author = profiles[post.authorId];
      final double? real = post.authorId == selfId
          ? null
          : (author != null ? _profileDistanceKm(author) : null);
      final double distance = real ??
          _fallbackDistanceKm('pulse-${post.id}', min: post.authorId == selfId ? 0.2 : 0.5, max: post.authorId == selfId ? 0.4 : 2.2);
      list.add(
        MeshPeer(
          id: 'pulse:${post.id}',
          name: post.authorName,
          transport: 'Live Pulse',
          location: post.location.isEmpty ? 'Nearby' : post.location,
          distanceKm: distance,
          angleRadians: _seedAngle('pulse-${post.id}'),
          signal: 82,
          relayDepth: 1,
          lastSeen: post.createdAt,
          relaying: false,
          demo: false,
        ),
      );
      pulseCount += 1;
    }
    int swapCount = 0;
    for (final SwapListing listing in openSwaps) {
      if (swapCount >= 12) break;
      if (listing.mine) continue;
      final UserProfile? owner = profiles[listing.ownerId];
      final double? real = owner != null ? _profileDistanceKm(owner) : null;
      final double distance = real ??
          (listing.distanceKm > 0
              ? listing.distanceKm
              : _fallbackDistanceKm('swap-${listing.id}'));
      list.add(
        MeshPeer(
          id: 'swap:${listing.id}',
          name: listing.title,
          transport: 'Open Swap',
          location: listing.location.isEmpty ? 'Nearby' : listing.location,
          distanceKm: distance,
          angleRadians: _seedAngle('swap-${listing.id}'),
          signal: 78,
          relayDepth: 1,
          lastSeen: listing.createdAt,
          relaying: false,
          demo: false,
        ),
      );
      swapCount += 1;
    }
    return list;
  }

  List<MeshPeer> get allPeers {
    final Map<String, MeshPeer> merged = <String, MeshPeer>{};
    if (showDemo) {
      for (final MeshPeer peer in demoPeers) {
        merged[peer.id] = peer;
      }
    }
    for (final MeshPeer peer in _cloudRadarPeers) {
      merged[peer.id] = peer;
    }
    for (final MeshPeer peer in engine.peers) {
      merged[peer.id] = peer;
    }
    final List<MeshPeer> list = merged.values.toList()
      ..sort((MeshPeer a, MeshPeer b) => a.distanceKm.compareTo(b.distanceKm));
    return list;
  }

  UserProfile? liveProfileForPeer(MeshPeer peer) {
    if (peer.transport != 'Cloud live') return null;
    final UserProfile? profile = profiles[peer.id];
    if (profile == null || profile.id == selfId) return null;
    return profile;
  }

  bool isUserOnline(String userId) {
    if (userId.isEmpty) return false;
    if (userId == selfId) return true;
    final UserProfile? profile = profiles[userId];
    final DateTime? lastSeen = profile?.lastSeen;
    if (lastSeen == null) return false;
    return DateTime.now().difference(lastSeen) <= const Duration(minutes: 5);
  }

  PulsePost? pulseForRadarPeer(MeshPeer peer) {
    if (!peer.id.startsWith('pulse:')) return null;
    return postById(peer.id.substring(6));
  }

  SwapListing? swapForRadarPeer(MeshPeer peer) {
    if (!peer.id.startsWith('swap:')) return null;
    return swapListingById(peer.id.substring(5));
  }

  double? distanceToProfile(UserProfile profile) => _profileDistanceKm(profile);

  MeshPeer? peerById(String id) {
    for (final MeshPeer peer in allPeers) {
      if (peer.id == id) return peer;
    }
    return null;
  }

  int get activeNodeCount => allPeers.length;

  double get meshRangeKm {
    double range = 0;
    for (final MeshPeer peer in allPeers) {
      if (peer.distanceKm > range) range = peer.distanceKm;
    }
    return range;
  }

  String get rangeLabel => meshRangeKm <= 0 ? '0 km' : '${meshRangeKm.toStringAsFixed(1)} km';

  int get relayMaxHops {
    int hops = 1;
    for (final MeshPeer peer in allPeers) {
      if (peer.relayDepth > hops) hops = peer.relayDepth;
    }
    return hops;
  }

  int get queuedDtnCount => engine.queuedCount;
  int get seenPacketCount => engine.seenCount;
  bool get lanActive => engine.lanActive;
  bool get nearbyActive => engine.nearbyActive;
  String get engineTransportLabel => engine.transportLabel;
  String? get internetBroker => engine.internetBroker;

  Future<int> pingMesh() async {
    final int realPeers = await engine.pingMesh();
    if (!_disposed) _notify();
    return realPeers;
  }

  Future<void> pingPeer(MeshPeer peer) async {
    if (peer.demo ||
        peer.transport.startsWith('Cloud') ||
        peer.transport.startsWith('Live') ||
        peer.transport.startsWith('Open')) {
      await Future<void>.delayed(const Duration(milliseconds: 380));
      if (!_disposed) _notify();
      return;
    }
    final MeshPacket packet = MeshPacket.create(
      type: PacketType.pulse,
      senderName: identity.name,
      senderId: identity.id,
      payload: <String, dynamic>{'kind': 'ping', 'targetId': peer.id, 'targetName': peer.name},
    );
    MeshPeer? target;
    for (final MeshPeer candidate in engine.peers) {
      if (candidate.id == peer.id) {
        target = candidate;
        break;
      }
    }
    await engine.sendPacket(packet, targetPeer: target);
    if (!_disposed) _notify();
  }
}

/// Quick action labels rendered as chips on the Agent screen.
const List<String> kAgentQuickActions = <String>[
  'Water nearby',
  'Power status',
  'Find a ride',
  'Draft a request',
];

/// Normalises transport names coming from packets or peers into short labels.
String shortTransportLabel(String raw) {
  final String lower = raw.toLowerCase();
  if (lower.contains('lora')) return 'LoRa IN865';
  if (lower.contains('wi-fi direct')) return 'Wi-Fi Direct';
  if (lower.contains('ble') || lower.contains('bluetooth')) return 'BLE';
  if (lower.contains('lan') || lower.contains('udp')) return 'LAN UDP';
  if (lower.contains('tcp')) return 'TCP relay';
  if (lower.contains('priority') || lower.contains('broadcast')) return raw.trim();
  if (lower.contains('nearby')) return 'Nearby';
  return raw.trim().isEmpty ? 'Mesh' : raw.trim();
}

String pimpoTimeAgo(DateTime time) {
  final Duration diff = DateTime.now().difference(time);
  if (diff.inSeconds < 10) return 'just now';
  if (diff.inSeconds < 60) return '${diff.inSeconds}s ago';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  return '${diff.inDays}d ago';
}

double haversineKm(double lat1, double lng1, double lat2, double lng2) {
  const double earthRadiusKm = 6371.0;
  final double dLat = (lat2 - lat1) * math.pi / 180.0;
  final double dLng = (lng2 - lng1) * math.pi / 180.0;
  final double a = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(lat1 * math.pi / 180.0) *
          math.cos(lat2 * math.pi / 180.0) *
          math.sin(dLng / 2) *
          math.sin(dLng / 2);
  final double c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  return earthRadiusKm * c;
}

String _str(Object? value, [String fallback = '']) => value == null ? fallback : value.toString();

int? _intOrNull(Object? value) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

double? _doubleOrNull(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '');
}

bool _bool(Object? value, [bool fallback = false]) {
  if (value is bool) return value;
  if (value == 'true') return true;
  if (value == 'false') return false;
  return fallback;
}

List<String> _parseInterestsList(Object? raw) {
  final List<String> items = <String>[];
  void add(String value) {
    final String clean = value.trim();
    if (clean.isEmpty) return;
    if (!items.any((String item) => item.toLowerCase() == clean.toLowerCase())) items.add(clean);
  }

  if (raw is List) {
    for (final Object? item in raw) {
      add(item?.toString() ?? '');
    }
  } else if (raw != null) {
    for (final String part in raw.toString().split(RegExp(r'[,\n;]'))) {
      add(part);
    }
  }
  return items.take(12).toList();
}

String _interestsToDb(List<String> interests) =>
    interests.map((String item) => item.trim()).where((String item) => item.isNotEmpty).join(', ');

SwapCategory _swapCategoryOr(Object? value, SwapCategory fallback) {
  final String? name = value?.toString();
  for (final SwapCategory category in SwapCategory.values) {
    if (category.name == name) return category;
  }
  return fallback;
}

