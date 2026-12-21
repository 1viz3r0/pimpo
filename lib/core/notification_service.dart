import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart';

/// Local notification wrapper for Pimpo v0.9.5.
///
/// v2 channels use IMPORTANCE_MAX + PRIORITY_MAX with sound, vibration and
/// lights so DMs, waves, calls, radar/drops, admin pushes and updates all
/// arrive as audible heads-up notifications.
class NotificationService {
  NotificationService._();

  static const String alertsChannelId = 'pimpo_alerts_v4';
  static const String alertsChannelName = 'Pimpo Alerts';
  static const String callsChannelId = 'pimpo_calls_v4';
  static const String callsChannelName = 'Pimpo Calls';
  static const String adminChannelId = 'pimpo_admin_v4';
  static const String adminChannelName = 'Pimpo Admin';

  // Legacy constants kept for compatibility with older payload handling.
  static const String activityChannelId = alertsChannelId;
  static const String activityChannelName = alertsChannelName;
  static const String approvalsChannelId = adminChannelId;
  static const String approvalsChannelName = adminChannelName;
  static const String scanChannelId = 'pimpo_scan';
  static const String scanChannelName = 'Background Scan';
  static const int scanNotificationId = 7001;
  static const String syncChannelId = 'pimpo_sync';
  static const String syncChannelName = 'Background Sync';
  static const int syncNotificationId = 7002;

  static final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  static bool _initialized = false;
  static int _nextId = 1000;
  static void Function(String payload)? onTap;
  static String? _launchPayload;

  /// Synced from PimpoController.presenceMode: DND silences all local alerts.
  static bool dnd = false;

  static void setDnd(bool value) {
    dnd = value;
  }

  static void setOnTap(void Function(String payload)? callback) {
    onTap = callback;
  }

  /// Payload that launched the app from a notification tap, if any.
  static String? takeLaunchPayload() {
    final String? value = _launchPayload;
    _launchPayload = null;
    return value;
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
      await _plugin.initialize(
        settings: settings,
        onDidReceiveNotificationResponse: (NotificationResponse response) {
          final String payload = (response.payload ?? '').trim();
          if (payload.isEmpty) return;
          try {
            onTap?.call(payload);
          } catch (_) {}
        },
      );
      try {
        final NotificationAppLaunchDetails? launch =
            await _plugin.getNotificationAppLaunchDetails();
        if (launch?.didNotificationLaunchApp == true) {
          final String payload = (launch?.notificationResponse?.payload ?? '').trim();
          if (payload.isNotEmpty) _launchPayload = payload;
        }
      } catch (_) {}
      _initialized = true;
      await ensureChannels();
    } catch (_) {
      // Notifications are optional; the in-app Activity feed still works.
    }
  }

  /// Creates the fresh v4 noisy channels (idempotent). Called on init and on
  /// every login/engine start so Android 13-16 always has max-importance
  /// channels with sound, vibration and lights.
  static Future<void> ensureChannels() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      final AndroidFlutterLocalNotificationsPlugin? android =
          _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      if (android == null) return;
      await android.createNotificationChannel(
        const AndroidNotificationChannel(
          alertsChannelId,
          alertsChannelName,
          description: 'Direct messages, texts, waves, radar pings, drops and updates.',
          importance: Importance.max,
          playSound: true,
          enableVibration: true,
          enableLights: true,
          ledColor: Color(0xFFF43F5E),
        ),
      );
      await android.createNotificationChannel(
        const AndroidNotificationChannel(
          callsChannelId,
          callsChannelName,
          description: 'Incoming voice and video calls.',
          importance: Importance.max,
          playSound: true,
          enableVibration: true,
          enableLights: true,
          ledColor: Color(0xFF22C55E),
        ),
      );
      await android.createNotificationChannel(
        const AndroidNotificationChannel(
          adminChannelId,
          adminChannelName,
          description: 'Admin approvals, direct pushes and broadcasts.',
          importance: Importance.max,
          playSound: true,
          enableVibration: true,
          enableLights: true,
          ledColor: Color(0xFF8B5CF6),
        ),
      );
      await android.createNotificationChannel(
        const AndroidNotificationChannel(
          syncChannelId,
          syncChannelName,
          description: 'Ongoing background sync, presence heartbeat and updates.',
          importance: Importance.low,
          playSound: false,
          enableVibration: false,
          enableLights: false,
          showBadge: false,
        ),
      );
      await android.createNotificationChannel(
        const AndroidNotificationChannel(
          scanChannelId,
          scanChannelName,
          description: 'Ongoing radar background scan status.',
          importance: Importance.low,
          playSound: false,
          enableVibration: false,
          enableLights: false,
          showBadge: false,
        ),
      );
    } catch (_) {}
  }

  /// Live Android notification permission state (true when enabled).
  static Future<bool> hasPermission() async {
    try {
      if (kIsWeb) return false;
      if (Platform.isAndroid) {
        try {
          final AndroidFlutterLocalNotificationsPlugin? android =
              _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
          final bool? enabled = await android?.areNotificationsEnabled();
          if (enabled != null) return enabled;
        } catch (_) {}
        final PermissionStatus status = await Permission.notification.status;
        return status.isGranted || status.isLimited;
      }
      if (Platform.isIOS) {
        final dynamic ios = _plugin
            .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
        if (ios == null) return false;
        final dynamic perms = await ios.checkPermissions();
        return perms?.isEnabled == true;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Human-readable permission badge for System & Sync / Admin Console.
  static Future<String> permissionStatusLabel() async {
    final bool ok = await hasPermission();
    return ok ? 'Notifications: ON' : 'Notifications: OFF';
  }

  static Future<bool> requestPermission() async {
    try {
      if (kIsWeb) return false;
      if (Platform.isAndroid) {
        await ensureChannels();
        bool granted = false;
        try {
          final AndroidFlutterLocalNotificationsPlugin? android =
              _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
          granted = await android?.requestNotificationsPermission() ?? false;
        } catch (_) {}
        if (!granted) {
          try {
            final PermissionStatus status = await Permission.notification.request();
            granted = status.isGranted || status.isLimited;
          } catch (_) {}
        }
        return granted;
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
    Importance importance = Importance.max,
    Priority priority = Priority.max,
    bool playSound = true,
    bool enableVibration = true,
    bool enableLights = true,
    bool ongoing = false,
    bool autoCancel = true,
    bool onlyAlertOnce = false,
    AndroidNotificationCategory? category,
    LinuxNotificationUrgency urgency = LinuxNotificationUrgency.critical,
    bool fullScreenIntent = false,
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
        enableLights: enableLights,
        ledColor: const Color(0xFFF43F5E),
        ongoing: ongoing,
        autoCancel: autoCancel,
        onlyAlertOnce: onlyAlertOnce,
        category: category,
        fullScreenIntent: fullScreenIntent,
        visibility: NotificationVisibility.public,
        color: const Color(0xFFF05D3B),
        icon: '@mipmap/ic_launcher',
      ),
      linux: LinuxNotificationDetails(urgency: urgency),
    );
  }

  static Future<void> _showMax({
    required String title,
    required String body,
    required String channelId,
    required String channelName,
    required String description,
    required AndroidNotificationCategory category,
    String? payload,
    bool call = false,
    bool admin = false,
    bool force = false,
  }) async {
    if (!_initialized || (dnd && !force)) return;
    try {
      await _plugin.show(
        id: _id(),
        title: title,
        body: body,
        notificationDetails: _details(
          channelId: channelId,
          channelName: channelName,
          description: description,
          importance: Importance.max,
          priority: Priority.max,
          playSound: true,
          enableVibration: true,
          enableLights: true,
          category: category,
          urgency: LinuxNotificationUrgency.critical,
          fullScreenIntent: call,
        ),
        payload: payload,
      );
    } catch (_) {}
  }

  /// Audible heads-up alert for DMs/texts, waves, radar/drops and updates.
  static Future<void> showAlert({
    required String title,
    required String body,
    String? payload,
  }) =>
      _showMax(
        title: title,
        body: body,
        channelId: alertsChannelId,
        channelName: alertsChannelName,
        description: 'Direct messages, texts, waves, radar pings, drops and updates.',
        category: AndroidNotificationCategory.message,
        payload: payload,
      );

  static Future<void> showActivity({
    required String title,
    required String body,
    String? payload,
    bool highPriority = false,
  }) =>
      showAlert(title: title, body: body, payload: payload);

  static Future<void> showCall({
    required String title,
    required String body,
    String? payload,
  }) =>
      _showMax(
        title: title,
        body: body,
        channelId: callsChannelId,
        channelName: callsChannelName,
        description: 'Incoming voice and video calls.',
        category: AndroidNotificationCategory.call,
        payload: payload,
        call: true,
      );

  static Future<void> showAdmin({
    required String title,
    required String body,
    String? payload,
  }) =>
      _showMax(
        title: title,
        body: body,
        channelId: adminChannelId,
        channelName: adminChannelName,
        description: 'Admin approvals, direct pushes and broadcasts.',
        category: AndroidNotificationCategory.event,
        payload: payload,
        admin: true,
      );

  /// One-tap test alert from System & Sync Settings. Bypasses DND and always
  /// uses the fresh max-importance alerts channel so users can verify sound
  /// and the heads-up banner immediately.
  static Future<void> showTest() async {
    await ensureChannels();
    try {
      final bool ok = await hasPermission();
      if (!ok) await requestPermission();
    } catch (_) {}
    await _showMax(
      title: 'Pimpo notifications are ON',
      body: 'DMs, waves, admin notices and calls will alert you like this.',
      channelId: alertsChannelId,
      channelName: alertsChannelName,
      description: 'Direct messages, texts, waves, radar pings, drops and updates.',
      category: AndroidNotificationCategory.message,
      payload: 'test',
      force: true,
    );
  }

  static Future<void> showUpdate({
    required String title,
    required String body,
    String payload = 'update',
  }) =>
      _showMax(
        title: title,
        body: body,
        channelId: alertsChannelId,
        channelName: alertsChannelName,
        description: 'Direct messages, texts, waves, radar pings, drops and updates.',
        category: AndroidNotificationCategory.event,
        payload: payload,
      );

  static Future<void> showApproval({
    required String handle,
    required String email,
    required String device,
  }) =>
      showAdmin(
        title: 'APPROVAL REQUIRED • @$handle',
        body: '$email${email.isEmpty ? '' : ' • '}$device • waiting for review',
        payload: 'admin_approval',
      );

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
          enableLights: false,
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
          enableLights: false,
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
