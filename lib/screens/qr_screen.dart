import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core/app_state.dart';
import '../core/theme.dart';
import '../core/user_profile_sheet.dart';
import '../core/v8_widgets.dart';
import '../core/widgets.dart';
import 'chats_screen.dart';

/// QR Invite Pass + camera scanner. Uses the real `Permission.camera` flow.
class QrScreen extends StatefulWidget {
  const QrScreen({super.key, required this.controller, this.initialScan = false});

  final PimpoController controller;
  final bool initialScan;

  @override
  State<QrScreen> createState() => _QrScreenState();
}

class _QrScreenState extends State<QrScreen> {
  late int _tab = widget.initialScan ? 1 : 0;
  MobileScannerController? _scanner;
  bool _requesting = false;
  bool _handled = false;
  bool _denied = false;
  String? _lastResult;

  @override
  void initState() {
    super.initState();
    if (widget.initialScan) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _startScan());
    }
  }

  @override
  void dispose() {
    final MobileScannerController? scanner = _scanner;
    _scanner = null;
    unawaited(_disposeScanner(scanner));
    super.dispose();
  }

  Future<void> _disposeScanner(MobileScannerController? scanner) async {
    if (scanner == null) return;
    try {
      await scanner.stop();
    } catch (_) {}
    try {
      await scanner.dispose();
    } catch (_) {}
  }

  String get _inviteLink {
    final PimpoController c = widget.controller;
    return Uri(
      scheme: 'pimpo',
      host: 'invite',
      queryParameters: <String, String>{
        'id': c.selfId,
        'handle': c.handle,
        'name': c.displayName,
      },
    ).toString();
  }

  Future<void> _releaseScanner() async {
    final MobileScannerController? scanner = _scanner;
    _scanner = null;
    await _disposeScanner(scanner);
  }

  Future<void> _startScan() async {
    if (_requesting) return;
    _requesting = true;
    try {
      if (mounted && _tab != 1) setState(() => _tab = 1);
      PermissionStatus status = await Permission.camera.status;
      if (!status.isGranted) {
        status = await Permission.camera.request();
      }
      if (!mounted) return;
      if (!status.isGranted || !await Permission.camera.isGranted) {
        unawaited(_releaseScanner());
        setState(() {
          _denied = true;
          _requesting = false;
          _tab = 1;
        });
        return;
      }
      if (_tab != 1) {
        _requesting = false;
        return;
      }
      final MobileScannerController? old = _scanner;
      _scanner = null;
      await _disposeScanner(old);
      if (!mounted || _tab != 1 || !await Permission.camera.isGranted) {
        _requesting = false;
        return;
      }
      _scanner = MobileScannerController(
        autoStart: true,
        formats: const <BarcodeFormat>[BarcodeFormat.qrCode],
      );
      setState(() {
        _denied = false;
        _requesting = false;
        _tab = 1;
        _handled = false;
        _lastResult = null;
      });
    } catch (_) {
      if (!mounted) return;
      unawaited(_releaseScanner());
      setState(() {
        _requesting = false;
        _denied = true;
        _tab = 1;
      });
    }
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
    setState(() => _lastResult = raw);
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
      return;
    }
    final UserProfile? profile = await c.lookupProfileByHandle(handle);
    if (!mounted) return;
    if (profile == null) {
      showPimpoToast(context, 'No neighbour found for @$handle.', coral: true);
      return;
    }
    await showUserProfileSheet(
      context,
      c,
      profile,
      onOpenChat: (CircleThread thread) => openChatDetail(context, c, thread),
    );
    if (!mounted) return;
    setState(() => _handled = false);
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _inviteLink));
    if (mounted) showPimpoToast(context, 'Invite link copied.');
  }

  @override
  Widget build(BuildContext context) {
    final PimpoController c = widget.controller;
    return Scaffold(
      backgroundColor: context.pBg,
      appBar: AppBar(
        backgroundColor: context.pBg,
        surfaceTintColor: Colors.transparent,
        title: Text(
          _tab == 0 ? 'PIMPO // QR PASS' : 'PIMPO // SCAN',
          style: context.pMono(size: 13, weight: FontWeight.w900, color: context.pInk, letterSpacing: 1.0),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
        children: <Widget>[
          PimpoSegmented(
            labels: const <String>['My Pass', 'Scan'],
            selectedIndex: _tab,
            expand: true,
            onChanged: (int index) {
              if (index == 1) {
                unawaited(_startScan());
              } else {
                unawaited(_releaseScanner());
                setState(() => _tab = 0);
              }
            },
          ),
          const SizedBox(height: 14),
          if (_tab == 0) ...<Widget>[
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
                          onPressed: _copy,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: V8PillButton(
                          label: 'SCAN',
                          icon: Icons.qr_code_scanner_rounded,
                          color: PimpoColors.jade,
                          height: 40,
                          fontSize: 10.5,
                          expand: true,
                          onTap: _startScan,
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
          ] else if (_denied) ...<Widget>[
            Container(
              padding: const EdgeInsets.all(18),
              decoration: context.pZineCard(radius: 4),
              child: Column(
                children: <Widget>[
                  const Icon(Icons.no_photography_rounded, size: 34, color: PimpoColors.vermilion),
                  const SizedBox(height: 10),
                  Text('Camera permission needed', style: context.pStyle(size: 14, weight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text(
                    'Allow camera access to scan a QR Invite Pass or room code.',
                    textAlign: TextAlign.center,
                    style: context.pStyle(size: 11, color: context.pMuted, height: 1.4),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: GradientButton(
                          label: 'ALLOW CAMERA',
                          icon: Icons.lock_open_rounded,
                          height: 40,
                          expand: true,
                          onPressed: _startScan,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: V8PillButton(
                          label: 'SETTINGS',
                          icon: Icons.settings_rounded,
                          color: PimpoColors.marigold,
                          height: 40,
                          expand: true,
                          onTap: openAppSettings,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ] else ...<Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: AspectRatio(
                aspectRatio: 1,
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    if (_scanner != null)
                      MobileScanner(
                        controller: _scanner!,
                        fit: BoxFit.cover,
                        onDetect: _onDetect,
                        errorBuilder: (
                          BuildContext context,
                          MobileScannerException error,
                          Widget? child,
                        ) {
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
                                const SizedBox(height: 10),
                                V8PillButton(
                                  label: 'RETRY',
                                  icon: Icons.refresh_rounded,
                                  color: PimpoColors.cobalt,
                                  filled: true,
                                  height: 38,
                                  fontSize: 10.5,
                                  onTap: () => unawaited(_startScan()),
                                ),
                              ],
                            ),
                          );
                        },
                      )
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
                    label: 'SCAN AGAIN',
                    icon: Icons.refresh_rounded,
                    color: PimpoColors.jade,
                    filled: true,
                    height: 40,
                    expand: true,
                    onTap: () {
                      setState(() {
                        _handled = false;
                        _lastResult = null;
                      });
                      _startScan();
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: V8PillButton(
                    label: 'MY PASS',
                    icon: Icons.qr_code_2_rounded,
                    color: PimpoColors.persimmon,
                    height: 40,
                    expand: true,
                    onTap: () {
                      unawaited(_releaseScanner());
                      setState(() => _tab = 0);
                    },
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
