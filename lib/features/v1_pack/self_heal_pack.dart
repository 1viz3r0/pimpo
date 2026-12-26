import 'dart:async';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/app_state.dart';
import '../../core/media_storage_service.dart';
import '../../core/platform_links.dart';
import '../../core/theme.dart';
import '../../core/update_checker.dart';
import '../../core/v8_widgets.dart';
import '../../core/widgets.dart';
import 'motion_kit.dart';
import 'security_ux_pack.dart';

/// Released build label shown in Settings diagnostics.
const String pimpoBuildVersionLabel = 'v1.0.2+28';

// -----------------------------------------------------------------------------
// Zero-Crash Tab Guard
// -----------------------------------------------------------------------------

/// Lightweight wrapper for tab bodies. Combined with [pimpoZeroCrashErrorBuilder]
/// it turns a bad DB row or null field into an in-place recovery card instead of
/// blanking the whole screen.
class ZeroCrashTabGuard extends StatefulWidget {
  const ZeroCrashTabGuard({
    super.key,
    required this.child,
    this.label = 'tab',
  });

  final Widget child;
  final String label;

  @override
  State<ZeroCrashTabGuard> createState() => _ZeroCrashTabGuardState();
}

class _ZeroCrashTabGuardState extends State<ZeroCrashTabGuard> {
  final int _resetToken = 0;

  @override
  Widget build(BuildContext context) {
    return KeyedSubtree(
      key: ValueKey<String>('zero-crash-${widget.label}-$_resetToken'),
      child: widget.child,
    );
  }
}

/// Global fallback used by [ErrorWidget.builder]. It records the crash in the
/// on-device diagnostic log and renders a readable recovery message.
Widget pimpoZeroCrashErrorBuilder(FlutterErrorDetails details) {
  try {
    unawaited(SecurityUxService.instance.recordCrash(
      details.exception,
      details.stack ?? StackTrace.current,
    ));
  } catch (_) {}
  return const _ZeroCrashFallback();
}

class _ZeroCrashFallback extends StatelessWidget {
  const _ZeroCrashFallback();

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: ColoredBox(
        color: const Color(0xFF0B0B0E),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(
                  Icons.health_and_safety_rounded,
                  size: 30,
                  color: Color(0xFF22C55E),
                ),
                const SizedBox(height: 8),
                const Text(
                  'This section recovered safely.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Color(0xFFEDEAE2),
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Switch tabs or pull to refresh to reload. No data was lost.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xFFA1A1AA),
                    fontSize: 10.5,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Live Health & Diagnostics Card
// -----------------------------------------------------------------------------

class SelfHealDiagnosticsCard extends StatefulWidget {
  const SelfHealDiagnosticsCard({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<SelfHealDiagnosticsCard> createState() => _SelfHealDiagnosticsCardState();
}

class _SelfHealDiagnosticsCardState extends State<SelfHealDiagnosticsCard> {
  bool _healing = false;
  bool _healed = false;
  bool _updateRunning = false;
  bool _showCrashes = false;
  String _permissionStatus = 'Checking…';
  int _cacheBytes = 0;
  String _fallbackUrl = '';
  String _statusLine = '';

  @override
  void initState() {
    super.initState();
    unawaited(_refreshDiagnostics());
  }

  Future<void> _refreshDiagnostics() async {
    final String perms = await _readPermissionSummary();
    if (!mounted) return;
    setState(() {
      _permissionStatus = perms;
      _cacheBytes = MediaStorageService.cacheSizeBytes();
    });
  }

  Future<String> _readPermissionSummary() async {
    try {
      final List<Permission> permissions = <Permission>[
        Permission.locationWhenInUse,
        Permission.camera,
        Permission.microphone,
        Permission.notification,
      ];
      int granted = 0;
      for (final Permission permission in permissions) {
        final PermissionStatus status = await permission.status;
        if (status.isGranted || status.isLimited) granted++;
      }
      return '$granted/${permissions.length} granted';
    } catch (_) {
      return 'Unavailable';
    }
  }

  String _versionLabel(PimpoController controller) {
    String base = controller.installedVersion.trim();
    if (base.isEmpty) base = appVersion;
    final int plus = base.indexOf('+');
    if (plus >= 0) base = base.substring(0, plus);
    if (!base.startsWith('v')) base = 'v$base';
    return '$base+28';
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  String _formatAt(DateTime at) {
    final DateTime local = at.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} ${two(local.hour)}:${two(local.minute)}';
  }

  Future<void> _heal() async {
    if (_healing) return;
    setState(() {
      _healing = true;
      _healed = false;
      _statusLine = 'Reconnecting realtime and syncing queued data…';
    });
    try {
      await widget.controller.autoHealSync();
      if (!mounted) return;
      await _refreshDiagnostics();
      if (!mounted) return;
      setState(() {
        _healing = false;
        _healed = true;
        _statusLine = 'Realtime reconnected · outbox flushed · profile and radar refreshed.';
      });
      showPimpoToast(
        context,
        'Reconnected & synced. Queued changes are flushed.',
      );
      unawaited(showMotionCheckmark(
        context,
        label: 'Auto-heal complete',
        message: 'Realtime reconnected without restarting the app.',
      ));
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _healing = false;
        _statusLine = 'Auto-heal could not finish. Tap to try again.';
      });
      showPimpoToast(context, 'Auto-heal could not finish. Try again.', coral: true);
    }
  }

  Future<void> _forceUpdate() async {
    if (_updateRunning || widget.controller.updateDownloading) return;
    setState(() {
      _updateRunning = true;
      _fallbackUrl = '';
      _statusLine = 'Checking release channel…';
    });
    try {
      await widget.controller.checkForUpdates();
      if (!mounted) return;
      final UpdateInfo? info = widget.controller.availableUpdate;
      if (info == null) {
        final String message = widget.controller.updateMessage ?? 'You are on the latest version.';
        if (!mounted) return;
        setState(() {
          _updateRunning = false;
          _statusLine = message;
        });
        showPimpoToast(context, message);
        return;
      }
      setState(() => _statusLine = 'Update ${info.tagName} ready · starting download…');
      UpdateInstallResult? result;
      if ((UpdateChecker.pendingInstallPath ?? '').trim().isNotEmpty) {
        result = await UpdateChecker.installPending();
      } else {
        result = await widget.controller.performOneClickUpdate();
      }
      if (!mounted) return;
      final String fallback = (result?.fallbackUrl ?? '').trim().isNotEmpty
          ? result!.fallbackUrl.trim()
          : info.htmlUrl.trim();
      setState(() {
        _updateRunning = false;
        _fallbackUrl = fallback;
        _statusLine = result?.message ??
            widget.controller.updateDownloadMessage ??
            widget.controller.updateMessage ??
            'Update check finished.';
      });
      if (result != null) {
        showPimpoToast(context, result.message, coral: !result.ok);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _updateRunning = false;
        _statusLine = 'Update check failed. Try again.';
      });
      showPimpoToast(context, 'Update check failed. Try again.', coral: true);
    }
  }

  Future<void> _openBrowser(String url) async {
    final bool opened = await openExternalUrl(url);
    if (!mounted) return;
    if (!opened) {
      showPimpoToast(context, 'Could not open the browser. Try again.', coral: true);
    }
  }

  Widget _diagRow(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              label,
              style: context.pStyle(size: 10.5, color: context.pMuted),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              style: context.pMono(size: 9.5, weight: FontWeight.w800, color: context.pInk),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[
        widget.controller,
        SecurityUxService.instance,
      ]),
      builder: (BuildContext context, Widget? _) {
        final PimpoController c = widget.controller;
        final SecurityUxService security = SecurityUxService.instance;
        final bool connected = c.realtimeConnected;
        final List<CrashLogEntry> crashes = security.crashes;
        final double progress = c.updateDownloadProgress.clamp(0.0, 1.0).toDouble();
        final bool downloading = c.updateDownloading;
        final String fallbackUrl = _fallbackUrl.trim().isNotEmpty
            ? _fallbackUrl.trim()
            : (c.availableUpdate?.htmlUrl.trim() ?? '');
        final Color liveTone = connected ? PimpoColors.mint : PimpoColors.vermilion;
        return Padding(
          padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
          child: Container(
            padding: const EdgeInsets.fromLTRB(11, 10, 11, 11),
            decoration: context.pZineCard(radius: 4, shadow: false),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const Icon(Icons.monitor_heart_rounded, size: 17, color: PimpoColors.cobalt),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        'LIVE HEALTH & DIAGNOSTICS',
                        style: context.pMono(size: 9.5, weight: FontWeight.w900, letterSpacing: 0.5),
                      ),
                    ),
                    Semantics(
                      label: connected ? 'Realtime Connected' : 'Realtime Offline',
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: liveTone.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: liveTone),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(color: liveTone, shape: BoxShape.circle),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              connected ? 'Connected' : 'Offline',
                              style: context.pMono(size: 8, weight: FontWeight.w900, color: liveTone),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                _diagRow(context, 'Version', _versionLabel(c)),
                _diagRow(context, 'Realtime Sync', connected ? 'Connected' : 'Offline'),
                _diagRow(context, 'Permissions', _permissionStatus),
                _diagRow(context, 'Local Cache', _formatBytes(_cacheBytes)),
                _diagRow(context, 'Crash Logs', '${crashes.length}/50 stored'),
                if (crashes.isNotEmpty)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => setState(() => _showCrashes = !_showCrashes),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 0, vertical: 2),
                        minimumSize: const Size(0, 28),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(
                        _showCrashes ? 'Hide Crash Logs' : 'View Last 50 Crash Logs',
                        style: context.pMono(
                          size: 8.8,
                          weight: FontWeight.w900,
                          color: PimpoColors.cobalt,
                        ),
                      ),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(
                      'No crashes recorded. Last 50 entries appear here.',
                      style: context.pStyle(size: 9.5, color: context.pMuted),
                    ),
                  ),
                if (_showCrashes && crashes.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 4),
                  Container(
                    constraints: const BoxConstraints(maxHeight: 160),
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: context.pField,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: context.pLine.withValues(alpha: 0.6)),
                    ),
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          for (final CrashLogEntry entry in crashes.take(50))
                            Padding(
                              padding: const EdgeInsets.only(bottom: 5),
                              child: Text(
                                '${_formatAt(entry.at)} · ${entry.message.split('\n').first}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: context.pMono(size: 8.2, color: context.pMuted),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                ],
                if (_healed) ...<Widget>[
                  const SizedBox(height: 2),
                  Row(
                    children: <Widget>[
                      const AnimatedCheckmark(size: 20, color: PimpoColors.mint),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Realtime reconnected · outbox flushed · profile and radar refreshed.',
                          style: context.pStyle(
                            size: 9.8,
                            weight: FontWeight.w700,
                            color: PimpoColors.mint,
                            height: 1.25,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 7),
                V8PillButton(
                  label: _healing ? 'Healing…' : 'Reconnect & Auto-Heal Sync',
                  icon: Icons.healing_rounded,
                  color: PimpoColors.mint,
                  filled: true,
                  height: 36,
                  fontSize: 10.5,
                  expand: true,
                  onTap: _healing ? null : _heal,
                ),
                const SizedBox(height: 7),
                V8PillButton(
                  label: downloading
                      ? 'Downloading ${(progress * 100).round()}%'
                      : (_updateRunning ? 'Checking…' : 'Force Check & Download Update'),
                  icon: Icons.system_update_alt_rounded,
                  color: PimpoColors.cobalt,
                  filled: true,
                  height: 36,
                  fontSize: 10.5,
                  expand: true,
                  onTap: (_updateRunning || downloading) ? null : _forceUpdate,
                ),
                if (downloading || _updateRunning) ...<Widget>[
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: downloading && progress > 0 ? progress : null,
                      minHeight: 5,
                      color: PimpoColors.cobalt,
                      backgroundColor: context.pField,
                    ),
                  ),
                ],
                if (fallbackUrl.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 7),
                  V8PillButton(
                    label: 'Open Release in Browser',
                    icon: Icons.open_in_browser_rounded,
                    color: PimpoColors.violet,
                    height: 34,
                    fontSize: 10,
                    expand: true,
                    onTap: () => unawaited(_openBrowser(fallbackUrl)),
                  ),
                ],
                if (_statusLine.trim().isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(
                    _statusLine,
                    style: context.pStyle(size: 10, color: context.pMuted, height: 1.3),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
