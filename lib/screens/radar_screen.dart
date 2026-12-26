import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/see_more_widgets.dart';
import '../core/theme.dart';
import '../core/user_profile_sheet.dart';
import '../core/v8_widgets.dart';
import '../core/widgets.dart';
import '../features/v1_pack/motion_kit.dart';
import '../features/v1_pack/safety_privacy_pack.dart';
import 'chats_screen.dart';
import 'qr_screen.dart';

/// v0.9.6 super-precise WGS-84 Radar: all users, exact distance sorting,
/// true bearing pin placement, NEARBY & LOCATED + OTHER USERS dark cards.
class RadarScreen extends StatefulWidget {
  const RadarScreen({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<RadarScreen> createState() => _RadarScreenState();
}

class _RadarScreenState extends State<RadarScreen> with TickerProviderStateMixin {
  Timer? _ticker;
  late final AnimationController _sweep = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  )..repeat();

  PimpoController get controller => widget.controller;
  bool _othersExpanded = false;
  bool _markedSafe = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) controller.setRadarTabActive(true);
    });
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && controller.hasWaveCooldowns) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _sweep.dispose();
    controller.setRadarTabActive(false);
    super.dispose();
  }

  void _openProfile(BuildContext context, UserProfile profile) {
    showUserProfileSheet(
      context,
      controller,
      profile,
      onOpenChat: (CircleThread thread) => openChatDetail(context, controller, thread),
    );
  }

  Future<void> _openDm(BuildContext context, UserProfile profile) async {
    if (controller.isFriend(profile.id)) {
      final CircleThread? thread = controller.openDirectWithProfile(profile);
      if (thread != null && context.mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => ChatDetailScreen(controller: controller, threadId: thread.id),
          ),
        );
      }
      return;
    }
    if (context.mounted) {
      showPimpoToast(
        context,
        'Wave first to connect with @${profile.handle.isEmpty ? profile.displayName : profile.handle}.',
      );
      _openProfile(context, profile);
    }
  }

  Future<void> _wave(BuildContext context, UserProfile profile) async {
    final bool ok = await controller.waveUser(profile);
    if (context.mounted) {
      showPimpoToast(
        context,
        ok ? 'Wave sent to ${profile.displayName}.' : 'Could not wave right now.',
        coral: !ok,
      );
    }
  }

  String _freshness(UserProfile profile) {
    final DateTime? at = profile.locationUpdatedAt ?? profile.lastSeen ?? profile.realLastSeen;
    if (at == null) return 'GPS freshness unknown';
    return 'GPS updated ${pimpoAgo(at)}';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (BuildContext context, Widget? _) {
        final bool hasLocation = controller.myLat != null && controller.myLng != null;
        final List<UserProfile> located = controller.radarProfiles;
        final List<UserProfile> others = controller.otherRadarProfiles;
        final List<(UserProfile, double?)> entries = <(UserProfile, double?)>[
          for (final UserProfile profile in located) (profile, controller.distanceMetersTo(profile)),
        ];
        return RefreshIndicator(
          color: PimpoColors.cobalt,
          backgroundColor: context.pCard,
          onRefresh: () async {
            await controller.refresh();
            if (controller.showOnRadar) await controller.refreshRadarLocation();
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: <Widget>[
                              Container(width: 5, height: 20, color: PimpoColors.cobalt),
                              const SizedBox(width: 7),
                              TextDecodeWidget(
                                text: 'LIVE RADAR',
                                style: context.pMono(size: 13, weight: FontWeight.w900, color: context.pInk, letterSpacing: 1.1),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          hasLocation
                              ? 'WGS-84 GPS · ${controller.myAccuracy == null ? 'accuracy pending' : '±${controller.myAccuracy!.round()} m accuracy'}'
                              : 'WGS-84 GPS · waiting for a fix',
                          style: context.pMono(
                            size: 8.5,
                            weight: FontWeight.w700,
                            color: hasLocation ? PimpoColors.mint : context.pMuted,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: <Widget>[
                            OdometerNumber(
                              value: located
                                  .where((UserProfile p) => p.isOnlinePresence)
                                  .length,
                              style: context.pMono(
                                size: 9.2,
                                weight: FontWeight.w900,
                                color: PimpoColors.mint,
                              ),
                            ),
                            Text(
                              ' online · ',
                              style: context.pMono(
                                size: 9,
                                weight: FontWeight.w700,
                                color: context.pMuted,
                              ),
                            ),
                            OdometerNumber(
                              value: entries.length,
                              style: context.pMono(
                                size: 9.2,
                                weight: FontWeight.w900,
                                color: PimpoColors.vermilion,
                              ),
                            ),
                            Text(
                              ' active',
                              style: context.pMono(
                                size: 9,
                                weight: FontWeight.w700,
                                color: context.pMuted,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  V8PillButton(
                    label: controller.radarLocating ? 'Locating…' : 'Refresh GPS',
                    icon: controller.radarLocating ? Icons.sync_rounded : Icons.my_location_rounded,
                    color: PimpoColors.vermilion,
                    filled: true,
                    height: 34,
                    fontSize: 10,
                    onTap: controller.radarLocating
                        ? null
                        : () async {
                            await controller.refreshRadarLocation();
                            if (!context.mounted) return;
                            final String? err = controller.radarSyncError;
                            if (err != null && err.isNotEmpty) {
                              showPimpoToast(context, err, coral: true);
                            } else if (controller.myLat == null) {
                              showPimpoToast(context, 'Could not get location. Check permissions.', coral: true);
                            }
                          },
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: <Widget>[
                    V1LocationChip(controller: controller),
                    const SizedBox(width: 8),
                    V8PillButton(
                      label: 'Walk Me Home',
                      icon: Icons.directions_walk_rounded,
                      color: PimpoColors.violet,
                      height: 34,
                      fontSize: 10,
                      onTap: () => unawaited(showWalkMeHomeSheet(context, controller)),
                    ),
                    ListenableBuilder(
                      listenable: V1WalkService.instance,
                      builder: (BuildContext context, Widget? _) {
                        final V1WalkSession? walk = V1WalkService.instance.active;
                        if (walk == null || walk.status == 'alert') {
                          return const SizedBox.shrink();
                        }
                        return Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: V8PillButton(
                            label: "I'm Safe",
                            icon: Icons.shield_rounded,
                            color: PimpoColors.mint,
                            filled: true,
                            height: 34,
                            fontSize: 10,
                            onTap: () async {
                              await V1WalkService.instance.markSafe();
                              if (!context.mounted) return;
                              setState(() => _markedSafe = true);
                              showPimpoToast(context, 'Marked safe. Walk closed.');
                            },
                          ),
                        );
                      },
                    ),
                    if (_markedSafe) ...<Widget>[
                      const SizedBox(width: 8),
                      const AnimatedCheckmark(size: 20, color: PimpoColors.mint),
                    ],
                  ],
                ),
              ),
              if (controller.radarSyncError != null && controller.radarSyncError!.isNotEmpty) ...<Widget>[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.fromLTRB(10, 7, 6, 7),
                  decoration: BoxDecoration(
                    color: PimpoColors.marigold.withValues(alpha: context.pDark ? 0.14 : 0.10),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: PimpoColors.marigold.withValues(alpha: 0.5)),
                  ),
                  child: Row(
                    children: <Widget>[
                      const Icon(Icons.gps_not_fixed_rounded, size: 15, color: PimpoColors.marigold),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          controller.radarSyncError!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: context.pStyle(size: 10, weight: FontWeight.w600, color: context.pInk),
                        ),
                      ),
                      InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: controller.radarLocating ? null : () => controller.refreshRadarLocation(),
                        child: const Padding(
                          padding: EdgeInsets.all(4),
                          child: Icon(Icons.refresh_rounded, size: 16, color: PimpoColors.marigold),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              _RadarScope(controller: controller, entries: entries, onOpenProfile: _openProfile, sweep: _sweep),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Text('INNER <250 m', style: context.pMono(size: 7.8, weight: FontWeight.w800, color: context.pMuted)),
                  Text('MIDDLE 250 m–2 km', style: context.pMono(size: 7.8, weight: FontWeight.w800, color: context.pMuted)),
                  Text('OUTER >2 km', style: context.pMono(size: 7.8, weight: FontWeight.w800, color: context.pMuted)),
                ],
              ),
              if (entries.isNotEmpty) ...<Widget>[
                const SizedBox(height: 12),
                const V8SectionHeader(
                  title: 'FEATURED ON RADAR',
                  subtitle: 'Closest active people',
                  accent: PimpoColors.cobalt,
                  icon: Icons.auto_awesome_rounded,
                ),
                DepthCarousel(
                  height: 86,
                  itemCount: entries.length,
                  viewportFraction: 0.78,
                  itemBuilder: (BuildContext context, int index) {
                    final (UserProfile profile, double? meters) = entries[index];
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => _openProfile(context, profile),
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                          decoration: context.pZineCard(radius: 14, shadow: false),
                          child: Row(
                            children: <Widget>[
                              AvatarCircle(
                                name: profile.displayName,
                                size: 38,
                                imageUrl: profile.avatarUrl,
                                cacheKey: profile.id,
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      profile.displayName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.pStyle(size: 12, weight: FontWeight.w800),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      pimpoFormatExactMeters(meters),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.pMono(
                                        size: 8.8,
                                        weight: FontWeight.w800,
                                        color: PimpoColors.cobalt,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(Icons.chevron_right_rounded, size: 18, color: PimpoColors.cobalt),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: context.pZineCard(radius: 16),
                child: Column(
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text('Show on Radar', style: context.pStyle(size: 11.5, weight: FontWeight.w700)),
                              Text(
                                controller.showOnRadar ? 'Visible' : 'Hidden',
                                style: context.pMono(size: 8.5, color: context.pMuted),
                              ),
                            ],
                          ),
                        ),
                        PimpoToggle(
                          value: controller.showOnRadar,
                          activeColor: PimpoColors.mint,
                          onChanged: (bool value) => controller.setShowOnRadar(value),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  Expanded(
                    child: V8PillButton(
                      label: 'My QR Pass',
                      icon: Icons.qr_code_2_rounded,
                      color: PimpoColors.cobalt,
                      filled: true,
                      height: 40,
                      fontSize: 11,
                      expand: true,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(builder: (_) => QrScreen(controller: controller)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: V8PillButton(
                      label: 'Scan QR',
                      icon: Icons.qr_code_scanner_rounded,
                      color: PimpoColors.jade,
                      height: 40,
                      fontSize: 11,
                      expand: true,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(builder: (_) => QrScannerScreen(controller: controller)),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _darkSectionCard(
                title: 'NEARBY & LOCATED',
                count: entries.length,
                subtitle: 'GPS-active · closest first',
                icon: Icons.radar_rounded,
                accent: PimpoColors.vermilion,
                emptyText: hasLocation
                    ? 'No one has Radar on with a valid GPS fix yet.'
                    : 'Tap Refresh GPS to get your fix and measure everyone.',
                children: entries.isEmpty
                    ? const <Widget>[]
                    : <Widget>[
                        SeeMoreList(
                          visibleCount: 5,
                          spacing: 7,
                          children: <Widget>[
                            for (final (UserProfile profile, double? meters) in entries)
                              _RadarPersonTile(
                                controller: controller,
                                profile: profile,
                                distanceLabel: pimpoFormatExactMeters(meters),
                                subtitle: _freshness(profile),
                                onOpen: () => _openProfile(context, profile),
                                onWave: () => unawaited(_wave(context, profile)),
                                onDm: () => unawaited(_openDm(context, profile)),
                              ),
                          ],
                        ),
                      ],
              ),
              const SizedBox(height: 12),
              _darkSectionCard(
                title: 'OTHERS (WAITING FOR GPS)',
                count: others.length,
                subtitle: 'remaining · everyone is reachable',
                icon: Icons.people_alt_rounded,
                accent: PimpoColors.cobalt,
                emptyText: 'Everyone in the network is located on Radar.',
                collapsed: !_othersExpanded,
                onToggle: () => setState(() => _othersExpanded = !_othersExpanded),
                children: others.isEmpty
                    ? const <Widget>[]
                    : <Widget>[
                        SeeMoreList(
                          visibleCount: 5,
                          spacing: 7,
                          children: <Widget>[
                            for (final UserProfile profile in others)
                              _RadarPersonTile(
                                controller: controller,
                                profile: profile,
                                distanceLabel: profile.showOnRadar ? 'NO GPS' : 'RADAR OFF',
                                subtitle: profile.showOnRadar
                                    ? 'No GPS fix yet'
                                    : 'Location off / hidden from Radar',
                                onOpen: () => _openProfile(context, profile),
                                onWave: () => unawaited(_wave(context, profile)),
                                onDm: () => unawaited(_openDm(context, profile)),
                              ),
                          ],
                        ),
                      ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _darkSectionCard({
    required String title,
    required String subtitle,
    int? count,
    required IconData icon,
    required Color accent,
    required String emptyText,
    required List<Widget> children,
    bool collapsed = false,
    VoidCallback? onToggle,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(
        color: const Color(0xFF141418),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF26262E)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onToggle,
            child: Row(
              children: <Widget>[
                Icon(icon, size: 17, color: accent),
                const SizedBox(width: 7),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFFEDEAE2),
                          fontSize: 10.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: <Widget>[
                          if (count != null) ...<Widget>[
                            OdometerNumber(
                              value: count,
                              style: context.pMono(
                                size: 8.5,
                                weight: FontWeight.w800,
                                color: const Color(0xFFA1A1AA),
                              ),
                            ),
                            const SizedBox(width: 4),
                          ],
                          Expanded(
                            child: Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFFA1A1AA),
                                fontSize: 8.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (onToggle != null)
                  Icon(
                    collapsed ? Icons.expand_more_rounded : Icons.expand_less_rounded,
                    size: 18,
                    color: const Color(0xFFA1A1AA),
                  ),
              ],
            ),
          ),
          if (collapsed) const SizedBox.shrink() else ...<Widget>[
          const SizedBox(height: 10),
          if (children.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF1C1C22),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF26262E)),
              ),
              child: Text(
                emptyText,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFFA1A1AA), fontSize: 10.5, height: 1.35),
              ),
            )
          else
            ...children,
          ],
        ],
      ),
    );
  }
}

String pimpoFormatExactMeters(double? meters) {
  if (meters == null) return 'GPS needed';
  if (meters < 1000) return '${meters.round()} m';
  return '${(meters / 1000).toStringAsFixed(1)} km';
}

class _RadarScope extends StatelessWidget {
  const _RadarScope({
    required this.controller,
    required this.entries,
    required this.onOpenProfile,
    required this.sweep,
  });

  final PimpoController controller;
  final List<(UserProfile, double?)> entries;
  final void Function(BuildContext, UserProfile) onOpenProfile;
  final Animation<double> sweep;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double size = math.min(constraints.maxWidth, 330);
        double maxMeters = 250;
        for (final (UserProfile _, double? meters) in entries) {
          if (meters != null && meters > maxMeters) maxMeters = meters;
        }
        return Center(
          child: SizedBox(
            width: size,
            height: size,
            child: Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                AnimatedBuilder(
                  animation: sweep,
                  builder: (BuildContext context, Widget? _) {
                    final double angle = sweep.value * 2 * math.pi;
                    return CustomPaint(
                      size: Size.square(size),
                      painter: _RadarPainter(
                        line: context.pLine,
                        ring: PimpoColors.cobalt.withValues(alpha: context.pDark ? 0.40 : 0.45),
                        sweep: PimpoColors.cobalt.withValues(alpha: context.pDark ? 0.12 : 0.14),
                        sweepAngle: angle,
                        pulse: 0.5 + 0.5 * math.sin(angle * 2),
                      ),
                    );
                  },
                ),
                Positioned(
                  left: 10,
                  top: 8,
                  child: Text(
                    'ALL PEOPLE',
                    style: context.pMono(size: 14, weight: FontWeight.w800, color: context.pInk),
                  ),
                ),
                Positioned(
                  right: 10,
                  top: 10,
                  child: PimpoBadge(
                    label: controller.myLat == null
                        ? 'NO GPS'
                        : (controller.myAccuracy == null
                            ? 'GPS LOCK'
                            : 'GPS ±${controller.myAccuracy!.round()} m'),
                    color: controller.myLat == null ? PimpoColors.marigold : PimpoColors.mint,
                    icon: Icons.gps_fixed_rounded,
                  ),
                ),
                for (final (UserProfile profile, double? meters) in entries)
                  _RadarDot(
                    controller: controller,
                    profile: profile,
                    distanceMeters: meters,
                    maxMeters: maxMeters,
                    size: size,
                    sweep: sweep,
                    onTap: () => onOpenProfile(context, profile),
                  ),
                Center(
                  child: AnimatedBuilder(
                    animation: sweep,
                    builder: (BuildContext context, Widget? _) {
                      final double pulse = 0.5 + 0.5 * math.sin(sweep.value * 2 * math.pi * 2);
                      return Container(
                        width: 14 + pulse * 6,
                        height: 14 + pulse * 6,
                        decoration: BoxDecoration(
                          color: PimpoColors.cobalt.withValues(alpha: 0.25 + pulse * 0.25),
                          shape: BoxShape.circle,
                        ),
                        alignment: Alignment.center,
                        child: Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            color: PimpoColors.mint,
                            shape: BoxShape.circle,
                            border: Border.all(color: context.pBg, width: 2.5),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

double _radarFraction(double? meters, double maxMeters) {
  if (meters == null) return 0.94;
  if (meters < 250) {
    return (0.06 + 0.26 * (meters / 250.0)).clamp(0.06, 0.32).toDouble();
  }
  if (meters <= 2000) {
    return (0.36 + 0.28 * ((meters - 250.0) / 1750.0)).clamp(0.36, 0.64).toDouble();
  }
  final double upper = maxMeters > 2000 ? maxMeters : 2000;
  double t = 0;
  if (upper > 2000) {
    t = math.log(meters / 2000.0) / math.log(upper / 2000.0);
  }
  return (0.70 + 0.26 * t.clamp(0.0, 1.0)).clamp(0.70, 0.96).toDouble();
}

class _RadarDot extends StatelessWidget {
  const _RadarDot({
    required this.controller,
    required this.profile,
    required this.distanceMeters,
    required this.maxMeters,
    required this.size,
    required this.sweep,
    required this.onTap,
  });

  final PimpoController controller;
  final UserProfile profile;
  final double? distanceMeters;
  final double maxMeters;
  final double size;
  final Animation<double> sweep;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final double center = size / 2;
    final double radius = center - 24;
    final double fraction = _radarFraction(distanceMeters, maxMeters);
    final double? trueBearing = controller.bearingDegreesTo(profile);
    final double bearingDeg = trueBearing ?? (controller.radarAngleFor(profile) * 180.0 / math.pi);
    final double rad = bearingDeg * math.pi / 180.0;
    final double x = center + math.sin(rad) * fraction * radius;
    final double y = center - math.cos(rad) * fraction * radius;
    return Positioned(
      left: x - 32,
      top: y - 17,
      width: 64,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          GestureDetector(
            onTap: onTap,
            child: AnimatedBuilder(
              animation: sweep,
              builder: (BuildContext context, Widget? _) {
                final double beamAngle = sweep.value * 2 * math.pi;
                final double pinAngle = (rad - math.pi / 2) % (2 * math.pi);
                double diff = (beamAngle - pinAngle) % (2 * math.pi);
                if (diff < 0) diff += 2 * math.pi;
                final double closeness = math.cos(diff);
                final double highlight =
                    closeness > 0.82 ? ((closeness - 0.82) / 0.18).clamp(0.0, 1.0) : 0.0;
                return Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: context.pCard,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Color.lerp(PimpoColors.vermilion, PimpoColors.mint, highlight) ??
                          PimpoColors.vermilion,
                      width: 1.5 + highlight * 1.2,
                    ),
                    boxShadow: highlight > 0
                        ? <BoxShadow>[
                            BoxShadow(
                              color: PimpoColors.mint.withValues(alpha: highlight * 0.65),
                              blurRadius: 12 * highlight,
                              spreadRadius: 1.5 * highlight,
                            ),
                          ]
                        : null,
                  ),
                  child: Stack(
                clipBehavior: Clip.none,
                children: <Widget>[
                  AvatarCircle(
                    name: profile.displayName,
                    size: 27,
                    imageUrl: profile.avatarUrl,
                    cacheKey: profile.id,
                  ),
                  Positioned(
                    right: -1,
                    bottom: -1,
                    child: Container(
                      padding: const EdgeInsets.all(1.5),
                      decoration: BoxDecoration(color: context.pCard, shape: BoxShape.circle),
                      child: PresenceDot(state: pimpoPresenceInfo(profile).state, size: 8),
                    ),
                  ),
                ],
              ),
            );
              },
            ),
          ),
          const SizedBox(height: 1),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            decoration: BoxDecoration(
              color: const Color(0xFF0B0B0E).withValues(alpha: 0.82),
              borderRadius: BorderRadius.circular(5),
              border: Border.all(color: const Color(0xFF26262E)),
            ),
            child: Text(
              pimpoFormatExactMeters(distanceMeters),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xFFEDEAE2),
                fontSize: 7.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RadarPersonTile extends StatelessWidget {
  const _RadarPersonTile({
    required this.controller,
    required this.profile,
    required this.distanceLabel,
    required this.subtitle,
    required this.onOpen,
    required this.onWave,
    required this.onDm,
  });

  final PimpoController controller;
  final UserProfile profile;
  final String distanceLabel;
  final String subtitle;
  final VoidCallback onOpen;
  final VoidCallback onWave;
  final VoidCallback onDm;

  @override
  Widget build(BuildContext context) {
    final bool friend = controller.isFriend(profile.id);
    final bool incoming = controller.hasPendingIncomingFrom(profile.id);
    final bool outgoing = controller.hasPendingOutgoingTo(profile.id);
    final int cooldown = controller.waveCooldownRemaining(profile.id);
    final bool cooling = cooldown > 0;
    final String state = friend ? 'FRIEND' : (incoming ? 'REQUEST' : (outgoing ? 'PENDING' : 'NEW'));
    final Color tone = friend
        ? PimpoColors.mint
        : (incoming ? PimpoColors.cobalt : (outgoing ? PimpoColors.marigold : PimpoColors.violet));
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onOpen,
      child: Container(
        padding: const EdgeInsets.fromLTRB(9, 8, 9, 8),
        decoration: BoxDecoration(
          color: const Color(0xFF1C1C22),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFF26262E)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Stack(
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    AvatarCircle(
                      name: profile.displayName,
                      size: 38,
                      imageUrl: profile.avatarUrl,
                      cacheKey: profile.id,
                    ),
                    Positioned(
                      right: -1,
                      bottom: -1,
                      child: Container(
                        padding: const EdgeInsets.all(2),
                        decoration: const BoxDecoration(color: Color(0xFF1C1C22), shape: BoxShape.circle),
                        child: PresenceDot(state: pimpoPresenceInfo(profile).state, size: 8),
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Flexible(
                            child: Text(
                              profile.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Color(0xFFEDEAE2), fontSize: 12, fontWeight: FontWeight.w800),
                            ),
                          ),
                          if (profile.isAdmin) ...<Widget>[
                            const SizedBox(width: 4),
                            const PimpoBadge(label: 'ADMIN', color: PimpoColors.violet, filled: true, fontSize: 7),
                          ],
                        ],
                      ),
                      const SizedBox(height: 1),
                      Text(
                        '@${profile.handle.isEmpty ? profile.id : profile.handle}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Color(0xFFA1A1AA), fontSize: 8.5, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Color(0xFFA1A1AA), fontSize: 8.2, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    Text(
                      distanceLabel,
                      style: const TextStyle(color: Color(0xFFF43F5E), fontSize: 9.5, fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 2),
                    Text(state, style: TextStyle(color: tone, fontSize: 7.5, fontWeight: FontWeight.w800)),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 7),
            Row(
              children: <Widget>[
                Expanded(
                  child: V8PillButton(
                    label: cooling ? '${cooldown}s' : 'Wave',
                    icon: cooling ? Icons.timer_outlined : Icons.waving_hand_rounded,
                    color: cooling ? PimpoColors.mint : PimpoColors.vermilion,
                    filled: cooling,
                    height: 28,
                    fontSize: 9,
                    expand: true,
                    onTap: cooling ? null : onWave,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: V8PillButton(
                    label: 'DM',
                    icon: Icons.chat_bubble_rounded,
                    color: PimpoColors.jade,
                    height: 28,
                    fontSize: 9,
                    expand: true,
                    onTap: onDm,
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

class _RadarPainter extends CustomPainter {
  const _RadarPainter({
    required this.line,
    required this.ring,
    required this.sweep,
    required this.sweepAngle,
    required this.pulse,
  });

  final Color line;
  final Color ring;
  final Color sweep;
  final double sweepAngle;
  final double pulse;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double radius = math.min(size.width, size.height) / 2 - 2;
    final Rect circle = Rect.fromCircle(center: center, radius: radius);
    final Paint border = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = line;
    final Paint ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = ring;
    final Paint axisPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = line.withValues(alpha: 0.55);

    // Range bands: <250 m (inner), 250 m – 2 km (middle), >2 km (outer).
    canvas.drawCircle(
      center,
      radius,
      Paint()..color = PimpoColors.cobalt.withValues(alpha: 0.05),
    );
    canvas.drawCircle(center, radius, border);
    for (final double factor in <double>[0.33, 0.66]) {
      canvas.drawCircle(center, radius * factor, ringPaint);
    }
    // Crosshair axes.
    canvas.drawLine(Offset(center.dx - radius, center.dy), Offset(center.dx + radius, center.dy), axisPaint);
    canvas.drawLine(Offset(center.dx, center.dy - radius), Offset(center.dx, center.dy + radius), axisPaint);

    // Rotating 360-degree radar sweep beam.
    final Paint beam = Paint()
      ..shader = SweepGradient(
        colors: <Color>[
          PimpoColors.mint.withValues(alpha: 0.0),
          PimpoColors.cobalt.withValues(alpha: 0.18),
          PimpoColors.cobalt.withValues(alpha: 0.42),
          PimpoColors.mint.withValues(alpha: 0.62),
        ],
        stops: const <double>[0.55, 0.78, 0.94, 1.0],
        transform: GradientRotation(sweepAngle),
      ).createShader(circle);
    canvas.drawCircle(center, radius, beam);
    final Offset edge = center + Offset(math.cos(sweepAngle), math.sin(sweepAngle)) * radius;
    canvas.drawLine(
      center,
      edge,
      Paint()
        ..color = PimpoColors.mint.withValues(alpha: 0.7)
        ..strokeWidth = 1.6,
    );

    // Glowing outer rim synced to the sweep.
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..shader = SweepGradient(
          colors: <Color>[
            PimpoColors.cobalt.withValues(alpha: 0.0),
            PimpoColors.cobalt.withValues(alpha: 0.65),
            PimpoColors.mint.withValues(alpha: 0.85),
          ],
          stops: const <double>[0.6, 0.95, 1.0],
          transform: GradientRotation(sweepAngle),
        ).createShader(circle),
    );

    // Pulsing center beacon for your live GPS pin.
    canvas.drawCircle(
      center,
      radius * (0.07 + pulse * 0.05),
      Paint()..color = PimpoColors.mint.withValues(alpha: 0.12 + pulse * 0.14),
    );
    canvas.drawCircle(
      center,
      5 + pulse * 2,
      Paint()..color = PimpoColors.cobalt.withValues(alpha: 0.85),
    );
  }

  @override
  bool shouldRepaint(covariant _RadarPainter oldDelegate) =>
      oldDelegate.line != line ||
      oldDelegate.ring != ring ||
      oldDelegate.sweep != sweep ||
      oldDelegate.sweepAngle != sweepAngle ||
      oldDelegate.pulse != pulse;
}
