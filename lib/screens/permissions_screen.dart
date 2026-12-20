import 'dart:io';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/app_state.dart';
import '../core/theme.dart';
import '../core/v8_widgets.dart';
import '../core/widgets.dart';

/// Up-front permissions gate shown once after sign-in/approval.
/// Everything is skippable: Pimpo still works, and the same page is reachable
/// later from Profile → Permissions.
class PermissionsScreen extends StatefulWidget {
  const PermissionsScreen({super.key, required this.controller, this.upfront = false});

  final PimpoController controller;
  final bool upfront;

  @override
  State<PermissionsScreen> createState() => _PermissionsScreenState();
}

class _PermissionsScreenState extends State<PermissionsScreen> {
  final Map<Permission, PermissionStatus> _status = <Permission, PermissionStatus>{};
  bool _busy = false;

  /// Android 13+ (SDK 33) uses READ_MEDIA_* via `photos`; older builds use
  /// legacy storage access via `storage`.
  static Permission get _mediaPermission {
    final RegExpMatch? match =
        RegExp(r'SDK (\d+)').firstMatch(Platform.operatingSystemVersion);
    final int sdk = int.tryParse(match?.group(1) ?? '') ?? 33;
    return sdk >= 33 ? Permission.photos : Permission.storage;
  }

  static final List<Permission> _permissions = <Permission>[
    Permission.locationWhenInUse,
    Permission.camera,
    Permission.microphone,
    _mediaPermission,
    Permission.notification,
    Permission.requestInstallPackages,
    Permission.ignoreBatteryOptimizations,
  ];

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    for (final Permission permission in _permissions) {
      try {
        _status[permission] = await permission.status;
      } catch (_) {
        _status[permission] = PermissionStatus.denied;
      }
    }
    if (mounted) setState(() {});
  }

  Future<void> _request(Permission permission) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final PermissionStatus status = await permission.request();
      _status[permission] = status;
      if (status.isPermanentlyDenied || status.isRestricted) {
        if (mounted) {
          final bool? open = await showDialog<bool>(
            context: context,
            builder: (BuildContext dialogContext) => AlertDialog(
              title: const Text('Permission blocked'),
              content: const Text('Android has blocked this permission. Open system settings and allow it for pimpo.'),
              actions: <Widget>[
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(false),
                  child: Text('Not now', style: dialogContext.pStyle(size: 12.5, color: dialogContext.pMuted)),
                ),
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(true),
                  child: Text('Open settings', style: dialogContext.pStyle(size: 12.5, weight: FontWeight.w800, color: dialogContext.pPersimmon)),
                ),
              ],
            ),
          );
          if (open == true) await openAppSettings();
        }
      }
    } catch (_) {
      if (mounted) showPimpoToast(context, 'Could not request this permission.', coral: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _requestAll() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final List<Permission> pending = _permissions.where((Permission permission) {
        final PermissionStatus? status = _status[permission];
        return status == null || !(status.isGranted || status.isLimited || status.isPermanentlyDenied || status.isRestricted);
      }).toList(growable: false);
      if (pending.isNotEmpty) {
        final Map<Permission, PermissionStatus> results = await pending.request();
        if (mounted) setState(() => _status.addAll(results));
      }
    } catch (_) {
      if (mounted) showPimpoToast(context, 'Could not request permissions.', coral: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _continue() {
    widget.controller.completePermissions();
    if (!widget.upfront) Navigator.of(context).pop();
  }

  bool _handled(Permission permission) {
    final PermissionStatus? status = _status[permission];
    return status == null || status.isGranted || status.isLimited || status.isPermanentlyDenied || status.isRestricted;
  }

  @override
  Widget build(BuildContext context) {
    final bool allHandled = _permissions.every(_handled);
    return Scaffold(
      backgroundColor: context.pBg,
      appBar: widget.upfront
          ? null
          : AppBar(
              backgroundColor: context.pBg,
              title: const Text('Permissions'),
            ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 26),
              children: <Widget>[
                if (widget.upfront) ...<Widget>[
                  const Center(child: PimpoLogo(iconSize: 42)),
                  const SizedBox(height: 18),
                  Text(
                    'Set up Pimpo',
                    textAlign: TextAlign.center,
                    style: context.pStyle(size: 24, weight: FontWeight.w800, letterSpacing: -0.5),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    'Seven quick permissions keep Radar, QR, voice notes, photos, notifications, updates and background sync working. You can change them later.',
                    textAlign: TextAlign.center,
                    style: context.pStyle(size: 12.5, color: context.pMuted, height: 1.45),
                  ),
                  const SizedBox(height: 18),
                ],
                if (!allHandled && !_busy) ...<Widget>[
                  V8PillButton(
                    label: 'ALLOW ALL SEVEN',
                    icon: Icons.fact_check_rounded,
                    color: PimpoColors.cobalt,
                    filled: true,
                    height: 42,
                    fontSize: 11,
                    expand: true,
                    onTap: _requestAll,
                  ),
                  const SizedBox(height: 12),
                ],
                _PermissionTile(
                  icon: Icons.my_location_rounded,
                  title: 'Location',
                  description: 'GPS Radar 1–50 km, distance and status location sharing.',
                  status: _status[Permission.locationWhenInUse],
                  onAllow: _busy ? null : () => _request(Permission.locationWhenInUse),
                ),
                const SizedBox(height: 9),
                _PermissionTile(
                  icon: Icons.qr_code_scanner_rounded,
                  title: 'Camera',
                  description: 'Scan QR Invite Passes and take photos for DMs, stories and posts.',
                  status: _status[Permission.camera],
                  onAllow: _busy ? null : () => _request(Permission.camera),
                ),
                const SizedBox(height: 9),
                _PermissionTile(
                  icon: Icons.mic_rounded,
                  title: 'Microphone',
                  description: 'Record voice notes and play them inline in DMs.',
                  status: _status[Permission.microphone],
                  onAllow: _busy ? null : () => _request(Permission.microphone),
                ),
                const SizedBox(height: 9),
                _PermissionTile(
                  icon: Icons.photo_library_rounded,
                  title: 'Photos & Storage',
                  description: 'Attach gallery photos plus optional, manually enabled auto-save of received media to Pictures/Pimpo.',
                  status: _status[_mediaPermission],
                  onAllow: _busy ? null : () => _request(_mediaPermission),
                ),
                const SizedBox(height: 9),
                _PermissionTile(
                  icon: Icons.notifications_active_rounded,
                  title: 'Notifications',
                  description: 'Messages, waves and approvals. Silenced automatically in DND.',
                  status: _status[Permission.notification],
                  onAllow: _busy ? null : () => _request(Permission.notification),
                ),
                const SizedBox(height: 9),
                _PermissionTile(
                  icon: Icons.system_update_alt_rounded,
                  title: 'Install updates',
                  description: 'Pimpo silently downloads the matching-ABI APK and opens Android’s installer.',
                  status: _status[Permission.requestInstallPackages],
                  onAllow: _busy ? null : () => _request(Permission.requestInstallPackages),
                ),
                const SizedBox(height: 9),
                _PermissionTile(
                  icon: Icons.battery_charging_full_rounded,
                  title: 'Battery optimization exemption',
                  description: 'Keeps background sync, presence heartbeat and 2-minute updates alive reliably.',
                  status: _status[Permission.ignoreBatteryOptimizations],
                  onAllow: _busy ? null : () => _request(Permission.ignoreBatteryOptimizations),
                ),
                const SizedBox(height: 18),
                GradientButton(
                  label: widget.upfront ? 'Continue to Pimpo' : 'Done',
                  icon: Icons.arrow_forward_rounded,
                  height: 48,
                  expand: true,
                  onPressed: _continue,
                ),
                if (widget.upfront) ...<Widget>[
                  const SizedBox(height: 8),
                  Center(
                    child: Text(
                      allHandled ? 'You can fine-tune these in Profile.' : 'Not now? You can allow these later in Profile → Permissions.',
                      textAlign: TextAlign.center,
                      style: context.pStyle(size: 10.5, color: context.pMuted),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PermissionTile extends StatelessWidget {
  const _PermissionTile({
    required this.icon,
    required this.title,
    required this.description,
    required this.status,
    required this.onAllow,
  });

  final IconData icon;
  final String title;
  final String description;
  final PermissionStatus? status;
  final VoidCallback? onAllow;

  @override
  Widget build(BuildContext context) {
    final bool granted = status?.isGranted == true || status?.isLimited == true;
    final bool blocked = status?.isPermanentlyDenied == true || status?.isRestricted == true;
    final Color tone = granted ? PimpoColors.jade : (blocked ? PimpoColors.persimmon : PimpoColors.marigold);
    final String label = granted ? 'Allowed' : (blocked ? 'Blocked' : (status == null ? 'Checking…' : 'Not allowed'));
    return Container(
      padding: const EdgeInsets.fromLTRB(13, 12, 12, 12),
      decoration: BoxDecoration(
        color: context.pCard,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.pLine),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: tone.withValues(alpha: context.pDark ? 0.15 : 0.10),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: tone.withValues(alpha: 0.35)),
            ),
            child: Icon(icon, size: 19, color: tone),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(title, style: context.pStyle(size: 13.5, weight: FontWeight.w800)),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: tone.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        label.toUpperCase(),
                        style: context.pMono(size: 8, weight: FontWeight.w800, color: tone, letterSpacing: 0.3),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(description, style: context.pStyle(size: 11.5, color: context.pMuted, height: 1.35)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (granted)
            const Icon(Icons.check_circle_rounded, size: 22, color: PimpoColors.jade)
          else
            V8PillButton(
              label: blocked ? 'Settings' : 'Allow',
              icon: blocked ? Icons.settings_rounded : Icons.lock_open_rounded,
              color: tone,
              height: 32,
              fontSize: 10.5,
              onTap: onAllow,
            ),
        ],
      ),
    );
  }
}
