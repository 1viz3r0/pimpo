import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Dart bridge to the native Android `PimpoKeepAliveService` foreground
/// service exposed by MainActivity (`com.pimpo.app/keepalive`).
class PimpoKeepAliveService {
  PimpoKeepAliveService._();

  static const MethodChannel _channel = MethodChannel('com.pimpo.app/keepalive');
  static bool _running = false;

  static bool get running => _running;

  static Future<void> start() async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod<void>('start');
      _running = true;
    } catch (_) {
      // Native service is Android-only; ignore elsewhere.
    }
  }

  static Future<void> stop() async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod<void>('stop');
    } catch (_) {}
    _running = false;
  }
}
