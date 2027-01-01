import 'dart:async';
import 'dart:ui' show PlatformDispatcher, PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/app_state.dart';
import 'core/call_service.dart';
import 'core/deep_link_router.dart';
import 'core/download_service.dart';
import 'core/music_player_service.dart';
import 'core/music_widgets.dart';
import 'core/notification_banner.dart';
import 'core/notification_engine.dart';
import 'core/notification_service.dart';
import 'core/playlist_service.dart';
import 'core/supabase_service.dart';
import 'core/theme.dart';
import 'core/update_checker.dart';
import 'core/v8_widgets.dart';
import 'core/widgets.dart';
import 'features/v1_pack/chill_social_pack.dart';
import 'features/v1_pack/compliance_hub.dart';
import 'features/v1_pack/motion_kit.dart';
import 'features/v1_pack/safety_privacy_pack.dart';
import 'features/v1_pack/security_ux_pack.dart';
import 'features/v1_pack/self_heal_pack.dart';
import 'screens/activity_screen.dart';
import 'screens/auth_screens.dart';
import 'screens/call_screen.dart';
import 'screens/chats_screen.dart';
import 'screens/chill_screen.dart';
import 'screens/home_screen.dart';
import 'screens/leaderboard_screen.dart';
import 'screens/permissions_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/radar_screen.dart';

Future<void> main() async {
  await runZonedGuarded<Future<void>>(() async {
    WidgetsFlutterBinding.ensureInitialized();
    ErrorWidget.builder = pimpoZeroCrashErrorBuilder;
    FlutterError.onError = (FlutterErrorDetails details) {
      FlutterError.presentError(details);
      debugPrint('Pimpo Flutter error: ${details.exceptionAsString()}');
      unawaited(SecurityUxService.instance.recordCrash(
        details.exception,
        details.stack ?? StackTrace.current,
      ));
    };
    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      debugPrint('Pimpo platform error: $error');
      unawaited(SecurityUxService.instance.recordCrash(error, stack));
      return true;
    };
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
      ),
    );
    try {
      await NotificationService.init();
    } catch (error) {
      debugPrint('Pimpo notifications init skipped: $error');
    }
    try {
      await SupabaseService.init();
    } catch (error) {
      debugPrint('Pimpo sync init skipped: $error');
    }
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final PimpoController controller = PimpoController(prefs);
    try {
      await controller.init();
    } catch (error) {
      debugPrint('Pimpo controller init recovered: $error');
    }
    MusicPlayerService.instance.bind(controller);
    runApp(PimpoApp(controller: controller));
  }, (Object error, StackTrace stack) {
    debugPrint('Pimpo uncaught error: $error');
    unawaited(SecurityUxService.instance.recordCrash(error, stack));
  });
}

final GlobalKey<NavigatorState> pimpoNavigatorKey = GlobalKey<NavigatorState>();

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
    UpdateChecker.navigatorKey = pimpoNavigatorKey;
    widget.controller.addListener(_onController);
    MusicPlayerService.instance.bind(widget.controller);
    NotificationService.setOnTap(_handleNotificationTap);
    unawaited(SecurityUxService.instance.bind(widget.controller));
    unawaited(V1SafetyService.instance.bind(widget.controller));
    unawaited(V1ChillService.instance.bind(widget.controller));
    V1Native.onDeviceShake = () {
      final BuildContext? ctx = pimpoNavigatorKey.currentContext;
      if (ctx == null || !ctx.mounted || !widget.controller.isLoggedIn) return;
      unawaited(HapticFeedback.lightImpact());
      unawaited(showShakeConnectSheet(ctx, widget.controller));
    };
  }

  void _handleNotificationTap(String payload) {
    if (!widget.controller.isLoggedIn) return;
    final BuildContext? context = pimpoNavigatorKey.currentContext;
    if (context == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final BuildContext? next = pimpoNavigatorKey.currentContext;
        if (next != null && next.mounted) {
          unawaited(handleNotificationPayload(next, widget.controller, payload));
        }
      });
      return;
    }
    unawaited(handleNotificationPayload(context, widget.controller, payload));
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onController);
    NotificationService.setOnTap(null);
    V1Native.onDeviceShake = null;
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
      navigatorKey: pimpoNavigatorKey,
      theme: _pimpoLight,
      darkTheme: _pimpoDark,
      themeMode: c.themeMode,
      scrollBehavior: const _PimpoScrollBehavior(),
      builder: (BuildContext context, Widget? child) {
        final Widget appContent = MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(c.fontScale),
          ),
          child: V1AppLockGate(
            child: NotificationBannerHost(
              onOpen: (NotificationBannerData data) {
                final BuildContext? ctx = pimpoNavigatorKey.currentContext;
                if (ctx != null && ctx.mounted && c.isLoggedIn) {
                  unawaited(handleNotificationPayload(ctx, c, data.payload));
                }
              },
              onUnsubscribe: () {
                final BuildContext? ctx = pimpoNavigatorKey.currentContext;
                unawaited(c.setBroadcastsUnsubscribed(true).then((_) {
                  if (ctx != null && ctx.mounted) {
                    showPimpoToast(ctx, 'Unsubscribed from broadcasts and alerts.');
                  }
                }));
              },
              child: child ?? const SizedBox.shrink(),
            ),
          ),
        );
        return CallbackShortcuts(
          bindings: <ShortcutActivator, VoidCallback>{
            const SingleActivator(LogicalKeyboardKey.escape): () {
              final NavigatorState? nav = pimpoNavigatorKey.currentState;
              if (nav != null && nav.canPop()) {
                unawaited(nav.maybePop());
              }
            },
          },
          child: Focus(
            autofocus: true,
            includeSemantics: false,
            child: FocusTraversalGroup(
              child: DarkModeWipeOverlay(
                isDark: c.isDarkMode,
                child: ToastStackOverlay(
                  child: appContent,
                ),
              ),
            ),
          ),
        );
      },
      home: _homeFor(c),
    );
  }

  Widget _homeFor(PimpoController c) {
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        _baseHomeFor(c),
        ConsentBanner(
          onSaved: () {
            unawaited(PimpoConsent.load().then((PimpoConsent consent) async {
              if (c.isLoggedIn) {
                await c.setConsentPrefs(consent.toMap());
              }
            }));
          },
        ),
      ],
    );
  }

  Widget _baseHomeFor(PimpoController c) {
    if (c.awaitingVerification) return VerifyEmailScreen(controller: c);
    if (!c.isLoggedIn) return AuthScreen(controller: c);
    if (c.accountSyncing) return const AccountLoadingScreen();
    if (c.bootFailed) return BootErrorScreen(controller: c);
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
  bool _incomingDialogOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(V1Native.startShakeListener());
    unawaited(V1ChillService.instance.bind(widget.controller));
    final CallService calls = CallService.instance;
    calls.isBlocked = widget.controller.isBlocked;
    calls.onIncomingCall = _handleIncomingCall;
    calls.onIncomingCancelled = _handleIncomingCancelled;
    calls.onCallActivity = ({
      required String callId,
      required String peerId,
      required String peerName,
      required bool video,
      required bool missed,
    }) {
      widget.controller.recordCallActivity(
        callId: callId,
        peerId: peerId,
        peerName: peerName,
        video: video,
        missed: missed,
        logCloud: false,
      );
    };
    calls.startListening(
      userId: widget.controller.selfId,
      displayName: widget.controller.identity.name,
      handle: widget.controller.handle,
    );
    unawaited(MusicPlayerService.instance.ensureKeepAlive());
    unawaited(PlaylistService.instance.load());
    unawaited(DownloadService.instance.load());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        widget.controller.startMesh();
        final String? launchPayload = NotificationService.takeLaunchPayload();
        if (launchPayload != null && launchPayload.isNotEmpty && widget.controller.isLoggedIn) {
          unawaited(handleNotificationPayload(context, widget.controller, launchPayload));
        }
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(V1Native.stopShakeListener());
    final CallService calls = CallService.instance;
    calls.onIncomingCall = null;
    calls.onIncomingCancelled = null;
    calls.isBlocked = null;
    unawaited(calls.stopListening());
    V1ChillService.instance.unbind();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    V1SafetyService.instance.onLifecycle(state);
    widget.controller.onAppLifecycleChanged(state);
    if (state == AppLifecycleState.resumed) {
      unawaited(_resumeSessionAndRealtime());
      final IncomingCall? pending = CallService.instance.pendingIncoming;
      if (pending != null && !_incomingDialogOpen) {
        if (widget.controller.isBlocked(pending.callerId)) {
          unawaited(CallService.instance.declineCall(pending));
        } else {
          _showIncomingCallDialog(pending);
        }
      }
    }
  }

  /// v1.1: on resume, refresh an expiring session, push the fresh token into
  /// Realtime, re-open subscriptions and run an immediate delta sync.
  Future<void> _resumeSessionAndRealtime() async {
    try {
      final String? token = await SupabaseService.refreshRealtimeAuth();
      if (token != null && token.isNotEmpty) {
        try {
          await SupabaseService.client?.realtime.setAuth(token);
        } catch (_) {}
      }
      SupabaseService.ensureRealtimeConnected();
      SupabaseService.resubscribeRealtime();
      await NotificationEngine.instance.resyncNow();
      if (widget.controller.isLoggedIn) {
        await widget.controller.forceSync();
      }
    } catch (_) {
      // Resume recovery is best-effort; the app keeps working offline.
    }
  }

  void _handleIncomingCall(IncomingCall call) {
    if (widget.controller.isBlocked(call.callerId)) {
      unawaited(CallService.instance.declineCall(call));
      return;
    }
    final AppLifecycleState? life = WidgetsBinding.instance.lifecycleState;
    final bool foreground = life == null || life == AppLifecycleState.resumed;
    widget.controller.recordIncomingCall(
      callId: call.callId,
      callerId: call.callerId,
      callerName: call.callerName,
      callerHandle: call.callerHandle,
      video: call.video,
    );
    // NotificationEngine already fires the loud incoming-call notification
    // (dual-engine realtime + delta poller), so only the foreground dialog is
    // handled here.
    if (!foreground) return;
    _showIncomingCallDialog(call);
  }

  void _handleIncomingCancelled(String callId) {
    // The dialog listens to CallService and closes itself when the offer ends.
  }

  Future<void> _showIncomingCallDialog(IncomingCall call) async {
    if (!mounted || _incomingDialogOpen) return;
    if (widget.controller.isBlocked(call.callerId)) {
      unawaited(CallService.instance.declineCall(call));
      return;
    }
    final UserProfile? profile = widget.controller.profiles[call.callerId];
    final String callerName = call.callerName.trim().isNotEmpty
        ? call.callerName.trim()
        : (profile?.displayName.trim().isNotEmpty ?? false)
            ? profile!.displayName.trim()
            : call.displayName;
    final String callerHandle = call.callerHandle.trim().isNotEmpty
        ? call.callerHandle.trim()
        : (profile?.handle.trim() ?? '');
    _incomingDialogOpen = true;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) => _IncomingCallDialog(
        call: call,
        callerName: callerName,
        callerHandle: callerHandle,
        callerAvatarUrl: profile?.avatarUrl ?? '',
        callerId: call.callerId,
        onAccept: () async {
          Navigator.of(dialogContext).pop();
          final CallService calls = CallService.instance;
          final bool ok = await calls.acceptCall(call);
          if (!mounted) return;
          if (!ok) {
            showPimpoToast(context, calls.lastError ?? 'Could not accept the call.', coral: true);
            return;
          }
          await Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => CallScreen(controller: widget.controller),
            ),
          );
        },
        onDecline: () async {
          Navigator.of(dialogContext).pop();
          await CallService.instance.declineCall(call);
        },
      ),
    );
    _incomingDialogOpen = false;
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
        return ChillScreen(controller: c);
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
              SafeArea(
                bottom: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    if (!c.cloudSyncOnline) const _OfflineBanner(),
                    _TopBar(controller: c),
                  ],
                ),
              ),
              if (c.adminMode) _AdminBanner(controller: c),
              if (c.availableUpdate != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                  child: PimpoNoticeBanner(
                    title: 'Update ${c.availableUpdate!.tagName} ready',
                    message: c.updateDownloading
                        ? 'Downloading ${(c.updateDownloadProgress * 100).round()}% · matching ABI'
                        : (UpdateChecker.pendingInstallPath != null
                            ? 'Downloaded APK ready. Tap Install Now to finish.'
                            : 'A newer build is available. Pimpo can install it for you.'),
                    icon: Icons.system_update_alt_rounded,
                    color: PimpoColors.jade,
                    actionLabel: c.updateDownloading
                        ? 'Installing…'
                        : (UpdateChecker.pendingInstallPath != null ? 'Install Now' : 'Install'),
                    busy: c.updateDownloading,
                    onAction: c.updateDownloading
                        ? null
                        : () async {
                            final UpdateInstallResult? result = UpdateChecker.pendingInstallPath != null
                                ? await UpdateChecker.installPending()
                                : await c.performOneClickUpdate();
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
              WalkMeHomeBanner(controller: c),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (Widget child, Animation<double> animation) {
                    final Animation<Offset> slide = Tween<Offset>(
                      begin: const Offset(0.035, 0),
                      end: Offset.zero,
                    ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic));
                    return FadeTransition(
                      opacity: animation,
                      child: SlideTransition(position: slide, child: child),
                    );
                  },
                  child: KeyedSubtree(
                    key: ValueKey<int>(tab),
                    child: ZeroCrashTabGuard(
                      label: 'tab-$tab',
                      child: _pages[tab]!,
                    ),
                  ),
                ),
              ),
              PimpoMiniPlayer(controller: c),
              _BottomNav(controller: c),
            ],
          ),
        );
      },
    );
  }
}

class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: PimpoColors.marigold.withValues(alpha: context.pDark ? 0.18 : 0.14),
        border: Border(
          bottom: BorderSide(color: PimpoColors.marigold.withValues(alpha: 0.55), width: 1),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Icon(Icons.cloud_off_rounded, size: 12, color: PimpoColors.marigold),
          const SizedBox(width: 5),
          Text(
            'Offline — reconnecting',
            style: context.pMono(
              size: 9,
              weight: FontWeight.w800,
              color: context.pInk,
              letterSpacing: 0.3,
            ),
          ),
        ],
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.controller});

  final PimpoController controller;

  void _openProfile(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext routeContext) => Scaffold(
          backgroundColor: routeContext.pBg,
          appBar: AppBar(
            backgroundColor: routeContext.pBg,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_rounded, size: 21),
              onPressed: () => Navigator.of(routeContext).pop(),
            ),
            title: Text(
              'PROFILE',
              style: routeContext.pMono(
                size: 12.5,
                weight: FontWeight.w900,
                color: routeContext.pInk,
                letterSpacing: 1.0,
              ),
            ),
          ),
          body: SafeArea(top: false, child: ProfileScreen(controller: controller)),
        ),
      ),
    );
  }

  void _openLeaderboard(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext routeContext) => LeaderboardScreen(controller: controller),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final UserProfile? me = controller.myProfile;
    final bool adminRing = controller.isAdmin && controller.adminMode;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 5, 8, 5),
      decoration: BoxDecoration(
        color: context.pBg,
        border: Border(bottom: BorderSide(color: context.pLine, width: context.pBorderWidth)),
      ),
      child: Row(
        children: <Widget>[
          const PimpoLogo(iconSize: 24),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: context.pCardAlt,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: context.pLine, width: 1),
            ),
            child: Text(
              'v1.1',
              style: context.pMono(
                size: 8.5,
                weight: FontWeight.w900,
                color: context.pInk,
                letterSpacing: 0.4,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: pimpoPresenceInfo(me).state == PresenceState.online
                  ? PimpoColors.mint
                  : Colors.transparent,
              shape: BoxShape.circle,
              border: Border.all(color: PimpoColors.mint, width: 1.6),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  ListenableBuilder(
                    listenable: MusicPlayerService.instance,
                builder: (BuildContext context, Widget? _) {
                  final bool playing = MusicPlayerService.instance.playing;
                  return Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => controller.selectTab(4),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: playing
                                ? const <Color>[Color(0xFF2563EB), Color(0xFF8B5CF6)]
                                : (context.pDark
                                    ? const <Color>[Color(0xFF1B1B22), Color(0xFF24242E)]
                                    : const <Color>[Color(0xFFF2F0EA), Color(0xFFE7E3DA)]),
                          ),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: playing
                                ? PimpoColors.mint.withValues(alpha: 0.7)
                                : context.pLine,
                            width: 1.2,
                          ),
                          boxShadow: playing
                              ? <BoxShadow>[
                                  BoxShadow(
                                    color: PimpoColors.cobalt.withValues(alpha: 0.32),
                                    blurRadius: 14,
                                    offset: const Offset(0, 4),
                                  ),
                                ]
                              : null,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            const Text('🎵', style: TextStyle(fontSize: 13)),
                            const SizedBox(width: 5),
                            Text(
                              'Chill',
                              style: context.pStyle(
                                size: 12.5,
                                weight: FontWeight.w900,
                                color: playing ? Colors.white : context.pInk,
                                letterSpacing: 0.3,
                              ),
                            ),
                            if (playing) ...<Widget>[
                              const SizedBox(width: 7),
                              const _ChillEqualizer(),
                            ],
                          ],
                        ),
                      ),
                    ),
                  );
                    },
                  ),
                  const SizedBox(width: 6),
                  InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => _openLeaderboard(context),
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: context.pCard,
                        border: Border.all(color: context.pLine),
                      ),
                      child: const Icon(Icons.emoji_events_rounded, size: 16, color: PimpoColors.cobalt),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 4),
          if (controller.isAdmin) ...<Widget>[
            ZineStamp(
              label: 'ADMIN',
              color: controller.adminMode ? PimpoColors.violet : context.pMuted,
              filled: controller.adminMode,
              fontSize: 8,
              onTap: () => controller.setAdminMode(!controller.adminMode),
            ),
            const SizedBox(width: 4),
          ],
          Semantics(
            button: true,
            label: 'Toggle dark mode',
            child: InkWell(
              key: pimpoThemeToggleKey,
              borderRadius: BorderRadius.circular(999),
              onTap: controller.toggleTheme,
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Icon(
                  controller.isDarkMode ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                  size: 18,
                  color: context.pMuted,
                ),
              ),
            ),
          ),
          const SizedBox(width: 2),
          GestureDetector(
            onTap: () => _openProfile(context),
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: adminRing ? PimpoColors.violet : context.pLine,
                  width: adminRing ? 2.2 : 1,
                ),
                boxShadow: adminRing
                    ? <BoxShadow>[
                        BoxShadow(
                          color: PimpoColors.violet.withValues(alpha: 0.45),
                          blurRadius: 8,
                        ),
                      ]
                    : null,
              ),
              child: AvatarCircle(
                name: me?.displayName ?? controller.displayName,
                size: 32,
                imageUrl: me?.avatarUrl ?? '',
                cacheKey: controller.selfId,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ChillEqualizer extends StatefulWidget {
  const _ChillEqualizer();

  @override
  State<_ChillEqualizer> createState() => _ChillEqualizerState();
}

class _ChillEqualizerState extends State<_ChillEqualizer> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 720),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? _) {
        final double t = _controller.value;
        return Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: <Widget>[
            _bar(5 + 7 * t),
            const SizedBox(width: 2),
            _bar(11 - 5 * t),
            const SizedBox(width: 2),
            _bar(6 + 6 * (1 - t)),
          ],
        );
      },
    );
  }

  Widget _bar(double height) {
    return Container(
      width: 2.5,
      height: height,
      decoration: BoxDecoration(
        color: PimpoColors.mint,
        borderRadius: BorderRadius.circular(2),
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

  static const List<String> _labels = <String>['Home', 'Chat', 'Activity', 'Radar', 'Chill'];
  static const List<IconData> _icons = <IconData>[
    Icons.home_rounded,
    Icons.chat_bubble_rounded,
    Icons.bolt_rounded,
    Icons.radar_rounded,
    Icons.nightlife_rounded,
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
            color: dark ? const Color(0xFF13131A) : const Color(0xFFFFFFFF),
            borderRadius: BorderRadius.circular(28),
            border: Border.all(
              color: dark ? const Color(0xFF272733) : const Color(0xFF111111),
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
                      highlightDots: i == 1 || i == 2,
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
    this.highlightDots = false,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final int badge;
  final VoidCallback onTap;
  final bool highlightDots;

  @override
  Widget build(BuildContext context) {
    final Color tone = selected ? PimpoColors.cobalt : context.pMuted;
    final bool dark = context.pDark;
    return InkWell(
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              AnimatedContainer(
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                  color: selected
                      ? (dark ? const Color(0xFF1C1C26) : const Color(0xFFF2F0EA))
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: selected ? PimpoColors.cobalt.withValues(alpha: 0.45) : Colors.transparent,
                    width: 1,
                  ),
                ),
                child: AnimatedScale(
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  scale: selected ? 1.08 : 1.0,
                  child: Icon(icon, size: 19, color: tone),
                ),
              ),
              if (highlightDots && badge > 0)
                Positioned(
                  right: -2,
                  top: -2,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: PimpoColors.vermilion,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: dark ? const Color(0xFF13131A) : const Color(0xFFFFFFFF),
                        width: 1.4,
                      ),
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: PimpoColors.vermilion.withValues(alpha: 0.55),
                          blurRadius: 6,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 2),
          AnimatedDefaultTextStyle(
            duration: const Duration(milliseconds: 200),
            style: context.pMono(
              size: 7.5,
              weight: selected ? FontWeight.w900 : FontWeight.w700,
              color: tone,
              letterSpacing: 0.4,
            ),
            child: Text(label.toUpperCase()),
          ),
        ],
      ),
    );
  }
}

class _IncomingCallDialog extends StatefulWidget {
  const _IncomingCallDialog({
    required this.call,
    required this.callerName,
    required this.callerHandle,
    required this.callerAvatarUrl,
    required this.callerId,
    required this.onAccept,
    required this.onDecline,
  });

  final IncomingCall call;
  final String callerName;
  final String callerHandle;
  final String callerAvatarUrl;
  final String callerId;
  final Future<void> Function() onAccept;
  final Future<void> Function() onDecline;

  @override
  State<_IncomingCallDialog> createState() => _IncomingCallDialogState();
}

class _IncomingCallDialogState extends State<_IncomingCallDialog> {
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    CallService.instance.addListener(_onCallChanged);
  }

  @override
  void dispose() {
    CallService.instance.removeListener(_onCallChanged);
    super.dispose();
  }

  void _onCallChanged() {
    if (!mounted || _closed) return;
    final CallService calls = CallService.instance;
    if (calls.phase != CallPhase.incoming || calls.pendingIncoming?.callId != widget.call.callId) {
      _closed = true;
      Navigator.of(context).maybePop();
    }
  }

  void _accept() {
    if (_closed) return;
    _closed = true;
    unawaited(widget.onAccept());
  }

  void _decline() {
    if (_closed) return;
    _closed = true;
    unawaited(widget.onDecline());
  }

  @override
  Widget build(BuildContext context) {
    const Color surface = Color(0xFF121216);
    const Color line = Color(0xFF2A2A34);
    const Color mint = Color(0xFF22C55E);
    const Color cobalt = Color(0xFF2563EB);
    const Color vermilion = Color(0xFFF43F5E);
    final bool video = widget.call.video;
    final Color accent = video ? cobalt : mint;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 22),
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: line),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.55),
              blurRadius: 30,
              offset: const Offset(0, 14),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: accent.withValues(alpha: 0.45)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(Icons.phone_in_talk_rounded, size: 13, color: accent),
                  const SizedBox(width: 6),
                  Text(
                    'INCOMING CALL',
                    style: TextStyle(
                      color: accent,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.1,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Container(
              width: 88,
              height: 88,
              clipBehavior: Clip.antiAlias,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: <Color>[Color(0xFF2B2B36), Color(0xFF16161C)],
                ),
                border: Border.all(color: accent.withValues(alpha: 0.65), width: 2),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: accent.withValues(alpha: 0.28),
                    blurRadius: 24,
                    spreadRadius: 1,
                  ),
                ],
              ),
              child: AvatarCircle(
                name: widget.callerName,
                size: 84,
                imageUrl: widget.callerAvatarUrl,
                cacheKey: widget.callerId,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              widget.callerName,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 19,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.2,
              ),
            ),
            if (widget.callerHandle.isNotEmpty) ...<Widget>[
              const SizedBox(height: 3),
              Text(
                '@${widget.callerHandle}',
                style: const TextStyle(
                  color: Colors.white60,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFF1B1B22),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: line),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    video ? Icons.videocam_rounded : Icons.call_rounded,
                    size: 15,
                    color: accent,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    video ? 'Video call' : 'Audio call',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: <Widget>[
                Expanded(
                  child: _IncomingActionButton(
                    label: 'Decline',
                    icon: Icons.call_end_rounded,
                    color: vermilion,
                    filled: false,
                    onTap: _decline,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _IncomingActionButton(
                    label: 'Accept',
                    icon: video ? Icons.videocam_rounded : Icons.call_rounded,
                    color: accent,
                    filled: true,
                    onTap: _accept,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _IncomingActionButton extends StatelessWidget {
  const _IncomingActionButton({
    required this.label,
    required this.icon,
    required this.color,
    required this.filled,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final bool filled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        height: 48,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: filled ? color : color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color.withValues(alpha: filled ? 1 : 0.55)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(icon, size: 18, color: filled ? Colors.white : color),
            const SizedBox(width: 7),
            Text(
              label,
              style: TextStyle(
                color: filled ? Colors.white : color,
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
