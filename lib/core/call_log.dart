import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'supabase_service.dart';

/// One call lifecycle record stored in `public.call_logs` and mirrored in the
/// local `pimpo_cache/call_logs.json` cache for offline history.
class CallLogEntry {
  CallLogEntry({
    required this.id,
    required this.callId,
    required this.callerId,
    required this.callerName,
    required this.calleeId,
    required this.calleeName,
    required this.callType,
    required this.status,
    required this.durationSec,
    required this.participants,
    required this.startedAt,
    this.endedAt,
  });

  final String id;
  final String callId;
  final String callerId;
  final String callerName;
  final String calleeId;
  final String calleeName;
  final String callType; // audio | video
  String status; // ringing | completed | declined | missed
  int durationSec;
  final List<String> participants;
  final DateTime startedAt;
  DateTime? endedAt;

  bool get isVideo => callType.trim().toLowerCase() == 'video';
  bool get isGroup => participants.length > 2;
  bool get isCompleted => status == 'completed';
  bool get isDeclined => status == 'declined';
  bool get isMissed => status == 'missed' || status == 'declined' || status == 'ringing';

  bool isOutgoingFor(String myId) => callerId.trim() == myId.trim();

  String peerIdFor(String myId) =>
      isOutgoingFor(myId) ? calleeId : callerId;

  String peerNameFor(String myId) =>
      isOutgoingFor(myId) ? calleeName : callerName;

  static DateTime? _parseDate(Object? raw) {
    if (raw == null) return null;
    if (raw is DateTime) return raw.toLocal();
    final String text = raw.toString().trim();
    if (text.isEmpty) return null;
    return DateTime.tryParse(text)?.toLocal();
  }

  static CallLogEntry? fromRow(Map<String, dynamic> row) {
    final String id = (row['id'] ?? '').toString().trim();
    final String callId = (row['call_id'] ?? row['callId'] ?? '').toString().trim();
    if (id.isEmpty && callId.isEmpty) return null;
    final String callerId = (row['caller_id'] ?? row['callerId'] ?? '').toString().trim();
    final String calleeId = (row['callee_id'] ?? row['calleeId'] ?? '').toString().trim();
    final String statusRaw = (row['status'] ?? 'completed').toString().trim().toLowerCase();
    final String status = const <String>{'completed', 'declined', 'missed', 'ringing'}.contains(statusRaw)
        ? statusRaw
        : 'completed';
    int duration = 0;
    final Object? rawDuration = row['duration_sec'] ?? row['duration'] ?? row['durationSec'];
    if (rawDuration is num) {
      duration = rawDuration.toInt();
    } else {
      duration = int.tryParse(rawDuration?.toString() ?? '') ?? 0;
    }
    if (duration < 0) duration = 0;
    final List<String> participants = <String>[];
    final Object? rawParticipants = row['participants'];
    if (rawParticipants is List) {
      for (final Object? p in rawParticipants) {
        final String value = (p ?? '').toString().trim();
        if (value.isNotEmpty && !participants.contains(value)) participants.add(value);
      }
    } else if (rawParticipants is String && rawParticipants.trim().isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(rawParticipants);
        if (decoded is List) {
          for (final Object? p in decoded) {
            final String value = (p ?? '').toString().trim();
            if (value.isNotEmpty && !participants.contains(value)) participants.add(value);
          }
        }
      } catch (_) {}
    }
    if (callerId.isNotEmpty && !participants.contains(callerId)) participants.insert(0, callerId);
    if (calleeId.isNotEmpty && !participants.contains(calleeId)) participants.add(calleeId);
    final DateTime startedAt = _parseDate(row['started_at'] ?? row['startedAt'] ?? row['created_at']) ??
        DateTime.now();
    final DateTime? endedAt = _parseDate(row['ended_at'] ?? row['endedAt']);
    final String callTypeRaw =
        (row['call_type'] ?? row['callType'] ?? row['type'] ?? 'audio').toString().trim().toLowerCase();
    final String callType = callTypeRaw == 'video' ? 'video' : 'audio';
    return CallLogEntry(
      id: id.isEmpty ? 'log_$callId' : id,
      callId: callId.isEmpty ? id : callId,
      callerId: callerId,
      callerName: (row['caller_name'] ?? row['callerName'] ?? '').toString().trim(),
      calleeId: calleeId,
      calleeName: (row['callee_name'] ?? row['calleeName'] ?? '').toString().trim(),
      callType: callType,
      status: status,
      durationSec: duration,
      participants: participants,
      startedAt: startedAt,
      endedAt: endedAt,
    );
  }

  Map<String, dynamic> toRow() => <String, dynamic>{
        'id': id,
        'call_id': callId,
        'caller_id': callerId,
        'caller_name': callerName,
        'callee_id': calleeId,
        'callee_name': calleeName,
        'call_type': callType,
        'status': status,
        'duration_sec': durationSec,
        'participants': participants,
        'started_at': startedAt.toUtc().toIso8601String(),
        if (endedAt != null) 'ended_at': endedAt!.toUtc().toIso8601String(),
      };
}

/// Call history store: writes full call lifecycle records to
/// `public.call_logs`, mirrors them to a local cache so history works offline,
/// and notifies listeners (Activity Calls tab + Call History screen) live.
class CallLogService extends ChangeNotifier {
  CallLogService._();

  static final CallLogService instance = CallLogService._();

  final List<CallLogEntry> _entries = <CallLogEntry>[];
  final Set<String> _loadingUsers = <String>{};
  Future<void>? _localLoadFuture;
  File? _cacheFile;
  String _loadedFor = '';
  bool _loadedOnce = false;
  DateTime? _lastLoadedAt;
  bool loading = false;
  String? error;

  List<CallLogEntry> get entries => List<CallLogEntry>.unmodifiable(_entries);

  List<CallLogEntry> entriesFor(String userId) {
    final String me = userId.trim();
    if (me.isEmpty) return entries;
    final List<CallLogEntry> list = _entries
        .where((CallLogEntry e) =>
            e.callerId == me || e.calleeId == me || e.participants.contains(me))
        .toList();
    list.sort((CallLogEntry a, CallLogEntry b) => b.startedAt.compareTo(a.startedAt));
    return list;
  }

  Future<File?> _resolveFile() async {
    if (_cacheFile != null) return _cacheFile;
    try {
      final Directory docs = await getApplicationDocumentsDirectory();
      final Directory dir = Directory('${docs.path}/pimpo_cache');
      if (!await dir.exists()) await dir.create(recursive: true);
      _cacheFile = File('${dir.path}/call_logs.json');
      return _cacheFile;
    } catch (_) {
      return null;
    }
  }

  Future<void> _loadLocalOnce() {
    return _localLoadFuture ??= _doLoadLocal();
  }

  Future<void> _doLoadLocal() async {
    try {
      final File? file = await _resolveFile();
      if (file == null || !await file.exists()) return;
      final Object? decoded = jsonDecode(await file.readAsString());
      if (decoded is List) {
        for (final Object? item in decoded) {
          if (item is Map) {
            final CallLogEntry? entry = CallLogEntry.fromRow(Map<String, dynamic>.from(item));
            if (entry != null && !_entries.any((CallLogEntry e) => e.id == entry.id)) {
              _entries.add(entry);
            }
          }
        }
        _entries.sort((CallLogEntry a, CallLogEntry b) => b.startedAt.compareTo(a.startedAt));
      }
    } catch (_) {}
  }

  Future<void> _persist() async {
    try {
      final File? file = await _resolveFile();
      if (file == null) return;
      final List<Map<String, dynamic>> rows =
          _entries.take(200).map((CallLogEntry e) => e.toRow()).toList();
      await file.writeAsString(jsonEncode(rows));
    } catch (_) {}
  }

  /// Loads local cache then merges cloud `call_logs` for [userId].
  Future<void> refresh(String userId, {bool force = false}) async {
    final String me = userId.trim();
    if (me.isEmpty) return;
    if (!force &&
        _loadedOnce &&
        _loadedFor == me &&
        _lastLoadedAt != null &&
        DateTime.now().difference(_lastLoadedAt!) < const Duration(seconds: 4)) {
      return;
    }
    if (!_loadingUsers.add(me)) return;
    loading = true;
    error = null;
    notifyListeners();
    try {
      await _loadLocalOnce();
      final List<Map<String, dynamic>> rows = await SupabaseService.fetchCallLogsForUser(me);
      for (final Map<String, dynamic> row in rows) {
        final CallLogEntry? remote = CallLogEntry.fromRow(row);
        if (remote != null) _mergeRemote(remote);
      }
      _entries.sort((CallLogEntry a, CallLogEntry b) => b.startedAt.compareTo(a.startedAt));
      _loadedFor = me;
      _loadedOnce = true;
      _lastLoadedAt = DateTime.now();
      await _persist();
    } catch (_) {
      error = 'Could not refresh call history.';
    } finally {
      _loadingUsers.remove(me);
      loading = _loadingUsers.isNotEmpty;
      notifyListeners();
    }
  }

  void _mergeRemote(CallLogEntry remote) {
    final int index = _entries.indexWhere((CallLogEntry e) =>
        e.callId == remote.callId &&
        (e.id == remote.id || e.callerId == remote.callerId || e.calleeId == remote.calleeId));
    if (index >= 0) {
      final CallLogEntry local = _entries[index];
      if (local.status == 'completed' && remote.status == 'ringing') return;
      local.status = remote.status;
      local.durationSec = remote.durationSec;
      local.endedAt = remote.endedAt ?? local.endedAt;
      return;
    }
    if (_entries.any((CallLogEntry e) => e.id == remote.id)) return;
    _entries.add(remote);
  }

  /// Called by CallService on dial: inserts the `call_logs` row and adds a
  /// local `ringing` entry immediately.
  Future<void> recordDial({
    required String id,
    required String callId,
    required String callerId,
    required String callerName,
    required String calleeId,
    required String calleeName,
    required String callType,
    required List<String> participants,
    DateTime? startedAt,
  }) async {
    if (callId.trim().isEmpty) return;
    final DateTime start = startedAt ?? DateTime.now();
    final CallLogEntry entry = CallLogEntry(
      id: id,
      callId: callId,
      callerId: callerId,
      callerName: callerName,
      calleeId: calleeId,
      calleeName: calleeName,
      callType: callType,
      status: 'ringing',
      durationSec: 0,
      participants: List<String>.from(participants),
      startedAt: start,
    );
    await _loadLocalOnce();
    _entries.removeWhere((CallLogEntry e) =>
        e.id == id || (e.callId == callId && e.callerId == callerId));
    _entries.insert(0, entry);
    notifyListeners();
    await _persist();
    unawaited(SupabaseService.insertCallLog(
      id: id,
      callId: callId,
      callerId: callerId,
      callerName: callerName,
      calleeId: calleeId,
      calleeName: calleeName,
      callType: callType,
      status: 'ringing',
      durationSec: 0,
      participants: participants,
      startedAt: start,
    ).catchError((Object _) => false));
  }

  /// Called by CallService when an incoming offer arrives so the callee sees
  /// the incoming call in history immediately (local cache entry).
  Future<void> recordIncoming({
    required String callId,
    required String callerId,
    required String callerName,
    required String calleeId,
    required String calleeName,
    required String callType,
    required List<String> participants,
  }) async {
    if (callId.trim().isEmpty) return;
    await _loadLocalOnce();
    if (_entries.any((CallLogEntry e) => e.callId == callId)) return;
    _entries.insert(
      0,
      CallLogEntry(
        id: 'local_$callId',
        callId: callId,
        callerId: callerId,
        callerName: callerName,
        calleeId: calleeId,
        calleeName: calleeName,
        callType: callType,
        status: 'ringing',
        durationSec: 0,
        participants: List<String>.from(participants),
        startedAt: DateTime.now(),
      ),
    );
    notifyListeners();
    await _persist();
  }

  /// Updates local + cloud `call_logs` rows for [callId] with the final
  /// status (`completed`, `declined`, `missed`), duration and `ended_at`.
  Future<void> markStatus({
    required String callId,
    required String status,
    int durationSec = 0,
    DateTime? endedAt,
  }) async {
    final String clean = callId.trim();
    if (clean.isEmpty) return;
    await _loadLocalOnce();
    final DateTime ended = endedAt ?? DateTime.now();
    final int duration = durationSec < 0 ? 0 : durationSec;
    bool changed = false;
    for (final CallLogEntry entry in _entries) {
      if (entry.callId != clean) continue;
      if (entry.status == 'completed' && status == 'missed') continue;
      entry.status = status;
      entry.durationSec = duration;
      entry.endedAt = ended;
      changed = true;
    }
    if (changed) notifyListeners();
    await _persist();
    unawaited(SupabaseService.updateCallLog(
      callId: clean,
      status: status,
      durationSec: duration,
      endedAt: ended,
    ).catchError((Object _) => false));
  }
}
