import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Snapshot of connectivity reported by the native `NWPathMonitor`.
class NetworkState {
  const NetworkState({
    required this.online,
    required this.constrained,
    this.interfaceType = 'unknown',
  });

  static const int normalBatchSize = 25;
  static const int constrainedBatchSize = 5;

  final bool online;
  final bool constrained;
  final String interfaceType;

  int get batchSize =>
      constrained || !online ? constrainedBatchSize : normalBatchSize;
}

/// Drains queued local outbox writes and returns how many were flushed.
///
/// A handler should consult [BackgroundSyncBridge.cancelRequested] while it
/// runs: iOS sets it through `cancel_flush` when a background task expires.
typedef OutboxFlushHandler = Future<int> Function({required bool constrained});

/// Flutter side of the iOS BackgroundTasks sync engine.
class BackgroundSyncBridge {
  BackgroundSyncBridge._();

  static final BackgroundSyncBridge instance = BackgroundSyncBridge._();

  static const String channelName = 'com.example.app/background_sync';
  static const String outboxKey = 'pimpo_outbox_v1';
  static const int minimumScheduleSeconds = 15 * 60;

  static const MethodChannel _channel = MethodChannel(channelName);

  /// Wire this to the app's local outbox flush. When unset, incoming flushes
  /// report how many entries are persisted in [outboxKey].
  OutboxFlushHandler? flushHandler;

  /// Called when iOS expires the background task or invokes `cancel_flush`.
  void Function()? cancelHandler;

  AppLifecycleListener? _lifecycle;
  bool _attached = false;
  bool _cancelRequested = false;

  bool get isAttached => _attached;
  bool get cancelRequested => _cancelRequested;

  /// Registers the native call handler and lifecycle observer. Idempotent.
  void attach() {
    if (_attached) return;
    _attached = true;
    _channel.setMethodCallHandler(_onNativeCall);
    _lifecycle = AppLifecycleListener(
      onPause: _onPause,
      onResume: _onResume,
    );
  }

  /// Releases the native handler and lifecycle observer.
  void detach() {
    if (!_attached) return;
    _attached = false;
    _lifecycle?.dispose();
    _lifecycle = null;
    _channel.setMethodCallHandler(null);
  }

  /// Asks iOS to schedule a `BGAppRefreshTask` (15 minute minimum hint).
  Future<bool> scheduleSync({Duration earliest = const Duration(minutes: 15)}) {
    return _invokeBool('scheduleSync', _scheduleArguments(earliest));
  }

  /// Asks iOS to schedule a `BGProcessingTask` for a heavy outbox flush.
  Future<bool> scheduleHeavyFlush({
    Duration earliest = const Duration(minutes: 15),
  }) {
    return _invokeBool('scheduleHeavyFlush', _scheduleArguments(earliest));
  }

  /// Reads the native connectivity snapshot.
  Future<NetworkState> networkState() async {
    NetworkState fallback() => const NetworkState(online: true, constrained: false);
    try {
      final Map<Object?, Object?>? raw =
          await _channel.invokeMethod<Map<Object?, Object?>>('networkState');
      if (raw != null) {
        return NetworkState(
          online: raw['online'] == true,
          constrained: raw['constrained'] == true,
          interfaceType: '${raw['interface'] ?? 'unknown'}',
        );
      }
    } on MissingPluginException {
      return fallback();
    } on PlatformException {
      return fallback();
    }
    return fallback();
  }

  void _onPause() {
    unawaited(_scheduleOnPause());
  }

  void _onResume() {
    unawaited(_flushOnResume());
  }

  Future<void> _scheduleOnPause() async {
    final bool scheduled = await scheduleSync();
    if (!scheduled) return;
    final int pending = await _pendingOutboxCount();
    if (pending > NetworkState.normalBatchSize) {
      await scheduleHeavyFlush();
    }
  }

  Future<void> _flushOnResume() async {
    final NetworkState state = await networkState();
    await _flushLocal(constrained: state.constrained);
  }

  Future<Object?> _onNativeCall(MethodCall call) async {
    final Object? rawArgs = call.arguments;
    final Map<Object?, Object?> args = rawArgs is Map
        ? rawArgs.cast<Object?, Object?>()
        : const <Object?, Object?>{};
    switch (call.method) {
      case 'flushOfflineQueue':
        return _flushLocal(constrained: args['constrained'] == true);
      case 'cancel_flush':
        _cancelRequested = true;
        cancelHandler?.call();
        return true;
      default:
        throw MissingPluginException(
          'No implementation for ${call.method} on $channelName',
        );
    }
  }

  Future<int> _flushLocal({required bool constrained}) async {
    _cancelRequested = false;
    final OutboxFlushHandler? handler = flushHandler;
    if (handler != null) return handler(constrained: constrained);
    return _pendingOutboxCount();
  }

  Future<int> _pendingOutboxCount() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString(outboxKey);
      if (raw == null || raw.isEmpty) return 0;
      final Object? decoded = jsonDecode(raw);
      if (decoded is List) return decoded.length;
    } catch (_) {
      return 0;
    }
    return 0;
  }

  Future<bool> _invokeBool(String method, Map<String, dynamic> arguments) async {
    try {
      final bool? result = await _channel.invokeMethod<bool>(method, arguments);
      return result ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Map<String, dynamic> _scheduleArguments(Duration earliest) {
    final int seconds = earliest.inSeconds < minimumScheduleSeconds
        ? minimumScheduleSeconds
        : earliest.inSeconds;
    return <String, dynamic>{'earliestSeconds': seconds};
  }
}
