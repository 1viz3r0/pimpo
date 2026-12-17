import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/app_state.dart';
import 'core/supabase_service.dart';
import 'core/theme.dart';
import 'core/widgets.dart';
import 'screens/circles_huddles_screens.dart';
import 'screens/pulse_screen.dart';
import 'screens/radar_sos_screens.dart';
import 'screens/swap_agent_screens.dart';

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
          title: 'pimpo — hyperlocal social',
          debugShowCheckedModeBanner: false,
          theme: _pimpoLight,
          darkTheme: _pimpoDark,
          themeMode: controller.themeMode,
          scrollBehavior: const _PimpoScrollBehavior(),
          home: PimpoShell(controller: controller),
        );
      },
    );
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

const List<String> _tabLabels = <String>[
  'Pulse',
  'Circles',
  'Huddles',
  'Swap',
  'Agent',
  'Radar',
  'SOS',
];

const List<IconData> _tabIcons = <IconData>[
  Icons.dynamic_feed_rounded,
  Icons.groups_rounded,
  Icons.graphic_eq_rounded,
  Icons.swap_horiz_rounded,
  Icons.smart_toy_rounded,
  Icons.radar_rounded,
  Icons.sos_rounded,
];

class PimpoShell extends StatefulWidget {
  const PimpoShell({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<PimpoShell> createState() => _PimpoShellState();
}

class _PimpoShellState extends State<PimpoShell> {
  bool _profilePromptShown = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.controller.startMesh();
      if (!widget.controller.hasCustomProfile && !_profilePromptShown) {
        _profilePromptShown = true;
        unawaited(showProfileDialog(context, widget.controller, firstLaunch: true));
      }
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
        return HuddlesScreen(controller: c);
      case 3:
        return SwapScreen(controller: c);
      case 4:
        return AgentScreen(controller: c);
      case 5:
        return RadarScreen(controller: c);
      default:
        return SosScreen(controller: c);
    }
  }

  @override
  Widget build(BuildContext context) {
    final PimpoController c = widget.controller;
    final bool forcedDark = c.tabIndex == 5 || c.tabIndex == 6;
    final ThemeData theme = (forcedDark || c.isDarkMode) ? _pimpoDark : _pimpoLight;
    return Theme(
      data: theme,
      child: Builder(
        builder: (BuildContext context) {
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
        },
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
          final double width = constraints.maxWidth;
          final bool singleRow = width >= 660;
          final bool narrow = width < 320;
          final Widget logo = PimpoLogo(iconSize: singleRow ? 32 : 28, showWordmark: !narrow);
          final Widget live = _LivePill(controller: controller);
          final Widget themeButton = PimpoIconButton(
            icon: controller.isDarkMode ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
            tooltip: controller.isDarkMode ? 'Switch to light mode' : 'Switch to dark mode',
            size: 38,
            background: context.pCard,
            borderColor: context.pLine,
            color: context.pInk,
            onTap: controller.toggleTheme,
          );
          final Widget profile = _ProfileChip(
            controller: controller,
            compact: !singleRow,
            showName: !narrow,
          );
          final Widget sos = _SosTopButton(
            active: controller.hasActiveSos,
            onTap: () => controller.selectTab(6),
          );
          if (singleRow) {
            return Row(
              children: <Widget>[
                logo,
                const SizedBox(width: 14),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: live,
                  ),
                ),
                const SizedBox(width: 8),
                themeButton,
                const SizedBox(width: 8),
                profile,
                const SizedBox(width: 10),
                sos,
              ],
            );
          }
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  logo,
                  const Spacer(),
                  themeButton,
                  const SizedBox(width: 6),
                  profile,
                  const SizedBox(width: 8),
                  sos,
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  Expanded(child: live),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _LivePill extends StatelessWidget {
  const _LivePill({required this.controller});

  final PimpoController controller;

  @override
  Widget build(BuildContext context) {
    final bool online = controller.cloudSyncOnline;
    final String text = online
        ? 'LIVE • Cloud Sync • ${controller.nearbyActiveUsers.length} Nearby • ${controller.pulsePosts.length} Pulses'
        : 'OFFLINE • ${controller.activeNodeCount} Nearby • ${controller.pulsePosts.length} Pulses';
    final Color dotColor = online ? PimpoColors.mint : PimpoColors.amber;
    return Container(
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
              color: dotColor,
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: dotColor.withValues(alpha: 0.6),
                  blurRadius: 8,
                  spreadRadius: 1,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.pStyle(
                size: 11,
                weight: FontWeight.w700,
                color: context.pInk,
                letterSpacing: 0.1,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileChip extends StatelessWidget {
  const _ProfileChip({required this.controller, required this.compact, required this.showName});

  final PimpoController controller;
  final bool compact;
  final bool showName;

  @override
  Widget build(BuildContext context) {
    final String first = controller.identity.name.split(' ').first;
    final String subtitle = controller.hasCustomProfile
        ? controller.handleLabel
        : 'Mesh ID • ${controller.identity.shortId}';
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => unawaited(showProfileDialog(context, controller)),
        child: Container(
          padding: EdgeInsets.fromLTRB(5, 5, compact ? 8 : 12, 5),
          decoration: BoxDecoration(
            color: context.pCard,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: context.pLine),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              AvatarCircle(name: controller.identity.name, size: 26),
              if (showName) ...<Widget>[
                const SizedBox(width: 6),
                if (compact)
                  Text(
                    first,
                    style: context.pStyle(size: 11.5, weight: FontWeight.w700),
                  )
                else
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        controller.identity.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.pStyle(size: 11.5, weight: FontWeight.w700, height: 1.15),
                      ),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.pStyle(size: 9.5, color: context.pMuted, height: 1.2),
                      ),
                    ],
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showProfileDialog(
  BuildContext context,
  PimpoController controller, {
  bool firstLaunch = false,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: !firstLaunch,
    builder: (BuildContext dialogContext) => _ProfileDialog(
      controller: controller,
      firstLaunch: firstLaunch,
    ),
  );
}

class _ProfileDialog extends StatefulWidget {
  const _ProfileDialog({required this.controller, required this.firstLaunch});

  final PimpoController controller;
  final bool firstLaunch;

  @override
  State<_ProfileDialog> createState() => _ProfileDialogState();
}

class _ProfileDialogState extends State<_ProfileDialog> {
  late final TextEditingController _name;
  late final TextEditingController _handle;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.controller.identity.name);
    _handle = TextEditingController(text: widget.controller.handle);
  }

  @override
  void dispose() {
    _name.dispose();
    _handle.dispose();
    super.dispose();
  }

  String _cleanHandle(String raw) {
    String clean = raw.trim().toLowerCase();
    while (clean.startsWith('@')) {
      clean = clean.substring(1);
    }
    clean = clean.replaceAll(RegExp(r'[^a-z0-9_.]'), '');
    if (clean.length > 24) clean = clean.substring(0, 24);
    return clean;
  }

  Future<void> _copyPhrase() async {
    await Clipboard.setData(ClipboardData(text: widget.controller.crypto.recoveryPhrase));
    if (!mounted) return;
    showPimpoToast(context, '12-word recovery phrase copied.');
  }

  Future<void> _save() async {
    if (_saving) return;
    final String cleanHandle = _cleanHandle(_handle.text);
    if (cleanHandle.isEmpty) {
      setState(() => _error = 'Choose an @handle with letters, numbers, _ or .');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    await widget.controller.updateProfile(name: _name.text, handle: cleanHandle);
    if (!mounted) return;
    showPimpoToast(context, 'Profile saved — signed as ${widget.controller.identity.name}.');
    Navigator.of(context).pop();
  }

  InputDecoration _decoration(BuildContext context, String hint, {String? prefixText}) {
    return InputDecoration(
      hintText: hint,
      hintStyle: context.pStyle(size: 12.5, color: context.pMuted),
      prefixText: prefixText,
      prefixStyle: context.pStyle(size: 13, weight: FontWeight.w700, color: context.pAccent),
      filled: true,
      fillColor: context.pField,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: BorderSide(color: context.pLine),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: BorderSide(color: context.pLine),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: const BorderSide(color: PimpoColors.mint, width: 1.4),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final PimpoController controller = widget.controller;
    final double maxHeight = MediaQuery.sizeOf(context).height * 0.88;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 460, maxHeight: maxHeight),
        child: PimpoCard(
          radius: 24,
          padding: const EdgeInsets.all(20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: PimpoColors.teal.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.badge_rounded, size: 19, color: PimpoColors.mint),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            widget.firstLaunch ? 'Set up your profile' : 'Mesh profile',
                            style: context.pStyle(size: 18, weight: FontWeight.w800),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            widget.firstLaunch
                                ? 'Pick a name and @handle — stored only on this device.'
                                : 'Edit how neighbours see you on the mesh.',
                            style: context.pStyle(size: 11.5, color: context.pMuted),
                          ),
                        ],
                      ),
                    ),
                    PimpoIconButton(
                      icon: Icons.close_rounded,
                      size: 32,
                      onTap: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text('Display name', style: context.pStyle(size: 11.5, weight: FontWeight.w800)),
                const SizedBox(height: 6),
                TextField(
                  controller: _name,
                  style: context.pStyle(size: 13),
                  textInputAction: TextInputAction.next,
                  decoration: _decoration(context, 'Your name on the mesh'),
                ),
                const SizedBox(height: 12),
                Text('Handle', style: context.pStyle(size: 11.5, weight: FontWeight.w800)),
                const SizedBox(height: 6),
                TextField(
                  controller: _handle,
                  style: context.pStyle(size: 13),
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _save(),
                  decoration: _decoration(context, 'riverside_addie', prefixText: '@'),
                ),
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: context.pField,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: context.pLine),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          const Icon(Icons.key_rounded, size: 15, color: PimpoColors.mint),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '12-WORD RECOVERY PHRASE',
                              style: context.pStyle(
                                size: 10,
                                weight: FontWeight.w800,
                                letterSpacing: 0.8,
                                color: context.pMuted,
                              ),
                            ),
                          ),
                          PimpoIconButton(
                            icon: Icons.copy_rounded,
                            tooltip: 'Copy recovery phrase',
                            size: 30,
                            background: PimpoColors.teal.withValues(alpha: 0.14),
                            color: PimpoColors.mint,
                            onTap: _copyPhrase,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: <Widget>[
                          for (int i = 0; i < controller.crypto.recoveryWords.length; i++)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                              decoration: BoxDecoration(
                                color: context.pCard,
                                borderRadius: BorderRadius.circular(9),
                                border: Border.all(color: context.pLine),
                              ),
                              child: Text(
                                '${i + 1}. ${controller.crypto.recoveryWords[i]}',
                                style: context.pStyle(size: 11, weight: FontWeight.w600),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Node ${controller.crypto.nodeId} • Ed25519 public key ${controller.crypto.publicKey.substring(0, 12)}…',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.pStyle(size: 10, color: context.pMuted, height: 1.35),
                      ),
                    ],
                  ),
                ),
                if (_error != null) ...<Widget>[
                  const SizedBox(height: 10),
                  Text(
                    _error!,
                    style: context.pStyle(size: 12, weight: FontWeight.w700, color: PimpoColors.coral),
                  ),
                ],
                const SizedBox(height: 16),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: GradientButton(
                        label: widget.firstLaunch ? 'Not now' : 'Cancel',
                        height: 44,
                        expand: true,
                        gradient: LinearGradient(colors: <Color>[context.pField, context.pField]),
                        foreground: context.pInk,
                        onPressed: _saving ? null : () => Navigator.of(context).pop(),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: GradientButton(
                        label: _saving ? 'Saving…' : 'Save profile',
                        icon: Icons.check_rounded,
                        height: 44,
                        expand: true,
                        onPressed: _saving ? null : _save,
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

class _SosTopButton extends StatelessWidget {
  const _SosTopButton({required this.active, required this.onTap});

  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          decoration: BoxDecoration(
            gradient: PimpoColors.coralGradient,
            borderRadius: BorderRadius.circular(12),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: PimpoColors.coral.withValues(alpha: active ? 0.55 : 0.32),
                blurRadius: active ? 18 : 12,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(Icons.sos_rounded, size: 17, color: Colors.white),
              const SizedBox(width: 5),
              Text(
                'SOS',
                style: context.pStyle(
                  size: 12.5,
                  weight: FontWeight.w800,
                  color: Colors.white,
                  letterSpacing: 0.4,
                ),
              ),
            ],
          ),
        ),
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
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 2, 8, 10),
            child: Text(
              'MESH MODULES',
              style: context.pStyle(
                size: 10,
                weight: FontWeight.w800,
                letterSpacing: 1.1,
                color: context.pMuted,
              ),
            ),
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
                    badge: i == 1 && unread > 0
                        ? '$unread'
                        : (i == 6 && controller.hasActiveSos ? 'LIVE' : null),
                    onTap: () => controller.selectTab(i),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: context.pField,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: context.pLine),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const Icon(Icons.sensors_rounded, size: 14, color: PimpoColors.mint),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '${controller.activeNodeCount} peers',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.pStyle(size: 11.5, weight: FontWeight.w800),
                      ),
                    ),
                    Text(
                      controller.rangeLabel,
                      style: context.pStyle(size: 10.5, weight: FontWeight.w700, color: context.pMuted),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${controller.relayMode ? 'Relay on' : 'Relay off'} • DTN ${controller.queuedDtnCount}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.pStyle(size: 10.5, color: context.pMuted),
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
    final bool sos = label == 'SOS';
    final Gradient gradient = sos ? PimpoColors.coralGradient : PimpoColors.tealGradient;
    final Color fg = selected ? (sos ? Colors.white : PimpoColors.ink) : context.pInk;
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
            gradient: selected ? gradient : null,
            color: selected ? null : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            boxShadow: selected
                ? <BoxShadow>[
                    BoxShadow(
                      color: (sos ? PimpoColors.coral : PimpoColors.teal).withValues(alpha: 0.28),
                      blurRadius: 16,
                      offset: const Offset(0, 7),
                    ),
                  ]
                : null,
          ),
          child: Row(
            children: <Widget>[
              Icon(
                icon,
                size: 20,
                color: selected ? fg : (sos ? PimpoColors.coral : context.pMuted),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.pStyle(
                    size: 13,
                    weight: selected ? FontWeight.w800 : FontWeight.w600,
                    color: selected ? fg : context.pInk,
                  ),
                ),
              ),
              if (badge != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: selected
                        ? Colors.white.withValues(alpha: 0.26)
                        : (sos ? PimpoColors.coral : PimpoColors.teal).withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    badge!,
                    style: context.pStyle(
                      size: 9,
                      weight: FontWeight.w800,
                      color: selected ? fg : (sos ? PimpoColors.coral : context.pAccent),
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
                indicator: i == 1 && unread > 0
                    ? '$unread'
                    : (i == 6 && controller.hasActiveSos ? '!' : null),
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
    final bool sos = label == 'SOS';
    final Color accent = sos ? PimpoColors.coral : context.pAccent;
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
                    width: 38,
                    height: 28,
                    decoration: BoxDecoration(
                      color: selected
                          ? (sos ? PimpoColors.coral : PimpoColors.teal.withValues(alpha: 0.20))
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      icon,
                      size: 19,
                      color: selected ? (sos ? Colors.white : accent) : context.pMuted,
                    ),
                  ),
                  if (indicator != null)
                    Positioned(
                      right: -5,
                      top: -4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                        constraints: const BoxConstraints(minWidth: 14),
                        decoration: BoxDecoration(
                          color: sos ? PimpoColors.coral : PimpoColors.coral,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: context.pCard, width: 1.5),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          indicator!,
                          style: context.pStyle(
                            size: 8,
                            weight: FontWeight.w800,
                            color: Colors.white,
                            height: 1.1,
                          ),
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
                  size: 9.5,
                  weight: selected ? FontWeight.w800 : FontWeight.w600,
                  color: selected ? (sos ? PimpoColors.coral : context.pInk) : context.pMuted,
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
