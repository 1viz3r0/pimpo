import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/app_state.dart';
import 'core/platform_links.dart';
import 'core/supabase_service.dart';
import 'core/theme.dart';
import 'core/update_checker.dart';
import 'core/widgets.dart';
import 'screens/auth_screens.dart';
import 'screens/circles_huddles_screens.dart';
import 'screens/contacts_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/pulse_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
    ),
  );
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

const List<String> _tabLabels = <String>['Home', 'Chats', 'Contacts', 'Profile'];

const List<IconData> _tabIcons = <IconData>[
  Icons.home_rounded,
  Icons.chat_bubble_rounded,
  Icons.people_alt_rounded,
  Icons.person_rounded,
];

class PimpoShell extends StatefulWidget {
  const PimpoShell({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<PimpoShell> createState() => _PimpoShellState();
}

class _PimpoShellState extends State<PimpoShell> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.controller.startMesh();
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
        return ContactsScreen(controller: c);
      default:
        return ProfileScreen(controller: c);
    }
  }

  @override
  Widget build(BuildContext context) {
    final PimpoController c = widget.controller;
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

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: context.pBg,
        border: Border(bottom: BorderSide(color: context.pLine)),
      ),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final bool showName = constraints.maxWidth >= 520;
          final bool showWordmark = constraints.maxWidth >= 300;
          return Row(
            children: <Widget>[
              PimpoLogo(iconSize: 32, showWordmark: showWordmark),
              const SizedBox(width: 12),
              Expanded(child: _StatusPill(controller: controller)),
              const SizedBox(width: 8),
              PimpoIconButton(
                icon: controller.isDarkMode ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                tooltip: controller.isDarkMode ? 'Switch to light mode' : 'Switch to dark mode',
                size: 38,
                background: context.pCard,
                borderColor: context.pLine,
                color: context.pInk,
                onTap: controller.toggleTheme,
              ),
              const SizedBox(width: 8),
              _ProfileChip(controller: controller, showName: showName),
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
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 11),
        decoration: BoxDecoration(
          color: context.pCard,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: context.pLine),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: dot,
                boxShadow: <BoxShadow>[
                  BoxShadow(color: dot.withValues(alpha: 0.55), blurRadius: 7, spreadRadius: 1),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.pStyle(size: 11, weight: FontWeight.w700, color: context.pInk),
              ),
            ),
          ],
        ),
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
        onTap: () => controller.selectTab(3),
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
            gradient: selected ? PimpoColors.tealGradient : null,
            borderRadius: BorderRadius.circular(14),
            boxShadow: selected
                ? <BoxShadow>[
                    BoxShadow(
                      color: PimpoColors.teal.withValues(alpha: 0.26),
                      blurRadius: 15,
                      offset: const Offset(0, 6),
                    ),
                  ]
                : null,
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
    return Container(
      decoration: BoxDecoration(
        color: context.pCard,
        border: Border(top: BorderSide(color: context.pLine)),
      ),
      padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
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
    final Color accent = context.pAccent;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 1),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Stack(
                clipBehavior: Clip.none,
                children: <Widget>[
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    width: 40,
                    height: 28,
                    decoration: BoxDecoration(
                      color: selected ? PimpoColors.teal.withValues(alpha: 0.20) : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: Icon(icon, size: 20, color: selected ? accent : context.pMuted),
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
