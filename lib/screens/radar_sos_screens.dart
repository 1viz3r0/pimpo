import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/mesh_models.dart';
import '../core/theme.dart';
import '../core/widgets.dart';

// -----------------------------------------------------------------------------
// RADAR — always dark, animated sweep, tappable peers, telemetry and radios.
// -----------------------------------------------------------------------------

Color _transportColor(String transport) {
  final String lower = transport.toLowerCase();
  if (lower.contains('lora')) return PimpoColors.warmCoral;
  if (lower.contains('ble') || lower.contains('bluetooth')) return PimpoColors.teal;
  if (lower.contains('wi-fi') || lower.contains('wifi')) return PimpoColors.sky;
  if (lower.contains('lan') || lower.contains('udp')) return PimpoColors.mint;
  if (lower.contains('cloud')) return PimpoColors.sky;
  if (lower.contains('pulse')) return PimpoColors.coral;
  if (lower.contains('swap')) return PimpoColors.amber;
  return PimpoColors.teal;
}

class _LiveStatusBar extends StatelessWidget {
  const _LiveStatusBar({required this.controller});

  final PimpoController controller;

  @override
  Widget build(BuildContext context) {
    final bool cloud = controller.cloudSyncOnline;
    final bool meshMode = controller.offlineMeshMode;
    final bool mesh = controller.offlineMeshActive;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        PimpoSegmented(
          labels: const <String>['Live Only', 'Show Demo'],
          selectedIndex: controller.showDemo ? 1 : 0,
          onChanged: (int index) => controller.setShowDemo(index == 1),
        ),
        PimpoBadge(
          label: 'Cloud Sync ${cloud ? 'Connected' : 'Offline'}',
          color: cloud ? PimpoColors.mint : PimpoColors.darkMuted,
          icon: cloud ? Icons.cloud_done_rounded : Icons.cloud_off_rounded,
          filled: cloud,
          fontSize: 9.5,
        ),
        PimpoBadge(
          label: !meshMode
              ? 'Offline Mesh Dormant'
              : 'Offline Mesh ${mesh ? 'Connected' : 'Starting'}',
          color: mesh ? PimpoColors.teal : PimpoColors.darkMuted,
          icon: mesh ? Icons.wifi_tethering_rounded : Icons.wifi_tethering_off_rounded,
          filled: mesh,
          fontSize: 9.5,
        ),
      ],
    );
  }
}

class RadarScreen extends StatefulWidget {
  const RadarScreen({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<RadarScreen> createState() => _RadarScreenState();
}

class _RadarScreenState extends State<RadarScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _sweep;
  String? _selectedPeerId;
  bool _pinging = false;

  @override
  void initState() {
    super.initState();
    _sweep = AnimationController(vsync: this, duration: const Duration(seconds: 6))..repeat();
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  Future<void> _pingMesh() async {
    if (_pinging) return;
    setState(() => _pinging = true);
    if (widget.controller.offlineMeshMode) {
      await widget.controller.pingMesh();
    } else {
      await widget.controller.pingCloudHealth();
    }
    if (!mounted) return;
    setState(() => _pinging = false);
    showPimpoToast(
      context,
      widget.controller.offlineMeshMode
          ? 'Beacon + DTN flush sent • ${widget.controller.activeNodeCount} peers on radar'
          : 'Cloud status refreshed • ${widget.controller.activeNodeCount} live nearby',
    );
  }

  Future<void> _pingPeer(MeshPeer peer) async {
    await widget.controller.pingPeer(peer);
    if (!mounted) return;
    showPimpoToast(context, 'Ping sent to ${peer.name} over ${shortTransportLabel(peer.transport)}');
  }

  void _handleSelect(BuildContext context, String id) {
    final PimpoController c = widget.controller;
    setState(() => _selectedPeerId = id);
    MeshPeer? peer;
    for (final MeshPeer candidate in c.allPeers) {
      if (candidate.id == id) {
        peer = candidate;
        break;
      }
    }
    if (peer == null) return;
    final UserProfile? profile = c.liveProfileForPeer(peer);
    if (profile != null) {
      unawaited(_showLiveUserSheet(context, profile, peer.distanceKm));
    }
  }

  Future<void> _showLiveUserSheet(BuildContext context, UserProfile profile, double distanceKm) async {
    final bool? goMessage = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) {
        final String handleLabel = profile.handle.isEmpty
            ? '@${profile.displayName.toLowerCase().replaceAll(RegExp(r'\s+'), '')}'
            : '@${profile.handle}';
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: PimpoCard(
              radius: 22,
              padding: const EdgeInsets.all(18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      AvatarCircle(name: profile.displayName, size: 46),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              profile.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.pStyle(size: 15, weight: FontWeight.w800),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '$handleLabel • ${distanceKm.toStringAsFixed(1)} km away',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.pStyle(size: 11.5, color: context.pMuted),
                            ),
                            if (profile.area.isNotEmpty)
                              Text(
                                profile.area,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.pStyle(size: 11, color: context.pMuted),
                              ),
                          ],
                        ),
                      ),
                      PimpoIconButton(
                        icon: Icons.close_rounded,
                        size: 32,
                        onTap: () => Navigator.of(sheetContext).pop(false),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: <Widget>[
                      const PimpoBadge(
                        label: 'LIVE NEARBY',
                        color: PimpoColors.mint,
                        icon: Icons.circle,
                        fontSize: 9.5,
                      ),
                      if (profile.lastSeen != null)
                        PimpoBadge(
                          label: 'Seen ${pimpoAgo(profile.lastSeen!)}',
                          color: PimpoColors.sky,
                          fontSize: 9.5,
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  GradientButton(
                    label: 'Message in Circles',
                    icon: Icons.chat_bubble_rounded,
                    height: 44,
                    expand: true,
                    onPressed: () => Navigator.of(sheetContext).pop(true),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (goMessage == true) {
      widget.controller.openDirectWithProfile(profile);
    }
  }

  @override
  Widget build(BuildContext context) {
    final PimpoController c = widget.controller;
    final List<MeshPeer> peers = c.allPeers;
    final MeshPeer? selected = _selectedPeerId == null ? null : c.peerById(_selectedPeerId!);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool wide = constraints.maxWidth >= 1020;
        final Widget side = Column(
          children: <Widget>[
            _RadarTelemetryCard(controller: c),
            const SizedBox(height: 14),
            _RadarTogglesCard(controller: c),
            const SizedBox(height: 14),
            _RadarPeerCard(
              controller: c,
              peer: selected,
              onPing: _pingPeer,
              onMessage: (UserProfile profile) => c.openDirectWithProfile(profile),
              onClear: () => setState(() => _selectedPeerId = null),
            ),
          ],
        );
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(wide ? 28 : 14, 22, wide ? 28 : 14, 36),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1200),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _RadarHeader(controller: c, pinging: _pinging, onPing: _pingMesh),
                  const SizedBox(height: 16),
                  if (wide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Expanded(
                          child: SizedBox(
                            height: 640,
                            child: _RadarCard(
                              controller: c,
                              peers: peers,
                              sweep: _sweep,
                              selectedId: _selectedPeerId,
                              onSelect: (String id) => _handleSelect(context, id),
                            ),
                          ),
                        ),
                        const SizedBox(width: 18),
                        SizedBox(width: 362, child: side),
                      ],
                    )
                  else ...<Widget>[
                    SizedBox(
                      height: 450,
                      child: _RadarCard(
                        controller: c,
                        peers: peers,
                        sweep: _sweep,
                        selectedId: _selectedPeerId,
                        onSelect: (String id) => _handleSelect(context, id),
                      ),
                    ),
                    const SizedBox(height: 14),
                    side,
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _RadarHeader extends StatelessWidget {
  const _RadarHeader({required this.controller, required this.pinging, required this.onPing});

  final PimpoController controller;
  final bool pinging;
  final VoidCallback onPing;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 16,
      runSpacing: 12,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: PimpoColors.teal.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: const Icon(Icons.radar_rounded, size: 20, color: PimpoColors.teal),
                ),
                const SizedBox(width: 10),
                Text(
                  'Radar',
                  style: context.pStyle(size: 24, weight: FontWeight.w800, color: Colors.white, letterSpacing: -0.4),
                ),
                const SizedBox(width: 10),
                PimpoBadge(
                  label: '${controller.activeNodeCount} LIVE • ${controller.rangeLabel}',
                  color: PimpoColors.teal,
                  icon: Icons.sensors_rounded,
                  fontSize: 9.5,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Live nearby people, pulses and open swaps — plus optional offline mesh radios.',
              style: context.pStyle(size: 12.5, color: PimpoColors.darkMuted),
            ),
            const SizedBox(height: 10),
            _LiveStatusBar(controller: controller),
          ],
        ),
        GradientButton(
          label: pinging ? 'Refreshing…' : (controller.offlineMeshMode ? 'Ping Mesh' : 'Refresh Live'),
          icon: controller.offlineMeshMode ? Icons.wifi_tethering_rounded : Icons.refresh_rounded,
          height: 44,
          onPressed: pinging ? null : onPing,
        ),
      ],
    );
  }
}

class _RadarCard extends StatelessWidget {
  const _RadarCard({
    required this.controller,
    required this.peers,
    required this.sweep,
    required this.selectedId,
    required this.onSelect,
  });

  final PimpoController controller;
  final List<MeshPeer> peers;
  final Animation<double> sweep;
  final String? selectedId;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final double maxDistance = math.max(1.0, controller.meshRangeKm);
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: <Color>[Color(0xFF0B131A), Color(0xFF10202C), Color(0xFF0C1E24)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: PimpoColors.darkBorder),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.32),
            blurRadius: 30,
            offset: const Offset(0, 16),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: <Widget>[
          Positioned(
            left: 16,
            top: 14,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 7,
                  height: 7,
                  decoration: const BoxDecoration(shape: BoxShape.circle, color: PimpoColors.teal),
                ),
                const SizedBox(width: 7),
                Text(
                  'SCANNING • 360°',
                  style: context.pStyle(
                    size: 10,
                    weight: FontWeight.w800,
                    letterSpacing: 1.0,
                    color: PimpoColors.teal,
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            right: 16,
            top: 14,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
              ),
              child: Text(
                'RANGE ${controller.rangeLabel} • TTL 5',
                style: context.pStyle(size: 9.5, weight: FontWeight.w800, letterSpacing: 0.6, color: PimpoColors.darkMuted),
              ),
            ),
          ),
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 46, 12, 40),
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  final double diameter = math.max(
                    170.0,
                    math.min(constraints.maxWidth, constraints.maxHeight),
                  );
                  return Center(
                    child: SizedBox(
                      width: diameter,
                      height: diameter,
                      child: AnimatedBuilder(
                        animation: sweep,
                        builder: (BuildContext context, Widget? _) {
                          final double angle = sweep.value * math.pi * 2 - math.pi / 2;
                          return Stack(
                            clipBehavior: Clip.none,
                            children: <Widget>[
                              Positioned.fill(
                                child: CustomPaint(painter: _RadarPainter(angle: angle)),
                              ),
                              Positioned(
                                left: diameter / 2 - 15,
                                top: diameter / 2 - 15,
                                child: Container(
                                  width: 30,
                                  height: 30,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: PimpoColors.coralGradient,
                                    border: Border.all(color: Colors.white.withValues(alpha: 0.75), width: 1.5),
                                    boxShadow: <BoxShadow>[
                                      BoxShadow(
                                        color: PimpoColors.coral.withValues(alpha: 0.55),
                                        blurRadius: 18,
                                        spreadRadius: 1,
                                      ),
                                    ],
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    'YOU',
                                    style: context.pStyle(
                                      size: 7.5,
                                      weight: FontWeight.w800,
                                      color: Colors.white,
                                      letterSpacing: 0.4,
                                    ),
                                  ),
                                ),
                              ),
                              for (final MeshPeer peer in peers)
                                _positionedBlip(context, peer, diameter, maxDistance, angle),
                            ],
                          );
                        },
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 12,
            child: Wrap(
              spacing: 12,
              runSpacing: 4,
              alignment: WrapAlignment.center,
              children: <Widget>[
                _LegendDot(color: PimpoColors.sky, label: 'Live people'),
                _LegendDot(color: PimpoColors.coral, label: 'Live Pulse'),
                _LegendDot(color: PimpoColors.amber, label: 'Open Swap'),
                if (controller.offlineMeshMode) ...<Widget>[
                  _LegendDot(color: PimpoColors.teal, label: 'BLE'),
                  _LegendDot(color: PimpoColors.mint, label: 'LAN UDP'),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _positionedBlip(
    BuildContext context,
    MeshPeer peer,
    double diameter,
    double maxDistance,
    double sweepAngle,
  ) {
    final double normalized = (peer.distanceKm / maxDistance).clamp(0.0, 1.0).toDouble();
    final double radius = (0.18 + 0.78 * math.sqrt(normalized)) * (diameter / 2 - 46);
    final double x = diameter / 2 + math.cos(peer.angleRadians) * radius;
    final double y = diameter / 2 + math.sin(peer.angleRadians) * radius;
    final double pulse = (math.sin(sweepAngle - peer.angleRadians) + 1) / 2;
    return Positioned(
      left: x - 36,
      top: y - 18,
      width: 72,
      child: _PeerBlip(
        peer: peer,
        selected: peer.id == selectedId,
        color: _transportColor(peer.transport),
        pulse: pulse,
        onTap: () => onSelect(peer.id),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(shape: BoxShape.circle, color: color),
        ),
        const SizedBox(width: 5),
        Text(label, style: context.pStyle(size: 10, weight: FontWeight.w600, color: PimpoColors.darkMuted)),
      ],
    );
  }
}

class _PeerBlip extends StatelessWidget {
  const _PeerBlip({
    required this.peer,
    required this.selected,
    required this.color,
    required this.pulse,
    required this.onTap,
  });

  final MeshPeer peer;
  final bool selected;
  final Color color;
  final double pulse;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  colors: <Color>[color, color.withValues(alpha: 0.65)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                border: Border.all(
                  color: selected ? Colors.white : color.withValues(alpha: 0.85),
                  width: selected ? 2.2 : 1.2,
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: color.withValues(alpha: selected ? 0.62 : 0.22 + pulse * 0.2),
                    blurRadius: selected ? 20 : 10 + pulse * 6,
                    spreadRadius: selected ? 1.5 : 0,
                  ),
                ],
              ),
              alignment: Alignment.center,
              child: Text(
                peer.initials,
                style: context.pStyle(
                  size: 9.5,
                  weight: FontWeight.w800,
                  color: PimpoColors.midnight,
                  height: 1.0,
                ),
              ),
            ),
            const SizedBox(height: 3),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
              decoration: BoxDecoration(
                color: selected ? color.withValues(alpha: 0.25) : Colors.black.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(6),
                border: selected ? Border.all(color: color.withValues(alpha: 0.65)) : null,
              ),
              child: Text(
                peer.name.split(' ').first,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.pStyle(
                  size: 9,
                  weight: FontWeight.w700,
                  color: selected ? Colors.white : const Color(0xFFD3E1E8),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RadarPainter extends CustomPainter {
  const _RadarPainter({required this.angle});

  final double angle;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = size.center(Offset.zero);
    final double radius = math.min(size.width, size.height) / 2 - 6;
    final Rect circle = Rect.fromCircle(center: center, radius: radius);

    final Paint background = Paint()
      ..shader = const RadialGradient(
        colors: <Color>[Color(0xFF11312E), Color(0xFF0C1B24), Color(0xFF0A141C)],
        stops: <double>[0.0, 0.62, 1.0],
      ).createShader(circle);
    canvas.drawCircle(center, radius, background);

    final Paint ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = PimpoColors.teal.withValues(alpha: 0.17);
    for (int i = 1; i <= 4; i++) {
      canvas.drawCircle(center, radius * i / 4, ringPaint);
    }
    final Paint outerPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = PimpoColors.teal.withValues(alpha: 0.32);
    canvas.drawCircle(center, radius, outerPaint);

    final Paint axis = Paint()
      ..color = PimpoColors.teal.withValues(alpha: 0.08)
      ..strokeWidth = 1;
    canvas.drawLine(Offset(center.dx - radius, center.dy), Offset(center.dx + radius, center.dy), axis);
    canvas.drawLine(Offset(center.dx, center.dy - radius), Offset(center.dx, center.dy + radius), axis);

    // Sweep wedge with radial fade.
    final Path wedge = Path()
      ..moveTo(center.dx, center.dy)
      ..arcTo(circle, angle - 0.62, 0.62, false)
      ..close();
    final Paint wedgePaint = Paint()
      ..shader = RadialGradient(
        colors: <Color>[
          PimpoColors.teal.withValues(alpha: 0.26),
          PimpoColors.teal.withValues(alpha: 0.0),
        ],
      ).createShader(circle);
    canvas.drawPath(wedge, wedgePaint);

    final Paint sweepLine = Paint()
      ..color = PimpoColors.teal.withValues(alpha: 0.85)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final Offset tip = center + Offset(math.cos(angle), math.sin(angle)) * radius;
    canvas.drawLine(center, tip, sweepLine);
    canvas.drawCircle(tip, 3.2, Paint()..color = PimpoColors.teal.withValues(alpha: 0.9));

    // Faint glow around own node.
    canvas.drawCircle(center, 30, Paint()..color = PimpoColors.coral.withValues(alpha: 0.08));
    canvas.drawCircle(center, 46, Paint()..color = PimpoColors.coral.withValues(alpha: 0.04));
  }

  @override
  bool shouldRepaint(covariant _RadarPainter oldDelegate) => oldDelegate.angle != angle;
}

class _RadarTelemetryCard extends StatelessWidget {
  const _RadarTelemetryCard({required this.controller});

  final PimpoController controller;

  @override
  Widget build(BuildContext context) {
    final DateTime? lastPing = controller.engine.lastPingAt;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: PimpoColors.darkCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: PimpoColors.darkBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: PimpoColors.teal.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.insights_rounded, size: 16, color: PimpoColors.teal),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  'Live telemetry',
                  style: context.pStyle(size: 13.5, weight: FontWeight.w800, color: Colors.white),
                ),
              ),
              PimpoBadge(label: 'LIVE', color: PimpoColors.teal, filled: true, fontSize: 9),
            ],
          ),
          const SizedBox(height: 13),
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final double tileWidth = (constraints.maxWidth - 10) / 2;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: <Widget>[
                  SizedBox(
                    width: tileWidth,
                    child: _TelemetryTile(
                      label: 'ACTIVE NODES',
                      value: '${controller.activeNodeCount}',
                      hint: '${controller.engine.peers.length} radio • ${controller.nearbyActiveUsers.length} people',
                      color: PimpoColors.teal,
                    ),
                  ),
                  SizedBox(
                    width: tileWidth,
                    child: _TelemetryTile(
                      label: 'LIVE RANGE',
                      value: controller.rangeLabel,
                      hint: 'furthest nearby',
                      color: PimpoColors.warmCoral,
                    ),
                  ),
                  SizedBox(
                    width: tileWidth,
                    child: _TelemetryTile(
                      label: 'RELAY DEPTH',
                      value: '${controller.relayMaxHops} hops',
                      hint: controller.relayMode ? 'relay mode on' : 'relay mode paused',
                      color: PimpoColors.sky,
                    ),
                  ),
                  SizedBox(
                    width: tileWidth,
                    child: _TelemetryTile(
                      label: 'DTN QUEUE',
                      value: '${controller.queuedDtnCount}',
                      hint: '${controller.seenPacketCount} IDs deduped',
                      color: PimpoColors.amber,
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: PimpoColors.darkCardAlt,
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: PimpoColors.darkBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const Icon(Icons.route_rounded, size: 14, color: PimpoColors.teal),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        controller.engineTransportLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.pStyle(size: 11, weight: FontWeight.w700, color: Colors.white),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: <Widget>[
                    PimpoBadge(
                      label: controller.internetActive ? 'Internet relay connected' : 'Internet relay offline',
                      color: controller.internetActive ? PimpoColors.mint : PimpoColors.darkMuted,
                      fontSize: 9,
                    ),
                    PimpoBadge(
                      label: controller.lanActive ? 'LAN active' : 'LAN idle',
                      color: controller.lanActive ? PimpoColors.mint : PimpoColors.darkMuted,
                      fontSize: 9,
                    ),
                    PimpoBadge(
                      label: controller.nearbyActive ? 'Nearby active' : 'Nearby standby',
                      color: controller.nearbyActive ? PimpoColors.teal : PimpoColors.darkMuted,
                      fontSize: 9,
                    ),
                    PimpoBadge(
                      label: lastPing == null ? 'No ping yet' : 'Last ping ${pimpoClock(lastPing)}',
                      color: PimpoColors.sky,
                      fontSize: 9,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TelemetryTile extends StatelessWidget {
  const _TelemetryTile({
    required this.label,
    required this.value,
    required this.hint,
    required this.color,
  });

  final String label;
  final String value;
  final String hint;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: PimpoColors.darkCardAlt,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: PimpoColors.darkBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(shape: BoxShape.circle, color: color),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.pStyle(
                    size: 9,
                    weight: FontWeight.w800,
                    letterSpacing: 0.7,
                    color: PimpoColors.darkMuted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.pStyle(size: 19, weight: FontWeight.w800, color: Colors.white, letterSpacing: -0.3),
          ),
          const SizedBox(height: 2),
          Text(
            hint,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.pStyle(size: 9.5, color: PimpoColors.darkMuted),
          ),
        ],
      ),
    );
  }
}

class _RadarTogglesCard extends StatelessWidget {
  const _RadarTogglesCard({required this.controller});

  final PimpoController controller;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: PimpoColors.darkCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: PimpoColors.darkBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(Icons.tune_rounded, size: 17, color: PimpoColors.teal),
              const SizedBox(width: 8),
              Text(
                'Radios & relay',
                style: context.pStyle(size: 13.5, weight: FontWeight.w800, color: Colors.white),
              ),
              const Spacer(),
              Text(
                'on-device',
                style: context.pStyle(size: 10, color: PimpoColors.darkMuted),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _RadarToggleRow(
            icon: Icons.wifi_tethering_rounded,
            title: 'Offline Mesh',
            subtitle: controller.offlineMeshMode
                ? 'BLE, Wi-Fi Direct and LAN radios active'
                : 'Dormant — app is online-first over Supabase',
            value: controller.offlineMeshMode,
            onChanged: controller.setOfflineMeshMode,
          ),
          _RadarToggleRow(
            icon: Icons.sync_alt_rounded,
            title: 'Relay Mode',
            subtitle: 'Forward neighbours’ packets automatically',
            value: controller.offlineMeshMode && controller.relayMode,
            onChanged: controller.offlineMeshMode ? (bool v) => controller.relayMode = v : (bool _) {},
          ),
          _RadarToggleRow(
            icon: Icons.bluetooth_rounded,
            title: 'BLE / Nearby',
            subtitle: 'Bluetooth LE + Wi-Fi Direct discovery',
            value: controller.offlineMeshMode && controller.bleEnabled,
            onChanged: controller.offlineMeshMode ? (bool v) => controller.bleEnabled = v : (bool _) {},
          ),
          _RadarToggleRow(
            icon: Icons.wifi_rounded,
            title: 'Wi-Fi + LAN',
            subtitle: 'Phone Wi-Fi + LAN UDP 45454 / TCP 45455 relay',
            value: controller.offlineMeshMode && controller.wifiEnabled,
            onChanged: controller.offlineMeshMode ? (bool v) => controller.wifiEnabled = v : (bool _) {},
            last: true,
          ),
        ],
      ),
    );
  }
}

class _RadarToggleRow extends StatelessWidget {
  const _RadarToggleRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    this.last = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool last;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: last ? 0 : 10),
      child: Row(
        children: <Widget>[
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: value ? PimpoColors.teal.withValues(alpha: 0.16) : PimpoColors.darkCardAlt,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 16, color: value ? PimpoColors.teal : PimpoColors.darkMuted),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: context.pStyle(size: 12, weight: FontWeight.w800, color: Colors.white),
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.pStyle(size: 10.5, color: PimpoColors.darkMuted, height: 1.3),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          PimpoToggle(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

class _RadarPeerCard extends StatelessWidget {
  const _RadarPeerCard({
    required this.controller,
    required this.peer,
    required this.onPing,
    required this.onMessage,
    required this.onClear,
  });

  final PimpoController controller;
  final MeshPeer? peer;
  final Future<void> Function(MeshPeer peer) onPing;
  final void Function(UserProfile profile) onMessage;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    if (peer == null) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: PimpoColors.darkCard,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: PimpoColors.darkBorder),
        ),
        child: Row(
          children: <Widget>[
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: PimpoColors.teal.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.touch_app_rounded, size: 18, color: PimpoColors.teal),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Tap a blip on the radar',
                    style: context.pStyle(size: 12.5, weight: FontWeight.w800, color: Colors.white),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Inspect nearby people, pulses and swaps — message them live or ping a radio peer.',
                    style: context.pStyle(size: 11, color: PimpoColors.darkMuted, height: 1.38),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    final MeshPeer p = peer!;
    final Color color = _transportColor(p.transport);
    final UserProfile? profile = controller.liveProfileForPeer(p);
    final PulsePost? pulse = controller.pulseForRadarPeer(p);
    final SwapListing? swap = controller.swapForRadarPeer(p);
    final bool isLivePerson = profile != null;
    final bool isPulse = pulse != null;
    final bool isSwap = swap != null;
    final bool isCloud = isLivePerson || isPulse || isSwap;
    final String? handle = profile == null || profile.handle.isEmpty ? null : '@${profile.handle}';
    final String subtitle = profile != null
        ? '${handle ?? profile.displayName} • ${p.distanceKm.toStringAsFixed(1)} km away'
        : '${p.location} • ${p.distanceKm.toStringAsFixed(1)} km';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: PimpoColors.darkCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              AvatarCircle(name: p.name, size: 42),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      isLivePerson ? profile.displayName : p.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.pStyle(size: 14, weight: FontWeight.w800, color: Colors.white),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.pStyle(size: 11, color: PimpoColors.darkMuted),
                    ),
                  ],
                ),
              ),
              PimpoIconButton(
                icon: Icons.close_rounded,
                size: 30,
                color: PimpoColors.darkMuted,
                onTap: onClear,
              ),
            ],
          ),
          if (isLivePerson && profile.bio.trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              profile.bio.trim(),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: context.pStyle(size: 11.5, color: PimpoColors.darkMuted, height: 1.4),
            ),
          ],
          if (isPulse) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              pulse.text,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: context.pStyle(size: 11.5, color: Colors.white, height: 1.42),
            ),
          ],
          if (isSwap) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              swap.description.isEmpty ? swap.lookingFor : swap.description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: context.pStyle(size: 11.5, color: Colors.white, height: 1.42),
            ),
            if (swap.lookingFor.trim().isNotEmpty) ...<Widget>[
              const SizedBox(height: 4),
              Text(
                'Looking for: ${swap.lookingFor}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.pStyle(size: 10.5, color: PimpoColors.darkMuted),
              ),
            ],
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              PimpoBadge(label: shortTransportLabel(p.transport), color: color, fontSize: 9.5),
              if (!isCloud) ...<Widget>[
                PimpoBadge(label: 'Signal ${p.signal}%', color: PimpoColors.sky, fontSize: 9.5),
                PimpoBadge(label: 'Relay depth ${p.relayDepth}', color: PimpoColors.teal, fontSize: 9.5),
              ],
              if (isPulse)
                PimpoBadge(
                  label: '${pulse.likes} likes • ${pulse.totalReactions} reactions',
                  color: PimpoColors.coral,
                  fontSize: 9.5,
                ),
              if (isSwap)
                PimpoBadge(
                  label: swap.category.label,
                  color: PimpoColors.amber,
                  fontSize: 9.5,
                ),
              PimpoBadge(
                label: p.demo ? 'Seed peer' : (isCloud ? 'Live sync' : 'Radio live'),
                color: p.demo ? PimpoColors.amber : (isCloud ? PimpoColors.sky : PimpoColors.mint),
                fontSize: 9.5,
              ),
              if (!isCloud && !p.supportsVoice)
                PimpoBadge(label: 'No voice', color: PimpoColors.warmCoral, fontSize: 9.5),
            ],
          ),
          const SizedBox(height: 11),
          Row(
            children: <Widget>[
              const Icon(Icons.schedule_rounded, size: 13, color: PimpoColors.darkMuted),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  isCloud
                      ? 'Seen ${pimpoAgo(p.lastSeen)} • synced live over Supabase'
                      : 'Seen ${pimpoAgo(p.lastSeen)} • ${p.relaying ? 'relaying packets' : 'not relaying'} • TTL 5 path',
                  style: context.pStyle(size: 10.5, color: PimpoColors.darkMuted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (isLivePerson)
            GradientButton(
              label: 'Message ${profile.displayName.split(' ').first}',
              icon: Icons.chat_bubble_rounded,
              height: 42,
              expand: true,
              onPressed: () => onMessage(profile),
            )
          else
            GradientButton(
              label: isCloud ? 'Ping ${p.name.split(' ').first}' : 'Ping ${p.name.split(' ').first}',
              icon: Icons.sensors_rounded,
              height: 42,
              expand: true,
              onPressed: () => onPing(p),
            ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// SOS — always dark, 4 categories, note, 3s hold ring, priority flood + ACKs.
// -----------------------------------------------------------------------------

IconData _sosCategoryIcon(SosCategory category) => switch (category) {
      SosCategory.medical => Icons.medical_services_rounded,
      SosCategory.power => Icons.power_rounded,
      SosCategory.lost => Icons.person_search_rounded,
      SosCategory.flood => Icons.water_rounded,
    };

Color _sosCategoryColor(SosCategory category) => switch (category) {
      SosCategory.medical => PimpoColors.coral,
      SosCategory.power => PimpoColors.amber,
      SosCategory.lost => PimpoColors.sky,
      SosCategory.flood => PimpoColors.teal,
    };

Color _logTransportColor(String transport) {
  final String lower = transport.toLowerCase();
  if (lower.contains('lora')) return PimpoColors.warmCoral;
  if (lower.contains('ble')) return PimpoColors.teal;
  if (lower.contains('lan') || lower.contains('udp')) return PimpoColors.mint;
  if (lower.contains('tcp')) return PimpoColors.sky;
  if (lower.contains('priority') || lower.contains('broadcast')) return PimpoColors.coral;
  return PimpoColors.teal;
}

class SosScreen extends StatefulWidget {
  const SosScreen({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<SosScreen> createState() => _SosScreenState();
}

class _SosScreenState extends State<SosScreen> {
  final TextEditingController _note = TextEditingController();
  SosCategory _selected = SosCategory.medical;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _broadcast() {
    FocusScope.of(context).unfocus();
    widget.controller.broadcastSos(_selected, _note.text);
    showPimpoToast(
      context,
      'SOS broadcast live — priority flood TTL 7 pushed to every radio.',
      coral: true,
    );
  }

  void _standDown() {
    widget.controller.standDownSos();
    setState(() => _note.clear());
    showPimpoToast(context, 'SOS stood down — neighbours notified that help is no longer needed.');
  }

  @override
  Widget build(BuildContext context) {
    final PimpoController c = widget.controller;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool wide = constraints.maxWidth >= 960;
        final Widget broadcastPanel = _BroadcastPanel(
          controller: c,
          selected: _selected,
          note: _note,
          onSelect: (SosCategory category) => setState(() => _selected = category),
          onBroadcast: _broadcast,
        );
        final Widget side = Column(
          children: <Widget>[
            _AckLogCard(controller: c),
            const SizedBox(height: 14),
            const _SosInfoCard(),
          ],
        );
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(wide ? 28 : 14, 22, wide ? 28 : 14, 36),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1060),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _SosHeader(controller: c),
                  if (c.hasActiveSos) ...<Widget>[
                    const SizedBox(height: 14),
                    _ActiveSosBanner(controller: c, onStandDown: _standDown),
                  ],
                  const SizedBox(height: 16),
                  if (wide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Expanded(child: broadcastPanel),
                        const SizedBox(width: 18),
                        SizedBox(width: 370, child: side),
                      ],
                    )
                  else ...<Widget>[
                    broadcastPanel,
                    const SizedBox(height: 14),
                    side,
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SosHeader extends StatelessWidget {
  const _SosHeader({required this.controller});

  final PimpoController controller;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 14,
      runSpacing: 10,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: PimpoColors.coral.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: PimpoColors.coral.withValues(alpha: 0.45)),
                  ),
                  child: const Icon(Icons.sos_rounded, size: 20, color: PimpoColors.coral),
                ),
                const SizedBox(width: 10),
                Text(
                  'SOS',
                  style: context.pStyle(size: 24, weight: FontWeight.w800, color: Colors.white, letterSpacing: -0.4),
                ),
                const SizedBox(width: 10),
                PimpoBadge(
                  label: 'TTL 7 • PRIORITY FLOOD',
                  color: PimpoColors.coral,
                  icon: Icons.warning_amber_rounded,
                  filled: controller.hasActiveSos,
                  fontSize: 9.5,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Emergency broadcast that jumps every queue and radio — works with zero internet.',
              style: context.pStyle(size: 12.5, color: PimpoColors.darkMuted),
            ),
            const SizedBox(height: 10),
            _LiveStatusBar(controller: controller),
          ],
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(Icons.lock_rounded, size: 13, color: PimpoColors.teal),
            const SizedBox(width: 5),
            Text(
              'Signed by your mesh identity',
              style: context.pStyle(size: 11, weight: FontWeight.w600, color: PimpoColors.darkMuted),
            ),
          ],
        ),
      ],
    );
  }
}

class _ActiveSosBanner extends StatelessWidget {
  const _ActiveSosBanner({required this.controller, required this.onStandDown});

  final PimpoController controller;
  final VoidCallback onStandDown;

  @override
  Widget build(BuildContext context) {
    final SosCategory? category = controller.activeSosCategory;
    if (category == null) return const SizedBox.shrink();
    final DateTime activated = controller.sosActivatedAt ?? DateTime.now();
    final int elapsed = DateTime.now().difference(activated).inSeconds;
    final String note = controller.sosNote;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: <Color>[
            PimpoColors.coral.withValues(alpha: 0.24),
            PimpoColors.warmCoral.withValues(alpha: 0.08),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: PimpoColors.coral.withValues(alpha: 0.6)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              gradient: PimpoColors.coralGradient,
              borderRadius: BorderRadius.circular(13),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: PimpoColors.coral.withValues(alpha: 0.45),
                  blurRadius: 18,
                  spreadRadius: 1,
                ),
              ],
            ),
            child: const Icon(Icons.warning_rounded, size: 22, color: Colors.white),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        'SOS BROADCASTING • ${category.label.toUpperCase()}',
                        style: context.pStyle(
                          size: 12,
                          weight: FontWeight.w800,
                          letterSpacing: 0.7,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Started ${pimpoClock(activated)} • ${pimpoDuration(elapsed)} elapsed • ${note.isEmpty ? category.prompt : note}',
                  style: context.pStyle(size: 11.5, color: const Color(0xFFFFD9CF), height: 1.4),
                ),
                const SizedBox(height: 4),
                Text(
                  'Priority flood TTL 7 • relay override active • ACKs stream into the live log.',
                  style: context.pStyle(size: 10.5, color: PimpoColors.warmCoral),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          GradientButton(
            label: 'Stand Down',
            icon: Icons.shield_rounded,
            height: 42,
            padding: const EdgeInsets.symmetric(horizontal: 13),
            gradient: LinearGradient(colors: <Color>[PimpoColors.coral, PimpoColors.warmCoral]),
            foreground: Colors.white,
            onPressed: onStandDown,
          ),
        ],
      ),
    );
  }
}

class _BroadcastPanel extends StatelessWidget {
  const _BroadcastPanel({
    required this.controller,
    required this.selected,
    required this.note,
    required this.onSelect,
    required this.onBroadcast,
  });

  final PimpoController controller;
  final SosCategory selected;
  final TextEditingController note;
  final ValueChanged<SosCategory> onSelect;
  final VoidCallback onBroadcast;

  @override
  Widget build(BuildContext context) {
    final bool active = controller.hasActiveSos;
    final Color accent = _sosCategoryColor(selected);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: PimpoColors.darkCard,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: PimpoColors.darkBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(Icons.campaign_rounded, size: 18, color: PimpoColors.coral),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Choose the emergency type',
                  style: context.pStyle(size: 14, weight: FontWeight.w800, color: Colors.white),
                ),
              ),
              PimpoBadge(label: '4 categories', color: PimpoColors.teal, fontSize: 9),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Pick the closest category so nearby responders know what to bring.',
            style: context.pStyle(size: 11.5, color: PimpoColors.darkMuted, height: 1.4),
          ),
          const SizedBox(height: 13),
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final double tileWidth = (constraints.maxWidth - 10) / 2;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: <Widget>[
                  for (final SosCategory category in SosCategory.values)
                    SizedBox(
                      width: tileWidth,
                      child: _SosCategoryTile(
                        category: category,
                        selected: category == selected,
                        onTap: () => onSelect(category),
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          Row(
            children: <Widget>[
              Icon(Icons.edit_note_rounded, size: 16, color: accent),
              const SizedBox(width: 6),
              Text(
                'Add a note (optional)',
                style: context.pStyle(size: 11.5, weight: FontWeight.w800, color: Colors.white),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: note,
            minLines: 2,
            maxLines: 4,
            style: context.pStyle(size: 13, color: Colors.white),
            decoration: InputDecoration(
              hintText: 'Landmark, gate, floor, number of people — e.g. “Block C, behind the clinic, 2 people”.',
              hintStyle: context.pStyle(size: 12.5, color: PimpoColors.darkMuted),
              filled: true,
              fillColor: const Color(0xFF0F1A23),
              contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: PimpoColors.darkBorder),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: PimpoColors.darkBorder),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: PimpoColors.coral, width: 1.5),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Center(
            child: _HoldToBroadcastButton(
              active: active,
              onBroadcast: onBroadcast,
            ),
          ),
          const SizedBox(height: 14),
          Center(
            child: Text(
              active
                  ? 'You already have an active SOS. Stand down first to broadcast another.'
                  : 'Hold the button for 3 full seconds. Lift early to cancel — nothing is sent accidentally.',
              textAlign: TextAlign.center,
              style: context.pStyle(
                size: 11.5,
                weight: FontWeight.w600,
                color: active ? PimpoColors.warmCoral : PimpoColors.darkMuted,
                height: 1.4,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Center(
            child: Text(
              'Category: ${selected.label} • ${selected.description}',
              textAlign: TextAlign.center,
              style: context.pStyle(size: 11, weight: FontWeight.w700, color: accent),
            ),
          ),
        ],
      ),
    );
  }
}

class _SosCategoryTile extends StatelessWidget {
  const _SosCategoryTile({required this.category, required this.selected, required this.onTap});

  final SosCategory category;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color color = _sosCategoryColor(category);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            color: selected ? color.withValues(alpha: 0.14) : PimpoColors.darkCardAlt,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(
              color: selected ? color.withValues(alpha: 0.75) : PimpoColors.darkBorder,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(_sosCategoryIcon(category), size: 17, color: color),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            category.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.pStyle(
                              size: 12,
                              weight: FontWeight.w800,
                              color: selected ? Colors.white : const Color(0xFFE2ECF0),
                            ),
                          ),
                        ),
                        if (selected)
                          Icon(Icons.check_circle_rounded, size: 15, color: color),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      category.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.pStyle(size: 10.5, color: PimpoColors.darkMuted, height: 1.32),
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

class _HoldToBroadcastButton extends StatefulWidget {
  const _HoldToBroadcastButton({required this.active, required this.onBroadcast});

  final bool active;
  final VoidCallback onBroadcast;

  @override
  State<_HoldToBroadcastButton> createState() => _HoldToBroadcastButtonState();
}

class _HoldToBroadcastButtonState extends State<_HoldToBroadcastButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _hold;
  bool _holding = false;

  @override
  void initState() {
    super.initState();
    _hold = AnimationController(vsync: this, duration: const Duration(seconds: 3));
    _hold.addStatusListener(_onStatus);
  }

  void _onStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    final bool fire = _holding;
    _holding = false;
    if (!fire) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onBroadcast();
      _hold.reset();
    });
  }

  @override
  void dispose() {
    _hold.removeStatusListener(_onStatus);
    _hold.dispose();
    super.dispose();
  }

  void _handleDown(PointerDownEvent event) {
    if (widget.active || _holding) return;
    setState(() => _holding = true);
    _hold.forward(from: 0);
  }

  void _handleUp(PointerEvent event) {
    if (!_holding) return;
    setState(() => _holding = false);
    if (_hold.value < 1) {
      _hold.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: widget.active ? SystemMouseCursors.basic : SystemMouseCursors.click,
      child: Listener(
        onPointerDown: _handleDown,
        onPointerUp: _handleUp,
        onPointerCancel: _handleUp,
        child: AnimatedBuilder(
          animation: _hold,
          builder: (BuildContext context, Widget? _) {
            final double progress = widget.active ? 1.0 : _hold.value;
            final bool lit = widget.active || _holding;
            return SizedBox(
              width: 186,
              height: 186,
              child: Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _HoldRingPainter(progress: progress, active: lit),
                    ),
                  ),
                  AnimatedScale(
                    scale: _holding ? 1.04 : 1.0,
                    duration: const Duration(milliseconds: 160),
                    child: Container(
                      width: 132,
                      height: 132,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: widget.active
                            ? const LinearGradient(
                                colors: <Color>[Color(0xFFB33A22), PimpoColors.coral],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              )
                            : PimpoColors.coralGradient,
                        border: Border.all(
                          color: Colors.white.withValues(alpha: _holding || widget.active ? 0.55 : 0.22),
                          width: 1.5,
                        ),
                        boxShadow: <BoxShadow>[
                          BoxShadow(
                            color: PimpoColors.coral.withValues(alpha: _holding ? 0.62 : 0.34),
                            blurRadius: _holding ? 34 : 22,
                            spreadRadius: _holding ? 3 : 0,
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          Icon(
                            widget.active ? Icons.warning_rounded : Icons.sos_rounded,
                            size: 40,
                            color: Colors.white,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            widget.active
                                ? 'SOS LIVE'
                                : _holding
                                    ? 'HOLD…'
                                    : 'HOLD 3s',
                            style: context.pStyle(
                              size: 14.5,
                              weight: FontWeight.w800,
                              color: Colors.white,
                              letterSpacing: 0.9,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            widget.active
                                ? 'priority flood active'
                                : _holding
                                    ? '${(progress * 3).toStringAsFixed(1)}s / 3.0s'
                                    : 'to broadcast',
                            style: context.pStyle(
                              size: 10.5,
                              weight: FontWeight.w600,
                              color: Colors.white.withValues(alpha: 0.86),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _HoldRingPainter extends CustomPainter {
  const _HoldRingPainter({required this.progress, required this.active});

  final double progress;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = size.center(Offset.zero);
    final double radius = math.min(size.width, size.height) / 2 - 12;
    final Rect rect = Rect.fromCircle(center: center, radius: radius);

    final Paint track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..color = Colors.white.withValues(alpha: 0.08);
    canvas.drawCircle(center, radius, track);

    final Paint tick = Paint()
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..color = Colors.white.withValues(alpha: 0.16);
    for (int i = 0; i < 36; i++) {
      final double angle = i / 36 * math.pi * 2;
      final Offset dir = Offset(math.cos(angle), math.sin(angle));
      final Offset p1 = center + dir * (radius + 11);
      final Offset p2 = center + dir * (radius + (i % 3 == 0 ? 18 : 15));
      canvas.drawLine(p1, p2, tick);
    }

    if (progress <= 0.001) return;
    final double sweep = math.pi * 2 * progress.clamp(0.0, 1.0).toDouble();
    final Paint glow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 13
      ..color = (active ? PimpoColors.coral : PimpoColors.teal).withValues(alpha: 0.26)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7);
    final Paint arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 7
      ..shader = const SweepGradient(
        colors: <Color>[PimpoColors.teal, PimpoColors.mint, PimpoColors.warmCoral, PimpoColors.coral],
        transform: GradientRotation(-math.pi / 2),
      ).createShader(rect);
    canvas.drawArc(rect, -math.pi / 2, sweep, false, glow);
    canvas.drawArc(rect, -math.pi / 2, sweep, false, arc);

    // Leading knob on the progress ring.
    final double headAngle = -math.pi / 2 + sweep;
    final Offset head = center + Offset(math.cos(headAngle), math.sin(headAngle)) * radius;
    canvas.drawCircle(head, 6.5, Paint()..color = Colors.white.withValues(alpha: 0.95));
    canvas.drawCircle(head, 3.5, Paint()..color = active ? PimpoColors.coral : PimpoColors.teal);
  }

  @override
  bool shouldRepaint(covariant _HoldRingPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.active != active;
}

class _AckLogCard extends StatelessWidget {
  const _AckLogCard({required this.controller});

  final PimpoController controller;

  @override
  Widget build(BuildContext context) {
    final List<SosLogEntry> logs = controller.visibleSosLogs;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: PimpoColors.darkCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: PimpoColors.darkBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: PimpoColors.coral.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.history_rounded, size: 16, color: PimpoColors.warmCoral),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  'Live ACK log',
                  style: context.pStyle(size: 13.5, weight: FontWeight.w800, color: Colors.white),
                ),
              ),
              PimpoBadge(
                label: '${logs.length} events',
                color: PimpoColors.warmCoral,
                fontSize: 9.5,
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 396,
            child: logs.isEmpty
                ? Center(
                    child: Text(
                      'No mesh events yet. ACKs will appear here the instant neighbours respond.',
                      textAlign: TextAlign.center,
                      style: context.pStyle(size: 12, color: PimpoColors.darkMuted, height: 1.4),
                    ),
                  )
                : ListView.separated(
                    padding: EdgeInsets.zero,
                    itemCount: logs.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (BuildContext context, int index) => _SosLogTile(entry: logs[index]),
                  ),
          ),
        ],
      ),
    );
  }
}

class _SosLogTile extends StatelessWidget {
  const _SosLogTile({required this.entry});

  final SosLogEntry entry;

  @override
  Widget build(BuildContext context) {
    final Color accent = entry.mine ? PimpoColors.coral : _logTransportColor(entry.transport);
    final bool isAck = entry.message.toUpperCase().startsWith('ACK');
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.15),
            shape: BoxShape.circle,
            border: Border.all(color: accent.withValues(alpha: 0.45)),
          ),
          child: Icon(
            entry.mine
                ? Icons.warning_amber_rounded
                : isAck
                    ? Icons.check_rounded
                    : Icons.sensors_rounded,
            size: 14,
            color: accent,
          ),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      entry.mine ? 'You' : entry.sender,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.pStyle(
                        size: 11.5,
                        weight: FontWeight.w800,
                        color: entry.mine ? PimpoColors.warmCoral : Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    pimpoClock(entry.time),
                    style: context.pStyle(size: 10, color: PimpoColors.darkMuted),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: entry.mine
                      ? PimpoColors.coral.withValues(alpha: 0.10)
                      : PimpoColors.darkCardAlt,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: entry.mine
                        ? PimpoColors.coral.withValues(alpha: 0.4)
                        : PimpoColors.darkBorder,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      entry.message,
                      style: context.pStyle(
                        size: 12,
                        height: 1.42,
                        color: entry.mine ? const Color(0xFFFFE2DA) : const Color(0xFFE3EDF2),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 5,
                      runSpacing: 4,
                      children: <Widget>[
                        PimpoBadge(
                          label: entry.transport,
                          color: _logTransportColor(entry.transport),
                          fontSize: 8.5,
                        ),
                        if (isAck)
                          const PimpoBadge(label: 'ACK', color: PimpoColors.mint, fontSize: 8.5),
                        if (entry.demo)
                          const PimpoBadge(label: 'DEMO', color: PimpoColors.amber, fontSize: 8.5),
                        if (entry.mine)
                          const PimpoBadge(label: 'This device', color: PimpoColors.coral, fontSize: 8.5),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SosInfoCard extends StatelessWidget {
  const _SosInfoCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: PimpoColors.darkCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: PimpoColors.darkBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(Icons.bolt_rounded, size: 17, color: PimpoColors.teal),
              const SizedBox(width: 7),
              Text(
                'How SOS travels',
                style: context.pStyle(size: 13, weight: FontWeight.w800, color: Colors.white),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const _SosInfoLine(text: 'TTL 7 — two extra hops beyond normal TTL 5 packets.'),
          const _SosInfoLine(text: 'Priority flood jumps the DTN queue and overrides relay sleep.'),
          const _SosInfoLine(text: 'Fans out over BLE, Wi-Fi Direct, LAN UDP/TCP and Cloud Sync.'),
          const _SosInfoLine(text: 'Every ACK, relay receipt and stand-down lands in the log.'),
        ],
      ),
    );
  }
}

class _SosInfoLine extends StatelessWidget {
  const _SosInfoLine({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(Icons.check_circle_rounded, size: 13, color: PimpoColors.teal),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(text, style: context.pStyle(size: 11.5, height: 1.4, color: PimpoColors.darkMuted)),
          ),
        ],
      ),
    );
  }
}
