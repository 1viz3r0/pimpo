import 'package:flutter/material.dart' show ThemeMode;
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'mesh_engine.dart';
import 'mesh_models.dart';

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
  });

  final String id;
  final String name;
  final String tag;
  final String title;
  final String text;
  final String timeLabel;
  final int accent;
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
  }) : comments = comments ?? <PulseComment>[];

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
  int likes;
  bool likedByMe;
  int relays;
  bool boostedByMe;
  final List<PulseComment> comments;
  DeliveryState delivery;
  int hops;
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
  final String title;
  final String subtitle;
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
  });

  final String id;
  final DateTime time;
  final String sender;
  final String message;
  final String transport;
  final bool mine;
}

class PimpoController extends ChangeNotifier {
  PimpoController(this.prefs);

  final SharedPreferences prefs;
  late MeshIdentity identity;
  late MeshEngine engine;

  bool _disposed = false;
  Timer? _tickTimer;
  Timer? _agentTimer;
  final List<Timer> _sosTimers = <Timer>[];
  final Map<String, Timer> _deliveryTimers = <String, Timer>{};
  final Map<String, void Function(int hops, String transport)> _deliveryWaiters =
      <String, void Function(int hops, String transport)>{};
  final Map<String, int> _huddleSpeakerIndex = <String, int>{};
  final Map<String, int> _huddleTurns = <String, int>{};
  bool _engineStarted = false;

  ThemeMode themeMode = ThemeMode.light;
  int tabIndex = 0;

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
  String sosNote = '';
  final List<SosLogEntry> sosLogs = <SosLogEntry>[];

  bool get isDarkMode => themeMode == ThemeMode.dark;
  bool get hasActiveSos => activeSosCategory != null;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> init() async {
    themeMode = prefs.getString('pimpo_theme_mode') == 'dark' ? ThemeMode.dark : ThemeMode.light;
    identity = await MeshIdentity.loadOrCreate(prefs);
    engine = MeshEngine(
      prefs: prefs,
      identity: identity,
      onPacket: _onMeshPacket,
      onDelivered: _onPacketDelivered,
      onChanged: _onEngineChanged,
    );
    _seedStories();
    _seedPulse();
    _seedCircles();
    _seedHuddles();
    _seedSwaps();
    _seedAgent();
    _seedSosLogs();
    _seedDemoPeers();
    _tickTimer = Timer.periodic(const Duration(seconds: 1), _onTick);
  }

  void startMesh() {
    if (_engineStarted || _disposed) return;
    _engineStarted = true;
    unawaited(engine.start());
  }

  @override
  void dispose() {
    _disposed = true;
    _tickTimer?.cancel();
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
    for (final CircleThread thread in threads) {
      final int before = thread.messages.length;
      thread.messages.removeWhere((CircleMessage m) => m.expiresAt != null && !m.expiresAt!.isAfter(current));
      if (thread.messages.length != before) needsRebuild = true;
      if (thread.messages.any((CircleMessage m) => m.expiresAt != null)) needsRebuild = true;
    }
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
    ]);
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
        ownerId: identity.id,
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
      ),
      SosLogEntry(
        id: newMeshId('soslog'),
        time: _ago(const Duration(minutes: 12)),
        sender: 'Neighborhood Watch',
        message: 'Relay online • 2 hops from you.',
        transport: 'TCP relay',
      ),
      SosLogEntry(
        id: newMeshId('soslog'),
        time: _ago(const Duration(minutes: 18)),
        sender: 'Hilltop LoRa gateway',
        message: 'Heartbeat stable • IN865 • RSSI -94 dBm.',
        transport: 'LoRa IN865',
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
    if (index < 0 || index > 6 || tabIndex == index) return;
    tabIndex = index;
    _notify();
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
  }) async {
    final String text = rawText.trim();
    if (text.isEmpty && voiceSeconds == null) return;
    final String body = text.isEmpty ? 'Voice update from ${identity.name}' : text;
    final DateTime now = DateTime.now();
    final String loc = location.trim().isEmpty ? 'Nearby' : location.trim();
    final MeshPacket packet = MeshPacket.create(
      type: PacketType.pulse,
      senderName: identity.name,
      senderId: identity.id,
      ttl: ttl,
      payload: <String, dynamic>{
        'kind': 'post',
        'text': body,
        'authorName': identity.name,
        'voiceSeconds': voiceSeconds,
        'location': loc,
        'humanPosted': true,
      },
    );
    final PulsePost post = PulsePost(
      id: 'pulse-${packet.id}',
      authorName: identity.name,
      authorId: identity.id,
      text: body,
      createdAt: now,
      voiceSeconds: voiceSeconds,
      voiceSeed: packet.id.hashCode.abs() % 97 + 3,
      location: loc,
      ttl: ttl,
      humanPosted: true,
      delivery: DeliveryState.queued,
      hops: 0,
    );
    pulsePosts.insert(0, post);
    _notify();
    final MeshSendResult result = await engine.sendPacket(packet);
    if (_disposed) return;
    if (result.queued) {
      _registerDeliveryWaiter(
        packet.id,
        (int hops, String transport) {
          post.delivery = DeliveryState.relayed;
          post.hops = hops;
          post.relays += 1;
        },
        baseHops: 1,
        demoSeconds: 2,
      );
    } else {
      post.delivery = DeliveryState.relayed;
      post.hops = 1;
      post.relays += 1;
      _notify();
    }
  }

  void toggleLike(String postId) {
    final PulsePost? post = postById(postId);
    if (post == null) return;
    post.likedByMe = !post.likedByMe;
    post.likes += post.likedByMe ? 1 : -1;
    if (post.likes < 0) post.likes = 0;
    _notify();
  }

  Future<void> boostPost(String postId) async {
    final PulsePost? post = postById(postId);
    if (post == null || post.boostedByMe) return;
    post.boostedByMe = true;
    post.relays += 2;
    _notify();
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
    final PulseComment comment = PulseComment(
      id: newMeshId('pc'),
      author: identity.name,
      text: text,
      createdAt: DateTime.now(),
    );
    post.comments.add(comment);
    post.relays += 1;
    _notify();
    final MeshPacket packet = MeshPacket.create(
      type: PacketType.pulse,
      senderName: identity.name,
      senderId: identity.id,
      payload: <String, dynamic>{'kind': 'comment', 'postId': post.id, 'text': text},
    );
    unawaited(engine.sendPacket(packet));
  }

  PulseDigest buildPulseDigest() {
    final int voices = pulsePosts.where((PulsePost p) => p.voiceSeconds != null).length;
    final int comments = pulsePosts.fold<int>(0, (int sum, PulsePost p) => sum + p.comments.length);
    final PulsePost? lead = pulsePosts.isEmpty ? null : pulsePosts.first;
    final String title = lead == null
        ? 'Quiet on the mesh right now'
        : '${pulsePosts.length} updates • ${comments + voices} neighbour replies';
    final String detail = lead == null
        ? 'Post an update or voice note — it will be relayed store-and-forward to peers in range.'
        : 'Top right now from ${lead.authorName}: ${lead.text}';
    return PulseDigest(title, detail, lead == null ? 0 : (lead.voiceSeconds != null ? 1 : 0));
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
      senderId: identity.id,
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
    _notify();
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
    _notify();
  }

  void _handlePulsePacket(MeshPacket packet, String transport) {
    final Map<String, dynamic> payload = packet.payload;
    final String kind = _str(payload['kind'], 'post');
    if (kind == 'post') {
      final String id = 'pulse-${packet.id}';
      if (postById(id) != null) return;
      final int? voiceSeconds = _intOrNull(payload['voiceSeconds']);
      final PulsePost post = PulsePost(
        id: id,
        authorName: _str(payload['authorName'], packet.senderName),
        authorId: packet.senderId,
        text: _str(payload['text'], 'Mesh update'),
        createdAt: DateTime.fromMillisecondsSinceEpoch(packet.timestamp),
        voiceSeconds: voiceSeconds,
        voiceSeed: packet.id.hashCode.abs() % 97 + 3,
        location: _str(payload['location'], 'Nearby'),
        ttl: packet.ttl,
        humanPosted: _bool(payload['humanPosted'], true),
        delivery: DeliveryState.relayed,
        hops: packet.hops,
      );
      pulsePosts.insert(0, post);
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
      ownerId: identity.id,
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
    _notify();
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
    _agentTimer?.cancel();
    _notify();
    _agentTimer = Timer(const Duration(milliseconds: 720), () {
      if (_disposed) return;
      _replyToAgent(prompt);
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

  void _replyToAgent(String prompt) {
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
    String reply = _localAgentAnswer(prompt);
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
    if (l.contains('sos') || l.contains('emergency') || l.contains('medical') || l.contains('injured')) {
      return 'If this is urgent, hold the SOS button for 3 seconds. SOS packets use TTL 7 and priority-flood every radio, overriding relay sleep.';
    }
    if (l.contains('water') || l.contains('tanker') || l.contains('drink')) {
      return 'Nearest clean water: tanker at Riverside Market clock tower, 0.4 km, until 6 PM (Meera). Community Hall has spare jerrycans and hot food until 8 PM.';
    }
    if (l.contains('power') || l.contains('charging') || l.contains('electric') || l.contains('light')) {
      return 'Community Hall charging desk opens at 4 PM with 12 sockets. Sector 2 and 3 supply is back with a boil notice; Hilltop LoRa battery sits at 78%.';
    }
    if (l.contains('ride') || l.contains('sector 9') || l.contains('lift')) {
      return 'Two rides nearby: Arjun has seats to Sector 9 at 5:30 PM from the clock tower, and Imran posted a shared ride at 6:00 PM (Swap, 0.9 km).';
    }
    if (l.contains('charger') || l.contains('usb')) {
      return 'No USB-C charger is listed on the mesh yet. Community Square is the right room to ask.';
    }
    if (l.contains('swap') || l.contains('trade') || l.contains('lend')) {
      return 'Active swaps: cordless drill (Zoya, 0.4 km), organic tomatoes (Kabir, 0.6 km), sourdough loaf (Fatima, 0.8 km).';
    }
    if (l.contains('road') || l.contains('bridge') || l.contains('route')) {
      return 'Old Bridge lane is clear for cycles and scooters. Mill Road stays dark until the 7 PM patrol — use the market route.';
    }
    final List<String> tokens = l
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((String t) => t.length > 3)
        .toList();
    for (final PulsePost post in pulsePosts) {
      final String haystack = '${post.text} ${post.location} ${post.authorName}'.toLowerCase();
      if (tokens.any(haystack.contains)) {
        return 'From ${post.authorName} on Pulse (${pimpoTimeAgo(post.createdAt)}): ${post.text}';
      }
    }
    for (final SwapListing listing in swapListings) {
      final String haystack = '${listing.title} ${listing.description} ${listing.category.label}'.toLowerCase();
      if (tokens.any(haystack.contains)) {
        return 'Swap match: ${listing.title} by ${listing.ownerName}, ${listing.distanceKm.toStringAsFixed(1)} km away at ${listing.location}.';
      }
    }
    return 'Nothing exact on the local mesh yet. I can prepare a mesh draft for a neighbour room if you want to ask around.';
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

  void _addSosLog(String sender, String message, String transport, {bool mine = false}) {
    sosLogs.insert(
      0,
      SosLogEntry(
        id: newMeshId('soslog'),
        time: DateTime.now(),
        sender: sender,
        message: message,
        transport: shortTransportLabel(transport),
        mine: mine,
      ),
    );
    if (sosLogs.length > 40) sosLogs.removeRange(40, sosLogs.length);
  }

  Future<void> broadcastSos(SosCategory category, String rawNote) async {
    _cancelSosTimers();
    final String note = rawNote.trim();
    activeSosCategory = category;
    sosActivatedAt = DateTime.now();
    sosNote = note;
    _addSosLog(
      'You',
      '${category.label.toUpperCase()}${note.isEmpty ? '' : ' • $note'} — priority flood TTL 7',
      'Priority flood',
      mine: true,
    );
    _notify();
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
    for (final (double delay, String sender, String message, String transport) in responders) {
      _sosTimers.add(
        Timer(Duration(milliseconds: (delay * 1000).round()), () {
          if (_disposed || activeSosCategory == null) return;
          _addSosLog(sender, message, transport);
          _notify();
        }),
      );
    }
  }

  void standDownSos() {
    if (activeSosCategory == null) return;
    _cancelSosTimers();
    activeSosCategory = null;
    sosActivatedAt = null;
    sosNote = '';
    _addSosLog('You', 'Stand down — alert resolved or help has arrived.', 'Priority flood cleared', mine: true);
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

  List<MeshPeer> get allPeers {
    final Map<String, MeshPeer> merged = <String, MeshPeer>{};
    for (final MeshPeer peer in demoPeers) {
      merged[peer.id] = peer;
    }
    for (final MeshPeer peer in engine.peers) {
      merged[peer.id] = peer;
    }
    final List<MeshPeer> list = merged.values.toList()
      ..sort((MeshPeer a, MeshPeer b) => a.distanceKm.compareTo(b.distanceKm));
    return list;
  }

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

  Future<int> pingMesh() async {
    final int realPeers = await engine.pingMesh();
    if (!_disposed) _notify();
    return realPeers;
  }

  Future<void> pingPeer(MeshPeer peer) async {
    if (peer.demo) {
      await Future<void>.delayed(const Duration(milliseconds: 420));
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

String _str(Object? value, [String fallback = '']) => value == null ? fallback : value.toString();

int? _intOrNull(Object? value) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

bool _bool(Object? value, [bool fallback = false]) {
  if (value is bool) return value;
  if (value == 'true') return true;
  if (value == 'false') return false;
  return fallback;
}

SwapCategory _swapCategoryOr(Object? value, SwapCategory fallback) {
  final String? name = value?.toString();
  for (final SwapCategory category in SwapCategory.values) {
    if (category.name == name) return category;
  }
  return fallback;
}

