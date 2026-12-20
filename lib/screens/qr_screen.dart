import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core/app_state.dart';
import '../core/call_service.dart';
import '../core/theme.dart';
import '../core/user_profile_sheet.dart';
import '../core/v8_widgets.dart';
import '../core/widgets.dart';
import 'chats_screen.dart';

/// QR Invite Pass page. Scanning always opens the dedicated pushed
/// [QrScannerScreen] route so CameraX is never initialized off-screen.
class QrScreen extends StatelessWidget {
  const QrScreen({super.key, required this.controller});

  final PimpoController controller;

  String get _inviteLink => Uri(
        scheme: 'pimpo',
        host: 'invite',
        queryParameters: <String, String>{
          'id': controller.selfId,
          'handle': controller.handle,
          'name': controller.displayName,
        },
      ).toString();

  Future<void> _copy(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: _inviteLink));
    if (context.mounted) showPimpoToast(context, 'Invite link copied.');
  }

  void _openScanner(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => QrScannerScreen(controller: controller),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final PimpoController c = controller;
    return Scaffold(
      backgroundColor: context.pBg,
      appBar: AppBar(
        backgroundColor: context.pBg,
        surfaceTintColor: Colors.transparent,
        title: Text(
          'PIMPO // QR PASS',
          style: context.pMono(size: 13, weight: FontWeight.w900, color: context.pInk, letterSpacing: 1.0),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
        children: <Widget>[
          ZineTicket(
            padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
            notchY: 0.72,
            child: Column(
              children: <Widget>[
                Row(
                  children: <Widget>[
                    AvatarCircle(
                      name: c.displayName,
                      size: 40,
                      imageUrl: c.myProfile?.avatarUrl ?? '',
                      cacheKey: c.selfId,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            c.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.pStyle(size: 15, weight: FontWeight.w800),
                          ),
                          Text(
                            c.handle.isEmpty ? '@pimpo' : '@${c.handle}',
                            style: context.pMono(size: 10, color: context.pMuted),
                          ),
                        ],
                      ),
                    ),
                    if (c.isAdmin) const PimpoBadge(label: 'ADMIN', color: PimpoColors.violet, filled: true, fontSize: 8),
                  ],
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(3),
                    border: Border.all(color: PimpoColors.inkShadow, width: 2),
                  ),
                  child: QrImageView(
                    data: _inviteLink,
                    version: QrVersions.auto,
                    size: 216,
                    backgroundColor: Colors.white,
                    eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Colors.black),
                    dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Colors.black),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Scan to connect.',
                  textAlign: TextAlign.center,
                  style: context.pStyle(size: 11, color: context.pMuted, height: 1.4),
                ),
                const SizedBox(height: 12),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: GradientButton(
                        label: 'COPY LINK',
                        icon: Icons.link_rounded,
                        height: 40,
                        expand: true,
                        fontSize: 10.5,
                        onPressed: () => _copy(context),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: V8PillButton(
                        label: 'SCAN QR',
                        icon: Icons.qr_code_scanner_rounded,
                        color: PimpoColors.jade,
                        height: 40,
                        fontSize: 10.5,
                        expand: true,
                        onTap: () => _openScanner(context),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: context.pZineCard(radius: 4, shadow: false),
            child: Row(
              children: <Widget>[
                const Icon(Icons.lock_rounded, size: 16, color: PimpoColors.mint),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Shares handle and name only.',
                    style: context.pStyle(size: 10.5, color: context.pMuted, height: 1.35),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Dedicated pushed QR camera route with explicit permission, WebRTC cleanup,
/// lifecycle pause/resume, one-shot controller.start() and clean retry/dispose.
class QrScannerScreen extends StatefulWidget {
  const QrScannerScreen({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends State<QrScannerScreen> with WidgetsBindingObserver {
  MobileScannerController? _scanner;
  bool _starting = false;
  bool _denied = false;
  bool _permanentlyDenied = false;
  bool _handled = false;
  bool _closing = false;
  bool _canPop = false;
  String? _error;
  String? _lastResult;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_startScanner());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final MobileScannerController? scanner = _scanner;
    _scanner = null;
    unawaited(_disposeController(scanner));
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_closing) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      unawaited(_stopScanner());
    } else if (state == AppLifecycleState.resumed) {
      unawaited(_resumeScanner());
    }
  }

  Future<void> _stopScanner() async {
    final MobileScannerController? scanner = _scanner;
    if (scanner == null) return;
    try {
      await scanner.stop();
    } catch (_) {}
  }

  Future<void> _resumeScanner() async {
    if (_closing || _starting || _scanner == null || _denied || _error != null) return;
    try {
      await _scanner!.start();
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = _formatError(error));
    }
  }

  Future<void> _disposeController(MobileScannerController? controller) async {
    if (controller == null) return;
    try {
      await controller.stop();
    } catch (_) {}
    try {
      await controller.dispose();
    } catch (_) {}
  }

  String _formatError(Object error) {
    if (error is MobileScannerException) {
      final String? detail = error.errorDetails?.message?.trim();
      if (detail != null && detail.isNotEmpty) return detail;
      return error.errorCode.name;
    }
    final String raw = error.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
    return raw.isEmpty ? 'Camera could not start.' : raw;
  }

  Future<void> _startScanner() async {
    if (_starting || _closing) return;
    _starting = true;
    if (mounted) {
      setState(() {
        _error = null;
        _denied = false;
        _permanentlyDenied = false;
        _handled = false;
        _lastResult = null;
      });
    }
    try {
      // (a) Stop lingering WebRTC local video when no call is active.
      await CallService.instance.releaseIdleLocalVideo();
      // (b) Explicit camera permission request; permanent denial -> settings.
      final PermissionStatus status = await Permission.camera.request();
      bool permanent = status.isPermanentlyDenied;
      if (!status.isGranted) {
        permanent = permanent || await Permission.camera.isPermanentlyDenied;
      }
      if (!mounted) {
        _starting = false;
        return;
      }
      if (!status.isGranted) {
        setState(() {
          _denied = true;
          _permanentlyDenied = permanent;
          _error = permanent
              ? 'Camera permission is permanently denied. Open App Settings to allow it.'
              : 'Camera permission denied. Allow camera access to scan QR codes.';
          _starting = false;
        });
        return;
      }
      final MobileScannerController? old = _scanner;
      _scanner = null;
      await _disposeController(old);
      if (!mounted || _closing) {
        _starting = false;
        return;
      }
      // (c) Fresh controller with autoStart false and explicit start().
      final MobileScannerController controller = MobileScannerController(
        autoStart: false,
        detectionSpeed: DetectionSpeed.normal,
        facing: CameraFacing.back,
      );
      _scanner = controller;
      if (mounted) {
        setState(() {
          _denied = false;
          _permanentlyDenied = false;
          _error = null;
        });
      }
      try {
        await controller.start();
      } catch (error) {
        final String message = _formatError(error);
        await _disposeController(controller);
        if (identical(_scanner, controller)) _scanner = null;
        if (!mounted) return;
        setState(() {
          _error = message;
          _starting = false;
        });
        return;
      }
      if (!mounted) return;
      setState(() {
        _error = null;
        _starting = false;
      });
    } catch (error) {
      if (!mounted) {
        _starting = false;
        return;
      }
      setState(() {
        _error = _formatError(error);
        _starting = false;
      });
    }
  }

  Future<void> _retryCamera() async {
    if (_starting || _closing) return;
    final MobileScannerController? old = _scanner;
    _scanner = null;
    await _disposeController(old);
    if (!mounted) return;
    setState(() {
      _error = null;
      _denied = false;
      _permanentlyDenied = false;
      _handled = false;
      _lastResult = null;
    });
    await _startScanner();
  }

  Future<void> _closeScanner() async {
    if (_closing) return;
    _closing = true;
    final MobileScannerController? scanner = _scanner;
    _scanner = null;
    await _disposeController(scanner);
    if (!mounted) return;
    setState(() => _canPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_handled) return;
    String? raw;
    for (final Barcode barcode in capture.barcodes) {
      final String? value = barcode.rawValue;
      if (value != null && value.trim().isNotEmpty) {
        raw = value.trim();
        break;
      }
    }
    if (raw == null) return;
    _handled = true;
    if (mounted) setState(() => _lastResult = raw);
    await _resolve(raw);
  }

  Future<void> _resolve(String raw) async {
    final PimpoController c = widget.controller;
    String? handle;
    Uri? uri;
    try {
      uri = Uri.tryParse(raw);
    } catch (_) {
      uri = null;
    }
    if (uri != null && uri.scheme == 'pimpo') {
      handle = uri.queryParameters['handle'];
      if (uri.host == 'room' || uri.path.contains('room')) {
        final CircleThread? thread = await c.joinRoomByLink(raw);
        if (!mounted) return;
        if (thread == null) {
          showPimpoToast(context, 'Could not join this room.', coral: true);
        } else {
          showPimpoToast(context, 'Joined ${thread.title}.');
          openChatDetail(context, c, thread);
        }
        if (mounted) {
          setState(() {
            _handled = false;
            _lastResult = null;
          });
        }
        return;
      }
    }
    handle ??= raw;
    handle = handle.trim().replaceFirst(RegExp(r'^@+'), '');
    if (handle.contains('/')) {
      handle = handle.split('/').last;
    }
    if (handle.isEmpty) {
      if (mounted) showPimpoToast(context, 'That QR code is not a Pimpo invite.', coral: true);
      if (mounted) setState(() => _handled = false);
      return;
    }
    final UserProfile? profile = await c.lookupProfileByHandle(handle);
    if (!mounted) return;
    if (profile == null) {
      showPimpoToast(context, 'No neighbour found for @$handle.', coral: true);
      setState(() => _handled = false);
      return;
    }
    await showUserProfileSheet(
      context,
      c,
      profile,
      onOpenChat: (CircleThread thread) => openChatDetail(context, c, thread),
    );
    if (!mounted) return;
    setState(() {
      _handled = false;
      _lastResult = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _canPop,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) return;
        unawaited(_closeScanner());
      },
      child: Scaffold(
        backgroundColor: context.pBg,
        appBar: AppBar(
          backgroundColor: context.pBg,
          surfaceTintColor: Colors.transparent,
          title: Text(
            'PIMPO // SCAN',
            style: context.pMono(size: 13, weight: FontWeight.w900, color: context.pInk, letterSpacing: 1.0),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
          children: <Widget>[
            if (_denied)
              _messageCard(
                context,
                icon: Icons.no_photography_rounded,
                title: _permanentlyDenied ? 'Camera permission blocked' : 'Camera permission needed',
                message: _error ?? 'Allow camera access to scan a QR Invite Pass or room code.',
                primaryLabel: _permanentlyDenied ? 'Open App Settings' : 'Allow Camera',
                primaryIcon: _permanentlyDenied ? Icons.settings_rounded : Icons.lock_open_rounded,
                onPrimary: _permanentlyDenied
                    ? () async {
                        await openAppSettings();
                      }
                    : () => unawaited(_retryCamera()),
                secondaryLabel: 'Retry Camera',
                onSecondary: () => unawaited(_retryCamera()),
              )
            else ...<Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      if (_scanner != null && _error == null)
                        MobileScanner(
                          controller: _scanner!,
                          fit: BoxFit.cover,
                          onDetect: _onDetect,
                          errorBuilder: (
                            BuildContext context,
                            MobileScannerException error,
                            Widget? child,
                          ) {
                            return _scannerErrorPanel(context, _formatError(error));
                          },
                        )
                      else if (_error != null)
                        _scannerErrorPanel(context, _error!)
                      else
                        Container(
                          color: context.pCard,
                          child: const Center(child: CircularProgressIndicator()),
                        ),
                      IgnorePointer(
                        child: Container(
                          margin: const EdgeInsets.all(42),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(22),
                            border: Border.all(color: PimpoColors.jade.withValues(alpha: 0.85), width: 2),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 12,
                        right: 12,
                        bottom: 12,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            _lastResult == null ? 'Point at a Pimpo QR code' : 'Scanned · resolving…',
                            textAlign: TextAlign.center,
                            style: context.pStyle(size: 10.5, color: Colors.white, weight: FontWeight.w600),
                          ),
                        ),
                      ),
                      Positioned(
                        right: 10,
                        top: 10,
                        child: PimpoIconButton(
                          icon: Icons.flashlight_on_rounded,
                          size: 36,
                          color: Colors.white,
                          background: Colors.black.withValues(alpha: 0.45),
                          onTap: () async {
                            try {
                              await _scanner?.toggleTorch();
                            } catch (_) {}
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Expanded(
                    child: V8PillButton(
                      label: 'Retry Camera',
                      icon: Icons.refresh_rounded,
                      color: PimpoColors.cobalt,
                      filled: true,
                      height: 40,
                      fontSize: 10.5,
                      expand: true,
                      onTap: () => unawaited(_retryCamera()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: V8PillButton(
                      label: 'Scan Again',
                      icon: Icons.qr_code_scanner_rounded,
                      color: PimpoColors.jade,
                      height: 40,
                      fontSize: 10.5,
                      expand: true,
                      onTap: () {
                        setState(() {
                          _handled = false;
                          _lastResult = null;
                        });
                      },
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _scannerErrorPanel(BuildContext context, String message) {
    return Container(
      color: context.pCard,
      padding: const EdgeInsets.all(18),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          const Icon(Icons.error_outline_rounded, size: 32, color: PimpoColors.vermilion),
          const SizedBox(height: 8),
          Text(
            'Camera could not start.',
            textAlign: TextAlign.center,
            style: context.pStyle(size: 12.5, weight: FontWeight.w800),
          ),
          const SizedBox(height: 5),
          Text(
            message,
            textAlign: TextAlign.center,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: context.pMono(size: 9, color: context.pMuted),
          ),
          const SizedBox(height: 10),
          V8PillButton(
            label: 'Retry Camera',
            icon: Icons.refresh_rounded,
            color: PimpoColors.cobalt,
            filled: true,
            height: 38,
            fontSize: 10.5,
            onTap: () => unawaited(_retryCamera()),
          ),
        ],
      ),
    );
  }

  Widget _messageCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String message,
    required String primaryLabel,
    required IconData primaryIcon,
    required VoidCallback onPrimary,
    required String secondaryLabel,
    required VoidCallback onSecondary,
  }) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: context.pZineCard(radius: 16),
      child: Column(
        children: <Widget>[
          Icon(icon, size: 34, color: PimpoColors.vermilion),
          const SizedBox(height: 10),
          Text(title, textAlign: TextAlign.center, style: context.pStyle(size: 14, weight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(
            message,
            textAlign: TextAlign.center,
            style: context.pStyle(size: 11, color: context.pMuted, height: 1.4),
          ),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              Expanded(
                child: GradientButton(
                  label: primaryLabel.toUpperCase(),
                  icon: primaryIcon,
                  height: 40,
                  expand: true,
                  onPressed: onPrimary,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: V8PillButton(
                  label: secondaryLabel,
                  icon: Icons.refresh_rounded,
                  color: PimpoColors.marigold,
                  height: 40,
                  expand: true,
                  onTap: onSecondary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
