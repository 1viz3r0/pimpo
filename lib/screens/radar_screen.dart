import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/theme.dart';
import '../core/widgets.dart';

class RadarScreen extends StatefulWidget {
  const RadarScreen({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<RadarScreen> createState() => _RadarScreenState();
}

class _RadarScreenState extends State<RadarScreen> {
  @override
  Widget build(BuildContext context) {
    final PimpoController c = widget.controller;
    final List<UserProfile> nearby = c.radarProfiles;
    final bool hasLocation = c.myLat != null && c.myLng != null;
    return RefreshIndicator(
      color: PimpoColors.teal,
      onRefresh: () async {
        await c.refresh();
        if (c.showOnRadar) await c.refreshRadarLocation();
      },
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 22, 14, 36),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'Radar',
                            style: context.pStyle(size: 22, weight: FontWeight.w800, letterSpacing: -0.4),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Discover approved neighbours nearby. Location stays off until you turn it on.',
                            style: context.pStyle(size: 12.5, color: context.pMuted, height: 1.4),
                          ),
                        ],
                      ),
                    ),
                    PimpoIconButton(
                      icon: Icons.my_location_rounded,
                      tooltip: 'Refresh location',
                      size: 38,
                      color: context.pInk,
                      onTap: c.showOnRadar && !c.radarLocating
                          ? () async {
                              await c.refreshRadarLocation();
                              if (!mounted) return;
                              showPimpoToast(
                                context,
                                c.myLat == null ? 'Could not get your location. Check permissions.' : 'Location updated.',
                                coral: c.myLat == null,
                              );
                            }
                          : null,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                PimpoCard(
                  radius: 20,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: PimpoColors.teal.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(Icons.radar_rounded, size: 19, color: PimpoColors.mint),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  'Show on Radar',
                                  style: context.pStyle(size: 14, weight: FontWeight.w800),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  c.showOnRadar ? 'Visible to approved users within range' : 'Hidden — your position is not shared',
                                  style: context.pStyle(size: 11.5, color: context.pMuted),
                                ),
                              ],
                            ),
                          ),
                          PimpoToggle(
                            value: c.showOnRadar,
                            onChanged: (bool value) async {
                              await c.setShowOnRadar(value);
                              if (!mounted) return;
                              if (value && c.myLat == null) {
                                showPimpoToast(
                                  context,
                                  'Radar is on, but location is unavailable. Check GPS permissions.',
                                  coral: true,
                                );
                              } else {
                                showPimpoToast(context, value ? 'You are now visible on Radar.' : 'You are hidden from Radar.');
                              }
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              'Distance Slider',
                              style: context.pStyle(size: 12.5, weight: FontWeight.w800),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: PimpoColors.teal.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '${c.radarRadiusKm.round()} km',
                              style: context.pStyle(
                                size: 12,
                                weight: FontWeight.w800,
                                color: context.pAccent,
                              ),
                            ),
                          ),
                        ],
                      ),
                      SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          activeTrackColor: PimpoColors.mint,
                          inactiveTrackColor: context.pLine,
                          thumbColor: PimpoColors.teal,
                          overlayColor: PimpoColors.teal.withValues(alpha: 0.16),
                          trackHeight: 4,
                          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
                        ),
                        child: Slider(
                          value: c.radarRadiusKm.clamp(1.0, 50.0).toDouble(),
                          min: 1,
                          max: 50,
                          divisions: 49,
                          label: '${c.radarRadiusKm.round()} km',
                          onChanged: c.setRadarRadiusKm,
                        ),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: <Widget>[
                          Text('1 km', style: context.pStyle(size: 10.5, color: context.pMuted)),
                          Text('50 km', style: context.pStyle(size: 10.5, color: context.pMuted)),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Icon(Icons.shield_outlined, size: 14, color: context.pMuted),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Coordinates are rounded to 3 decimals (~110 m). Radar is optional and off by default.',
                              style: context.pStyle(size: 10.8, color: context.pMuted, height: 1.35),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                PimpoCard(
                  radius: 20,
                  padding: const EdgeInsets.all(16),
                  borderColor: c.backgroundScanEnabled ? PimpoColors.lime.withValues(alpha: 0.35) : null,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: PimpoColors.lime.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(Icons.radar_rounded, size: 19, color: PimpoColors.lime),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  c.backgroundScanEnabled ? 'BACKGROUND SCAN ON' : 'BACKGROUND SCAN OFF',
                                  style: context.pMono(size: 12, weight: FontWeight.w800, letterSpacing: 0.5),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  c.backgroundScanEnabled
                                      ? 'Radar sweeps every 5 minutes while Pimpo is open.'
                                      : 'Battery-safe periodic sweep. Off by default.',
                                  style: context.pStyle(size: 11.5, color: context.pMuted),
                                ),
                              ],
                            ),
                          ),
                          PimpoToggle(
                            value: c.backgroundScanEnabled,
                            onChanged: (bool value) async {
                              await c.setBackgroundScanEnabled(value);
                              if (!mounted) return;
                              showPimpoToast(context, value ? 'Background Radar scanning on.' : 'Background Radar scanning off.');
                            },
                          ),
                        ],
                      ),
                      if (c.backgroundScanEnabled) ...<Widget>[
                        const SizedBox(height: 10),
                        Row(
                          children: <Widget>[
                            const PimpoScanningPill(),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                c.lastBackgroundScanAt == null
                                    ? 'Awaiting first sweep…'
                                    : 'LAST SWEEP ${pimpoAgo(c.lastBackgroundScanAt!)}'.toUpperCase(),
                                style: context.pMono(size: 9.5, weight: FontWeight.w600, color: PimpoColors.textMuted),
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 10),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          const Icon(Icons.battery_saver_rounded, size: 14, color: PimpoColors.textMuted),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Battery-safe: no wake-lock and no continuous GPS. Scans only run while Pimpo is open.',
                              style: context.pStyle(size: 10.8, color: context.pMuted, height: 1.35),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                PimpoCard(
                  radius: 22,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          const Icon(Icons.explore_rounded, size: 18, color: PimpoColors.coral),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Nearby • ${nearby.length}',
                              style: context.pStyle(size: 15, weight: FontWeight.w800),
                            ),
                          ),
                          if (c.radarLocating)
                            const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2, color: PimpoColors.mint),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      if (!c.showOnRadar)
                        _RadarNotice(
                          icon: Icons.visibility_off_rounded,
                          title: 'Radar is off',
                          message: 'Turn on Show on Radar to share your approximate area and see nearby approved users.',
                        )
                      else if (!hasLocation)
                        _RadarNotice(
                          icon: Icons.location_searching_rounded,
                          title: c.radarLocating ? 'Finding your location…' : 'Location unavailable',
                          message: Platform.isLinux
                              ? 'Live GPS is available on Android. On desktop you can still browse approved users in Discover.'
                              : 'Allow location access and make sure GPS is enabled, then tap refresh.',
                        )
                      else
                        LayoutBuilder(
                          builder: (BuildContext context, BoxConstraints constraints) {
                            final double size = math.min(constraints.maxWidth, 330);
                            return Center(
                              child: SizedBox(
                                width: size,
                                height: size,
                                child: Stack(
                                  clipBehavior: Clip.none,
                                  children: <Widget>[
                                    CustomPaint(
                                      size: Size.square(size),
                                      painter: RadarPainter(
                                        dark: context.pDark,
                                        accent: PimpoColors.lime,
                                        dots: <RadarDot>[
                                          for (final UserProfile p in nearby)
                                            RadarDot(
                                              distanceFraction: (haversineKm(c.myLat!, c.myLng!, p.lat!, p.lng!) / c.radarRadiusKm)
                                                  .clamp(0.0, 1.0)
                                                  .toDouble(),
                                              angle: c.radarAngleFor(p),
                                              color: PimpoColors.lime,
                                            ),
                                        ],
                                      ),
                                    ),
                                    Positioned(
                                      left: 8,
                                      top: 6,
                                      child: IgnorePointer(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: <Widget>[
                                            Text(
                                              '${c.radarRadiusKm.round()} KM',
                                              style: context.pStyle(
                                                size: 27,
                                                weight: FontWeight.w800,
                                                letterSpacing: -1.2,
                                                height: 1.0,
                                              ),
                                            ),
                                            Text(
                                              'SCAN RADIUS',
                                              style: context.pMono(
                                                size: 8.5,
                                                weight: FontWeight.w800,
                                                color: PimpoColors.textMuted,
                                                letterSpacing: 1.1,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    for (final UserProfile p in nearby)
                                      _RadarDotButton(
                                        controller: c,
                                        profile: p,
                                        size: size,
                                        onTap: () => _showUserCard(p),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      if (c.showOnRadar && hasLocation) ...<Widget>[
                        const SizedBox(height: 14),
                        if (nearby.isEmpty)
                          Text(
                            'No one else is on Radar within ${c.radarRadiusKm.round()} km right now.',
                            style: context.pStyle(size: 12.5, color: context.pMuted, height: 1.4),
                          )
                        else
                          for (final UserProfile p in nearby) ...<Widget>[
                            _RadarUserRow(
                              profile: p,
                              distanceKm: haversineKm(c.myLat!, c.myLng!, p.lat!, p.lng!),
                              controller: c,
                              onTap: () => _showUserCard(p),
                            ),
                            const SizedBox(height: 8),
                          ],
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showUserCard(UserProfile profile) async {
    final PimpoController c = widget.controller;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (BuildContext sheetContext) {
        return ListenableBuilder(
          listenable: c,
          builder: (BuildContext context, Widget? _) {
            final double? distance = (c.myLat != null && c.myLng != null && profile.lat != null && profile.lng != null)
                ? haversineKm(c.myLat!, c.myLng!, profile.lat!, profile.lng!)
                : null;
            final bool friend = c.isFriend(profile.id);
            final bool outgoing = c.hasPendingOutgoingTo(profile.id);
            final bool incoming = c.hasPendingIncomingFrom(profile.id);
            return Container(
              padding: EdgeInsets.fromLTRB(18, 14, 18, 22 + MediaQuery.of(context).padding.bottom),
              decoration: BoxDecoration(
                color: context.pCard,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                border: Border.all(color: context.pLine),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Center(
                    child: Container(
                      width: 42,
                      height: 4,
                      decoration: BoxDecoration(
                        color: context.pLine,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: <Widget>[
                      AvatarCircle(name: profile.displayName, size: 52, imageBase64: profile.avatarBase64),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(profile.displayName, style: context.pStyle(size: 17, weight: FontWeight.w800)),
                            const SizedBox(height: 2),
                            Text(
                              '@${profile.handle}',
                              style: context.pStyle(size: 12.5, weight: FontWeight.w700, color: context.pAccent),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: PimpoColors.teal.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: PimpoColors.teal.withValues(alpha: 0.35)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            const Icon(Icons.near_me_rounded, size: 14, color: PimpoColors.mint),
                            const SizedBox(width: 4),
                            Text(
                              distance == null ? 'Nearby' : '${distance.toStringAsFixed(1)} km',
                              style: context.pStyle(size: 12, weight: FontWeight.w800, color: context.pAccent),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  PimpoPresencePill(
                    mode: profile.presenceMode,
                    realOnline: pimpoProfileRealOnline(profile),
                    adminView: c.isAdmin,
                  ),
                  if (profile.area.trim().isNotEmpty) ...<Widget>[
                    const SizedBox(height: 10),
                    Row(
                      children: <Widget>[
                        Icon(Icons.place_rounded, size: 14, color: context.pMuted),
                        const SizedBox(width: 4),
                        Text(profile.area, style: context.pStyle(size: 11.5, color: context.pMuted)),
                      ],
                    ),
                  ],
                  if (profile.bio.trim().isNotEmpty) ...<Widget>[
                    const SizedBox(height: 10),
                    Text(profile.bio, style: context.pStyle(size: 12.5, color: context.pMuted, height: 1.45)),
                  ],
                  const SizedBox(height: 16),
                  if (friend)
                    GradientButton(
                      label: 'Message',
                      icon: Icons.chat_bubble_rounded,
                      height: 44,
                      expand: true,
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        c.openDirectWithProfile(profile);
                        c.selectTab(1);
                      },
                    )
                  else if (incoming)
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: GradientButton(
                            label: 'Accept',
                            icon: Icons.check_rounded,
                            height: 44,
                            expand: true,
                            onPressed: () async {
                              for (final FriendRequest r in c.incomingRequests) {
                                if (r.fromUserId == profile.id) {
                                  await c.respondToFriendRequest(r.id, true);
                                  break;
                                }
                              }
                              if (sheetContext.mounted) Navigator.of(sheetContext).pop();
                              if (mounted) showPimpoToast(context, 'You are now friends with ${profile.displayName}.');
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: GradientButton(
                            label: 'Reject',
                            icon: Icons.close_rounded,
                            height: 44,
                            expand: true,
                            gradient: PimpoColors.coralGradient,
                            foreground: Colors.white,
                            onPressed: () async {
                              for (final FriendRequest r in c.incomingRequests) {
                                if (r.fromUserId == profile.id) {
                                  await c.respondToFriendRequest(r.id, false);
                                  break;
                                }
                              }
                              if (sheetContext.mounted) Navigator.of(sheetContext).pop();
                              if (mounted) showPimpoToast(context, 'Request rejected.');
                            },
                          ),
                        ),
                      ],
                    )
                  else if (outgoing)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                      decoration: BoxDecoration(
                        color: PimpoColors.amber.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(15),
                        border: Border.all(color: PimpoColors.amber.withValues(alpha: 0.4)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          const Icon(Icons.hourglass_top_rounded, size: 17, color: PimpoColors.amber),
                          const SizedBox(width: 8),
                          Text('Friend request sent • waiting for reply', style: context.pStyle(size: 12, weight: FontWeight.w700)),
                        ],
                      ),
                    )
                  else
                    GradientButton(
                      label: 'Send Friend Request',
                      icon: Icons.person_add_alt_1_rounded,
                      height: 44,
                      expand: true,
                      onPressed: () async {
                        final bool sent = await c.sendFriendRequest(profile.id);
                        if (sheetContext.mounted) Navigator.of(sheetContext).pop();
                        if (!mounted) return;
                        showPimpoToast(
                          context,
                          sent ? 'Friend request sent to ${profile.displayName}.' : 'Could not send request.',
                          coral: !sent,
                        );
                      },
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _RadarNotice extends StatelessWidget {
  const _RadarNotice({required this.icon, required this.title, required this.message});

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.pField,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.pLine),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 20, color: context.pMuted),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: context.pStyle(size: 13, weight: FontWeight.w800)),
                const SizedBox(height: 3),
                Text(message, style: context.pStyle(size: 12, color: context.pMuted, height: 1.4)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RadarUserRow extends StatelessWidget {
  const _RadarUserRow({
    required this.profile,
    required this.distanceKm,
    required this.controller,
    required this.onTap,
  });

  final UserProfile profile;
  final double distanceKm;
  final PimpoController controller;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bool friend = controller.isFriend(profile.id);
    final bool outgoing = controller.hasPendingOutgoingTo(profile.id);
    final bool incoming = controller.hasPendingIncomingFrom(profile.id);
    final String status = friend
        ? 'Friend'
        : (outgoing ? 'Request sent' : (incoming ? 'Wants to connect' : 'Send request'));
    return PimpoCard(
      radius: 16,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      color: context.pField,
      onTap: onTap,
      child: Row(
        children: <Widget>[
          AvatarCircle(name: profile.displayName, size: 38, imageBase64: profile.avatarBase64),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  profile.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.pStyle(size: 13, weight: FontWeight.w800),
                ),
                const SizedBox(height: 3),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    PimpoPresencePill(
                      mode: profile.presenceMode,
                      realOnline: pimpoProfileRealOnline(profile),
                      adminView: controller.isAdmin,
                    ),
                    Text(
                      '@${profile.handle} • ${distanceKm.toStringAsFixed(1)} km away',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.pMono(size: 10.2, weight: FontWeight.w600, color: context.pMuted),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            status,
            style: context.pStyle(
              size: 10.5,
              weight: FontWeight.w700,
              color: friend
                  ? PimpoColors.mint
                  : (incoming ? PimpoColors.coral : context.pMuted),
            ),
          ),
        ],
      ),
    );
  }
}

class _RadarDotButton extends StatelessWidget {
  const _RadarDotButton({
    required this.controller,
    required this.profile,
    required this.size,
    required this.onTap,
  });

  final PimpoController controller;
  final UserProfile profile;
  final double size;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final double center = size / 2;
    final double radius = center - 8;
    final double distance = haversineKm(
      controller.myLat ?? 0,
      controller.myLng ?? 0,
      profile.lat ?? 0,
      profile.lng ?? 0,
    );
    final double fraction = (distance / controller.radarRadiusKm).clamp(0.0, 1.0).toDouble();
    final double angle = controller.radarAngleFor(profile);
    final double x = center + math.cos(angle) * fraction * radius;
    final double y = center + math.sin(angle) * fraction * radius;
    return Positioned(
      left: x - 18,
      top: y - 18,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          child: Container(
            width: 14,
            height: 14,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: PimpoColors.lime,
              border: Border.all(color: PimpoColors.ink, width: 2),
            ),
          ),
        ),
      ),
    );
  }
}

class RadarDot {
  const RadarDot({required this.distanceFraction, required this.angle, required this.color});

  final double distanceFraction;
  final double angle;
  final Color color;
}

class RadarPainter extends CustomPainter {
  const RadarPainter({required this.dark, required this.accent, required this.dots});

  final bool dark;
  final Color accent;
  final List<RadarDot> dots;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double radius = size.shortestSide / 2 - 8;

    // Flat dark field.
    final Paint fill = Paint()..color = dark ? PimpoColors.field : const Color(0xFFF1F3F7);
    canvas.drawCircle(center, radius, fill);

    // Fine square grid clipped to the radar face.
    canvas.save();
    canvas.clipPath(Path()..addOval(Rect.fromCircle(center: center, radius: radius)));
    final Paint grid = Paint()
      ..color = PimpoColors.textMuted.withValues(alpha: dark ? 0.16 : 0.14)
      ..strokeWidth = 1;
    final double step = radius / 4;
    for (double offset = -radius; offset <= radius; offset += step) {
      canvas.drawLine(Offset(center.dx - radius, center.dy + offset), Offset(center.dx + radius, center.dy + offset), grid);
      canvas.drawLine(Offset(center.dx + offset, center.dy - radius), Offset(center.dx + offset, center.dy + radius), grid);
    }
    canvas.restore();

    // Concentric lime / gray rings.
    final Paint grayRing = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = PimpoColors.textMuted.withValues(alpha: dark ? 0.42 : 0.32);
    final Paint limeRing = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = accent.withValues(alpha: 0.85);
    canvas.drawCircle(center, radius * 0.33, grayRing);
    canvas.drawCircle(center, radius * 0.66, limeRing);
    canvas.drawCircle(center, radius, grayRing);

    // Flat crosshair axes.
    final Paint axis = Paint()
      ..strokeWidth = 1
      ..color = PimpoColors.textMuted.withValues(alpha: dark ? 0.30 : 0.24);
    canvas.drawLine(Offset(center.dx - radius, center.dy), Offset(center.dx + radius, center.dy), axis);
    canvas.drawLine(Offset(center.dx, center.dy - radius), Offset(center.dx, center.dy + radius), axis);

    // Self marker: solid lime dot with an ink ring.
    canvas.drawCircle(center, 5.5, Paint()..color = accent);
    canvas.drawCircle(
      center,
      8.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = dark ? PimpoColors.ink : Colors.white,
    );

    // Solid lime pins, no glow.
    for (final RadarDot dot in dots) {
      final Offset p = center +
          Offset(
            math.cos(dot.angle) * dot.distanceFraction * radius,
            math.sin(dot.angle) * dot.distanceFraction * radius,
          );
      canvas.drawCircle(p, 5, Paint()..color = dot.color);
      canvas.drawCircle(
        p,
        5,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = dark ? PimpoColors.ink : Colors.white,
      );
    }
  }

  @override
  bool shouldRepaint(covariant RadarPainter oldDelegate) => true;
}
