import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/app_state.dart';
import '../../core/media_storage_service.dart';
import '../../core/photo_picker.dart';
import '../../core/theme.dart';
import '../../core/v8_widgets.dart';
import '../../core/widgets.dart';
import 'compliance_hub.dart';

/// Native bridge for v1.0.1 security/screen-share controls (`pimpo/native`).
///
/// `V1Native.init()` in the safety pack owns the single method-call handler.
class SecurityUxNative {
  SecurityUxNative._();

  static const MethodChannel _channel = MethodChannel('pimpo/native');

  static Future<void> setSecureScreen(bool secure) async {
    try {
      await _channel.invokeMethod<bool>(
        'setSecureScreen',
        <String, dynamic>{'enabled': secure, 'secure': secure},
      );
    } catch (_) {}
  }

  static Future<bool> startMediaProjectionService() async {
    try {
      final bool? ok = await _channel.invokeMethod<bool>('startMediaProjectionService');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> stopMediaProjectionService() async {
    try {
      await _channel.invokeMethod<bool>('stopMediaProjectionService');
    } catch (_) {}
  }

  static Future<void> bindMediaProjectionCallback(String trackId) async {
    try {
      await _channel.invokeMethod<bool>(
        'bindMediaProjectionCallback',
        <String, dynamic>{'trackId': trackId},
      );
    } catch (_) {}
  }
}

// ---------------------------------------------------------------------------
// Deterministic pure-Dart SHA-256 (no packages).
// ---------------------------------------------------------------------------

const List<int> _sha256K = <int>[
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1,
  0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
  0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
  0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
  0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
  0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
  0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
  0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
  0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];

int _rotr32(int x, int n) => ((x >>> n) | (x << (32 - n))) & 0xffffffff;

String sha256Hex(String input) {
  final List<int> message = utf8.encode(input);
  final int bitLength = message.length * 8;
  final List<int> padded = List<int>.from(message);
  padded.add(0x80);
  while (padded.length % 64 != 56) {
    padded.add(0);
  }
  for (int i = 7; i >= 0; i--) {
    padded.add((bitLength >>> (i * 8)) & 0xff);
  }
  final List<int> h = <int>[
    0x6a09e667,
    0xbb67ae85,
    0x3c6ef372,
    0xa54ff53a,
    0x510e527f,
    0x9b05688c,
    0x1f83d9ab,
    0x5be0cd19,
  ];
  final List<int> w = List<int>.filled(64, 0);
  for (int chunk = 0; chunk < padded.length; chunk += 64) {
    for (int i = 0; i < 16; i++) {
      final int o = chunk + i * 4;
      w[i] = ((padded[o] << 24) |
              (padded[o + 1] << 16) |
              (padded[o + 2] << 8) |
              padded[o + 3]) &
          0xffffffff;
    }
    for (int i = 16; i < 64; i++) {
      final int s0 = _rotr32(w[i - 15], 7) ^ _rotr32(w[i - 15], 18) ^ (w[i - 15] >>> 3);
      final int s1 = _rotr32(w[i - 2], 17) ^ _rotr32(w[i - 2], 19) ^ (w[i - 2] >>> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
    }
    int a = h[0], b = h[1], c = h[2], d = h[3];
    int e = h[4], f = h[5], g = h[6], hh = h[7];
    for (int i = 0; i < 64; i++) {
      final int s1 = _rotr32(e, 6) ^ _rotr32(e, 11) ^ _rotr32(e, 25);
      final int ch = (e & f) ^ ((~e & 0xffffffff) & g);
      final int temp1 = (hh + s1 + ch + _sha256K[i] + w[i]) & 0xffffffff;
      final int s0 = _rotr32(a, 2) ^ _rotr32(a, 13) ^ _rotr32(a, 22);
      final int maj = (a & b) ^ (a & c) ^ (b & c);
      final int temp2 = (s0 + maj) & 0xffffffff;
      hh = g;
      g = f;
      f = e;
      e = (d + temp1) & 0xffffffff;
      d = c;
      c = b;
      b = a;
      a = (temp1 + temp2) & 0xffffffff;
    }
    h[0] = (h[0] + a) & 0xffffffff;
    h[1] = (h[1] + b) & 0xffffffff;
    h[2] = (h[2] + c) & 0xffffffff;
    h[3] = (h[3] + d) & 0xffffffff;
    h[4] = (h[4] + e) & 0xffffffff;
    h[5] = (h[5] + f) & 0xffffffff;
    h[6] = (h[6] + g) & 0xffffffff;
    h[7] = (h[7] + hh) & 0xffffffff;
  }
  final StringBuffer out = StringBuffer();
  for (final int word in h) {
    out.write(word.toRadixString(16).padLeft(8, '0'));
  }
  return out.toString();
}

/// Deterministic PIN hash. Never persist the plaintext PIN.
String hashPin(String pin) => sha256Hex(pin.trim());

// ---------------------------------------------------------------------------
// Crash log
// ---------------------------------------------------------------------------

class CrashLogEntry {
  const CrashLogEntry({required this.at, required this.message, required this.stack});

  final DateTime at;
  final String message;
  final String stack;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'at': at.millisecondsSinceEpoch,
        'message': message,
        'stack': stack,
      };

  static CrashLogEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final int ms = raw['at'] is num ? (raw['at'] as num).toInt() : int.tryParse('${raw['at']}') ?? 0;
    return CrashLogEntry(
      at: DateTime.fromMillisecondsSinceEpoch(ms == 0 ? DateTime.now().millisecondsSinceEpoch : ms),
      message: (raw['message'] ?? '').toString(),
      stack: (raw['stack'] ?? '').toString(),
    );
  }
}

/// Screenshot shield, secure-screen scopes, crash log and cache controls.
class SecurityUxService extends ChangeNotifier {
  SecurityUxService._();

  static final SecurityUxService instance = SecurityUxService._();

  static const String _kScreenshotShield = 'v1_screenshot_shield';
  static const String _kCrashLog = 'v1_crash_log_entries_v1';
  static const int _maxCrashEntries = 50;

  SharedPreferences? _prefs;
  bool _bound = false;
  bool screenshotShield = false;
  final Map<String, int> _secureScopes = <String, int>{};
  final List<CrashLogEntry> _crashes = <CrashLogEntry>[];
  bool _lastSecureApplied = false;

  bool get hasSecureScopes => _secureScopes.isNotEmpty;
  bool get effectiveSecure => screenshotShield || _secureScopes.isNotEmpty;
  List<CrashLogEntry> get crashes => List<CrashLogEntry>.unmodifiable(_crashes);

  /// Native `MediaProjection.Callback.onStop()` forwarded from `V1Native`.
  void onNativeMediaProjectionStopped() {
    notifyListeners();
  }

  Future<void> bind(PimpoController controller) async {
    _prefs = controller.prefs;
    if (_bound) {
      await _applySecureScreen(force: true);
      return;
    }
    _bound = true;
    screenshotShield = _prefs?.getBool(_kScreenshotShield) ?? false;
    _loadCrashes();
    await _applySecureScreen(force: true);
  }

  void _loadCrashes() {
    _crashes.clear();
    final String? raw = _prefs?.getString(_kCrashLog);
    if (raw == null || raw.trim().isEmpty) return;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is List) {
        for (final Object? item in decoded) {
          final CrashLogEntry? entry = CrashLogEntry.fromJson(item);
          if (entry != null) _crashes.add(entry);
        }
      }
    } catch (_) {}
    if (_crashes.length > _maxCrashEntries) {
      _crashes.removeRange(0, _crashes.length - _maxCrashEntries);
    }
  }

  Future<void> setScreenshotShield(bool enabled) async {
    if (screenshotShield == enabled) return;
    screenshotShield = enabled;
    await _prefs?.setBool(_kScreenshotShield, enabled);
    await _applySecureScreen();
    notifyListeners();
  }

  Future<void> pushSecureScope(String scope) async {
    final String key = scope.trim().isEmpty ? 'secure' : scope.trim();
    _secureScopes[key] = (_secureScopes[key] ?? 0) + 1;
    await _applySecureScreen();
  }

  Future<void> popSecureScope(String scope) async {
    final String key = scope.trim().isEmpty ? 'secure' : scope.trim();
    final int next = (_secureScopes[key] ?? 0) - 1;
    if (next <= 0) {
      _secureScopes.remove(key);
    } else {
      _secureScopes[key] = next;
    }
    await _applySecureScreen();
  }

  Future<void> _applySecureScreen({bool force = false}) async {
    final bool next = effectiveSecure;
    if (!force && next == _lastSecureApplied) return;
    _lastSecureApplied = next;
    await SecurityUxNative.setSecureScreen(next);
  }

  Future<void> recordCrash(Object error, StackTrace stack) async {
    final CrashLogEntry entry = CrashLogEntry(
      at: DateTime.now(),
      message: error.toString(),
      stack: stack.toString(),
    );
    _crashes.insert(0, entry);
    if (_crashes.length > _maxCrashEntries) {
      _crashes.removeRange(_maxCrashEntries, _crashes.length);
    }
    try {
      final String raw = jsonEncode(_crashes.map((CrashLogEntry e) => e.toJson()).toList(growable: false));
      final SharedPreferences? p = _prefs;
      if (p != null) {
        await p.setString(_kCrashLog, raw);
      } else {
        final SharedPreferences fallback = await SharedPreferences.getInstance();
        _prefs = fallback;
        await fallback.setString(_kCrashLog, raw);
      }
    } catch (_) {}
    notifyListeners();
  }

  Future<void> clearCrashLog() async {
    _crashes.clear();
    await _prefs?.remove(_kCrashLog);
    notifyListeners();
  }

  Future<bool> clearLocalCache() async {
    return MediaStorageService.clearLocalCache();
  }
}

// ---------------------------------------------------------------------------
// View-Once photo
// ---------------------------------------------------------------------------

bool isViewOnceViewed(CircleMessage message) {
  final Map<String, dynamic>? meta = message.metaJson;
  if (meta == null) return false;
  final Object? value = meta['viewed'];
  return value == true || value.toString().toLowerCase() == 'true';
}

Future<void> showViewOncePhotoViewer(
  BuildContext context,
  PimpoController controller,
  CircleMessage message,
) async {
  if (isViewOnceViewed(message)) {
    showPimpoToast(context, 'This view-once photo has already been opened.', coral: true);
    return;
  }
  await SecurityUxService.instance.pushSecureScope('view_once');
  try {
    if (!context.mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (BuildContext routeContext) => _ViewOnceViewer(
          message: message,
        ),
      ),
    );
  } finally {
    await SecurityUxService.instance.popSecureScope('view_once');
    await controller.markViewOnceViewed(message.id);
  }
}

class _ViewOnceViewer extends StatefulWidget {
  const _ViewOnceViewer({required this.message});

  final CircleMessage message;

  @override
  State<_ViewOnceViewer> createState() => _ViewOnceViewerState();
}

class _ViewOnceViewerState extends State<_ViewOnceViewer> {
  @override
  Widget build(BuildContext context) {
    final CircleMessage message = widget.message;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(
          'VIEW ONCE',
          style: context.pMono(size: 11, weight: FontWeight.w900, color: Colors.white),
        ),
        actions: <Widget>[
          IconButton(
            icon: const Icon(Icons.close_rounded),
            tooltip: 'Close',
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: InteractiveViewer(
            minScale: 1,
            maxScale: 4,
            child: buildPimpoPhoto(
                  photoBase64: message.photoBase64,
                  imageUrl: message.imageUrl,
                  mediaUrl: message.mediaUrl,
                  cacheId: message.id,
                ) ??
                const Icon(Icons.broken_image_rounded, color: Colors.white54, size: 48),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Privacy & Safety Hub
// ---------------------------------------------------------------------------

Future<void> showPrivacySafetyHub(
  BuildContext context,
  PimpoController controller, {
  Future<void> Function()? onAppLock,
  Future<void> Function()? onLocationPrecision,
}) async {
  final SecurityUxService security = SecurityUxService.instance;
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) {
      return SafeArea(
        top: false,
        child: ListenableBuilder(
          listenable: security,
          builder: (BuildContext context, Widget? _) {
            return Container(
              margin: const EdgeInsets.all(12),
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.82),
              decoration: sheetContext.pZineCard(radius: 10),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        const Icon(Icons.privacy_tip_rounded, size: 18, color: PimpoColors.cobalt),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            'PRIVACY & SAFETY HUB',
                            style: sheetContext.pMono(size: 11, weight: FontWeight.w900),
                          ),
                        ),
                        PimpoIconButton(
                          icon: Icons.close_rounded,
                          size: 28,
                          onTap: () => Navigator.of(sheetContext).pop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Lock down your account, screen, location and local data.',
                      style: sheetContext.pStyle(size: 10.5, color: sheetContext.pMuted),
                    ),
                    const SizedBox(height: 10),
                    _HubTile(
                      icon: Icons.fingerprint_rounded,
                      title: 'Biometric Lock',
                      subtitle: 'Require biometrics or a 4-digit PIN to open Pimpo.',
                      trailing: const Icon(Icons.chevron_right_rounded, size: 18),
                      onTap: () async {
                        Navigator.of(sheetContext).pop();
                        if (onAppLock != null) await onAppLock();
                      },
                    ),
                    _HubTile(
                      icon: Icons.screenshot_rounded,
                      title: 'Screenshot Shield',
                      subtitle: 'Block screenshots and screen recording app-wide.',
                      trailing: Switch(
                        value: security.screenshotShield,
                        activeThumbColor: PimpoColors.cobalt,
                        onChanged: (bool value) => unawaited(security.setScreenshotShield(value)),
                      ),
                      onTap: () => unawaited(security.setScreenshotShield(!security.screenshotShield)),
                    ),
                    _HubTile(
                      icon: Icons.my_location_rounded,
                      title: 'Location Precision',
                      subtitle: 'Exact, fuzzy (~1 km) or hidden on Radar.',
                      trailing: const Icon(Icons.chevron_right_rounded, size: 18),
                      onTap: () async {
                        Navigator.of(sheetContext).pop();
                        if (onLocationPrecision != null) await onLocationPrecision();
                      },
                    ),
                    _HubTile(
                      icon: Icons.block_rounded,
                      title: 'Blocked Users',
                      subtitle: 'Manage neighbours hidden from Radar, Chats, Waves and Stories.',
                      trailing: const Icon(Icons.chevron_right_rounded, size: 18),
                      onTap: () {
                        Navigator.of(sheetContext).pop();
                        unawaited(showBlockedUsersSheet(context, controller));
                      },
                    ),
                    _HubTile(
                      icon: Icons.cleaning_services_rounded,
                      title: 'Clear Local Cache',
                      subtitle: 'Remove cached photos, voice notes and local feed snapshots.',
                      trailing: const Icon(Icons.chevron_right_rounded, size: 18),
                      onTap: () async {
                        final bool ok = await security.clearLocalCache();
                        if (!sheetContext.mounted) return;
                        showPimpoToast(
                          sheetContext,
                          ok ? 'Local cache cleared.' : 'Could not clear local cache.',
                          coral: !ok,
                        );
                      },
                    ),
                    _HubTile(
                      icon: Icons.bug_report_rounded,
                      title: 'Local Crash Log',
                      subtitle: '${security.crashes.length} stored entries (last 50).',
                      trailing: const Icon(Icons.chevron_right_rounded, size: 18),
                      onTap: () {
                        Navigator.of(sheetContext).pop();
                        unawaited(showCrashLogSheet(context));
                      },
                    ),
                    _HubTile(
                      icon: Icons.delete_forever_rounded,
                      title: 'Delete My Account & Data',
                      subtitle: 'Two-step confirmation · wipes account, preferences and pimpo_cache.',
                      trailing: const Icon(Icons.chevron_right_rounded, size: 18),
                      onTap: () {
                        Navigator.of(sheetContext).pop();
                        unawaited(showDeleteAccountFlow(context, controller));
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      );
    },
  );
}

class _HubTile extends StatelessWidget {
  const _HubTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 9, 8, 9),
          decoration: BoxDecoration(
            color: context.pField,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: context.pLine),
          ),
          child: Row(
            children: <Widget>[
              Icon(icon, size: 19, color: PimpoColors.cobalt),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(title, style: context.pStyle(size: 12, weight: FontWeight.w800)),
                    Text(
                      subtitle,
                      style: context.pStyle(size: 10, color: context.pMuted, height: 1.25),
                    ),
                  ],
                ),
              ),
              if (trailing != null) ...<Widget>[const SizedBox(width: 6), trailing!],
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showBlockedUsersSheet(BuildContext context, PimpoController controller) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) {
      return SafeArea(
        top: false,
        child: ListenableBuilder(
          listenable: controller,
          builder: (BuildContext context, Widget? _) {
            final List<UserProfile> blocked = controller.blockedProfiles;
            return Container(
              margin: const EdgeInsets.all(12),
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.75),
              decoration: sheetContext.pZineCard(radius: 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const Icon(Icons.block_rounded, size: 18, color: PimpoColors.vermilion),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          'BLOCKED USERS',
                          style: sheetContext.pMono(size: 11, weight: FontWeight.w900),
                        ),
                      ),
                      PimpoIconButton(
                        icon: Icons.close_rounded,
                        size: 28,
                        onTap: () => Navigator.of(sheetContext).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (blocked.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: sheetContext.pField,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: sheetContext.pLine),
                      ),
                      child: Text(
                        'No blocked users. Open any profile and tap Block to hide them from Radar, Chats, Waves and Stories.',
                        style: sheetContext.pStyle(size: 11, color: sheetContext.pMuted, height: 1.35),
                      ),
                    )
                  else
                    Flexible(
                      child: ListView(
                        shrinkWrap: true,
                        children: <Widget>[
                          for (final UserProfile p in blocked)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 7),
                              child: Container(
                                padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
                                decoration: BoxDecoration(
                                  color: sheetContext.pField,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: sheetContext.pLine),
                                ),
                                child: Row(
                                  children: <Widget>[
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: <Widget>[
                                          Text(
                                            p.displayName.trim().isEmpty ? 'Neighbour' : p.displayName,
                                            style: sheetContext.pStyle(size: 12, weight: FontWeight.w800),
                                          ),
                                          Text(
                                            p.handle.trim().isEmpty ? p.id : '@${p.handle}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: sheetContext.pMono(size: 9.5, color: sheetContext.pMuted),
                                          ),
                                        ],
                                      ),
                                    ),
                                    V8PillButton(
                                      label: 'Unblock',
                                      icon: Icons.lock_open_rounded,
                                      color: PimpoColors.cobalt,
                                      height: 28,
                                      fontSize: 9,
                                      onTap: () => unawaited(controller.toggleBlocked(p.id)),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      );
    },
  );
}

Future<void> showCrashLogSheet(BuildContext context) async {
  final SecurityUxService security = SecurityUxService.instance;
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) {
      return SafeArea(
        top: false,
        child: ListenableBuilder(
          listenable: security,
          builder: (BuildContext context, Widget? _) {
            final List<CrashLogEntry> entries = security.crashes;
            return Container(
              margin: const EdgeInsets.all(12),
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.78),
              decoration: sheetContext.pZineCard(radius: 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const Icon(Icons.bug_report_rounded, size: 18, color: PimpoColors.vermilion),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          'LOCAL CRASH LOG',
                          style: sheetContext.pMono(size: 11, weight: FontWeight.w900),
                        ),
                      ),
                      if (entries.isNotEmpty)
                        TextButton(
                          onPressed: () => unawaited(security.clearCrashLog()),
                          child: const Text('Clear'),
                        ),
                      PimpoIconButton(
                        icon: Icons.close_rounded,
                        size: 28,
                        onTap: () => Navigator.of(sheetContext).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (entries.isEmpty)
                    Text(
                      'No crashes recorded. Unhandled errors will appear here (last 50).',
                      style: sheetContext.pStyle(size: 11, color: sheetContext.pMuted),
                    )
                  else
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: entries.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 6),
                        itemBuilder: (BuildContext context, int index) {
                          final CrashLogEntry entry = entries[index];
                          return Container(
                            padding: const EdgeInsets.all(9),
                            decoration: BoxDecoration(
                              color: sheetContext.pField,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: sheetContext.pLine),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  '${entry.at.toLocal()}',
                                  style: sheetContext.pMono(size: 8.5, color: sheetContext.pMuted),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  entry.message,
                                  maxLines: 4,
                                  overflow: TextOverflow.ellipsis,
                                  style: sheetContext.pStyle(size: 10.5, weight: FontWeight.w700),
                                ),
                                if (entry.stack.trim().isNotEmpty) ...<Widget>[
                                  const SizedBox(height: 3),
                                  Text(
                                    entry.stack.trim(),
                                    maxLines: 5,
                                    overflow: TextOverflow.ellipsis,
                                    style: sheetContext.pMono(size: 8.5, color: sheetContext.pMuted),
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      );
    },
  );
}
