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
      c.fontScale,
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
      builder: (BuildContext context, Widget? child) {
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(c.fontScale),
          ),
          child: child ?? const SizedBox.shrink(),
        );
      },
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
      padding: const EdgeInsets.fromLTRB(12, 5, 8, 5),
      decoration: BoxDecoration(
        color: context.pBg,
        border: Border(bottom: BorderSide(color: context.pLine, width: context.pBorderWidth)),
      ),
      child: Row(
        children: <Widget>[
          const PimpoLogo(iconSize: 23),
          const SizedBox(width: 7),
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: pimpoPresenceInfo(controller.myProfile).state == PresenceState.online
                  ? PimpoColors.mint
                  : Colors.transparent,
              shape: BoxShape.circle,
              border: Border.all(color: PimpoColors.mint, width: 1.6),
            ),
          ),
          const Spacer(),
          if (controller.isAdmin) ...<Widget>[
            ZineStamp(
              label: 'ADMIN',
              color: controller.adminMode ? PimpoColors.violet : context.pMuted,
              filled: controller.adminMode,
              fontSize: 8,
              onTap: () => controller.setAdminMode(!controller.adminMode),
            ),
            const SizedBox(width: 6),
            Transform.scale(
              scale: 0.82,
              child: PimpoToggle(
                value: controller.adminMode,
                width: 38,
                height: 22,
                activeColor: PimpoColors.violet,
                onChanged: controller.setAdminMode,
              ),
            ),
            const SizedBox(width: 4),
          ],
          ZineStamp(
            label: controller.isDarkMode ? 'LIGHT' : 'DARK',
            color: context.pInk,
            fontSize: 8,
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
      padding: const EdgeInsets.fromLTRB(10, 7, 6, 7),
      decoration: BoxDecoration(
        color: PimpoColors.violet.withValues(alpha: context.pDark ? 0.18 : 0.08),
        borderRadius: BorderRadius.circular(3),
        border: Border.all(color: PimpoColors.violet, width: 2),
      ),
      child: Row(
        children: <Widget>[
          ZineStamp(
            label: 'ADMIN MODE // ${controller.adminMode ? 'ON' : 'OFF'}',
            color: PimpoColors.violet,
            filled: true,
            fontSize: 9,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'INLINE EDIT · DEL',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.pMono(size: 8.5, weight: FontWeight.w800, color: PimpoColors.violet, letterSpacing: 0.4),
            ),
          ),
          InkWell(
            borderRadius: BorderRadius.circular(3),
            onTap: () => controller.setAdminMode(false),
            child: const Padding(
              padding: EdgeInsets.all(4),
              child: Icon(Icons.close_rounded, size: 16, color: PimpoColors.violet),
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

  static const List<String> _labels = <String>['Home', 'Chat', 'Activity', 'Radar', 'Me'];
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
    final bool dark = context.pDark;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        child: Container(
          height: 58,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: dark ? const Color(0xFF141418) : const Color(0xFFFFFFFF),
            borderRadius: BorderRadius.circular(28),
            border: Border.all(
              color: dark ? const Color(0xFF26262E) : const Color(0xFF111111),
              width: dark ? 1.0 : 1.5,
            ),
            boxShadow: dark
                ? <BoxShadow>[
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.35),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ]
                : const <BoxShadow>[
                    BoxShadow(
                      color: Color(0xFF111111),
                      offset: Offset(2, 2),
                      blurRadius: 0,
                    ),
                  ],
          ),
          child: Material(
            color: Colors.transparent,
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
    final Color tone = selected ? PimpoColors.cobalt : context.pMuted;
    return InkWell(
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                  color: selected
                      ? PimpoColors.cobalt.withValues(alpha: context.pDark ? 0.22 : 0.1)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Icon(icon, size: 19, color: tone),
              ),
              if (badge > 0)
                Positioned(
                  right: -4,
                  top: -4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 3.5, vertical: 1),
                    decoration: BoxDecoration(
                      color: PimpoColors.vermilion,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      badge > 99 ? '99+' : '$badge',
                      style: context.pMono(size: 6.5, weight: FontWeight.w900, color: Colors.white),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            label.toUpperCase(),
            style: context.pMono(
              size: 7.5,
              weight: selected ? FontWeight.w900 : FontWeight.w700,
              color: tone,
              letterSpacing: 0.4,
            ),
          ),
        ],
      ),
    );
  }
}
