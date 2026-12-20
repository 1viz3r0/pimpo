import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/theme.dart';
import '../core/user_profile_sheet.dart';
import '../core/v8_widgets.dart';
import '../core/widgets.dart';
import 'chats_screen.dart';
import 'qr_screen.dart';

/// v0.9.5 GPS Radar: fixed indoor/outdoor chain, exact distances, radius chips.
class RadarScreen extends StatefulWidget {
  const RadarScreen({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<RadarScreen> createState() => _RadarScreenState();
}

class _RadarScreenState extends State<RadarScreen> {
  Timer? _ticker;

  PimpoController get controller => widget.controller;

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

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (BuildContext context, Widget? _) {
        final bool hasLocation = controller.myLat != null && controller.myLng != null;
        final List<UserProfile> visible = controller.radarProfiles;
        final List<(UserProfile, double?)> entries = <(UserProfile, double?)>[
          for (final UserProfile profile in visible) (profile, controller.distanceKmTo(profile)),
        ];
        final double radius = controller.radarRadiusKm;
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
                        Row(
                          children: <Widget>[
                            Container(width: 5, height: 20, color: PimpoColors.cobalt),
                            const SizedBox(width: 7),
                            Text(
                              'LIVE RADAR',
                              style: context.pMono(size: 13, weight: FontWeight.w900, color: context.pInk, letterSpacing: 1.1),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          hasLocation
                              ? 'LIVE GPS · ${controller.myAccuracy == null ? 'accuracy pending' : '±${controller.myAccuracy!.round()} m accuracy'}'
                              : 'LIVE GPS · waiting for a fix',
                          style: context.pMono(
                            size: 8.5,
                            weight: FontWeight.w700,
                            color: hasLocation ? PimpoColors.mint : context.pMuted,
                          ),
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
              _RadarScope(controller: controller, entries: entries, onOpenProfile: _openProfile),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: context.pZineCard(radius: 16),
                child: Column(
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        const Icon(Icons.radar_rounded, size: 17, color: PimpoColors.vermilion),
                        const SizedBox(width: 6),
                        Text('Radius', style: context.pStyle(size: 12, weight: FontWeight.w700)),
                        const Spacer(),
                        Text(
                          radius <= 0 ? 'ALL' : '${radius.round()} km',
                          style: context.pMono(size: 11, weight: FontWeight.w800, color: PimpoColors.vermilion),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: <Widget>[
                        for (final (String label, double km) in const <(String, double)>[
                          ('1 km', 1),
                          ('10 km', 10),
                          ('All', 0),
                        ]) ...<Widget>[
                          Expanded(
                            child: V8PillButton(
                              label: label,
                              color: PimpoColors.vermilion,
                              filled: radius <= 0 ? km == 0 : (radius - km).abs() < 0.01,
                              height: 32,
                              fontSize: 10.5,
                              expand: true,
                              onTap: () => controller.setRadarRadiusKm(km),
                            ),
                          ),
                          if (km != 0) const SizedBox(width: 7),
                        ],
                      ],
                    ),
                    const SizedBox(height: 10),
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
                        MaterialPageRoute<void>(builder: (_) => QrScreen(controller: controller, initialScan: true)),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              V8SectionHeader(
                title: 'NEARBY PEOPLE',
                subtitle: '${entries.length} visible',
                accent: PimpoColors.vermilion,
                icon: Icons.people_alt_rounded,
              ),
              const SizedBox(height: 8),
              if (entries.isEmpty)
                V8EmptyHint(
                  icon: Icons.radar_rounded,
                  title: hasLocation ? 'No one visible' : 'Location needed',
                  message: hasLocation
                      ? 'People with Radar on and a valid GPS fix appear here.'
                      : 'Tap Refresh GPS to get a fix and load nearby people.',
                )
              else
                for (final (UserProfile profile, double? distance) in entries)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: _NearbyTile(
                      controller: controller,
                      profile: profile,
                      distanceKm: distance,
                      onOpen: () => _openProfile(context, profile),
                    ),
                  ),
            ],
          ),
        );
      },
    );
  }
}

class _RadarScope extends StatelessWidget {
  const _RadarScope({required this.controller, required this.entries, required this.onOpenProfile});

  final PimpoController controller;
  final List<(UserProfile, double?)> entries;
  final void Function(BuildContext, UserProfile) onOpenProfile;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double size = math.min(constraints.maxWidth, 320);
        double maxKm = 1;
        for (final (UserProfile _, double? km) in entries) {
          if (km != null && km > maxKm) maxKm = km;
        }
        final double span = controller.radarRadiusKm > 0 ? controller.radarRadiusKm : maxKm;
        return Center(
          child: SizedBox(
            width: size,
            height: size,
            child: Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                CustomPaint(
                  size: Size.square(size),
                  painter: _RadarPainter(
                    line: context.pLine,
                    ring: PimpoColors.vermilion.withValues(alpha: context.pDark ? 0.35 : 0.45),
                    sweep: PimpoColors.vermilion.withValues(alpha: context.pDark ? 0.14 : 0.18),
                  ),
                ),
                Positioned(
                  left: 10,
                  top: 8,
                  child: Text(
                    controller.radarRadiusKm <= 0 ? 'ALL' : '${controller.radarRadiusKm.round()} KM',
                    style: context.pMono(size: 18, weight: FontWeight.w800, color: context.pInk),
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
                for (final (UserProfile profile, double? _) in entries.take(32))
                  _RadarDot(
                    controller: controller,
                    profile: profile,
                    size: size,
                    spanKm: span,
                    onTap: () => onOpenProfile(context, profile),
                  ),
                Center(
                  child: Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: PimpoColors.cobalt,
                      shape: BoxShape.circle,
                      border: Border.all(color: context.pBg, width: 3),
                    ),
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

class _RadarDot extends StatelessWidget {
  const _RadarDot({
    required this.controller,
    required this.profile,
    required this.size,
    required this.spanKm,
    required this.onTap,
  });

  final PimpoController controller;
  final UserProfile profile;
  final double size;
  final double spanKm;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final double center = size / 2;
    final double radius = center - 24;
    final double? distance = controller.distanceKmTo(profile);
    final double safeSpan = spanKm <= 0 ? 1 : spanKm;
    final double fraction = distance == null
        ? 0.94
        : (distance / safeSpan).clamp(0.08, 1.0).toDouble();
    final double angle = controller.radarAngleFor(profile);
    final double x = center + math.cos(angle) * fraction * radius;
    final double y = center + math.sin(angle) * fraction * radius;
    return Positioned(
      left: x - 17,
      top: y - 17,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 34,
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: context.pCard,
            shape: BoxShape.circle,
            border: Border.all(color: PimpoColors.vermilion, width: 1.5),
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
        ),
      ),
    );
  }
}

class _NearbyTile extends StatelessWidget {
  const _NearbyTile({
    required this.controller,
    required this.profile,
    required this.distanceKm,
    required this.onOpen,
  });

  final PimpoController controller;
  final UserProfile profile;
  final double? distanceKm;
  final VoidCallback onOpen;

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
      borderRadius: BorderRadius.circular(17),
      onTap: onOpen,
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 9, 9, 9),
        decoration: context.pZineCard(radius: 16),
        child: Row(
          children: <Widget>[
            Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                AvatarCircle(
                  name: profile.displayName,
                  size: 40,
                  imageUrl: profile.avatarUrl,
                  cacheKey: profile.id,
                ),
                Positioned(
                  right: -1,
                  bottom: -1,
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(color: context.pCard, shape: BoxShape.circle),
                    child: PresenceDot(state: pimpoPresenceInfo(profile).state, size: 9),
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
                          style: context.pStyle(size: 12.5, weight: FontWeight.w800),
                        ),
                      ),
                      if (profile.isAdmin) ...<Widget>[
                        const SizedBox(width: 4),
                        const PimpoBadge(label: 'ADMIN', color: PimpoColors.violet, filled: true, fontSize: 7),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          '@${profile.handle}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.pMono(size: 8.5, color: context.pMuted),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        distanceKm == null ? 'distance pending' : pimpoFormatDistanceKm(distanceKm!),
                        style: context.pMono(size: 8.5, weight: FontWeight.w700, color: PimpoColors.vermilion),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Text(state, style: context.pMono(size: 7.8, weight: FontWeight.w800, color: tone)),
                const SizedBox(height: 3),
                V8PillButton(
                  label: cooling ? '${cooldown}s' : 'Wave',
                  icon: cooling ? Icons.timer_outlined : Icons.waving_hand_rounded,
                  color: cooling ? PimpoColors.mint : PimpoColors.vermilion,
                  filled: cooling,
                  height: 27,
                  fontSize: 9,
                  onTap: cooling
                      ? null
                      : () async {
                          final bool ok = await controller.waveUser(profile);
                          if (context.mounted) {
                            showPimpoToast(
                              context,
                              ok ? 'Wave sent to ${profile.displayName}.' : 'Could not wave right now.',
                              coral: !ok,
                            );
                          }
                        },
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
  const _RadarPainter({required this.line, required this.ring, required this.sweep});

  final Color line;
  final Color ring;
  final Color sweep;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double radius = math.min(size.width, size.height) / 2 - 2;
    final Paint border = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = line;
    final Paint ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = ring;
    canvas.drawCircle(center, radius, border);
    for (final double factor in <double>[0.33, 0.66]) {
      canvas.drawCircle(center, radius * factor, ringPaint);
    }
    canvas.drawLine(Offset(center.dx - radius, center.dy), Offset(center.dx + radius, center.dy), border);
    canvas.drawLine(Offset(center.dx, center.dy - radius), Offset(center.dx, center.dy + radius), border);
    final Path wedge = Path()
      ..moveTo(center.dx, center.dy)
      ..arcTo(Rect.fromCircle(center: center, radius: radius), -0.55, 1.1, false)
      ..close();
    canvas.drawPath(wedge, Paint()..color = sweep);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..shader = SweepGradient(
          colors: <Color>[PimpoColors.vermilion.withValues(alpha: 0.0), PimpoColors.vermilion.withValues(alpha: 0.65)],
          stops: const <double>[0.55, 1.0],
          transform: const GradientRotation(-math.pi / 2),
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );
  }

  @override
  bool shouldRepaint(covariant _RadarPainter oldDelegate) =>
      oldDelegate.line != line || oldDelegate.ring != ring || oldDelegate.sweep != sweep;
}
