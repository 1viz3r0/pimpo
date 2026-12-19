import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart';

/// Local notification wrapper for Pimpo v0.7.0.
///
/// Best-effort: every plugin call is guarded so a missing notification daemon
/// (for example on a headless Linux session) can never break app startup.
class NotificationService {
  NotificationService._();

  static const String activityChannelId = 'pimpo_activity';
  static const String activityChannelName = 'Pimpo Activity';
  static const String approvalsChannelId = 'pimpo_approvals';
  static const String approvalsChannelName = 'Admin Approvals';
  static const String scanChannelId = 'pimpo_scan';
  static const String scanChannelName = 'Background Scan';
  static const int scanNotificationId = 7001;
  static const String syncChannelId = 'pimpo_sync';
  static const String syncChannelName = 'Background Sync';
  static const int syncNotificationId = 7002;

  static final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  static bool _initialized = false;
  static int _nextId = 1000;

  /// Synced from PimpoController.presenceMode: DND silences all local alerts.
  static bool dnd = false;

  static void setDnd(bool value) {
    dnd = value;
  }

  static int _id() {
    _nextId = (_nextId + 1) % 9000;
    return _nextId < 1000 ? (_nextId = 1000) : _nextId;
  }

  static Future<void> init() async {
    if (_initialized) return;
    try {
      final InitializationSettings settings = InitializationSettings(
        android: const AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: const DarwinInitializationSettings(),
        linux: const LinuxInitializationSettings(defaultActionName: 'Open'),
      );
      await _plugin.initialize(settings: settings);
      _initialized = true;
      if (!kIsWeb && Platform.isAndroid) {
        final AndroidFlutterLocalNotificationsPlugin? android =
            _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
        await android?.createNotificationChannel(
          const AndroidNotificationChannel(
            activityChannelId,
            activityChannelName,
            description: 'Messages, friend requests, radar pings, comments and reactions.',
            importance: Importance.high,
            playSound: true,
            enableVibration: true,
          ),
        );
        await android?.createNotificationChannel(
          const AndroidNotificationChannel(
            approvalsChannelId,
            approvalsChannelName,
            description: 'New pending accounts waiting for admin approval.',
            importance: Importance.max,
            playSound: true,
            enableVibration: true,
          ),
        );
        await android?.createNotificationChannel(
          const AndroidNotificationChannel(
            syncChannelId,
            syncChannelName,
            description: 'Ongoing background sync, presence heartbeat and updates.',
            importance: Importance.low,
            playSound: false,
            enableVibration: false,
            showBadge: false,
          ),
        );
        await android?.createNotificationChannel(
          const AndroidNotificationChannel(
            scanChannelId,
            scanChannelName,
            description: 'Ongoing radar background scan status.',
            importance: Importance.low,
            playSound: false,
            enableVibration: false,
            showBadge: false,
          ),
        );
      }
    } catch (_) {
      // Notifications are optional; the in-app Activity feed still works.
    }
  }

  static Future<bool> requestPermission() async {
    try {
      if (kIsWeb) return false;
      if (Platform.isAndroid) {
        final PermissionStatus status = await Permission.notification.request();
        return status.isGranted || status.isLimited;
      }
      if (Platform.isIOS) {
        final bool? granted = await _plugin
            .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
            ?.requestPermissions(alert: true, badge: true, sound: true);
        return granted ?? false;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  static NotificationDetails _details({
    required String channelId,
    required String channelName,
    String? description,
    Importance importance = Importance.high,
    Priority priority = Priority.high,
    bool playSound = true,
    bool enableVibration = true,
    bool ongoing = false,
    bool autoCancel = true,
    bool onlyAlertOnce = false,
    AndroidNotificationCategory? category,
    LinuxNotificationUrgency urgency = LinuxNotificationUrgency.normal,
  }) {
    return NotificationDetails(
      android: AndroidNotificationDetails(
        channelId,
        channelName,
        channelDescription: description,
        importance: importance,
        priority: priority,
        playSound: playSound,
        enableVibration: enableVibration,
        ongoing: ongoing,
        autoCancel: autoCancel,
        onlyAlertOnce: onlyAlertOnce,
        category: category,
        visibility: NotificationVisibility.public,
        color: const Color(0xFFF05D3B),
        icon: '@mipmap/ic_launcher',
      ),
      linux: LinuxNotificationDetails(urgency: urgency),
    );
  }

  static Future<void> showActivity({
    required String title,
    required String body,
    String? payload,
    bool highPriority = false,
  }) async {
    if (!_initialized || dnd) return;
    try {
      await _plugin.show(
        id: _id(),
        title: title,
        body: body,
        notificationDetails: _details(
          channelId: activityChannelId,
          channelName: activityChannelName,
          description: 'Messages, friend requests, radar pings, comments and reactions.',
          importance: highPriority ? Importance.max : Importance.high,
          priority: Priority.high,
          category: AndroidNotificationCategory.message,
        ),
        payload: payload,
      );
    } catch (_) {}
  }

  static Future<void> showApproval({
    required String handle,
    required String email,
    required String device,
  }) async {
    if (!_initialized || dnd) return;
    try {
      await _plugin.show(
        id: _id(),
        title: 'APPROVAL REQUIRED • @$handle',
        body: '$email${email.isEmpty ? '' : ' • '}$device • waiting for review',
        notificationDetails: _details(
          channelId: approvalsChannelId,
          channelName: approvalsChannelName,
          description: 'New pending accounts waiting for admin approval.',
          importance: Importance.max,
          priority: Priority.high,
          enableVibration: true,
          category: AndroidNotificationCategory.event,
          urgency: LinuxNotificationUrgency.critical,
        ),
        payload: 'admin_approval',
      );
    } catch (_) {}
  }

  static Future<void> showSyncActive(bool active) async {
    if (!_initialized) return;
    try {
      if (!active) {
        await _plugin.cancel(id: syncNotificationId);
        return;
      }
      await _plugin.show(
        id: syncNotificationId,
        title: 'PIMPO SYNC ACTIVE',
        body: 'Syncing messages, presence and updates in the background.',
        notificationDetails: _details(
          channelId: syncChannelId,
          channelName: syncChannelName,
          description: 'Ongoing background sync, presence heartbeat and updates.',
          importance: Importance.low,
          priority: Priority.low,
          playSound: false,
          enableVibration: false,
          ongoing: true,
          autoCancel: false,
          onlyAlertOnce: true,
          urgency: LinuxNotificationUrgency.low,
        ),
        payload: 'sync',
      );
    } catch (_) {}
  }

  static Future<void> showScanning(bool active) async {
    if (!_initialized) return;
    try {
      if (!active) {
        await _plugin.cancel(id: scanNotificationId);
        return;
      }
      if (dnd) return;
      await _plugin.show(
        id: scanNotificationId,
        title: 'SCANNING',
        body: 'Pimpo is scanning Radar in the background.',
        notificationDetails: _details(
          channelId: scanChannelId,
          channelName: scanChannelName,
          description: 'Ongoing radar background scan status.',
          importance: Importance.low,
          priority: Priority.low,
          playSound: false,
          enableVibration: false,
          ongoing: true,
          autoCancel: false,
          onlyAlertOnce: true,
          urgency: LinuxNotificationUrgency.low,
        ),
        payload: 'scanning',
      );
    } catch (_) {}
  }

  static Future<void> cancelAll() async {
    if (!_initialized) return;
    try {
      await _plugin.cancelAll();
    } catch (_) {}
  }
}
