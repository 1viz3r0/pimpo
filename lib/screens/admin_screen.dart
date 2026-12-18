import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/theme.dart';
import '../core/widgets.dart';

class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  String _filter = 'pending';
  final Set<String> _reviewing = <String>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(widget.controller.refreshAdminUsers());
      unawaited(widget.controller.refreshReports());
    });
  }

  Future<void> _setStatus(UserProfile profile, String status) async {
    if (_reviewing.contains(profile.id)) return;
    setState(() => _reviewing.add(profile.id));
    final bool ok = await widget.controller.setProfileStatus(profile.id, status);
    if (!mounted) return;
    if (ok) {
      // Pull the authoritative row back so counts and filters stay in sync
      // even if another admin changed it in the meantime.
      await widget.controller.refreshAdminUsers();
      if (!mounted) return;
    }
    setState(() => _reviewing.remove(profile.id));
    if (ok) {
      showPimpoToast(context, status == 'approved' ? '${profile.displayName} approved.' : '${profile.displayName} rejected.');
    } else {
      showPimpoToast(
        context,
        widget.controller.adminActionError ??
            'Could not update status — check connection and try again.',
        coral: true,
      );
    }
  }

  Future<void> _deleteReported(AppReport report) async {
    final PimpoController c = widget.controller;
    if (report.targetType == 'post') {
      await c.deletePulse(report.targetId);
    } else if (report.targetType == 'message') {
      await c.deleteCircleMessage(report.targetId);
    }
    await c.deleteReport(report.id);
    if (!mounted) return;
    showPimpoToast(context, 'Reported content removed.');
  }

  @override
  Widget build(BuildContext context) {
    final PimpoController c = widget.controller;
    if (!c.isAdmin) {
      return Scaffold(
        backgroundColor: context.pBg,
        appBar: AppBar(
          backgroundColor: context.pBg,
          foregroundColor: context.pInk,
          elevation: 0,
          title: Text('Admin', style: context.pStyle(size: 16, weight: FontWeight.w800)),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: PimpoCard(
                radius: 22,
                padding: const EdgeInsets.all(22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const Icon(Icons.lock_rounded, size: 34, color: PimpoColors.coral),
                    const SizedBox(height: 12),
                    Text('Admins only', style: context.pStyle(size: 18, weight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    Text(
                      'This dashboard is restricted to admins. Your account does not have admin access.',
                      textAlign: TextAlign.center,
                      style: context.pStyle(size: 12.5, color: context.pMuted, height: 1.45),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    final List<UserProfile> allUsers = c.adminUsers;
    final List<UserProfile> filtered = switch (_filter) {
      'approved' => allUsers.where((UserProfile p) => p.isApproved).toList(),
      'rejected' => allUsers.where((UserProfile p) => p.isRejected).toList(),
      'all' => allUsers,
      _ => allUsers.where((UserProfile p) => p.isPending).toList(),
    };
    final int pendingCount = allUsers.where((UserProfile p) => p.isPending).length;
    final List<AppReport> reports = c.reports;
    return Scaffold(
      backgroundColor: context.pBg,
      appBar: AppBar(
        backgroundColor: context.pBg,
        foregroundColor: context.pInk,
        elevation: 0,
        title: Row(
          children: <Widget>[
            Text('Admin Dashboard', style: context.pStyle(size: 16, weight: FontWeight.w800)),
            const SizedBox(width: 8),
            const PimpoBadge(label: 'Admin', color: PimpoColors.amber),
          ],
        ),
      ),
      body: RefreshIndicator(
        color: PimpoColors.teal,
        onRefresh: () async {
          await c.refreshAdminUsers();
          await c.refreshReports();
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(14, 16, 14, 36),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text('Users', style: context.pStyle(size: 17, weight: FontWeight.w800)),
                      ),
                      if (c.adminLoading)
                        const Padding(
                          padding: EdgeInsets.only(right: 8),
                          child: SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2, color: PimpoColors.teal),
                          ),
                        ),
                      if (pendingCount > 0)
                        PimpoBadge(label: '$pendingCount pending', color: PimpoColors.amber, filled: true),
                      const SizedBox(width: 8),
                      PimpoBadge(label: '${allUsers.length} total', color: PimpoColors.mint),
                      const SizedBox(width: 6),
                      PimpoIconButton(
                        icon: Icons.refresh_rounded,
                        tooltip: 'Refresh users',
                        size: 34,
                        color: context.pInk,
                        onTap: c.adminLoading ? null : () => unawaited(c.refreshAdminUsers()),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  PimpoSegmented(
                    labels: <String>[
                      'Pending${pendingCount > 0 ? ' ($pendingCount)' : ''}',
                      'Approved',
                      'Rejected',
                      'All',
                    ],
                    selectedIndex: switch (_filter) {
                      'approved' => 1,
                      'rejected' => 2,
                      'all' => 3,
                      _ => 0,
                    },
                    onChanged: (int index) {
                      setState(() {
                        _filter = switch (index) {
                          1 => 'approved',
                          2 => 'rejected',
                          3 => 'all',
                          _ => 'pending',
                        };
                      });
                    },
                    expand: true,
                  ),
                  const SizedBox(height: 12),
                  if (c.adminError != null) ...<Widget>[
                    PimpoCard(
                      radius: 18,
                      padding: const EdgeInsets.all(16),
                      borderColor: PimpoColors.coral.withValues(alpha: 0.45),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              const Icon(Icons.error_outline_rounded, size: 19, color: PimpoColors.coral),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  c.adminError!,
                                  style: context.pStyle(
                                    size: 12.5,
                                    weight: FontWeight.w600,
                                    color: PimpoColors.coral,
                                    height: 1.4,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          GradientButton(
                            label: 'Retry',
                            icon: Icons.refresh_rounded,
                            height: 36,
                            fontSize: 11.5,
                            radius: 11,
                            onPressed: c.adminLoading ? null : () => unawaited(c.refreshAdminUsers()),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (c.adminLoading && allUsers.isEmpty)
                    PimpoCard(
                      radius: 18,
                      padding: const EdgeInsets.all(22),
                      child: Row(
                        children: <Widget>[
                          const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: PimpoColors.teal),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Loading users from Supabase…',
                              style: context.pStyle(size: 12.5, color: context.pMuted),
                            ),
                          ),
                        ],
                      ),
                    )
                  else if (filtered.isEmpty)
                    PimpoCard(
                      radius: 18,
                      padding: const EdgeInsets.all(18),
                      child: Text(
                        allUsers.isEmpty
                            ? (c.adminError != null
                                ? 'No users loaded. Fix the RLS error above, then retry.'
                                : 'No users loaded yet. Pull to refresh.')
                            : 'No $_filter users right now.',
                        style: context.pStyle(size: 12.5, color: context.pMuted),
                      ),
                    )
                  else
                    for (final UserProfile profile in filtered) ...<Widget>[
                      _AdminUserCard(
                        profile: profile,
                        busy: _reviewing.contains(profile.id),
                        onApprove: () => _setStatus(profile, 'approved'),
                        onReject: () => _setStatus(profile, 'rejected'),
                      ),
                      const SizedBox(height: 10),
                    ],
                  const SizedBox(height: 18),
                  Row(
                    children: <Widget>[
                      const Icon(Icons.flag_rounded, size: 18, color: PimpoColors.coral),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text('Reports', style: context.pStyle(size: 17, weight: FontWeight.w800)),
                      ),
                      PimpoBadge(label: '${reports.length}', color: PimpoColors.coral),
                      const SizedBox(width: 6),
                      PimpoIconButton(
                        icon: Icons.refresh_rounded,
                        tooltip: 'Refresh reports',
                        size: 34,
                        color: context.pInk,
                        onTap: () => unawaited(c.refreshReports()),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (reports.isEmpty)
                    PimpoCard(
                      radius: 18,
                      padding: const EdgeInsets.all(18),
                      child: Text(
                        'No content reports in the queue.',
                        style: context.pStyle(size: 12.5, color: context.pMuted),
                      ),
                    )
                  else
                    for (final AppReport report in reports) ...<Widget>[
                      _ReportCard(
                        report: report,
                        controller: c,
                        onDismiss: () async {
                          await c.deleteReport(report.id);
                          if (!mounted) return;
                          showPimpoToast(context, 'Report dismissed.');
                        },
                        onDeleteContent: () => _deleteReported(report),
                      ),
                      const SizedBox(height: 10),
                    ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AdminUserCard extends StatelessWidget {
  const _AdminUserCard({
    required this.profile,
    required this.busy,
    required this.onApprove,
    required this.onReject,
  });

  final UserProfile profile;
  final bool busy;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  Color _statusColor() {
    if (profile.isPending) return PimpoColors.amber;
    if (profile.isRejected) return PimpoColors.coral;
    return PimpoColors.mint;
  }

  String get _statusLabel {
    if (profile.isPending) return 'Pending';
    if (profile.isRejected) return 'Rejected';
    return 'Approved';
  }

  @override
  Widget build(BuildContext context) {
    final String device = profile.deviceName.trim().isEmpty ? 'Unknown device' : profile.deviceName.trim();
    final String os = profile.deviceOs.trim().isEmpty ? 'Unknown OS' : profile.deviceOs.trim();
    final String app = profile.appVersion.trim().isEmpty ? 'Unknown' : 'v${profile.appVersion.trim()}';
    final DateTime? seen = profile.lastSeen;
    return PimpoCard(
      radius: 18,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              AvatarCircle(name: profile.displayName, size: 42, imageBase64: profile.avatarBase64),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      profile.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.pStyle(size: 14, weight: FontWeight.w800),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      '@${profile.handle}',
                      style: context.pStyle(size: 12, weight: FontWeight.w700, color: context.pAccent),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              PimpoBadge(label: _statusLabel, color: _statusColor(), filled: true),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: context.pField,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: context.pLine),
            ),
            child: Wrap(
              spacing: 14,
              runSpacing: 6,
              children: <Widget>[
                _InfoChip(icon: Icons.smartphone_rounded, label: device),
                _InfoChip(icon: Icons.memory_rounded, label: os),
                _InfoChip(icon: Icons.apps_rounded, label: 'App $app'),
                _InfoChip(
                  icon: Icons.schedule_rounded,
                  label: seen == null ? 'Last seen unknown' : 'Last seen ${pimpoAgo(seen)}',
                ),
                _InfoChip(
                  icon: profile.emailConfirmed ? Icons.verified_rounded : Icons.error_outline_rounded,
                  label: profile.emailConfirmed ? 'Email verified' : 'Email unverified',
                  color: profile.emailConfirmed ? PimpoColors.mint : PimpoColors.coral,
                ),
              ],
            ),
          ),
          if (profile.isPending) ...<Widget>[
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                Expanded(
                  child: GradientButton(
                    label: busy ? 'Working…' : 'Approve',
                    icon: Icons.check_rounded,
                    height: 38,
                    fontSize: 11.5,
                    radius: 12,
                    expand: true,
                    onPressed: busy ? null : onApprove,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: GradientButton(
                    label: 'Reject',
                    icon: Icons.close_rounded,
                    height: 38,
                    fontSize: 11.5,
                    radius: 12,
                    expand: true,
                    gradient: PimpoColors.coralGradient,
                    foreground: Colors.white,
                    onPressed: busy ? null : onReject,
                  ),
                ),
              ],
            ),
          ] else if (profile.isApproved) ...<Widget>[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: GradientButton(
                label: 'Reject',
                icon: Icons.block_rounded,
                height: 34,
                fontSize: 11,
                radius: 11,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                gradient: PimpoColors.coralGradient,
                foreground: Colors.white,
                onPressed: busy ? null : onReject,
              ),
            ),
          ] else ...<Widget>[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: GradientButton(
                label: 'Approve',
                icon: Icons.check_rounded,
                height: 34,
                fontSize: 11,
                radius: 11,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                onPressed: busy ? null : onApprove,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _InfoChip extends StatelessWidget {
  const _InfoChip({required this.icon, required this.label, this.color});

  final IconData icon;
  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final Color tone = color ?? context.pMuted;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon, size: 13, color: tone),
        const SizedBox(width: 4),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 240),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.pStyle(size: 11, weight: FontWeight.w600, color: tone),
          ),
        ),
      ],
    );
  }
}

class _ReportCard extends StatelessWidget {
  const _ReportCard({
    required this.report,
    required this.controller,
    required this.onDismiss,
    required this.onDeleteContent,
  });

  final AppReport report;
  final PimpoController controller;
  final Future<void> Function() onDismiss;
  final Future<void> Function() onDeleteContent;

  String _targetPreview() {
    if (report.targetType == 'post') {
      final PulsePost? post = controller.postById(report.targetId);
      if (post != null) return '${post.authorName}: ${post.text}';
    } else if (report.targetType == 'message') {
      final CircleMessage? message = controller.circleMessageById(report.targetId);
      if (message != null) return '${message.senderName}: ${message.text}';
    }
    return 'Target ${report.targetId}';
  }

  bool get _targetExists {
    if (report.targetType == 'post') return controller.postById(report.targetId) != null;
    if (report.targetType == 'message') return controller.circleMessageById(report.targetId) != null;
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final UserProfile? reporter = controller.profiles[report.reporterId];
    return PimpoCard(
      radius: 18,
      padding: const EdgeInsets.all(14),
      borderColor: PimpoColors.coral.withValues(alpha: 0.35),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              PimpoBadge(label: report.targetType.toUpperCase(), color: PimpoColors.coral),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  pimpoAgo(report.createdAt),
                  textAlign: TextAlign.right,
                  style: context.pStyle(size: 11, color: context.pMuted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Reason: ${report.reason}',
            style: context.pStyle(size: 12.5, weight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            'Reported by ${reporter?.displayName ?? (report.reporterId == controller.selfId ? 'You' : 'User ${report.reporterId}')}',
            style: context.pStyle(size: 11.5, color: context.pMuted),
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: context.pField,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: context.pLine),
            ),
            child: Text(
              _targetPreview(),
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: context.pStyle(size: 12, color: context.pInk, height: 1.4),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              if (_targetExists) ...<Widget>[
                Expanded(
                  child: GradientButton(
                    label: 'Remove Content',
                    icon: Icons.delete_rounded,
                    height: 36,
                    fontSize: 11,
                    radius: 11,
                    expand: true,
                    gradient: PimpoColors.coralGradient,
                    foreground: Colors.white,
                    onPressed: () => onDeleteContent(),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: GradientButton(
                  label: 'Dismiss',
                  icon: Icons.check_rounded,
                  height: 36,
                  fontSize: 11,
                  radius: 11,
                  expand: true,
                  gradient: LinearGradient(colors: <Color>[context.pField, context.pField]),
                  foreground: context.pInk,
                  onPressed: () => onDismiss(),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
