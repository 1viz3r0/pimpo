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
  int _tabIndex = 0;
  String _filter = 'pending';
  String _activityFilter = 'all';
  String _query = '';
  final TextEditingController _search = TextEditingController();
  final Set<String> _reviewing = <String>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(widget.controller.refreshAdminUsers());
      unawaited(widget.controller.refreshReports());
      unawaited(widget.controller.refreshActivityLogs());
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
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
      showPimpoToast(
        context,
        status == 'approved' ? '${profile.displayName} approved.' : '${profile.displayName} blocked.',
      );
    } else {
      showPimpoToast(
        context,
        widget.controller.adminActionError ?? 'Could not update status — check connection and try again.',
        coral: true,
      );
    }
  }

  Future<void> _refreshAll() async {
    final PimpoController c = widget.controller;
    await Future.wait<void>(<Future<void>>[
      c.refreshAdminUsers(manual: true),
      c.refreshReports(),
      c.refreshActivityLogs(),
    ]);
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

  List<UserProfile> _directoryUsers(PimpoController c) {
    final String query = _query.trim().toLowerCase();
    final List<UserProfile> users = c.adminUsers
        .where((UserProfile p) => p.id != c.selfId)
        .where((UserProfile p) {
          if (query.isEmpty) return true;
          return p.displayName.toLowerCase().contains(query) ||
              p.handle.toLowerCase().contains(query) ||
              p.deviceName.toLowerCase().contains(query) ||
              p.deviceOs.toLowerCase().contains(query) ||
              p.email.toLowerCase().contains(query);
        })
        .toList();
    users.sort((UserProfile a, UserProfile b) {
      final int pending = (b.isPending ? 1 : 0) - (a.isPending ? 1 : 0);
      if (pending != 0) return pending;
      final DateTime ad = a.lastSeen ?? DateTime.fromMillisecondsSinceEpoch(0);
      final DateTime bd = b.lastSeen ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bd.compareTo(ad);
    });
    switch (_filter) {
      case 'pending':
        return users.where((UserProfile p) => p.isPending).toList();
      case 'approved':
        return users.where((UserProfile p) => p.isApproved).toList();
      case 'blocked':
        return users.where((UserProfile p) => p.isRejected).toList();
      default:
        return users;
    }
  }

  List<ActivityLogEntry> _activityEntries(PimpoController c) {
    switch (_activityFilter) {
      case 'auth':
        return c.activityLogs.where((ActivityLogEntry e) => e.category == 'auth').toList();
      case 'messages':
        return c.activityLogs.where((ActivityLogEntry e) => e.category == 'messages').toList();
      case 'admin':
        return c.activityLogs.where((ActivityLogEntry e) => e.category == 'admin').toList();
      default:
        return c.activityLogs;
    }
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
            const PimpoBadge(label: 'ADMIN', color: PimpoColors.lime, filled: true),
          ],
        ),
      ),
      body: RefreshIndicator(
        color: PimpoColors.lime,
        onRefresh: _refreshAll,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(14, 16, 14, 36),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 880),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: PimpoColors.lime.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: const Icon(Icons.admin_panel_settings_rounded, size: 20, color: PimpoColors.lime),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              'ADMIN CONTROL',
                              style: context.pMono(size: 10, weight: FontWeight.w800, letterSpacing: 1.0, color: PimpoColors.textMuted),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Approvals, directory and audit trail.',
                              style: context.pStyle(size: 12.5, color: PimpoColors.textMuted),
                            ),
                          ],
                        ),
                      ),
                      if (c.adminLoading)
                        const Padding(
                          padding: EdgeInsets.only(right: 8, top: 8),
                          child: SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2, color: PimpoColors.lime),
                          ),
                        ),
                      PimpoIconButton(
                        icon: Icons.refresh_rounded,
                        tooltip: 'Refresh (re-prompts pending approvals)',
                        size: 36,
                        color: context.pInk,
                        onTap: c.adminLoading ? null : () => unawaited(_refreshAll()),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  PimpoSegmented(
                    labels: const <String>['USER DIRECTORY', 'ACTIVITY LOG'],
                    selectedIndex: _tabIndex,
                    onChanged: (int index) => setState(() => _tabIndex = index),
                    expand: true,
                  ),
                  const SizedBox(height: 14),
                  if (_tabIndex == 0) _buildDirectory(c) else _buildActivityLog(c),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDirectory(PimpoController c) {
    final List<UserProfile> allUsers = c.adminUsers.where((UserProfile p) => p.id != c.selfId).toList();
    final int pendingCount = allUsers.where((UserProfile p) => p.isPending).length;
    final int approvedCount = allUsers.where((UserProfile p) => p.isApproved).length;
    final int blockedCount = allUsers.where((UserProfile p) => p.isRejected).length;
    final List<UserProfile> filtered = _directoryUsers(c);
    final List<AppReport> reports = c.reports;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final int columns = constraints.maxWidth >= 700 ? 4 : 2;
            const double spacing = 10;
            final double tileWidth = (constraints.maxWidth - spacing * (columns - 1)) / columns;
            final List<Widget> tiles = <Widget>[
              _KpiTile(
                label: 'PENDING',
                value: pendingCount,
                color: PimpoColors.lime,
                icon: Icons.hourglass_top_rounded,
                width: tileWidth,
              ),
              _KpiTile(
                label: 'TOTAL',
                value: allUsers.length,
                color: PimpoColors.text,
                icon: Icons.people_alt_rounded,
                width: tileWidth,
              ),
              _KpiTile(
                label: 'APPROVED',
                value: approvedCount,
                color: PimpoColors.mint,
                icon: Icons.verified_rounded,
                width: tileWidth,
              ),
              _KpiTile(
                label: 'BLOCKED',
                value: blockedCount,
                color: PimpoColors.coral,
                icon: Icons.block_rounded,
                width: tileWidth,
              ),
            ];
            return Wrap(spacing: spacing, runSpacing: spacing, children: tiles);
          },
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _search,
          onChanged: (String value) => setState(() => _query = value),
          style: context.pStyle(size: 13),
          decoration: InputDecoration(
            hintText: 'Search by name, @handle or device',
            hintStyle: context.pStyle(size: 12, color: PimpoColors.textMuted),
            prefixIcon: const Icon(Icons.search_rounded, size: 19, color: PimpoColors.textMuted),
            filled: true,
            fillColor: context.pField,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: context.pLine),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: context.pLine),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: PimpoColors.lime, width: 1.4),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            PimpoChoiceChip(
              label: 'ALL (${allUsers.length})',
              selected: _filter == 'all',
              accent: PimpoColors.text,
              onTap: () => setState(() => _filter = 'all'),
            ),
            PimpoChoiceChip(
              label: 'PENDING ($pendingCount)',
              selected: _filter == 'pending',
              accent: PimpoColors.lime,
              onTap: () => setState(() => _filter = 'pending'),
            ),
            PimpoChoiceChip(
              label: 'APPROVED ($approvedCount)',
              selected: _filter == 'approved',
              accent: PimpoColors.mint,
              onTap: () => setState(() => _filter = 'approved'),
            ),
            PimpoChoiceChip(
              label: 'BLOCKED ($blockedCount)',
              selected: _filter == 'blocked',
              accent: PimpoColors.coral,
              onTap: () => setState(() => _filter = 'blocked'),
            ),
          ],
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
                  onPressed: c.adminLoading ? null : () => unawaited(c.refreshAdminUsers(manual: true)),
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
                  child: CircularProgressIndicator(strokeWidth: 2, color: PimpoColors.lime),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Loading users from Supabase…',
                    style: context.pStyle(size: 12.5, color: PimpoColors.textMuted),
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
                  : 'No ${_filter == 'all' ? '' : '$_filter '}users match this view.',
              style: context.pStyle(size: 12.5, color: PimpoColors.textMuted),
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
              child: Text('REPORTS', style: context.pMono(size: 11, weight: FontWeight.w800, letterSpacing: 0.7)),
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
              style: context.pStyle(size: 12.5, color: PimpoColors.textMuted),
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
    );
  }

  Widget _buildActivityLog(PimpoController c) {
    final List<ActivityLogEntry> entries = _activityEntries(c);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            const Icon(Icons.receipt_long_rounded, size: 18, color: PimpoColors.lime),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('ACTIVITY LOG', style: context.pMono(size: 11, weight: FontWeight.w800, letterSpacing: 0.8)),
                  Text(
                    'Admin-only audit trail from Supabase activity_logs.',
                    style: context.pStyle(size: 11, color: PimpoColors.textMuted),
                  ),
                ],
              ),
            ),
            if (c.activityLogsLoading)
              const Padding(
                padding: EdgeInsets.only(right: 8),
                child: SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(strokeWidth: 2, color: PimpoColors.lime),
                ),
              ),
            PimpoIconButton(
              icon: Icons.refresh_rounded,
              tooltip: 'Refresh activity log',
              size: 34,
              color: context.pInk,
              onTap: c.activityLogsLoading ? null : () => unawaited(c.refreshActivityLogs()),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            PimpoChoiceChip(
              label: 'ALL',
              selected: _activityFilter == 'all',
              accent: PimpoColors.text,
              onTap: () => setState(() => _activityFilter = 'all'),
            ),
            PimpoChoiceChip(
              label: 'AUTH',
              selected: _activityFilter == 'auth',
              accent: PimpoColors.sky,
              onTap: () => setState(() => _activityFilter = 'auth'),
            ),
            PimpoChoiceChip(
              label: 'MESSAGES',
              selected: _activityFilter == 'messages',
              accent: PimpoColors.lime,
              onTap: () => setState(() => _activityFilter = 'messages'),
            ),
            PimpoChoiceChip(
              label: 'ADMIN',
              selected: _activityFilter == 'admin',
              accent: PimpoColors.coral,
              onTap: () => setState(() => _activityFilter = 'admin'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (c.activityLogsError != null) ...<Widget>[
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
                        c.activityLogsError!,
                        style: context.pStyle(size: 12.5, weight: FontWeight.w600, color: PimpoColors.coral, height: 1.4),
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
                  onPressed: c.activityLogsLoading ? null : () => unawaited(c.refreshActivityLogs()),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (c.activityLogsLoading && c.activityLogs.isEmpty)
          PimpoCard(
            radius: 18,
            padding: const EdgeInsets.all(22),
            child: Row(
              children: <Widget>[
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: PimpoColors.lime),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Loading activity_logs…',
                    style: context.pStyle(size: 12.5, color: PimpoColors.textMuted),
                  ),
                ),
              ],
            ),
          )
        else if (entries.isEmpty)
          PimpoCard(
            radius: 18,
            padding: const EdgeInsets.all(18),
            child: Text(
              c.activityLogs.isEmpty
                  ? 'No activity recorded yet. Logins, messages, Radar toggles and admin actions will appear here.'
                  : 'No ${_activityFilter.toUpperCase()} events yet.',
              style: context.pStyle(size: 12.5, color: PimpoColors.textMuted, height: 1.4),
            ),
          )
        else
          for (final ActivityLogEntry entry in entries) ...<Widget>[
            _ActivityLogCard(entry: entry),
            const SizedBox(height: 8),
          ],
      ],
    );
  }
}

class _KpiTile extends StatelessWidget {
  const _KpiTile({
    required this.label,
    required this.value,
    required this.color,
    required this.icon,
    required this.width,
  });

  final String label;
  final int value;
  final Color color;
  final IconData icon;
  final double width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: PimpoCard(
        radius: 16,
        padding: const EdgeInsets.all(13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    label,
                    style: context.pMono(size: 9.5, weight: FontWeight.w800, color: PimpoColors.textMuted, letterSpacing: 0.8),
                  ),
                ),
                Icon(icon, size: 15, color: color),
              ],
            ),
            const SizedBox(height: 7),
            Text(
              '$value',
              style: context.pStyle(size: 27, weight: FontWeight.w800, color: color, height: 1.0, letterSpacing: -0.8),
            ),
          ],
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

  Color get _statusColor {
    if (profile.isPending) return PimpoColors.lime;
    if (profile.isRejected) return PimpoColors.coral;
    return PimpoColors.mint;
  }

  String get _statusLabel {
    if (profile.isPending) return 'PENDING';
    if (profile.isRejected) return 'BLOCKED';
    if (profile.status.trim().toLowerCase() == 'active') return 'ACTIVE';
    return 'APPROVED';
  }

  @override
  Widget build(BuildContext context) {
    final String device = profile.deviceName.trim().isEmpty ? 'Unknown device' : profile.deviceName.trim();
    final String os = profile.deviceOs.trim().isEmpty ? 'Unknown OS' : profile.deviceOs.trim();
    final String app = profile.appVersion.trim().isEmpty ? '' : ' • v${profile.appVersion.trim()}';
    final DateTime? seen = profile.lastSeen;
    return PimpoCard(
      radius: 18,
      padding: const EdgeInsets.all(14),
      borderColor: profile.isPending ? PimpoColors.lime.withValues(alpha: 0.30) : null,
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
                      '@${profile.handle.isEmpty ? 'unknown' : profile.handle}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.pMono(size: 11, weight: FontWeight.w700, color: PimpoColors.lime),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              PimpoBadge(label: _statusLabel, color: _statusColor, filled: true, fontSize: 9),
            ],
          ),
          const SizedBox(height: 9),
          Wrap(
            spacing: 6,
            runSpacing: 5,
            children: <Widget>[
              PimpoPresencePill(
                mode: profile.presenceMode,
                realOnline: pimpoProfileRealOnline(profile),
                adminView: true,
              ),
              PimpoBadge(
                label: profile.emailConfirmed ? 'EMAIL VERIFIED' : 'EMAIL UNVERIFIED',
                color: profile.emailConfirmed ? PimpoColors.mint : PimpoColors.coral,
                icon: profile.emailConfirmed ? Icons.verified_rounded : Icons.error_outline_rounded,
                fontSize: 9,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: context.pField,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: context.pLine),
            ),
            child: Wrap(
              spacing: 12,
              runSpacing: 6,
              children: <Widget>[
                _MonoChip(icon: Icons.smartphone_rounded, label: '$device • $os$app'),
                _MonoChip(
                  icon: Icons.schedule_rounded,
                  label: seen == null ? 'Last seen unknown' : 'Last seen ${pimpoAgo(seen)}',
                ),
              ],
            ),
          ),
          if (profile.statusText.trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              profile.statusText.trim(),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: context.pStyle(size: 11.5, color: PimpoColors.textMuted, height: 1.35),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              if (!profile.isApproved) ...<Widget>[
                Expanded(
                  child: GradientButton(
                    label: busy ? 'WORKING…' : 'APPROVE',
                    icon: Icons.check_rounded,
                    height: 36,
                    fontSize: 10.5,
                    radius: 11,
                    expand: true,
                    onPressed: busy ? null : onApprove,
                  ),
                ),
              ],
              if (!profile.isApproved && !profile.isRejected) const SizedBox(width: 8),
              if (!profile.isRejected)
                Expanded(
                  child: PimpoOutlineButton(
                    label: 'REJECT',
                    icon: Icons.close_rounded,
                    color: PimpoColors.coral,
                    height: 36,
                    fontSize: 10.5,
                    radius: 11,
                    expand: true,
                    onPressed: busy ? null : onReject,
                  ),
                ),
              if (profile.isRejected)
                Expanded(
                  child: GradientButton(
                    label: busy ? 'WORKING…' : 'APPROVE',
                    icon: Icons.check_rounded,
                    height: 36,
                    fontSize: 10.5,
                    radius: 11,
                    expand: true,
                    onPressed: busy ? null : onApprove,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MonoChip extends StatelessWidget {
  const _MonoChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon, size: 13, color: PimpoColors.textMuted),
        const SizedBox(width: 4),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 280),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.pMono(size: 9.8, weight: FontWeight.w600, color: PimpoColors.textMuted),
          ),
        ),
      ],
    );
  }
}

class _ActivityLogCard extends StatelessWidget {
  const _ActivityLogCard({required this.entry});

  final ActivityLogEntry entry;

  Color get _categoryColor {
    switch (entry.category) {
      case 'admin':
        return PimpoColors.coral;
      case 'messages':
      case 'radar':
        return PimpoColors.lime;
      case 'social':
        return PimpoColors.mint;
      default:
        return PimpoColors.sky;
    }
  }

  IconData get _categoryIcon {
    switch (entry.category) {
      case 'admin':
        return Icons.shield_rounded;
      case 'messages':
        return Icons.chat_bubble_rounded;
      case 'radar':
        return Icons.radar_rounded;
      case 'social':
        return Icons.people_alt_rounded;
      default:
        return Icons.login_rounded;
    }
  }

  String get _eventLabel => entry.eventType.replaceAll('_', ' ').toUpperCase();

  String _timestamp(DateTime time) {
    final DateTime local = time.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} ${two(local.hour)}:${two(local.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final String device = entry.deviceName.trim();
    return PimpoCard(
      radius: 16,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: _categoryColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(_categoryIcon, size: 15, color: _categoryColor),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            entry.handle.isEmpty ? 'unknown' : '@${entry.handle}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.pMono(size: 11, weight: FontWeight.w800, color: PimpoColors.lime),
                          ),
                        ),
                        const SizedBox(width: 6),
                        PimpoBadge(label: entry.category.toUpperCase(), color: _categoryColor, fontSize: 8.5),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _eventLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.pMono(size: 9, weight: FontWeight.w700, color: PimpoColors.textMuted, letterSpacing: 0.4),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _timestamp(entry.createdAt),
                style: context.pMono(size: 8.8, weight: FontWeight.w600, color: PimpoColors.textMuted),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            entry.summary.isEmpty ? 'No summary recorded.' : entry.summary,
            style: context.pStyle(size: 12, weight: FontWeight.w500, color: context.pInk, height: 1.4),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 5,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              PimpoPresencePill(mode: entry.presenceMode, realOnline: entry.realOnline, adminView: true),
              if (device.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: context.pField,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: context.pLine),
                  ),
                  child: Text(
                    device,
                    style: context.pMono(size: 9, weight: FontWeight.w600, color: PimpoColors.textMuted),
                  ),
                ),
              Text(
                pimpoAgo(entry.createdAt),
                style: context.pMono(size: 8.8, weight: FontWeight.w600, color: PimpoColors.textMuted),
              ),
            ],
          ),
        ],
      ),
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
                  style: context.pMono(size: 9.5, weight: FontWeight.w600, color: PimpoColors.textMuted),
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
            style: context.pStyle(size: 11.5, color: PimpoColors.textMuted),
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
