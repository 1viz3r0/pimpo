import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/app_state.dart';
import '../../core/music_player_service.dart';
import '../../core/notification_service.dart';
import '../../core/supabase_service.dart';
import '../../core/theme.dart';
import '../../core/v8_widgets.dart';
import '../../core/widgets.dart';
import 'motion_kit.dart';
import 'security_ux_pack.dart';

/// Native bridge for Pimpo v1.0.0 (`pimpo/native`).
class V1Native {
  V1Native._();

  static const MethodChannel _channel = MethodChannel('pimpo/native');
  static bool _bound = false;
  static void Function()? onDeviceShake;

  static Future<void> init() async {
    if (_bound) return;
    _bound = true;
    try {
      _channel.setMethodCallHandler((MethodCall call) async {
        if (call.method == 'onDeviceShake') {
          try {
            onDeviceShake?.call();
          } catch (_) {}
        } else if (call.method == 'onMediaProjectionStopped') {
          try {
            SecurityUxService.instance.onNativeMediaProjectionStopped();
          } catch (_) {}
        }
        return null;
      });
    } catch (_) {}
  }

  static Future<bool> authenticateBiometric() async {
    try {
      final bool? ok = await _channel.invokeMethod<bool>('authenticateBiometric');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> setKeepScreenOn(bool value) async {
    try {
      await _channel.invokeMethod<bool>('setKeepScreenOn', <String, dynamic>{'enabled': value});
    } catch (_) {}
  }

  static Future<void> startShakeListener() async {
    try {
      await _channel.invokeMethod<bool>('startShakeListener');
    } catch (_) {}
  }

  static Future<void> stopShakeListener() async {
    try {
      await _channel.invokeMethod<bool>('stopShakeListener');
    } catch (_) {}
  }

  static Future<void> updateHomeWidget({
    required String title,
    required String subtitle,
    required String status,
  }) async {
    try {
      await _channel.invokeMethod<bool>('updateHomeWidget', <String, dynamic>{
        'title': title,
        'subtitle': subtitle,
        'status': status,
      });
    } catch (_) {}
  }

  static Future<void> setScreenSharing(bool sharing) async {
    try {
      await _channel.invokeMethod<bool>('setScreenSharing', <String, dynamic>{'sharing': sharing});
    } catch (_) {}
  }
}

/// App lock, hidden chats, fuzzy location, ghosting, nearby alerts and widget sync.
class V1SafetyService extends ChangeNotifier {
  V1SafetyService._();

  static final V1SafetyService instance = V1SafetyService._();

  static const String _kAppLock = 'v1_app_lock_enabled';
  static const String _kLegacyPin = 'v1_app_lock_pin';
  static const String _kPinHash = 'v1_app_lock_pin_hash';
  static const String _kHidden = 'v1_hidden_chats';
  static const String _kPrecision = 'v1_location_precision';
  static const String _kNearbyCooldown = 'v1_nearby_cooldowns';

  PimpoController? _controller;
  SharedPreferences? _prefs;
  bool _bound = false;

  bool appLockEnabled = false;
  String pin = '';
  bool _unlocked = true;
  String locationPrecision = 'exact';
  final Set<String> _hiddenChats = <String>{};
  final Map<String, DateTime> _nearbyCooldown = <String, DateTime>{};
  Timer? _widgetDebounce;
  String _lastWidgetPayload = '';

  PimpoController? get controller => _controller;
  bool get locked => appLockEnabled && !_unlocked;
  List<String> get ghostedIds => List<String>.unmodifiable(_controller?.myProfile?.ghostedIds ?? const <String>[]);
  Set<String> get hiddenChats => <String>{
        ..._hiddenChats,
        ...?_controller?.myProfile?.hiddenChatIds,
      };

  bool isChatHidden(String id) => hiddenChats.contains(id);

  Future<void> bind(PimpoController c) async {
    if (_bound && identical(_controller, c)) return;
    if (_bound && _controller != null) _controller!.removeListener(_onController);
    _controller = c;
    _prefs = c.prefs;
    _bound = true;
    await V1Native.init();
    await _load();
    c.addListener(_onController);
    try {
      MusicPlayerService.instance.addListener(_onMusicChanged);
    } catch (_) {}
    _unlocked = !appLockEnabled;
    notifyListeners();
    _scheduleWidgetSync(immediate: true);
  }

  Future<void> _load() async {
    final SharedPreferences? p = _prefs;
    if (p == null) return;
    appLockEnabled = p.getBool(_kAppLock) ?? false;
    final String storedHash = (p.getString(_kPinHash) ?? '').trim();
    final String legacyPlain = (p.getString(_kLegacyPin) ?? '').trim();
    if (storedHash.isNotEmpty) {
      pin = storedHash;
      if (legacyPlain.isNotEmpty) await p.remove(_kLegacyPin);
    } else if (legacyPlain.isNotEmpty) {
      pin = hashPin(legacyPlain);
      await p.setString(_kPinHash, pin);
      await p.remove(_kLegacyPin);
    } else {
      pin = '';
    }
    _hiddenChats
      ..clear()
      ..addAll(p.getStringList(_kHidden) ?? const <String>[]);
    final String? localPrecision = p.getString(_kPrecision);
    final String profilePrecision = _controller?.myProfile?.locationPrecision ?? 'exact';
    locationPrecision = _normalizePrecision(localPrecision ?? profilePrecision);
    _hiddenChats.addAll(_controller?.myProfile?.hiddenChatIds ?? const <String>[]);
    _nearbyCooldown.clear();
    final String rawCooldown = p.getString(_kNearbyCooldown) ?? '';
    if (rawCooldown.isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(rawCooldown);
        if (decoded is Map) {
          decoded.forEach((Object? key, Object? value) {
            final DateTime? at = DateTime.tryParse(value?.toString() ?? '');
            if (key != null && at != null) _nearbyCooldown[key.toString()] = at;
          });
        }
      } catch (_) {}
    }
  }

  static String _normalizePrecision(Object? raw) {
    final String value = (raw ?? '').toString().trim().toLowerCase();
    if (value == 'fuzzy' || value == 'hidden') return value;
    return 'exact';
  }

  String get locationPrecisionLabel {
    if (locationPrecision == 'fuzzy') return 'Fuzzy ~1km';
    if (locationPrecision == 'hidden') return 'Hidden';
    return 'Exact';
  }

  void _onController() {
    final PimpoController? c = _controller;
    if (c == null) return;
    final UserProfile? own = c.myProfile;
    if (own != null) {
      final String nextHidden = own.hiddenChatIds.join(',');
      final String prevHidden = _hiddenChats.join(',');
      if (nextHidden.isNotEmpty && nextHidden != prevHidden) {
        _hiddenChats
          ..clear()
          ..addAll(own.hiddenChatIds);
      }
      if (own.locationPrecision != 'exact' && own.locationPrecision != locationPrecision) {
        final bool hasLocal = _prefs?.containsKey(_kPrecision) ?? false;
        if (!hasLocal) locationPrecision = _normalizePrecision(own.locationPrecision);
      }
    }
    _scheduleWidgetSync();
  }

  void _onMusicChanged() => _scheduleWidgetSync();

  void onLifecycle(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      if (appLockEnabled && _unlocked) {
        _unlocked = false;
        notifyListeners();
      }
    }
  }

  Future<bool> authenticateBiometric() async {
    if (!appLockEnabled) {
      _unlocked = true;
      return true;
    }
    final bool ok = await V1Native.authenticateBiometric();
    if (ok) {
      _unlocked = true;
      notifyListeners();
    }
    return ok;
  }

  bool verifyPin(String value) {
    final String clean = value.replaceAll(RegExp(r'[^0-9]'), '');
    if (pin.isEmpty || clean.isEmpty) return false;
    return hashPin(clean) == pin;
  }

  bool unlockWithPin(String value) {
    if (verifyPin(value)) {
      _unlocked = true;
      notifyListeners();
      return true;
    }
    return false;
  }

  void markUnlocked() {
    if (!_unlocked) {
      _unlocked = true;
      notifyListeners();
    }
  }

  Future<void> enableAppLock(String newPin) async {
    pin = hashPin(newPin);
    appLockEnabled = true;
    _unlocked = true;
    await _prefs?.setString(_kPinHash, pin);
    await _prefs?.remove(_kLegacyPin);
    await _prefs?.setBool(_kAppLock, true);
    notifyListeners();
  }

  Future<void> disableAppLock() async {
    appLockEnabled = false;
    _unlocked = true;
    await _prefs?.setBool(_kAppLock, false);
    notifyListeners();
  }

  Future<void> setPin(String newPin) async {
    pin = hashPin(newPin);
    await _prefs?.setString(_kPinHash, pin);
    await _prefs?.remove(_kLegacyPin);
    notifyListeners();
  }

  void lockNow() {
    if (!appLockEnabled) return;
    _unlocked = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _widgetDebounce?.cancel();
    _widgetDebounce = null;
    try {
      MusicPlayerService.instance.removeListener(_onMusicChanged);
    } catch (_) {}
    final PimpoController? c = _controller;
    if (c != null) c.removeListener(_onController);
    super.dispose();
  }

  Future<void> toggleHiddenChat(String threadId) async {
    final Set<String> next = hiddenChats;
    if (!next.add(threadId)) next.remove(threadId);
    _hiddenChats
      ..clear()
      ..addAll(next);
    await _prefs?.setStringList(_kHidden, next.toList());
    final PimpoController? c = _controller;
    if (c != null) {
      await c.updateOwnV1ProfileFields(<String, dynamic>{'hidden_chat_ids': next.toList()});
    }
    notifyListeners();
  }

  Future<void> setLocationPrecision(String value) async {
    final String next = _normalizePrecision(value);
    locationPrecision = next;
    await _prefs?.setString(_kPrecision, next);
    final PimpoController? c = _controller;
    if (c != null) {
      await c.updateOwnV1ProfileFields(<String, dynamic>{'location_precision': next});
      await c.applyV1LocationPrecision();
    }
    notifyListeners();
  }

  Future<bool> toggleGhost(String friendId) async {
    final PimpoController? c = _controller;
    if (c == null || friendId.trim().isEmpty) return false;
    final List<String> next = List<String>.from(ghostedIds);
    final bool added = next.remove(friendId);
    if (!added) next.add(friendId);
    await c.updateOwnV1ProfileFields(<String, dynamic>{'ghosted_ids': next});
    notifyListeners();
    return !added;
  }

  bool isGhosted(String friendId) => ghostedIds.contains(friendId);

  Future<void> onLocationSynced(PimpoController c) async {
    final DateTime now = DateTime.now();
    bool changedCooldown = false;
    for (final UserProfile friend in c.friends) {
      if (friend.locationPrecision == 'hidden') continue;
      if (friend.ghostedIds.contains(c.selfId)) continue;
      if (ghostedIds.contains(friend.id)) continue;
      final double? meters = c.distanceMetersTo(friend);
      if (meters == null || meters <= 0 || meters >= 500) continue;
      final DateTime? last = _nearbyCooldown[friend.id];
      if (last != null && now.difference(last) < const Duration(minutes: 30)) continue;
      _nearbyCooldown[friend.id] = now;
      changedCooldown = true;
      final String name = friend.displayName.trim().isEmpty ? 'A friend' : friend.displayName.trim();
      await NotificationService.showAlert(
        title: '$name is nearby',
        body: '$name is nearby (~${meters.round()}m)',
        payload: 'radar',
      );
    }
    if (changedCooldown) {
      final Map<String, String> raw = _nearbyCooldown.map(
        (String key, DateTime value) => MapEntry<String, String>(key, value.toIso8601String()),
      );
      await _prefs?.setString(_kNearbyCooldown, jsonEncode(raw));
    }
  }

  void _scheduleWidgetSync({bool immediate = false}) {
    if (immediate) {
      unawaited(syncHomeWidget());
      return;
    }
    _widgetDebounce?.cancel();
    _widgetDebounce = Timer(const Duration(milliseconds: 900), () => unawaited(syncHomeWidget()));
  }

  Future<void> syncHomeWidget() async {
    final PimpoController? c = _controller;
    if (c == null) return;
    String subtitle = '';
    final MusicTrack? current = MusicPlayerService.instance.current;
    if (current != null && MusicPlayerService.instance.playing) {
      subtitle = 'Now playing: ${current.title} · ${current.artist}';
    } else if (c.activeVibeNotes.isNotEmpty) {
      subtitle = c.activeVibeNotes.first.text;
    } else if (c.activeHangoutDrops.isNotEmpty) {
      subtitle = 'Hangout: ${c.activeHangoutDrops.first.title}';
    } else {
      subtitle = 'Tap to open Pimpo';
    }
    final int online = c.profiles.values.where((UserProfile p) => p.id != c.selfId && p.realOnline).length;
    final String status = '${c.isLoggedIn ? 'ONLINE' : 'LOCAL'} · $online nearby · ${c.friends.length} friends';
    final String payload = '$subtitle|$status';
    if (payload == _lastWidgetPayload) return;
    _lastWidgetPayload = payload;
    await V1Native.updateHomeWidget(title: 'Pimpo', subtitle: subtitle, status: status);
  }
}

/// Unlock prompt used by hidden chats and settings.
Future<bool> requireV1Auth(BuildContext context) async {
  final V1SafetyService svc = V1SafetyService.instance;
  if (await V1Native.authenticateBiometric()) {
    if (svc.appLockEnabled) svc.markUnlocked();
    return true;
  }
  if (!context.mounted) return false;
  final TextEditingController pinCtrl = TextEditingController();
  String? error;
  bool settingPin = svc.pin.isEmpty;
  final bool? ok = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) {
      return StatefulBuilder(builder: (BuildContext context, StateSetter setDialogState) {
        return AlertDialog(
          backgroundColor: context.pCard,
          title: Text(settingPin ? 'Set a 4-digit PIN' : 'Enter your PIN'),
          content: TextField(
            controller: pinCtrl,
            autofocus: true,
            keyboardType: TextInputType.number,
            obscureText: true,
            maxLength: 4,
            inputFormatters: <TextInputFormatter>[FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(hintText: '4 digits', errorText: error, counterText: ''),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final String value = pinCtrl.text.trim();
                if (value.length != 4) {
                  setDialogState(() => error = 'Enter exactly 4 digits.');
                  return;
                }
                if (settingPin) {
                  await svc.setPin(value);
                  if (svc.appLockEnabled) svc.unlockWithPin(value);
                  if (dialogContext.mounted) Navigator.of(dialogContext).pop(true);
                } else if (svc.verifyPin(value)) {
                  if (svc.appLockEnabled) svc.unlockWithPin(value);
                  if (dialogContext.mounted) Navigator.of(dialogContext).pop(true);
                } else {
                  setDialogState(() => error = 'Incorrect PIN.');
                }
              },
              child: Text(settingPin ? 'Save PIN' : 'Unlock'),
            ),
          ],
        );
      });
    },
  );
  pinCtrl.dispose();
  return ok ?? false;
}

/// Full-screen lock gate used in MaterialApp.builder.
class V1AppLockGate extends StatefulWidget {
  const V1AppLockGate({super.key, required this.child});

  final Widget child;

  @override
  State<V1AppLockGate> createState() => _V1AppLockGateState();
}

class _V1AppLockGateState extends State<V1AppLockGate> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    V1SafetyService.instance.onLifecycle(state);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: V1SafetyService.instance,
      builder: (BuildContext context, Widget? _) {
        final bool locked = V1SafetyService.instance.locked;
        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            widget.child,
            if (locked) Positioned.fill(child: _V1LockScreen(key: const ValueKey<String>('v1-lock'))),
          ],
        );
      },
    );
  }
}

class _V1LockScreen extends StatefulWidget {
  const _V1LockScreen({super.key});

  @override
  State<_V1LockScreen> createState() => _V1LockScreenState();
}

class _V1LockScreenState extends State<_V1LockScreen> {
  final TextEditingController _pin = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _bio());
  }

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _bio() async {
    if (_busy || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final bool ok = await V1SafetyService.instance.authenticateBiometric();
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!ok) _error = 'Use biometrics or enter your 4-digit PIN.';
    });
  }

  void _submitPin() {
    final String value = _pin.text.trim();
    if (value.length != 4) {
      setState(() => _error = 'Enter exactly 4 digits.');
      return;
    }
    if (!V1SafetyService.instance.unlockWithPin(value)) {
      setState(() => _error = 'Incorrect PIN.');
      _pin.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final Color bg = context.pBg;
    final Color card = context.pCard;
    return Material(
      color: bg,
      child: SafeArea(
        child: Center(
          child: Container(
            margin: const EdgeInsets.all(22),
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
            decoration: context.pZineCard(radius: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 62,
                  height: 62,
                  decoration: BoxDecoration(
                    color: card,
                    shape: BoxShape.circle,
                    border: Border.all(color: PimpoColors.cobalt, width: 2),
                  ),
                  child: const Icon(Icons.fingerprint_rounded, size: 34, color: PimpoColors.cobalt),
                ),
                const SizedBox(height: 14),
                Text('PIMPO LOCKED', style: context.pMono(size: 14, weight: FontWeight.w900, letterSpacing: 1.1)),
                const SizedBox(height: 6),
                Text(
                  'Unlock with biometrics or your 4-digit PIN.',
                  textAlign: TextAlign.center,
                  style: context.pStyle(size: 11.5, color: context.pMuted, height: 1.35),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _pin,
                  keyboardType: TextInputType.number,
                  obscureText: true,
                  maxLength: 4,
                  inputFormatters: <TextInputFormatter>[FilteringTextInputFormatter.digitsOnly],
                  textAlign: TextAlign.center,
                  style: context.pMono(size: 20, weight: FontWeight.w900, letterSpacing: 5),
                  onSubmitted: (_) => _submitPin(),
                  decoration: const InputDecoration(hintText: '••••', counterText: ''),
                ),
                if (_error != null) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(_error!, textAlign: TextAlign.center, style: context.pMono(size: 9.5, color: PimpoColors.vermilion)),
                ],
                const SizedBox(height: 14),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: V8PillButton(
                        label: _busy ? 'Waiting…' : 'Biometric',
                        icon: Icons.fingerprint_rounded,
                        color: PimpoColors.cobalt,
                        height: 38,
                        fontSize: 10.5,
                        expand: true,
                        onTap: _busy ? null : _bio,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: V8PillButton(
                        label: 'Unlock',
                        icon: Icons.lock_open_rounded,
                        color: PimpoColors.cobalt,
                        filled: true,
                        height: 38,
                        fontSize: 10.5,
                        expand: true,
                        onTap: _submitPin,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showV1AppLockDialog(BuildContext context, {bool? enable}) async {
  final V1SafetyService svc = V1SafetyService.instance;
  final TextEditingController ctrl = TextEditingController();
  String? error;
  final bool turningOn = enable ?? !svc.appLockEnabled;
  final bool? ok = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) {
      return StatefulBuilder(builder: (BuildContext context, StateSetter setDialogState) {
        return AlertDialog(
          backgroundColor: context.pCard,
          title: Text(turningOn ? 'Turn on App Lock' : 'App Lock settings'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                turningOn
                    ? 'Pimpo will ask for biometrics or this PIN when opened or resumed.'
                    : 'App Lock is ON. Enter a new 4-digit PIN to change it, or turn it off below.',
                style: context.pStyle(size: 11.5, color: context.pMuted, height: 1.35),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: ctrl,
                keyboardType: TextInputType.number,
                obscureText: true,
                maxLength: 4,
                inputFormatters: <TextInputFormatter>[FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: turningOn ? 'Choose 4-digit PIN' : 'New 4-digit PIN (optional)',
                  errorText: error,
                  counterText: '',
                ),
              ),
            ],
          ),
          actions: <Widget>[
            if (!turningOn)
              TextButton(
                onPressed: () async {
                  await svc.disableAppLock();
                  if (dialogContext.mounted) Navigator.of(dialogContext).pop(true);
                },
                child: const Text('Turn Off', style: TextStyle(color: PimpoColors.vermilion)),
              ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final String value = ctrl.text.trim();
                if (value.isEmpty && !turningOn) {
                  Navigator.of(dialogContext).pop(false);
                  return;
                }
                if (value.length != 4) {
                  setDialogState(() => error = 'PIN must be exactly 4 digits.');
                  return;
                }
                if (turningOn) {
                  await svc.enableAppLock(value);
                } else {
                  await svc.setPin(value);
                }
                if (dialogContext.mounted) Navigator.of(dialogContext).pop(true);
              },
              child: Text(turningOn ? 'Enable Lock' : 'Save PIN'),
            ),
          ],
        );
      });
    },
  );
  ctrl.dispose();
  if (ok == true && context.mounted) {
    showPimpoToast(context, turningOn ? 'App Lock enabled.' : 'App Lock updated.');
  }
}

Future<void> showLocationPrecisionSheet(BuildContext context, PimpoController controller) async {
  final V1SafetyService svc = V1SafetyService.instance;
  const List<(String, String, String, IconData)> options = <(String, String, String, IconData)>[
    ('exact', 'Exact', 'Share precise GPS with Radar.', Icons.my_location_rounded),
    ('fuzzy', 'Fuzzy ~1km', 'Round coordinates to 2 decimals (~1.1 km).', Icons.blur_on_rounded),
    ('hidden', 'Hidden', 'Stop sharing your location on Radar.', Icons.visibility_off_rounded),
  ];
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (BuildContext sheetContext) {
      return SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.all(12),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
          decoration: sheetContext.pZineCard(radius: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const Icon(Icons.privacy_tip_rounded, size: 18, color: PimpoColors.cobalt),
                  const SizedBox(width: 7),
                  Text('LOCATION PRECISION', style: sheetContext.pMono(size: 11, weight: FontWeight.w900)),
                ],
              ),
              const SizedBox(height: 10),
              for (final (String value, String label, String desc, IconData icon) in options)
                Padding(
                  padding: const EdgeInsets.only(bottom: 7),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () async {
                      Navigator.of(sheetContext).pop();
                      await svc.setLocationPrecision(value);
                      if (context.mounted) {
                        showPimpoToast(context, 'Location precision: ${svc.locationPrecisionLabel}');
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
                      decoration: BoxDecoration(
                        color: svc.locationPrecision == value
                            ? PimpoColors.cobalt.withValues(alpha: 0.12)
                            : sheetContext.pField,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: svc.locationPrecision == value ? PimpoColors.cobalt : sheetContext.pLine,
                        ),
                      ),
                      child: Row(
                        children: <Widget>[
                          Icon(icon, size: 19, color: PimpoColors.cobalt),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(label, style: sheetContext.pStyle(size: 12, weight: FontWeight.w800)),
                                Text(desc, style: sheetContext.pStyle(size: 10, color: sheetContext.pMuted)),
                              ],
                            ),
                          ),
                          if (svc.locationPrecision == value)
                            const Icon(Icons.check_circle_rounded, size: 18, color: PimpoColors.cobalt),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> showHiddenChatsSheet(
  BuildContext context,
  PimpoController controller, {
  ValueChanged<CircleThread>? onOpen,
}) async {
  final V1SafetyService svc = V1SafetyService.instance;
  await SecurityUxService.instance.pushSecureScope('hidden_chats');
  try {
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) {
      return ListenableBuilder(
        listenable: Listenable.merge(<Listenable>[svc, controller]),
        builder: (BuildContext context, Widget? _) {
          final Set<String> hidden = svc.hiddenChats;
          final List<CircleThread> list = controller.threads.where((CircleThread t) => hidden.contains(t.id)).toList();
          return SafeArea(
            top: false,
            child: Container(
              margin: const EdgeInsets.all(12),
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
              decoration: context.pZineCard(radius: 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const Icon(Icons.lock_rounded, size: 17, color: PimpoColors.cobalt),
                      const SizedBox(width: 6),
                      Text('HIDDEN CHATS', style: context.pMono(size: 11, weight: FontWeight.w900)),
                      const Spacer(),
                      PimpoIconButton(
                        icon: Icons.close_rounded,
                        size: 28,
                        onTap: () => Navigator.of(sheetContext).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 9),
                  if (list.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
                      decoration: BoxDecoration(
                        color: sheetContext.pField,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: sheetContext.pLine),
                      ),
                      child: Column(
                        children: <Widget>[
                          const Icon(Icons.lock_outline_rounded, size: 24, color: PimpoColors.cobalt),
                          const SizedBox(height: 6),
                          Text(
                            'No hidden chats',
                            style: sheetContext.pStyle(size: 12, weight: FontWeight.w800),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Long-press any chat and choose Hide Chat to tuck it behind this lock.',
                            textAlign: TextAlign.center,
                            style: sheetContext.pStyle(size: 10.5, color: sheetContext.pMuted, height: 1.3),
                          ),
                          const SizedBox(height: 10),
                          V8PillButton(
                            label: 'Browse Chats',
                            icon: Icons.chat_bubble_rounded,
                            color: PimpoColors.cobalt,
                            filled: true,
                            height: 32,
                            fontSize: 10,
                            onTap: () {
                              Navigator.of(sheetContext).pop();
                              controller.selectTab(1);
                            },
                          ),
                        ],
                      ),
                    )
                  else
                    Flexible(
                      child: ListView(
                        shrinkWrap: true,
                        children: <Widget>[
                          for (final CircleThread t in list)
                            _HiddenChatRow(
                              key: ValueKey<String>('hidden-${t.id}'),
                              thread: t,
                              svc: svc,
                              sheetContext: sheetContext,
                              onOpen: onOpen,
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
  } finally {
    await SecurityUxService.instance.popSecureScope('hidden_chats');
  }
}

class _HiddenChatRow extends StatefulWidget {
  const _HiddenChatRow({
    super.key,
    required this.thread,
    required this.svc,
    required this.sheetContext,
    this.onOpen,
  });

  final CircleThread thread;
  final V1SafetyService svc;
  final BuildContext sheetContext;
  final ValueChanged<CircleThread>? onOpen;

  @override
  State<_HiddenChatRow> createState() => _HiddenChatRowState();
}

class _HiddenChatRowState extends State<_HiddenChatRow> {
  bool _collapsing = false;

  @override
  Widget build(BuildContext context) {
    final CircleThread t = widget.thread;
    final BuildContext sheetContext = widget.sheetContext;
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: DeleteCollapseItem(
        collapsed: _collapsing,
        onCollapsed: () => unawaited(widget.svc.toggleHiddenChat(t.id)),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () {
            final ValueChanged<CircleThread>? onOpen = widget.onOpen;
            if (onOpen != null) {
              Navigator.of(sheetContext).pop();
              onOpen(t);
            }
          },
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
            decoration: BoxDecoration(
              color: sheetContext.pField,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: sheetContext.pLine),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(t.title, style: context.pStyle(size: 12, weight: FontWeight.w800)),
                      Text(
                        t.lastMessage?.text ?? 'No messages',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.pStyle(size: 10, color: context.pMuted),
                      ),
                    ],
                  ),
                ),
                V8PillButton(
                  label: 'Unhide',
                  icon: Icons.visibility_rounded,
                  color: PimpoColors.cobalt,
                  height: 28,
                  fontSize: 9,
                  onTap: () {
                    if (!mounted) return;
                    setState(() => _collapsing = true);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showShakeConnectSheet(BuildContext context, PimpoController controller) async {
  final List<UserProfile> nearby = controller.radarProfiles
      .where((UserProfile p) => (controller.distanceMetersTo(p) ?? 9999) < 200)
      .take(6)
      .toList();
  final String invite = Uri(
    scheme: 'pimpo',
    host: 'invite',
    queryParameters: <String, String>{
      'id': controller.selfId,
      'handle': controller.handle,
      'name': controller.displayName,
    },
  ).toString();
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) {
      return SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.all(12),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.8),
          decoration: sheetContext.pZineCard(radius: 10),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const Icon(Icons.vibration_rounded, size: 18, color: PimpoColors.cobalt),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text('SHAKE TO CONNECT', style: sheetContext.pMono(size: 11, weight: FontWeight.w900)),
                    ),
                    PimpoIconButton(
                      icon: Icons.close_rounded,
                      size: 28,
                      onTap: () => Navigator.of(sheetContext).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Neighbours within 200 m right now.',
                  style: sheetContext.pStyle(size: 10.5, color: sheetContext.pMuted),
                ),
                const SizedBox(height: 8),
                if (nearby.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      'No one under 200 m yet. Share your QR code instead.',
                      style: sheetContext.pStyle(size: 11, color: sheetContext.pMuted),
                    ),
                  )
                else
                  for (final UserProfile p in nearby)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 7),
                      child: Row(
                        children: <Widget>[
                          AvatarCircle(name: p.displayName, size: 34, imageUrl: p.avatarUrl, cacheKey: p.id),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(p.displayName, maxLines: 1, overflow: TextOverflow.ellipsis, style: sheetContext.pStyle(size: 12, weight: FontWeight.w800)),
                                Text(
                                  '~${(controller.distanceMetersTo(p) ?? 0).round()} m away',
                                  style: sheetContext.pMono(size: 9, color: sheetContext.pMuted),
                                ),
                              ],
                            ),
                          ),
                          V8PillButton(
                            label: 'Wave',
                            color: PimpoColors.cobalt,
                            filled: true,
                            height: 28,
                            fontSize: 9.5,
                            onTap: () async {
                              final bool ok = await controller.waveUser(p);
                              if (sheetContext.mounted) {
                                showPimpoToast(sheetContext, ok ? '👋 Wave sent to ${p.displayName}' : 'Could not wave right now.', coral: !ok);
                              }
                            },
                          ),
                          const SizedBox(width: 5),
                          if (!controller.isFriend(p.id))
                            V8PillButton(
                              label: 'Add',
                              icon: Icons.person_add_alt_1_rounded,
                              color: PimpoColors.mint,
                              height: 28,
                              fontSize: 9.5,
                              onTap: () async {
                                final bool ok = await controller.sendFriendRequest(p.id);
                                if (sheetContext.mounted) {
                                  showPimpoToast(sheetContext, ok ? 'Friend request sent.' : 'Request already sent or unavailable.', coral: !ok);
                                }
                              },
                            ),
                        ],
                      ),
                    ),
                const SizedBox(height: 8),
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: sheetContext.pLine),
                    ),
                    child: QrImageView(
                      data: invite,
                      size: 140,
                      backgroundColor: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Center(
                  child: Text(
                    'Let a nearby friend scan this QR to add you.',
                    textAlign: TextAlign.center,
                    style: sheetContext.pMono(size: 8.5, color: sheetContext.pMuted),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class V1LocationChip extends StatelessWidget {
  const V1LocationChip({super.key, required this.controller, this.compact = false});

  final PimpoController controller;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: V1SafetyService.instance,
      builder: (BuildContext context, Widget? _) {
        final V1SafetyService svc = V1SafetyService.instance;
        final IconData icon = svc.locationPrecision == 'fuzzy'
            ? Icons.blur_on_rounded
            : (svc.locationPrecision == 'hidden' ? Icons.visibility_off_rounded : Icons.my_location_rounded);
        return InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: () => showLocationPrecisionSheet(context, controller),
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10, vertical: compact ? 5 : 7),
            decoration: BoxDecoration(
              color: context.pCard,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: context.pLine, width: context.pBorderWidth),
            ),
            child: Row(
              mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(icon, size: 14, color: PimpoColors.cobalt),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    svc.locationPrecisionLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.pMono(size: 9.5, weight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class V1WalkSession {
  V1WalkSession({
    required this.id,
    required this.watcherIds,
    required this.destination,
    required this.etaMinutes,
    required this.startedAt,
    required this.endsAt,
    this.lat,
    this.lng,
    this.status = 'active',
  });

  final String id;
  final List<String> watcherIds;
  final String destination;
  final int etaMinutes;
  final DateTime startedAt;
  final DateTime endsAt;
  double? lat;
  double? lng;
  String status;
}

class V1WalkService extends ChangeNotifier {
  V1WalkService._();

  static final V1WalkService instance = V1WalkService._();

  V1WalkSession? active;
  PimpoController? _controller;
  Timer? _ticker;
  Timer? _gpsTimer;
  bool _alertSent = false;

  Duration get remaining {
    final V1WalkSession? s = active;
    if (s == null) return Duration.zero;
    final Duration left = s.endsAt.difference(DateTime.now());
    return left.isNegative ? Duration.zero : left;
  }

  void _ensureTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (active == null) return;
      if (active!.status == 'active' && remaining <= Duration.zero) {
        unawaited(_fireAlert());
      }
      notifyListeners();
    });
  }

  Future<void> start({
    required PimpoController controller,
    required List<String> watcherIds,
    required String destination,
    required int etaMinutes,
  }) async {
    await stop(deleteCloud: true);
    _controller = controller;
    final DateTime now = DateTime.now();
    final int minutes = etaMinutes.clamp(10, 90);
    final V1WalkSession session = V1WalkSession(
      id: 'walk-${now.microsecondsSinceEpoch.toRadixString(36)}',
      watcherIds: List<String>.from(watcherIds),
      destination: destination.trim().isEmpty ? 'Home' : destination.trim(),
      etaMinutes: minutes,
      startedAt: now,
      endsAt: now.add(Duration(minutes: minutes)),
    );
    active = session;
    _alertSent = false;
    await _pushLocation();
    await _upsert();
    _ensureTicker();
    _gpsTimer?.cancel();
    _gpsTimer = Timer.periodic(const Duration(seconds: 30), (_) => unawaited(_pushLocation()));
    notifyListeners();
  }

  Future<void> _pushLocation() async {
    final V1WalkSession? s = active;
    final PimpoController? c = _controller;
    if (s == null || c == null) return;
    try {
      final Position pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.medium, timeLimit: Duration(seconds: 8)),
      ).timeout(const Duration(seconds: 9));
      s.lat = double.parse(pos.latitude.toStringAsFixed(6));
      s.lng = double.parse(pos.longitude.toStringAsFixed(6));
      await _upsert();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _upsert() async {
    final V1WalkSession? s = active;
    final PimpoController? c = _controller;
    if (s == null || c == null) return;
    try {
      final dynamic client = SupabaseService.client;
      if (client == null) return;
      await client.from('walk_sessions').upsert(<String, dynamic>{
        'id': s.id,
        'user_id': c.selfId,
        'user_name': c.displayName,
        'watcher_ids': s.watcherIds,
        'destination': s.destination,
        'eta_minutes': s.etaMinutes,
        'status': s.status,
        'lat': s.lat,
        'lng': s.lng,
        'started_at': s.startedAt.toUtc().toIso8601String(),
        'ends_at': s.endsAt.toUtc().toIso8601String(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'id');
    } catch (_) {}
  }

  Future<void> _fireAlert() async {
    final V1WalkSession? s = active;
    final PimpoController? c = _controller;
    if (s == null || c == null || _alertSent) return;
    _alertSent = true;
    s.status = 'alert';
    await _upsert();
    await NotificationService.showAlert(
      title: 'Walk Me Home alert',
      body: '${c.displayName} did not mark I\'m Safe at ${s.destination}. Watchers notified.',
      payload: 'radar',
    );
    final List<String> watchers = List<String>.from(s.watcherIds);
    for (final String watcherId in watchers) {
      try {
        final UserProfile? w = c.profiles[watcherId];
        if (w != null) {
          await c.waveUser(w);
        }
      } catch (_) {}
    }
    notifyListeners();
  }

  Future<void> markSafe() async {
    final V1WalkSession? s = active;
    if (s == null) return;
    _ticker?.cancel();
    _gpsTimer?.cancel();
    s.status = 'safe';
    await _upsert();
    active = null;
    _alertSent = false;
    notifyListeners();
  }

  Future<void> stop({bool deleteCloud = false}) async {
    _ticker?.cancel();
    _gpsTimer?.cancel();
    _ticker = null;
    _gpsTimer = null;
    if (active != null && deleteCloud) {
      active = null;
      notifyListeners();
    }
  }

  void dismissAlert() {
    if (active?.status == 'alert') {
      active = null;
      _alertSent = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _gpsTimer?.cancel();
    _ticker = null;
    _gpsTimer = null;
    _controller = null;
    super.dispose();
  }
}

class WalkMeHomeBanner extends StatelessWidget {
  const WalkMeHomeBanner({super.key, required this.controller});

  final PimpoController controller;

  String _fmt(Duration d) {
    final int total = d.inSeconds;
    final int m = total ~/ 60;
    final int s = total % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: V1WalkService.instance,
      builder: (BuildContext context, Widget? _) {
        final V1WalkService svc = V1WalkService.instance;
        final V1WalkSession? s = svc.active;
        if (s == null) return const SizedBox.shrink();
        final bool alert = s.status == 'alert';
        final Color tone = alert ? PimpoColors.vermilion : PimpoColors.violet;
        return Container(
          margin: const EdgeInsets.fromLTRB(14, 8, 14, 0),
          padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
          decoration: BoxDecoration(
            color: tone.withValues(alpha: context.pDark ? 0.16 : 0.10),
            borderRadius: BorderRadius.circular(context.pDark ? 14 : 4),
            border: Border.all(color: tone, width: context.pBorderWidth),
          ),
          child: Row(
            children: <Widget>[
              Icon(alert ? Icons.warning_amber_rounded : Icons.directions_walk_rounded, size: 18, color: tone),
              const SizedBox(width: 7),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      alert ? 'WALK ALERT SENT' : 'WALK ME HOME · ${svc.remaining.inMinutes + (svc.remaining.inSeconds % 60 > 0 ? 1 : 0)}m',
                      style: context.pMono(size: 9, weight: FontWeight.w900, color: tone),
                    ),
                    Text(
                      '${s.destination} · ${alert ? 'Watchers notified' : _fmt(svc.remaining)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.pStyle(size: 10.5, weight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              if (alert)
                V8PillButton(
                  label: 'Dismiss',
                  color: tone,
                  height: 28,
                  fontSize: 9.5,
                  onTap: svc.dismissAlert,
                )
              else
                V8PillButton(
                  label: "I'm Safe",
                  icon: Icons.shield_rounded,
                  color: PimpoColors.mint,
                  filled: true,
                  height: 28,
                  fontSize: 9.5,
                  onTap: () async {
                    await svc.markSafe();
                    if (!context.mounted) return;
                    unawaited(showMotionCheckmark(
                      context,
                      label: "You're safe",
                      message: 'Walk home closed.',
                    ));
                    showPimpoToast(context, 'Marked safe. Walk closed.');
                  },
                ),
            ],
          ),
        );
      },
    );
  }
}

Future<void> showWalkMeHomeSheet(BuildContext context, PimpoController controller) async {
  final List<UserProfile> friends = controller.friends;
  final Set<String> selected = <String>{};
  final TextEditingController destination = TextEditingController();
  int eta = 30;
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) {
      return StatefulBuilder(builder: (BuildContext context, StateSetter setSheetState) {
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheetContext).bottom),
          child: SafeArea(
            top: false,
            child: Container(
              margin: const EdgeInsets.all(12),
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.82),
              decoration: sheetContext.pZineCard(radius: 10),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        const Icon(Icons.directions_walk_rounded, size: 18, color: PimpoColors.violet),
                        const SizedBox(width: 7),
                        Expanded(child: Text('WALK ME HOME', style: sheetContext.pMono(size: 11, weight: FontWeight.w900))),
                        PimpoIconButton(
                          icon: Icons.close_rounded,
                          size: 28,
                          onTap: () => Navigator.of(sheetContext).pop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: destination,
                      maxLength: 80,
                      decoration: const InputDecoration(
                        labelText: 'Destination',
                        hintText: 'Where are you heading?',
                        counterText: '',
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text('ETA · $eta min', style: sheetContext.pMono(size: 9.5, weight: FontWeight.w800, color: sheetContext.pMuted)),
                    Slider(
                      value: eta.toDouble(),
                      min: 10,
                      max: 90,
                      divisions: 16,
                      activeColor: PimpoColors.violet,
                      label: '$eta min',
                      onChanged: (double v) => setSheetState(() => eta = v.round()),
                    ),
                    Text('WATCHERS', style: sheetContext.pMono(size: 9.5, weight: FontWeight.w800, color: sheetContext.pMuted)),
                    const SizedBox(height: 6),
                    if (friends.isEmpty)
                      Text('Add a friend first to choose a watcher.', style: sheetContext.pStyle(size: 11, color: sheetContext.pMuted))
                    else
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: <Widget>[
                          for (final UserProfile f in friends)
                            InkWell(
                              borderRadius: BorderRadius.circular(999),
                              onTap: () => setSheetState(() {
                                if (!selected.add(f.id)) selected.remove(f.id);
                              }),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                                decoration: BoxDecoration(
                                  color: selected.contains(f.id)
                                      ? PimpoColors.violet.withValues(alpha: 0.16)
                                      : sheetContext.pField,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: selected.contains(f.id) ? PimpoColors.violet : sheetContext.pLine,
                                  ),
                                ),
                                child: Text(
                                  selected.contains(f.id) ? '✓ ${f.displayName}' : f.displayName,
                                  style: sheetContext.pStyle(size: 10.5, weight: FontWeight.w700),
                                ),
                              ),
                            ),
                        ],
                      ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: V8PillButton(
                        label: 'Start Walk',
                        icon: Icons.play_arrow_rounded,
                        color: PimpoColors.violet,
                        filled: true,
                        height: 40,
                        fontSize: 11.5,
                        expand: true,
                        onTap: () async {
                          if (selected.isEmpty) {
                            showPimpoToast(sheetContext, 'Pick at least one watcher friend.', coral: true);
                            return;
                          }
                          final String dest = destination.text.trim();
                          if (dest.isEmpty) {
                            showPimpoToast(sheetContext, 'Enter a destination.', coral: true);
                            return;
                          }
                          Navigator.of(sheetContext).pop();
                          await V1WalkService.instance.start(
                            controller: controller,
                            watcherIds: selected.toList(),
                            destination: dest,
                            etaMinutes: eta,
                          );
                          if (context.mounted) {
                            showPimpoToast(context, 'Walk started · ${eta}m timer running.');
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      });
    },
  );
  destination.dispose();
}
