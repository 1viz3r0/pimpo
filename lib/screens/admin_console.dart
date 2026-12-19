import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/theme.dart';
import '../core/user_profile_sheet.dart';
import '../core/v8_widgets.dart';
import '../core/widgets.dart';
import 'chats_screen.dart';

/// Admin Console: KPIs, full user list, activity log, approvals and reports.
class AdminConsole extends StatefulWidget {
  const AdminConsole({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<AdminConsole> createState() => _AdminConsoleState();
}

class _AdminConsoleState extends State<AdminConsole> {
  int _tab = 0;
  final TextEditingController _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.controller.refreshAdminUsers(manual: true);
      widget.controller.refreshActivityLogs();
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    await Future.wait<void>(<Future<void>>[
      widget.controller.refreshAdminUsers(manual: true),
      widget.controller.refreshActivityLogs(),
    ]);
  }

  void _openUser(UserProfile profile) {
    showUserProfileSheet(
      context,
      widget.controller,
      profile,
      onOpenChat: (CircleThread thread) => openChatDetail(context, widget.controller, thread),
    );
  }

  @override
  Widget build(BuildContext context) {
    final PimpoController c = widget.controller;
    if (!c.isAdmin) {
      return Scaffold(
        backgroundColor: context.pBg,
        appBar: AppBar(backgroundColor: context.pBg, title: const Text('Admin Console')),
        body: const V8EmptyHint(
          icon: Icons.lock_rounded,
          title: 'Admins only',
          message: 'This console is available to accounts with is_admin = true.',
        ),
      );
    }
    return ListenableBuilder(
      listenable: c,
      builder: (BuildContext context, Widget? _) {
        final List<UserProfile> approved = c.approvedProfiles;
        final int online = approved.where((UserProfile p) => pimpoProfileRealOnline(p)).length;
        final int away = approved.length - online;
        return Scaffold(
          backgroundColor: context.pBg,
          appBar: AppBar(
            backgroundColor: context.pBg,
            surfaceTintColor: Colors.transparent,
            title: Row(
              children: <Widget>[
                Text('Admin Console', style: context.pStyle(size: 15, weight: FontWeight.w800)),
                const SizedBox(width: 7),
                const PimpoBadge(label: 'ADMIN', color: PimpoColors.violet, filled: true, fontSize: 8),
              ],
            ),
            actions: <Widget>[
              IconButton(
                tooltip: 'Refresh',
                onPressed: c.adminLoading ? null : _refresh,
                icon: c.adminLoading
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.refresh_rounded, size: 20),
              ),
            ],
          ),
          body: RefreshIndicator(
            color: PimpoColors.violet,
            onRefresh: _refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 26),
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(child: _Kpi(label: 'Installed', value: '${c.profiles.length}', icon: Icons.phone_android_rounded, tone: PimpoColors.violet)),
                    const SizedBox(width: 7),
                    Expanded(child: _Kpi(label: 'Online', value: '$online', icon: Icons.circle_rounded, tone: PimpoColors.jade)),
                    const SizedBox(width: 7),
                    Expanded(child: _Kpi(label: 'Away', value: '$away', icon: Icons.nights_stay_rounded, tone: PimpoColors.marigold)),
                  ],
                ),
                if (c.adminError != null) ...<Widget>[
                  const SizedBox(height: 9),
                  PimpoNoticeBanner(
                    title: 'Admin sync issue',
                    message: c.adminError!,
                    icon: Icons.cloud_off_rounded,
                    color: PimpoColors.persimmon,
                    actionLabel: 'Retry',
                    onAction: () => c.refreshAdminUsers(manual: true),
                  ),
                ],
                const SizedBox(height: 12),
                PimpoSegmented(
                  labels: const <String>['Users', 'Activity', 'Approvals', 'Reports'],
                  selectedIndex: _tab,
                  expand: true,
                  onChanged: (int index) {
                    setState(() => _tab = index);
                    if (index == 1) c.refreshActivityLogs();
                  },
                ),
                const SizedBox(height: 12),
                if (_tab == 0) ..._users(c),
                if (_tab == 1) ..._activity(c),
                if (_tab == 2) ..._approvals(c),
                if (_tab == 3) ..._reports(c),
              ],
            ),
          ),
        );
      },
    );
  }

  List<Widget> _users(PimpoController c) {
    final String query = _search.text.trim().toLowerCase().replaceFirst(RegExp(r'^@+'), '');
    final List<UserProfile> users = c.profiles.values
        .where((UserProfile p) => p.id != c.selfId && p.id != c.identity.id)
        .where((UserProfile p) {
          if (query.isEmpty) return true;
          return p.displayName.toLowerCase().contains(query) ||
              p.handle.toLowerCase().contains(query) ||
              p.email.toLowerCase().contains(query);
        })
        .toList()
      ..sort((UserProfile a, UserProfile b) {
        if (a.isPending != b.isPending) return a.isPending ? -1 : 1;
        return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
      });
    return <Widget>[
      TextField(
        controller: _search,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(
          hintText: 'Search name, @handle or email',
          prefixIcon: Icon(Icons.search_rounded, size: 18),
          isDense: true,
        ),
      ),
      const SizedBox(height: 9),
      Row(
        children: <Widget>[
          Text(
            '${users.length} user${users.length == 1 ? '' : 's'}',
            style: context.pMono(size: 9, weight: FontWeight.w700, color: context.pMuted),
          ),
          const Spacer(),
          Text(
            '${c.pendingProfiles.length} pending',
            style: context.pMono(size: 9, weight: FontWeight.w700, color: PimpoColors.marigold),
          ),
        ],
      ),
      const SizedBox(height: 7),
      if (users.isEmpty)
        const V8EmptyHint(icon: Icons.people_outline_rounded, title: 'No users found', message: 'Try a different search.')
      else
        for (final UserProfile user in users)
          Padding(
            padding: const EdgeInsets.only(bottom: 7),
            child: _UserTile(controller: c, user: user, onOpen: () => _openUser(user)),
          ),
    ];
  }

  List<Widget> _activity(PimpoController c) {
    final List<ActivityLogEntry> logs = c.activityLogs;
    return <Widget>[
      Row(
        children: <Widget>[
          Text('Activity log', style: context.pStyle(size: 13, weight: FontWeight.w800)),
          const SizedBox(width: 6),
          Text('${logs.length}', style: context.pMono(size: 9, color: context.pMuted)),
          const Spacer(),
          V8PillButton(
            label: c.activityLogsLoading ? 'Loading…' : 'Refresh',
            icon: Icons.refresh_rounded,
            color: PimpoColors.violet,
            height: 28,
            fontSize: 9,
            onTap: c.activityLogsLoading ? null : c.refreshActivityLogs,
          ),
        ],
      ),
      if (c.activityLogsError != null) ...<Widget>[
        const SizedBox(height: 7),
        Text(c.activityLogsError!, style: context.pStyle(size: 10, color: PimpoColors.persimmon)),
      ],
      const SizedBox(height: 7),
      if (logs.isEmpty)
        const V8EmptyHint(
          icon: Icons.receipt_long_rounded,
          title: 'No activity rows',
          message: 'Run the activity_logs SQL, then refresh. Local events still show in the Activity tab.',
        )
      else
        for (final ActivityLogEntry entry in logs.take(100))
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Container(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              decoration: BoxDecoration(
                color: context.pCard,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: context.pLine),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: PimpoColors.violet.withValues(alpha: context.pDark ? 0.14 : 0.09),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: const Icon(Icons.bolt_rounded, size: 14, color: PimpoColors.violet),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(entry.summary, style: context.pStyle(size: 10.5, weight: FontWeight.w600, height: 1.3)),
                        const SizedBox(height: 2),
                        Text(
                          '${entry.handle.isEmpty ? entry.userId : '@${entry.handle}'} · ${entry.category}/${entry.eventType}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.pMono(size: 7.8, color: context.pMuted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(pimpoAgo(entry.createdAt), style: context.pMono(size: 7.5, color: context.pMuted)),
                ],
              ),
            ),
          ),
    ];
  }

  List<Widget> _approvals(PimpoController c) {
    final List<UserProfile> pending = c.pendingProfiles;
    final List<UserProfile> later = c.reviewLaterProfiles;
    return <Widget>[
      V8SectionHeader(
        title: 'Pending approvals',
        subtitle: '${pending.length} waiting',
        accent: PimpoColors.violet,
        icon: Icons.verified_user_rounded,
      ),
      const SizedBox(height: 7),
      if (pending.isEmpty)
        const V8EmptyHint(icon: Icons.task_alt_rounded, title: 'No pending approvals', message: 'New sign-ups appear here for review.')
      else
        for (final UserProfile profile in pending)
          Padding(
            padding: const EdgeInsets.only(bottom: 7),
            child: _ApprovalRow(controller: c, profile: profile),
          ),
      const SizedBox(height: 12),
      V8SectionHeader(
        title: 'Review later',
        subtitle: '${later.length} parked',
        accent: PimpoColors.marigold,
        icon: Icons.schedule_rounded,
      ),
      const SizedBox(height: 7),
      if (later.isEmpty)
        const V8EmptyHint(icon: Icons.schedule_rounded, title: 'Nothing parked', message: 'Use Review later on any approval to move it here.')
      else
        for (final UserProfile profile in later)
          Padding(
            padding: const EdgeInsets.only(bottom: 7),
            child: _ApprovalRow(controller: c, profile: profile, reviewLater: true),
          ),
    ];
  }

  List<Widget> _reports(PimpoController c) {
    final List<AppReport> reports = c.reports;
    return <Widget>[
      V8SectionHeader(
        title: 'Reports',
        subtitle: '${reports.length} open',
        accent: PimpoColors.persimmon,
        icon: Icons.flag_rounded,
      ),
      const SizedBox(height: 7),
      if (reports.isEmpty)
        const V8EmptyHint(icon: Icons.flag_outlined, title: 'No reports', message: 'Reported posts and messages land here.')
      else
        for (final AppReport report in reports)
          Padding(
            padding: const EdgeInsets.only(bottom: 7),
            child: Container(
              padding: const EdgeInsets.fromLTRB(10, 9, 8, 9),
              decoration: BoxDecoration(
                color: context.pCard,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: context.pLine),
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '${report.targetType.toUpperCase()} · ${report.reason}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: context.pStyle(size: 10.5, weight: FontWeight.w600),
                        ),
                        Text(
                          'by ${report.reporterId} · ${pimpoAgo(report.createdAt)}',
                          style: context.pMono(size: 7.8, color: context.pMuted),
                        ),
                      ],
                    ),
                  ),
                  V8PillButton(
                    label: 'Dismiss',
                    color: PimpoColors.jade,
                    height: 27,
                    fontSize: 9,
                    onTap: () => c.deleteReport(report.id),
                  ),
                ],
              ),
            ),
          ),
    ];
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi({required this.label, required this.value, required this.icon, required this.tone});

  final String label;
  final String value;
  final IconData icon;
  final Color tone;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
      decoration: BoxDecoration(
        color: context.pCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tone.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(icon, size: 13, color: tone),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  label.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.pMono(size: 7.5, weight: FontWeight.w800, color: context.pMuted, letterSpacing: 0.4),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(value, style: context.pMono(size: 19, weight: FontWeight.w800, color: tone)),
        ],
      ),
    );
  }
}

class _UserTile extends StatelessWidget {
  const _UserTile({required this.controller, required this.user, required this.onOpen});

  final PimpoController controller;
  final UserProfile user;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final Color statusTone = user.isApproved
        ? PimpoColors.jade
        : (user.isPending ? PimpoColors.marigold : PimpoColors.persimmon);
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onOpen,
      child: Container(
        padding: const EdgeInsets.fromLTRB(9, 9, 9, 9),
        decoration: BoxDecoration(
          color: context.pCard,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: user.isPending ? PimpoColors.marigold.withValues(alpha: 0.4) : context.pLine),
        ),
        child: Row(
          children: <Widget>[
            Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                AvatarCircle(name: user.displayName, size: 38, imageBase64: user.avatarBase64),
                Positioned(
                  right: -1,
                  bottom: -1,
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(color: context.pCard, shape: BoxShape.circle),
                    child: PresenceDot(state: pimpoPresenceInfo(user).state, size: 9),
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
                          user.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.pStyle(size: 11.5, weight: FontWeight.w800),
                        ),
                      ),
                      if (user.isAdmin) ...<Widget>[
                        const SizedBox(width: 4),
                        const PimpoBadge(label: 'ADMIN', color: PimpoColors.violet, filled: true, fontSize: 7),
                      ],
                    ],
                  ),
                  const SizedBox(height: 1),
                  Text(
                    '@${user.handle} · ${user.deviceOs.isEmpty ? 'unknown device' : user.deviceOs}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.pMono(size: 7.8, color: context.pMuted),
                  ),
                  const SizedBox(height: 2),
                  PresenceBadge(profile: user, compact: true),
                ],
              ),
            ),
            const SizedBox(width: 5),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: statusTone.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    user.status.toUpperCase(),
                    style: context.pMono(size: 7.2, weight: FontWeight.w800, color: statusTone),
                  ),
                ),
                const SizedBox(height: 4),
                Icon(Icons.chevron_right_rounded, size: 16, color: context.pMuted),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ApprovalRow extends StatelessWidget {
  const _ApprovalRow({required this.controller, required this.profile, this.reviewLater = false});

  final PimpoController controller;
  final UserProfile profile;
  final bool reviewLater;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(9, 9, 9, 9),
      decoration: BoxDecoration(
        color: context.pCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: PimpoColors.violet.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              AvatarCircle(name: profile.displayName, size: 36, imageBase64: profile.avatarBase64),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      profile.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.pStyle(size: 11.5, weight: FontWeight.w800),
                    ),
                    Text(
                      '@${profile.handle}${profile.email.isEmpty ? '' : ' · ${profile.email}'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.pMono(size: 7.8, color: context.pMuted),
                    ),
                  ],
                ),
              ),
              Text(pimpoAgo(profile.lastSeen ?? DateTime.now()), style: context.pMono(size: 7.5, color: context.pMuted)),
            ],
          ),
          const SizedBox(height: 7),
          Row(
            children: <Widget>[
              Expanded(
                child: V8PillButton(
                  label: 'Approve',
                  icon: Icons.check_rounded,
                  color: PimpoColors.jade,
                  filled: true,
                  height: 28,
                  fontSize: 9,
                  expand: true,
                  onTap: () => controller.setProfileStatus(profile.id, 'approved'),
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: V8PillButton(
                  label: 'Reject',
                  icon: Icons.block_rounded,
                  color: PimpoColors.persimmon,
                  height: 28,
                  fontSize: 9,
                  expand: true,
                  onTap: () => controller.setProfileStatus(profile.id, 'rejected'),
                ),
              ),
              if (!reviewLater) ...<Widget>[
                const SizedBox(width: 5),
                Expanded(
                  child: V8PillButton(
                    label: 'Later',
                    icon: Icons.schedule_rounded,
                    color: PimpoColors.marigold,
                    height: 28,
                    fontSize: 9,
                    expand: true,
                    onTap: () => controller.reviewLaterApproval(profile.id),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
