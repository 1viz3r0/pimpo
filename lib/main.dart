import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/app_state.dart';
import 'core/backup_service.dart';
import 'core/notification_service.dart';
import 'core/platform_links.dart';
import 'core/supabase_service.dart';
import 'core/theme.dart';
import 'core/update_checker.dart';
import 'core/widgets.dart';
import 'screens/admin_screen.dart';
import 'screens/auth_screens.dart';
import 'screens/circles_huddles_screens.dart';
import 'screens/discover_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/pulse_screen.dart';
import 'screens/radar_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
    ),
  );
  await NotificationService.init();
  unawaited(NotificationService.requestPermission());
  await SupabaseService.init();
  final SharedPreferences prefs = await SharedPreferences.getInstance();
  final PimpoController controller = PimpoController(prefs);
  await controller.init();
  runApp(PimpoApp(controller: controller));
}

final ThemeData _pimpoLight = pimpoLightTheme();
final ThemeData _pimpoDark = pimpoDarkTheme();

class PimpoApp extends StatelessWidget {
  const PimpoApp({super.key, required this.controller});

  final PimpoController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (BuildContext context, Widget? _) {
        return MaterialApp(
          title: 'pimpo — social',
          debugShowCheckedModeBanner: false,
          theme: _pimpoLight,
          darkTheme: _pimpoDark,
          themeMode: controller.themeMode,
          scrollBehavior: const _PimpoScrollBehavior(),
          home: _homeFor(controller),
        );
      },
    );
  }

  Widget _homeFor(PimpoController c) {
    if (c.awaitingVerification) return VerifyEmailScreen(controller: c);
    if (!c.isLoggedIn) return AuthScreen(controller: c);
    if (c.accountSyncing) return const AccountLoadingScreen();
    switch (c.accountStatus) {
      case 'pending':
        return PendingApprovalScreen(controller: c);
      case 'rejected':
        return AccessDeniedScreen(controller: c);
      case 'signed_out':
        return AuthScreen(controller: c);
      default:
        return PimpoShell(controller: c);
    }
  }
}

class _PimpoScrollBehavior extends MaterialScrollBehavior {
  const _PimpoScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => <PointerDeviceKind>{
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
        PointerDeviceKind.invertedStylus,
        PointerDeviceKind.unknown,
      };
}

const List<String> _tabLabels = <String>['Home', 'Chats', 'Discover', 'Radar', 'Profile'];

const List<IconData> _tabIcons = <IconData>[
  Icons.home_rounded,
  Icons.chat_bubble_rounded,
  Icons.explore_rounded,
  Icons.radar_rounded,
  Icons.person_rounded,
];

class PimpoShell extends StatefulWidget {
  const PimpoShell({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<PimpoShell> createState() => _PimpoShellState();
}

class _PimpoShellState extends State<PimpoShell> {
  bool _showingUpdateDialog = false;
  String? _approvalDialogUserId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.controller.startMesh();
    });
  }

  void _maybeShowApprovalDialog() {
    if (!mounted) return;
    final PimpoController c = widget.controller;
    final UserProfile? pending = c.pendingApprovalProfile;
    if (!c.isAdmin || pending == null) {
      return;
    }
    if (_approvalDialogUserId == pending.id) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    _approvalDialogUserId = pending.id;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) => _ApprovalPopup(controller: c, profile: pending),
    ).whenComplete(() {
      _approvalDialogUserId = null;
      if (!mounted) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _maybeShowApprovalDialog();
      });
    });
  }

  void _maybeShowUpdateDialog() {
    if (!mounted || _showingUpdateDialog) return;
    final PimpoController c = widget.controller;
    if (!c.shouldPromptUpdate || c.availableUpdate == null) return;
    _showingUpdateDialog = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) => _UpdateDialog(controller: c),
    ).whenComplete(() {
      _showingUpdateDialog = false;
      if (!mounted) return;
      if (widget.controller.shouldPromptUpdate) widget.controller.dismissUpdatePrompt();
    });
  }

  Widget _screenFor(int index) {
    final PimpoController c = widget.controller;
    switch (index) {
      case 0:
        return PulseScreen(controller: c);
      case 1:
        return CirclesScreen(controller: c);
      case 2:
        return DiscoverScreen(controller: c);
      case 3:
        return RadarScreen(controller: c);
      default:
        return ProfileScreen(controller: c);
    }
  }

  @override
  Widget build(BuildContext context) {
    final PimpoController c = widget.controller;
    if (c.shouldPromptUpdate) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShowUpdateDialog());
    }
    if (c.isAdmin && c.pendingApprovalProfile != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShowApprovalDialog());
    }
    return Scaffold(
      backgroundColor: context.pBg,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final bool rail = constraints.maxWidth >= 800;
            return Row(
              children: <Widget>[
                if (rail) _LeftRail(controller: c),
                Expanded(
                  child: Column(
                    children: <Widget>[
                      _TopBar(controller: c),
                      if (c.availableUpdate != null) _UpdateBanner(controller: c),
                      if (c.backupWarningActive) _BackupBanner(controller: c),
                      if (c.showProfileSyncBanner)
                        PimpoNoticeBanner(
                          title: 'Profile not synced',
                          message: c.profileSyncError!,
                          icon: Icons.cloud_off_rounded,
                          color: PimpoColors.amber,
                          actionLabel: 'Retry',
                          busy: c.profileSyncing,
                          onAction: () => unawaited(c.retryProfileSync()),
                          margin: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                        ),
                      Expanded(
                        child: Container(
                          color: context.pBg,
                          child: _screenFor(c.tabIndex),
                        ),
                      ),
                      if (!rail) _BottomNav(controller: c),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.controller});

  final PimpoController controller;

  List<Widget> _pills() {
    return <Widget>[
      _StatusPill(controller: controller),
      const SizedBox(width: 6),
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => controller.selectTab(4),
        child: PimpoPresencePill(
          mode: controller.presenceMode,
          realOnline: controller.myRealOnline,
          adminView: controller.isAdmin,
        ),
      ),
      if (controller.backgroundScanEnabled) ...<Widget>[
        const SizedBox(width: 6),
        const PimpoScanningPill(),
      ],
    ];
  }

  Widget _actions(BuildContext context, {required bool showName}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (controller.isAdmin) ...<Widget>[
          PimpoIconButton(
            icon: Icons.admin_panel_settings_rounded,
            tooltip: 'Admin dashboard',
            size: 36,
            background: context.pCard,
            borderColor: context.pLine,
            color: PimpoColors.amber,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => AdminScreen(controller: controller),
              ),
            ),
          ),
          const SizedBox(width: 6),
        ],
        PimpoIconButton(
          icon: controller.isDarkMode ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
          tooltip: controller.isDarkMode ? 'Switch to light mode' : 'Switch to dark mode',
          size: 36,
          background: context.pCard,
          borderColor: context.pLine,
          color: context.pInk,
          onTap: controller.toggleTheme,
        ),
        const SizedBox(width: 6),
        _ProfileChip(controller: controller, showName: showName),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: context.pBg,
        border: Border(bottom: BorderSide(color: context.pLine)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final double width = constraints.maxWidth;
          final bool narrow = width < 560;
          if (narrow) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: PimpoLogo(iconSize: 30, showWordmark: width >= 280),
                      ),
                    ),
                    const SizedBox(width: 6),
                    _actions(context, showName: false),
                  ],
                ),
                const SizedBox(height: 7),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: _pills(),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            );
          }
          return Row(
            children: <Widget>[
              const PimpoLogo(iconSize: 32, showWordmark: true),
              const SizedBox(width: 12),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: _pills(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _actions(context, showName: width >= 680),
            ],
          );
        },
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.controller});

  final PimpoController controller;

  @override
  Widget build(BuildContext context) {
    final bool online = controller.cloudSyncOnline;
    final int queued = controller.outboxCount;
    final String text = online
        ? (queued > 0 ? 'Online • $queued waiting to sync' : 'Online')
        : (queued > 0 ? 'Offline • $queued waiting to sync' : 'Offline');
    final Color dot = online ? PimpoColors.mint : PimpoColors.amber;
    return Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: context.pCard,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: context.pLine),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(shape: BoxShape.circle, color: dot),
          ),
          const SizedBox(width: 7),
          Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.pMono(size: 9.5, weight: FontWeight.w700, color: context.pInk),
          ),
        ],
      ),
    );
  }
}

class _ProfileChip extends StatelessWidget {
  const _ProfileChip({required this.controller, required this.showName});

  final PimpoController controller;
  final bool showName;

  @override
  Widget build(BuildContext context) {
    final UserProfile? own = controller.myProfile;
    final String name = own?.displayName ?? controller.displayName;
    final String subtitle = controller.handleLabel.isNotEmpty ? controller.handleLabel : (controller.accountEmail.isNotEmpty ? controller.accountEmail : 'Profile');
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => controller.selectTab(4),
        child: Container(
          padding: EdgeInsets.fromLTRB(5, 5, showName ? 12 : 6, 5),
          decoration: BoxDecoration(
            color: context.pCard,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: context.pLine),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              AvatarCircle(name: name, size: 26, imageBase64: own?.avatarBase64 ?? ''),
              if (showName) ...<Widget>[
                const SizedBox(width: 7),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 150),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.pStyle(size: 11.5, weight: FontWeight.w800, height: 1.15),
                      ),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.pStyle(size: 9.5, color: context.pMuted, height: 1.2),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _BackupBanner extends StatelessWidget {
  const _BackupBanner({required this.controller});

  final PimpoController controller;

  Future<void> _updateBackup(BuildContext context) async {
    final result = await controller.exportBackup();
    if (!context.mounted) return;
    showPimpoToast(
      context,
      result.ok ? 'Backup updated (${result.posts} posts, ${result.chats} chats).' : result.message,
      coral: !result.ok,
    );
  }

  Future<void> _importBackup(BuildContext context) async {
    final result = await controller.importBackup();
    if (!context.mounted) return;
    showPimpoToast(context, result.message, coral: !result.ok);
  }

  @override
  Widget build(BuildContext context) {
    final BackupStatus? status = controller.backupStatus;
    final bool overdue = status?.overdue ?? false;
    final int days = status?.daysLeft ?? 0;
    final Color tone = overdue ? PimpoColors.coral : PimpoColors.amber;
    final String detail = overdue
        ? 'Backup overdue — your 30-day cycle has passed.'
        : 'Backup due in $days day${days == 1 ? '' : 's'} — save your posts & chats.';
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(14, 10, 14, 0),
      padding: const EdgeInsets.fromLTRB(13, 10, 11, 10),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: context.pDark ? 0.16 : 0.12),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tone.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.backup_rounded, size: 18, color: tone),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  detail,
                  style: context.pStyle(size: 12, weight: FontWeight.w800, color: tone, height: 1.3),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: <Widget>[
              GradientButton(
                label: 'Update Backup',
                icon: Icons.save_alt_rounded,
                height: 32,
                fontSize: 10.5,
                radius: 10,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                onPressed: () => _updateBackup(context),
              ),
              GradientButton(
                label: 'Import Backup',
                icon: Icons.file_download_rounded,
                height: 32,
                fontSize: 10.5,
                radius: 10,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                gradient: LinearGradient(colors: <Color>[context.pField, context.pField]),
                foreground: context.pInk,
                onPressed: () => _importBackup(context),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog({required this.controller});

  final PimpoController controller;

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  String? _notice;

  Future<void> _install() async {
    final info = widget.controller.availableUpdate;
    if (info == null || widget.controller.updateDownloading) return;
    setState(() => _notice = null);
    final result = await widget.controller.performOneClickUpdate();
    if (!mounted || result == null) return;
    if (!result.ok) {
      final String url = result.fallbackUrl.trim().isNotEmpty ? result.fallbackUrl.trim() : info.downloadUrl;
      try {
        await Clipboard.setData(ClipboardData(text: url));
      } catch (_) {}
      if (!mounted) return;
      setState(() => _notice = '${result.message} Update link copied to clipboard.');
    } else {
      setState(() => _notice = result.message);
    }
  }

  void _later() {
    widget.controller.dismissUpdatePrompt();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final PimpoController c = widget.controller;
    return ListenableBuilder(
      listenable: c,
      builder: (BuildContext context, Widget? _) {
        final UpdateInfo? info = c.availableUpdate;
        if (info == null) return const SizedBox.shrink();
        final String notes = info.notes.trim();
        final String? message = _notice ?? c.updateDownloadMessage;
        return AlertDialog(
          backgroundColor: context.pCard,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: BorderSide(color: context.pLine),
          ),
          titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
          contentPadding: const EdgeInsets.fromLTRB(20, 6, 20, 8),
          title: Row(
            children: <Widget>[
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: PimpoColors.coral.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: const Icon(Icons.system_update_rounded, size: 20, color: PimpoColors.coral),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Update ${info.tagName}',
                  style: context.pStyle(size: 17, weight: FontWeight.w800),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'You are on v$appVersion. Install the latest Pimpo release in one tap.',
                  style: context.pStyle(size: 12.5, color: context.pMuted, height: 1.4),
                ),
                if (notes.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 10),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 150),
                    child: SingleChildScrollView(
                      child: Text(
                        notes,
                        style: context.pStyle(size: 12, color: context.pInk, height: 1.4),
                      ),
                    ),
                  ),
                ],
                if (c.updateDownloading || c.updateDownloadProgress > 0) ...<Widget>[
                  const SizedBox(height: 14),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: c.updateDownloading ? c.updateDownloadProgress : 1,
                      minHeight: 6,
                      backgroundColor: context.pLine,
                      valueColor: const AlwaysStoppedAnimation<Color>(PimpoColors.mint),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    c.updateDownloading
                        ? 'Downloading… ${(c.updateDownloadProgress * 100).round()}%'
                        : 'Download complete.',
                    style: context.pStyle(size: 11, weight: FontWeight.w700, color: context.pMuted),
                  ),
                ],
                if (message != null && message.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 10),
                  Text(
                    message,
                    style: context.pStyle(size: 11.5, weight: FontWeight.w600, color: context.pAccent, height: 1.35),
                  ),
                ],
              ],
            ),
          ),
          actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          actions: <Widget>[
            TextButton(
              onPressed: c.updateDownloading ? null : _later,
              child: Text(
                'Later',
                style: context.pStyle(size: 12.5, weight: FontWeight.w700, color: context.pMuted),
              ),
            ),
            TextButton(
              onPressed: c.updateDownloading
                  ? null
                  : () async {
                      try {
                        await Clipboard.setData(ClipboardData(text: info.downloadUrl));
                      } catch (_) {}
                      if (!context.mounted) return;
                      setState(() => _notice = 'Update link copied to clipboard.');
                    },
              child: Text(
                'Copy Link',
                style: context.pStyle(size: 12.5, weight: FontWeight.w700, color: context.pInk),
              ),
            ),
            GradientButton(
              label: c.updateDownloading ? 'Downloading…' : '1-Click Update',
              icon: Icons.download_rounded,
              height: 40,
              fontSize: 12,
              radius: 12,
              padding: const EdgeInsets.symmetric(horizontal: 13),
              onPressed: c.updateDownloading ? null : _install,
            ),
          ],
        );
      },
    );
  }
}

class _UpdateBanner extends StatelessWidget {
  const _UpdateBanner({required this.controller});

  final PimpoController controller;

  Future<void> _copyLink(BuildContext context, UpdateInfo info) async {
    final String link = info.apkUrl.trim().isNotEmpty ? info.apkUrl : info.htmlUrl;
    await Clipboard.setData(ClipboardData(text: link));
    if (!context.mounted) return;
    showPimpoToast(context, 'APK download link copied.');
  }

  Future<void> _openLink(BuildContext context, UpdateInfo info) async {
    final String link = info.apkUrl.trim().isNotEmpty ? info.apkUrl : info.htmlUrl;
    final bool opened = await openExternalUrl(link);
    if (!context.mounted) return;
    if (!opened) {
      await Clipboard.setData(ClipboardData(text: link));
      if (!context.mounted) return;
      showPimpoToast(context, 'Could not open browser — link copied instead.', coral: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final UpdateInfo info = controller.availableUpdate!;
    final String notes = info.notes.trim();
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(14, 10, 14, 0),
      padding: const EdgeInsets.fromLTRB(13, 11, 11, 11),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: <Color>[
            PimpoColors.coral.withValues(alpha: context.pDark ? 0.22 : 0.13),
            PimpoColors.amber.withValues(alpha: context.pDark ? 0.12 : 0.10),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: PimpoColors.coral.withValues(alpha: 0.42)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: PimpoColors.coral.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.system_update_rounded, size: 18, color: PimpoColors.coral),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Update Available • ${info.tagName}',
                      style: context.pStyle(size: 13, weight: FontWeight.w800, color: PimpoColors.coral),
                    ),
                    if (notes.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 3),
                      Text(
                        notes,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.pStyle(size: 11.5, color: context.pMuted, height: 1.35),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Wrap(
            spacing: 8,
            runSpacing: 7,
            children: <Widget>[
              GradientButton(
                label: 'Copy Link',
                icon: Icons.copy_rounded,
                height: 36,
                fontSize: 11.5,
                padding: const EdgeInsets.symmetric(horizontal: 11),
                gradient: LinearGradient(colors: <Color>[context.pField, context.pField]),
                foreground: context.pInk,
                onPressed: () => _copyLink(context, info),
              ),
              GradientButton(
                label: 'Open APK Download Link',
                icon: Icons.open_in_new_rounded,
                height: 36,
                fontSize: 11.5,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                onPressed: () => _openLink(context, info),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LeftRail extends StatelessWidget {
  const _LeftRail({required this.controller});

  final PimpoController controller;

  @override
  Widget build(BuildContext context) {
    final int unread = controller.threads.fold<int>(0, (int sum, CircleThread t) => sum + t.unread);
    return Container(
      width: 204,
      decoration: BoxDecoration(
        color: context.pCard,
        border: Border(right: BorderSide(color: context.pLine)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Padding(
            padding: EdgeInsets.fromLTRB(8, 4, 8, 14),
            child: PimpoLogo(iconSize: 32),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: <Widget>[
                for (int i = 0; i < _tabLabels.length; i++)
                  _RailItem(
                    label: _tabLabels[i],
                    icon: _tabIcons[i],
                    selected: controller.tabIndex == i,
                    badge: i == 1 && unread > 0 ? '$unread' : null,
                    onTap: () => controller.selectTab(i),
                  ),
              ],
            ),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: context.pField,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: context.pLine),
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  controller.cloudSyncOnline ? Icons.cloud_done_rounded : Icons.cloud_off_rounded,
                  size: 15,
                  color: controller.cloudSyncOnline ? PimpoColors.mint : PimpoColors.amber,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    controller.cloudSyncOnline
                        ? (controller.outboxCount > 0 ? 'Syncing ${controller.outboxCount} item${controller.outboxCount == 1 ? '' : 's'}…' : 'All caught up')
                        : 'Offline${controller.outboxCount > 0 ? ' • ${controller.outboxCount} queued' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.pStyle(size: 10.5, weight: FontWeight.w700, color: context.pMuted),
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

class _RailItem extends StatelessWidget {
  const _RailItem({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.badge,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: 46,
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: selected ? PimpoColors.lime : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: <Widget>[
              Icon(icon, size: 20, color: selected ? PimpoColors.ink : context.pMuted),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.pStyle(
                    size: 13,
                    weight: selected ? FontWeight.w800 : FontWeight.w600,
                    color: selected ? PimpoColors.ink : context.pInk,
                  ),
                ),
              ),
              if (badge != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: selected ? Colors.white.withValues(alpha: 0.28) : PimpoColors.coral,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    badge!,
                    style: context.pStyle(
                      size: 9,
                      weight: FontWeight.w800,
                      color: selected ? PimpoColors.ink : Colors.white,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BottomNav extends StatelessWidget {
  const _BottomNav({required this.controller});

  final PimpoController controller;

  @override
  Widget build(BuildContext context) {
    final int unread = controller.threads.fold<int>(0, (int sum, CircleThread t) => sum + t.unread);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
      child: Container(
        decoration: BoxDecoration(
          color: context.pCard,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: context.pLine),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Row(
          children: <Widget>[
            for (int i = 0; i < _tabLabels.length; i++)
              Expanded(
                child: _BottomNavItem(
                  label: _tabLabels[i],
                  icon: _tabIcons[i],
                  selected: controller.tabIndex == i,
                  indicator: i == 1 && unread > 0 ? '$unread' : null,
                  onTap: () => controller.selectTab(i),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _BottomNavItem extends StatelessWidget {
  const _BottomNavItem({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.indicator,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  final String? indicator;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 1),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Stack(
                clipBehavior: Clip.none,
                children: <Widget>[
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    width: 42,
                    height: 28,
                    decoration: BoxDecoration(
                      color: selected ? PimpoColors.lime : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    alignment: Alignment.center,
                    child: Icon(icon, size: 19, color: selected ? PimpoColors.ink : context.pMuted),
                  ),
                  if (indicator != null)
                    Positioned(
                      right: -5,
                      top: -4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                        constraints: const BoxConstraints(minWidth: 14),
                        decoration: BoxDecoration(
                          color: PimpoColors.coral,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: context.pCard, width: 1.5),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          indicator!,
                          style: context.pStyle(size: 8, weight: FontWeight.w800, color: Colors.white, height: 1.1),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.pStyle(
                  size: 10,
                  weight: selected ? FontWeight.w800 : FontWeight.w600,
                  color: selected ? context.pInk : context.pMuted,
                  height: 1.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}


// -----------------------------------------------------------------------------
// Admin approval pop-up (v0.7.0)
// -----------------------------------------------------------------------------

class _ApprovalPopup extends StatefulWidget {
  const _ApprovalPopup({required this.controller, required this.profile});

  final PimpoController controller;
  final UserProfile profile;

  @override
  State<_ApprovalPopup> createState() => _ApprovalPopupState();
}

class _ApprovalPopupState extends State<_ApprovalPopup> {
  bool _busy = false;
  String? _error;

  Future<void> _resolve(String status) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final bool ok = await widget.controller.setProfileStatus(widget.profile.id, status);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _busy = false;
      _error = widget.controller.adminActionError ?? 'Could not update status. Check connection and try again.';
    });
  }

  void _reviewLater() {
    widget.controller.reviewLaterApproval(widget.profile.id);
    Navigator.of(context).pop();
  }

  String _formatWhen(DateTime? when) {
    if (when == null) return 'REQUEST TIME UNKNOWN';
    final DateTime local = when.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return 'REQUESTED ${local.year}-${two(local.month)}-${two(local.day)} ${two(local.hour)}:${two(local.minute)} • ${pimpoAgo(local)}';
  }

  @override
  Widget build(BuildContext context) {
    final UserProfile profile = widget.profile;
    final String device = profile.deviceName.trim().isEmpty ? 'Unknown device' : profile.deviceName.trim();
    final String os = profile.deviceOs.trim().isEmpty ? 'Unknown OS' : profile.deviceOs.trim();
    final String app = profile.appVersion.trim().isEmpty ? '' : ' • v${profile.appVersion.trim()}';
    final String email = profile.email.trim();
    final bool verified = profile.emailConfirmed;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 430),
        child: PimpoCard(
          radius: 24,
          padding: EdgeInsets.zero,
          borderColor: PimpoColors.border,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Container(
                padding: const EdgeInsets.fromLTRB(18, 15, 12, 15),
                decoration: const BoxDecoration(
                  color: PimpoColors.lime,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(23)),
                ),
                child: Row(
                  children: <Widget>[
                    const Icon(Icons.shield_rounded, size: 20, color: PimpoColors.ink),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        'APPROVAL REQUIRED',
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: PimpoColors.ink,
                          letterSpacing: 0.7,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: PimpoColors.ink.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        'PENDING',
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          color: PimpoColors.ink,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: <Widget>[
                        AvatarCircle(name: profile.displayName, size: 52, imageBase64: profile.avatarBase64),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                profile.displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.pStyle(size: 17, weight: FontWeight.w800),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '@${profile.handle.isEmpty ? 'unknown' : profile.handle}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.pMono(size: 12, weight: FontWeight.w700, color: PimpoColors.lime),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 7,
                      runSpacing: 6,
                      children: <Widget>[
                        PimpoBadge(
                          label: verified ? (email.isEmpty ? 'EMAIL VERIFIED' : email) : 'EMAIL UNVERIFIED',
                          color: verified ? PimpoColors.mint : PimpoColors.coral,
                          icon: verified ? Icons.verified_rounded : Icons.error_outline_rounded,
                          fontSize: 9.5,
                        ),
                        PimpoPresencePill(
                          mode: profile.presenceMode,
                          realOnline: pimpoProfileRealOnline(profile),
                          adminView: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                      decoration: BoxDecoration(
                        color: context.pField,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: context.pLine),
                      ),
                      child: Row(
                        children: <Widget>[
                          const Icon(Icons.smartphone_rounded, size: 15, color: PimpoColors.textMuted),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              '$device • $os$app',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: context.pMono(size: 10.5, weight: FontWeight.w600, color: context.pInk, height: 1.35),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _formatWhen(profile.lastSeen),
                      style: context.pMono(size: 9.5, weight: FontWeight.w600, color: PimpoColors.textMuted, letterSpacing: 0.2),
                    ),
                    if (_error != null) ...<Widget>[
                      const SizedBox(height: 10),
                      Text(
                        _error!,
                        style: context.pStyle(size: 11.5, weight: FontWeight.w600, color: PimpoColors.coral, height: 1.35),
                      ),
                    ],
                    const SizedBox(height: 16),
                    GradientButton(
                      label: _busy ? 'APPROVING…' : 'APPROVE',
                      icon: Icons.check_rounded,
                      height: 46,
                      expand: true,
                      radius: 14,
                      fontSize: 12.5,
                      onPressed: _busy ? null : () => _resolve('approved'),
                    ),
                    const SizedBox(height: 9),
                    PimpoOutlineButton(
                      label: _busy ? 'WORKING…' : 'REJECT',
                      icon: Icons.close_rounded,
                      color: PimpoColors.coral,
                      height: 44,
                      radius: 14,
                      expand: true,
                      onPressed: _busy ? null : () => _resolve('rejected'),
                    ),
                    const SizedBox(height: 9),
                    PimpoOutlineButton(
                      label: 'REVIEW LATER',
                      icon: Icons.schedule_rounded,
                      color: PimpoColors.textMuted,
                      height: 42,
                      radius: 14,
                      expand: true,
                      onPressed: _busy ? null : _reviewLater,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Review Later keeps this account in the Pending queue. It will re-prompt on restart or manual refresh.',
                      style: context.pStyle(size: 10.5, color: PimpoColors.textMuted, height: 1.35),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
