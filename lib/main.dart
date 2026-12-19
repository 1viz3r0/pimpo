import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/app_state.dart';
import 'core/notification_service.dart';
import 'core/supabase_service.dart';
import 'core/theme.dart';
import 'core/v8_widgets.dart';
import 'core/widgets.dart';
import 'screens/activity_screen.dart';
import 'screens/auth_screens.dart';
import 'screens/chats_screen.dart';
import 'screens/home_screen.dart';
import 'screens/permissions_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/radar_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
    ),
  );
  await NotificationService.init();
  await SupabaseService.init();
  final SharedPreferences prefs = await SharedPreferences.getInstance();
  final PimpoController controller = PimpoController(prefs);
  await controller.init();
  runApp(PimpoApp(controller: controller));
}

final ThemeData _pimpoLight = pimpoLightTheme();
final ThemeData _pimpoDark = pimpoDarkTheme();

class PimpoApp extends StatefulWidget {
  const PimpoApp({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<PimpoApp> createState() => _PimpoAppState();
}

class _PimpoAppState extends State<PimpoApp> {
  late String _signature;

  @override
  void initState() {
    super.initState();
    _signature = _readSignature();
    widget.controller.addListener(_onController);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onController);
    super.dispose();
  }

  String _readSignature() {
    final PimpoController c = widget.controller;
    return <Object>[
      c.themeMode.index,
      c.isLoggedIn,
      c.accountStatus,
      c.accountSyncing,
      c.awaitingVerification,
      c.permissionsComplete,
    ].join('|');
  }

  void _onController() {
    final String next = _readSignature();
    if (next == _signature) return;
    _signature = next;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final PimpoController c = widget.controller;
    return MaterialApp(
      title: 'pimpo — social',
      debugShowCheckedModeBanner: false,
      theme: _pimpoLight,
      darkTheme: _pimpoDark,
      themeMode: c.themeMode,
      scrollBehavior: const _PimpoScrollBehavior(),
      home: _homeFor(c),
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
        if (!c.permissionsComplete) return PermissionsScreen(controller: c, upfront: true);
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

class PimpoShell extends StatefulWidget {
  const PimpoShell({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<PimpoShell> createState() => _PimpoShellState();
}

class _PimpoShellState extends State<PimpoShell> with WidgetsBindingObserver {
  final List<Widget?> _pages = List<Widget?>.filled(5, null);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.controller.startMesh();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    widget.controller.onAppLifecycleChanged(state);
  }

  Widget _screenFor(int index) {
    final PimpoController c = widget.controller;
    switch (index) {
      case 0:
        return HomeScreen(controller: c);
      case 1:
        return ChatsScreen(controller: c);
      case 2:
        return ActivityScreen(controller: c);
      case 3:
        return RadarScreen(controller: c);
      default:
        return ProfileScreen(controller: c);
    }
  }

  @override
  Widget build(BuildContext context) {
    final PimpoController c = widget.controller;
    return ListenableBuilder(
      listenable: c,
      builder: (BuildContext context, Widget? _) {
        final int tab = c.tabIndex.clamp(0, 4);
        _pages[tab] ??= _screenFor(tab);
        return Scaffold(
          backgroundColor: context.pBg,
          resizeToAvoidBottomInset: true,
          body: Column(
            children: <Widget>[
              SafeArea(bottom: false, child: _TopBar(controller: c)),
              if (c.adminMode) _AdminBanner(controller: c),
              if (c.availableUpdate != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                  child: PimpoNoticeBanner(
                    title: 'Update ${c.availableUpdate!.tagName} ready',
                    message: c.updateDownloading
                        ? 'Downloading ${(c.updateDownloadProgress * 100).round()}% · matching ABI'
                        : 'A newer build is available. Pimpo can install it for you.',
                    icon: Icons.system_update_alt_rounded,
                    color: PimpoColors.jade,
                    actionLabel: c.updateDownloading ? 'Installing…' : 'Install',
                    busy: c.updateDownloading,
                    onAction: c.updateDownloading
                        ? null
                        : () async {
                            final result = await c.performOneClickUpdate();
                            if (context.mounted && result != null) {
                              showPimpoToast(context, result.message, coral: !result.ok);
                            }
                          },
                  ),
                ),
              if (c.showProfileSyncBanner)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                  child: PimpoNoticeBanner(
                    title: 'Profile not synced',
                    message: c.profileSyncError ?? 'Cloud sync will retry automatically.',
                    icon: Icons.cloud_off_rounded,
                    color: PimpoColors.marigold,
                    actionLabel: 'Retry',
                    busy: c.profileSyncing,
                    onAction: c.profileSyncing ? null : () => c.retryProfileSync(),
                  ),
                ),
              Expanded(child: _pages[tab]!),
              _BottomNav(controller: c),
            ],
          ),
        );
      },
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.controller});

  final PimpoController controller;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
      decoration: BoxDecoration(
        color: context.pBg,
        border: Border(bottom: BorderSide(color: context.pLine)),
      ),
      child: Row(
        children: <Widget>[
          const PimpoLogo(iconSize: 25),
          const SizedBox(width: 7),
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: pimpoPresenceInfo(controller.myProfile).state == PresenceState.online
                  ? PimpoColors.jade
                  : Colors.transparent,
              shape: BoxShape.circle,
              border: Border.all(color: PimpoColors.jade, width: 1.4),
            ),
          ),
          const Spacer(),
          if (controller.isAdmin)
            Container(
              margin: const EdgeInsets.only(right: 6),
              padding: const EdgeInsets.fromLTRB(8, 3, 5, 3),
              decoration: BoxDecoration(
                color: controller.adminMode
                    ? PimpoColors.violet.withValues(alpha: 0.15)
                    : context.pField,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: controller.adminMode ? PimpoColors.violet.withValues(alpha: 0.55) : context.pLine,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    'Admin',
                    style: context.pMono(
                      size: 9,
                      weight: FontWeight.w800,
                      color: controller.adminMode ? PimpoColors.violet : context.pMuted,
                    ),
                  ),
                  const SizedBox(width: 5),
                  PimpoToggle(
                    value: controller.adminMode,
                    width: 34,
                    height: 20,
                    activeColor: PimpoColors.violet,
                    onChanged: controller.setAdminMode,
                  ),
                ],
              ),
            ),
          PimpoIconButton(
            icon: controller.isDarkMode ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
            tooltip: controller.isDarkMode ? 'Warm Paper' : 'Dark mode',
            size: 34,
            onTap: controller.toggleTheme,
          ),
        ],
      ),
    );
  }
}

class _AdminBanner extends StatelessWidget {
  const _AdminBanner({required this.controller});

  final PimpoController controller;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(14, 8, 14, 0),
      padding: const EdgeInsets.fromLTRB(11, 8, 8, 8),
      decoration: BoxDecoration(
        color: PimpoColors.violet.withValues(alpha: context.pDark ? 0.17 : 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: PimpoColors.violet.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: <Widget>[
          const Icon(Icons.admin_panel_settings_rounded, size: 17, color: PimpoColors.violet),
          const SizedBox(width: 7),
          Text(
            'ADMIN MODE ON',
            style: context.pMono(size: 10, weight: FontWeight.w800, color: PimpoColors.violet, letterSpacing: 0.5),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              'Inline edit · delete · manage',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.pMono(size: 8, color: context.pMuted),
            ),
          ),
          InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: () => controller.setAdminMode(false),
            child: const Padding(
              padding: EdgeInsets.all(4),
              child: Icon(Icons.close_rounded, size: 15, color: PimpoColors.violet),
            ),
          ),
        ],
      ),
    );
  }
}

class _BottomNav extends StatelessWidget {
  const _BottomNav({required this.controller});

  final PimpoController controller;

  static const List<String> _labels = <String>['Home', 'Chats', 'Activity', 'Radar', 'Profile'];
  static const List<IconData> _icons = <IconData>[
    Icons.home_rounded,
    Icons.chat_bubble_rounded,
    Icons.bolt_rounded,
    Icons.radar_rounded,
    Icons.person_rounded,
  ];

  @override
  Widget build(BuildContext context) {
    int unread = 0;
    for (final CircleThread thread in controller.threadsForTab(0)) {
      unread += thread.unread;
    }
    final int activity = controller.visibleActivityItems.length;
    return Container(
      decoration: BoxDecoration(
        color: context.pCard,
        border: Border(top: BorderSide(color: context.pLine)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 54,
          child: Row(
            children: <Widget>[
              for (int i = 0; i < 5; i++)
                Expanded(
                  child: _NavItem(
                    label: _labels[i],
                    icon: _icons[i],
                    selected: controller.tabIndex == i,
                    badge: i == 1 ? unread : (i == 2 ? activity : 0),
                    onTap: () => controller.selectTab(i),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.label,
    required this.icon,
    required this.selected,
    required this.badge,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final int badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color tone = selected ? PimpoColors.persimmon : context.pMuted;
    return InkWell(
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              Icon(icon, size: 20, color: tone),
              if (badge > 0)
                Positioned(
                  right: -7,
                  top: -4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 3.5, vertical: 1),
                    decoration: BoxDecoration(
                      color: PimpoColors.persimmon,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      badge > 99 ? '99+' : '$badge',
                      style: context.pMono(size: 6.5, weight: FontWeight.w800, color: Colors.white),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: context.pStyle(
              size: 8.5,
              weight: selected ? FontWeight.w800 : FontWeight.w600,
              color: tone,
            ),
          ),
        ],
      ),
    );
  }
}
