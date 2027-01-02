import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/call_service.dart';
import '../core/notification_service.dart';
import '../core/see_more_widgets.dart';
import '../core/supabase_service.dart';
import '../core/theme.dart';
import '../core/user_profile_sheet.dart';
import '../core/v8_widgets.dart';
import '../core/widgets.dart';
import '../features/v1_pack/chill_player_pro.dart';
import 'chats_screen.dart';

/// v0.9.5 @1vi Admin Console: separated cards for presence KPIs, user
/// directory, push center, moderation/system tools, approvals, reports and log.
class AdminConsole extends StatefulWidget {
  const AdminConsole({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<AdminConsole> createState() => _AdminConsoleState();
}

class _AdminConsoleState extends State<AdminConsole> {
  final TextEditingController _search = TextEditingController();
  String _presenceFilter = 'all';
  int _notifTick = 0;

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

  Future<void> _openDm(UserProfile user) async {
    final PimpoController c = widget.controller;
    if (c.isFriend(user.id)) {
      final CircleThread? thread = c.openDirectWithProfile(user);
      if (thread != null) {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => ChatDetailScreen(controller: c, threadId: thread.id),
          ),
        );
        return;
      }
    }
    _openUser(user);
  }

  Future<void> _showPushDialog({UserProfile? target}) async {
    final PimpoController c = widget.controller;
    final TextEditingController title = TextEditingController();
    final TextEditingController body = TextEditingController();
    bool sending = false;
    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setDialogState) {
            final bool valid = title.text.trim().isNotEmpty && body.text.trim().isNotEmpty && !sending;
            return AlertDialog(
              title: Text(target == null ? 'Broadcast to ALL' : 'Direct Push to ${target.displayName}'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  TextField(
                    controller: title,
                    maxLength: 80,
                    onChanged: (_) => setDialogState(() {}),
                    decoration: const InputDecoration(hintText: 'Notification title', counterText: ''),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: body,
                    maxLength: 240,
                    maxLines: 3,
                    onChanged: (_) => setDialogState(() {}),
                    decoration: const InputDecoration(hintText: 'Message body', counterText: ''),
                  ),
                  if (target != null) ...<Widget>[
                    const SizedBox(height: 4),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Target: @${target.handle} · ${target.id}',
                        style: context.pMono(size: 8.5, color: context.pMuted),
                      ),
                    ),
                  ],
                ],
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: sending ? null : () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: valid
                      ? () async {
                          setDialogState(() => sending = true);
                          final bool ok = await c.sendAdminNotification(
                            title: title.text.trim(),
                            body: body.text.trim(),
                            targetUserId: target?.id,
                          );
                          if (!dialogContext.mounted) return;
                          Navigator.of(dialogContext).pop();
                          if (mounted) {
                            final String success = target == null
                                ? 'Broadcast sent to all'
                                : 'Sent to @${target.handle.isEmpty ? target.id : target.handle}';
                            showPimpoToast(
                              this.context,
                              ok ? success : (c.adminActionError ?? 'Could not send notification.'),
                              coral: !ok,
                            );
                          }
                        }
                      : null,
                  child: Text(sending ? 'Sending…' : (target == null ? 'Broadcast ALL' : 'Send Push')),
                ),
              ],
            );
          },
        );
      },
    );
    title.dispose();
    body.dispose();
  }

  Future<void> _pickUserForPush() async {
    final PimpoController c = widget.controller;
    List<UserProfile> users = await c.fetchPushRecipients();
    if (!mounted) return;
    if (users.isEmpty) {
      users = c.adminUsers;
      if (users.isEmpty) {
        showPimpoToast(context, 'No users found. Refresh and try again.', coral: true);
        return;
      }
    }
    final UserProfile? picked = await showModalBottomSheet<UserProfile>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) {
        return SafeArea(
          top: false,
          child: Container(
            height: MediaQuery.sizeOf(sheetContext).height * 0.66,
            margin: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: sheetContext.pCard,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: sheetContext.pLine, width: sheetContext.pBorderWidth),
            ),
            child: Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 8, 6),
                  child: Row(
                    children: <Widget>[
                      Text('PICK A USER', style: sheetContext.pMono(size: 11, weight: FontWeight.w900, color: sheetContext.pInk, letterSpacing: 1)),
                      const Spacer(),
                      IconButton(
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        icon: Icon(Icons.close_rounded, size: 18, color: sheetContext.pMuted),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: users.isEmpty
                      ? const V8EmptyHint(icon: Icons.people_outline_rounded, title: 'No users')
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
                          itemCount: users.length,
                          itemBuilder: (BuildContext context, int index) {
                            final UserProfile user = users[index];
                            return ListTile(
                              dense: true,
                              leading: AvatarCircle(
                                name: user.displayName,
                                size: 32,
                                imageUrl: user.avatarUrl,
                                cacheKey: user.id,
                              ),
                              title: Text(user.displayName, maxLines: 1, overflow: TextOverflow.ellipsis, style: sheetContext.pStyle(size: 12, weight: FontWeight.w700)),
                              subtitle: Text('@${user.handle}', style: sheetContext.pMono(size: 8.5, color: sheetContext.pMuted)),
                              onTap: () => Navigator.of(sheetContext).pop(user),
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
    if (picked != null && mounted) await _showPushDialog(target: picked);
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
        return Scaffold(
          backgroundColor: context.pBg,
          appBar: AppBar(
            backgroundColor: context.pBg,
            surfaceTintColor: Colors.transparent,
            title: Row(
              children: <Widget>[
                Text('ADMIN', style: context.pMono(size: 13, weight: FontWeight.w900, color: PimpoColors.violet, letterSpacing: 1.0)),
                const SizedBox(width: 7),
                const ZineStamp(label: 'ADMIN', color: PimpoColors.violet, filled: true, fontSize: 8),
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
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 28),
              children: <Widget>[
                if (c.adminError != null) ...<Widget>[
                  PimpoNoticeBanner(
                    title: 'Admin sync issue',
                    message: c.adminError!,
                    icon: Icons.cloud_off_rounded,
                    color: PimpoColors.persimmon,
                    actionLabel: 'Retry',
                    onAction: () => c.refreshAdminUsers(manual: true),
                  ),
                  const SizedBox(height: 10),
                ],
                _kpiCard(context, c),
                const SizedBox(height: 12),
                _directoryCard(context, c),
                const SizedBox(height: 12),
                _pushCenterCard(context, c),
                const SizedBox(height: 12),
                _moderationCard(context, c),
                const SizedBox(height: 12),
                _systemCard(context, c),
                const SizedBox(height: 12),
                const _TurnSetupCard(),
                const SizedBox(height: 12),
                const _JamendoSetupCard(),
                const SizedBox(height: 12),
                const _MusicSearchKeyCard(),
                const SizedBox(height: 12),
                _approvalsCard(context, c),
                const SizedBox(height: 12),
                _reportsCard(context, c),
                const SizedBox(height: 12),
                _activityCard(context, c),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _sectionCard({
    required BuildContext context,
    required String title,
    required IconData icon,
    required Color color,
    String? subtitle,
    Widget? trailing,
    required List<Widget> children,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 12),
      decoration: context.pZineCard(radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 7),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(title, style: context.pMono(size: 11, weight: FontWeight.w900, color: context.pInk, letterSpacing: 0.9)),
                    if (subtitle != null && subtitle.isNotEmpty)
                      Text(subtitle, style: context.pMono(size: 8.2, color: context.pMuted)),
                  ],
                ),
              ),
              if (trailing != null) trailing,
            ],
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }

  Widget _kpiCard(BuildContext context, PimpoController c) {
    return _sectionCard(
      context: context,
      title: 'LIVE PRESENCE',
      subtitle: 'Heartbeat every 60s',
      icon: Icons.sensors_rounded,
      color: PimpoColors.violet,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(child: ZineKpiBox(label: 'Online (<2m)', value: '${c.adminOnlineCount}', icon: Icons.circle_rounded, color: PimpoColors.mint)),
            const SizedBox(width: 7),
            Expanded(child: ZineKpiBox(label: 'Active (<15m)', value: '${c.adminActiveCount}', icon: Icons.bolt_rounded, color: PimpoColors.marigold)),
          ],
        ),
        const SizedBox(height: 7),
        Row(
          children: <Widget>[
            Expanded(child: ZineKpiBox(label: 'Away (>=15m)', value: '${c.adminAwayCount}', icon: Icons.nights_stay_rounded, color: PimpoColors.vermilion)),
            const SizedBox(width: 7),
            Expanded(child: ZineKpiBox(label: 'Radar Live', value: '${c.adminRadarLiveCount}', icon: Icons.radar_rounded, color: PimpoColors.cobalt)),
          ],
        ),
      ],
    );
  }

  Widget _directoryCard(BuildContext context, PimpoController c) {
    final String query = _search.text.trim().toLowerCase().replaceFirst(RegExp(r'^@+'), '');
    final List<UserProfile> all = c.adminUsers;
    final List<UserProfile> users = all.where((UserProfile p) {
      if (query.isNotEmpty) {
        final bool match = p.displayName.toLowerCase().contains(query) ||
            p.handle.toLowerCase().contains(query) ||
            p.email.toLowerCase().contains(query) ||
            p.id.toLowerCase().contains(query);
        if (!match) return false;
      }
      if (_presenceFilter == 'all') return true;
      return c.adminPresenceBand(p) == _presenceFilter;
    }).toList();
    const List<(String, String)> filters = <(String, String)>[
      ('All', 'all'),
      ('Online', 'online'),
      ('Active', 'active'),
      ('Away', 'away'),
    ];
    return _sectionCard(
      context: context,
      title: 'ALL USERS DIRECTORY',
      subtitle: '${all.length} accounts · ${c.pendingProfiles.length} pending',
      icon: Icons.people_alt_rounded,
      color: PimpoColors.cobalt,
      children: <Widget>[
        TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            hintText: 'Search name, @handle, email or id',
            prefixIcon: Icon(Icons.search_rounded, size: 18),
            isDense: true,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: <Widget>[
            for (final (String label, String key) in filters) ...<Widget>[
              Expanded(
                child: V8PillButton(
                  label: label,
                  color: PimpoColors.cobalt,
                  filled: _presenceFilter == key,
                  height: 30,
                  fontSize: 9.5,
                  expand: true,
                  onTap: () => setState(() => _presenceFilter = key),
                ),
              ),
              if (key != 'away') const SizedBox(width: 6),
            ],
          ],
        ),
        const SizedBox(height: 9),
        if (users.isEmpty)
          const V8EmptyHint(icon: Icons.people_outline_rounded, title: 'No users found', message: 'Try a different search or filter.')
        else
          SeeMoreList(
            visibleCount: 5,
            children: <Widget>[
              for (final UserProfile user in users)
                _AdminUserCard(
                  controller: c,
                  user: user,
                  onOpen: () => _openUser(user),
                  onPush: () => _showPushDialog(target: user),
                  onHideRadar: () async {
                    final bool ok = await c.hideUserFromRadar(user.id);
                    if (context.mounted) {
                      showPimpoToast(
                        context,
                        ok
                            ? '${user.displayName} hidden from Radar.'
                            : (c.adminActionError ?? 'Could not hide user from Radar.'),
                        coral: !ok,
                      );
                    }
                  },
                  onRequestLocation: () async {
                    final bool ok = await c.requestRadarLocation(user.id);
                    if (context.mounted) {
                      showPimpoToast(
                        context,
                        ok
                            ? 'Radar location requested from @${user.handle.isEmpty ? user.id : user.handle}.'
                            : (c.adminActionError ?? 'Could not request location.'),
                        coral: !ok,
                      );
                    }
                  },
                  onToggleStatus: () async {
                    final bool ok = await c.toggleUserSuspended(user.id);
                    if (context.mounted) {
                      showPimpoToast(
                        context,
                        ok ? '${user.displayName} is now ${user.isApproved ? 'active' : 'suspended'}.' : (c.adminActionError ?? 'Could not update status.'),
                        coral: !ok,
                      );
                    }
                  },
                  onDm: () => _openDm(user),
                ),
            ],
          ),
      ],
    );
  }

  Widget _pushCenterCard(BuildContext context, PimpoController c) {
    return _sectionCard(
      context: context,
      title: 'BROADCAST & PUSH CENTER',
      subtitle: 'admin_notifications · Realtime heads-up',
      icon: Icons.campaign_rounded,
      color: PimpoColors.violet,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: V8PillButton(
                label: 'Direct Push',
                icon: Icons.person_rounded,
                color: PimpoColors.cobalt,
                filled: true,
                height: 36,
                fontSize: 10.5,
                expand: true,
                onTap: _pickUserForPush,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: V8PillButton(
                label: 'Broadcast ALL',
                icon: Icons.cell_tower_rounded,
                color: PimpoColors.vermilion,
                height: 36,
                fontSize: 10.5,
                expand: true,
                onTap: () => _showPushDialog(),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _moderationCard(BuildContext context, PimpoController c) {
    return _sectionCard(
      context: context,
      title: 'MODERATION',
      subtitle: 'Delete any Drop / Post / Story / Vibe / Track',
      icon: Icons.gavel_rounded,
      color: PimpoColors.persimmon,
      children: <Widget>[
        _moderationGroup(
          context,
          c,
          kind: 'drop',
          label: 'Hangout Drops',
          items: <(String, String)>[
            for (final HangoutDrop d in c.activeHangoutDrops) (d.id, '${d.title} · ${d.place} · ${d.authorName}'),
          ],
        ),
        _moderationGroup(
          context,
          c,
          kind: 'post',
          label: 'Pulse Posts',
          items: <(String, String)>[
            for (final PulsePost p in c.pulsePosts) (p.id, '${p.authorName}: ${p.text.trim().isEmpty ? 'Photo post' : p.text.trim()}'),
          ],
        ),
        _moderationGroup(
          context,
          c,
          kind: 'story',
          label: 'Stories',
          items: <(String, String)>[
            for (final PulseStory s in c.activeStories) (s.id, '${s.name}: ${s.text.trim().isEmpty ? 'Photo story' : s.text.trim()}'),
          ],
        ),
        _moderationGroup(
          context,
          c,
          kind: 'vibe',
          label: 'Vibe Notes',
          items: <(String, String)>[
            for (final VibeNote n in c.activeVibeNotes) (n.id, '${n.authorName}: ${n.text}'),
          ],
        ),
        _moderationGroup(
          context,
          c,
          kind: 'track',
          label: 'Music Tracks',
          items: <(String, String)>[
            for (final MusicTrack t in c.musicTracks) (t.id, '${t.title} · ${t.artist} · ${t.uploaderName}'),
          ],
          last: true,
        ),
      ],
    );
  }

  Widget _moderationGroup(
    BuildContext context,
    PimpoController c, {
    required String kind,
    required String label,
    required List<(String, String)> items,
    bool last = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(label.toUpperCase(), style: context.pMono(size: 8.5, weight: FontWeight.w900, color: context.pMuted, letterSpacing: 0.6)),
            const SizedBox(width: 5),
            Text('${items.length}', style: context.pMono(size: 8, color: context.pMuted)),
          ],
        ),
        const SizedBox(height: 4),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text('Nothing to moderate.', style: context.pStyle(size: 9.5, color: context.pMuted)),
          )
        else
          for (final (String id, String title) in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Container(
                padding: const EdgeInsets.fromLTRB(8, 5, 4, 5),
                decoration: BoxDecoration(
                  color: context.pField,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: context.pLine.withValues(alpha: 0.7)),
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.pStyle(size: 9.5, weight: FontWeight.w600),
                      ),
                    ),
                    InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () async {
                        final bool confirm = await showV8Confirm(
                          context,
                          title: 'Delete $kind?',
                          message: 'Remove this $kind for everyone? This bypasses author checks.',
                          confirmLabel: 'Delete',
                        );
                        if (!confirm) return;
                        final bool ok = await c.deleteAdminContent(kind, id);
                        if (context.mounted) {
                          showPimpoToast(context, ok ? '${kind.toUpperCase()} deleted.' : 'Could not delete $kind.', coral: !ok);
                        }
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(Icons.delete_forever_rounded, size: 16, color: PimpoColors.vermilion),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        if (!last) const SizedBox(height: 4),
      ],
    );
  }

  Widget _systemCard(BuildContext context, PimpoController c) {
    return _sectionCard(
      context: context,
      title: 'SYSTEM & MAINTENANCE',
      subtitle: 'Outbox · Realtime · Sync · Call signals',
      icon: Icons.settings_suggest_rounded,
      color: PimpoColors.mint,
      children: <Widget>[
        Wrap(
          spacing: 7,
          runSpacing: 6,
          children: <Widget>[
            PimpoBadge(
              label: 'OUTBOX ${c.outboxCount}',
              color: c.outboxCount == 0 ? PimpoColors.mint : PimpoColors.marigold,
              icon: Icons.cloud_upload_rounded,
            ),
            PimpoBadge(
              label: c.realtimeConnected ? 'REALTIME CONNECTED' : 'REALTIME OFFLINE',
              color: c.realtimeConnected ? PimpoColors.mint : PimpoColors.vermilion,
              icon: c.realtimeConnected ? Icons.wifi_tethering_rounded : Icons.wifi_tethering_off_rounded,
            ),
            FutureBuilder<bool>(
              key: ValueKey<int>(_notifTick),
              future: NotificationService.hasPermission(),
              builder: (BuildContext context, AsyncSnapshot<bool> snapshot) {
                final bool on = snapshot.data ?? false;
                return PimpoBadge(
                  label: snapshot.connectionState == ConnectionState.waiting
                      ? 'NOTIFICATIONS …'
                      : (on ? 'NOTIFICATIONS ON' : 'NOTIFICATIONS OFF'),
                  color: on ? PimpoColors.mint : PimpoColors.persimmon,
                  icon: on ? Icons.notifications_active_rounded : Icons.notifications_off_rounded,
                );
              },
            ),
          ],
        ),
        if (c.lastMaintenanceMessage != null) ...<Widget>[
          const SizedBox(height: 7),
          Text(c.lastMaintenanceMessage!, style: context.pStyle(size: 9.5, color: PimpoColors.mint, weight: FontWeight.w700)),
        ],
        if (c.adminActionError != null) ...<Widget>[
          const SizedBox(height: 7),
          Text(c.adminActionError!, style: context.pStyle(size: 9.5, color: PimpoColors.persimmon, weight: FontWeight.w700)),
        ],
        const SizedBox(height: 10),
        V8PillButton(
          label: 'Send Test Notification',
          icon: Icons.notifications_active_rounded,
          color: PimpoColors.violet,
          filled: true,
          height: 34,
          fontSize: 10,
          expand: true,
          onTap: () async {
            await NotificationService.showTest();
            if (!context.mounted) return;
            if (mounted) setState(() => _notifTick++);
            showPimpoToast(context, 'Test notification sent.');
          },
        ),
        const SizedBox(height: 8),
        Row(
          children: <Widget>[
            Expanded(
              child: V8PillButton(
                label: 'Force Sync',
                icon: Icons.sync_rounded,
                color: PimpoColors.cobalt,
                filled: true,
                height: 34,
                fontSize: 10,
                expand: true,
                onTap: () async {
                  await c.forceSync();
                  if (context.mounted) showPimpoToast(context, 'Force sync complete.');
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: V8PillButton(
                label: 'Flush Stale Calls',
                icon: Icons.phone_disabled_rounded,
                color: PimpoColors.marigold,
                height: 34,
                fontSize: 10,
                expand: true,
                onTap: () async {
                  final bool ok = await c.flushStaleCallSignals();
                  if (context.mounted) {
                    showPimpoToast(
                      context,
                      c.lastMaintenanceMessage ?? (ok ? 'Stale call signals flushed.' : 'Could not flush call signals.'),
                      coral: !ok,
                    );
                  }
                },
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _approvalsCard(BuildContext context, PimpoController c) {
    final List<UserProfile> pending = c.pendingProfiles;
    final List<UserProfile> later = c.reviewLaterProfiles;
    return _sectionCard(
      context: context,
      title: 'APPROVALS',
      subtitle: '${pending.length} waiting · ${later.length} review later',
      icon: Icons.verified_user_rounded,
      color: PimpoColors.violet,
      children: <Widget>[
        if (pending.isEmpty && later.isEmpty)
          const V8EmptyHint(icon: Icons.task_alt_rounded, title: 'No pending approvals', message: 'New sign-ups appear here for review.')
        else ...<Widget>[
          for (final UserProfile profile in pending)
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: _ApprovalRow(controller: c, profile: profile),
            ),
          if (later.isNotEmpty) ...<Widget>[
            const SizedBox(height: 4),
            Text('REVIEW LATER', style: context.pMono(size: 8.5, weight: FontWeight.w900, color: context.pMuted, letterSpacing: 0.6)),
            const SizedBox(height: 5),
            for (final UserProfile profile in later)
              Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: _ApprovalRow(controller: c, profile: profile, reviewLater: true),
              ),
          ],
        ],
      ],
    );
  }

  Widget _reportsCard(BuildContext context, PimpoController c) {
    final List<AppReport> reports = c.reports;
    final int openCount = reports.where((AppReport r) => !r.resolved).length;
    final int resolvedCount = reports.length - openCount;
    return _sectionCard(
      context: context,
      title: 'REPORTS',
      subtitle: '$openCount open · $resolvedCount resolved',
      icon: Icons.flag_rounded,
      color: PimpoColors.persimmon,
      children: <Widget>[
        if (reports.isEmpty)
          const V8EmptyHint(icon: Icons.flag_outlined, title: 'No reports', message: 'Reported posts and messages land here.')
        else
          for (final AppReport report in reports)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Container(
                padding: const EdgeInsets.fromLTRB(9, 8, 7, 8),
                decoration: BoxDecoration(
                  color: context.pField,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: report.resolved
                        ? PimpoColors.jade.withValues(alpha: 0.45)
                        : context.pLine.withValues(alpha: 0.7),
                  ),
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              PimpoBadge(
                                label: report.resolved ? 'RESOLVED' : 'OPEN',
                                color: report.resolved ? PimpoColors.jade : PimpoColors.vermilion,
                                fontSize: 7.2,
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(
                                  '${report.targetType.toUpperCase()} · ${report.reason}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.pStyle(size: 10, weight: FontWeight.w600),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'by ${report.reporterId} · ${pimpoAgo(report.createdAt)}${report.resolved && report.resolvedAt != null ? ' · resolved ${pimpoAgo(report.resolvedAt!)}' : ''}',
                            style: context.pMono(size: 7.6, color: context.pMuted),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: <Widget>[
                        if (!report.resolved)
                          V8PillButton(
                            label: 'Resolve',
                            icon: Icons.check_circle_rounded,
                            color: PimpoColors.jade,
                            height: 26,
                            fontSize: 8.5,
                            onTap: () => unawaited(c.resolveReport(report.id)),
                          ),
                        if (!report.resolved) const SizedBox(height: 4),
                        V8PillButton(
                          label: 'Dismiss',
                          color: PimpoColors.persimmon,
                          height: 26,
                          fontSize: 8.5,
                          onTap: () => c.deleteReport(report.id),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }

  Widget _activityCard(BuildContext context, PimpoController c) {
    final List<ActivityLogEntry> logs = c.activityLogs;
    return _sectionCard(
      context: context,
      title: 'ACTIVITY LOG',
      subtitle: '${logs.length} rows',
      icon: Icons.receipt_long_rounded,
      color: PimpoColors.marigold,
      trailing: V8PillButton(
        label: c.activityLogsLoading ? 'Loading…' : 'Refresh',
        icon: Icons.refresh_rounded,
        color: PimpoColors.violet,
        height: 27,
        fontSize: 8.5,
        onTap: c.activityLogsLoading ? null : c.refreshActivityLogs,
      ),
      children: <Widget>[
        if (c.activityLogsError != null) ...<Widget>[
          Text(c.activityLogsError!, style: context.pStyle(size: 9.5, color: PimpoColors.persimmon)),
          const SizedBox(height: 6),
        ],
        if (logs.isEmpty)
          const V8EmptyHint(
            icon: Icons.receipt_long_rounded,
            title: 'No activity rows',
            message: 'Run the activity_logs SQL, then refresh. Local events still show in the Activity tab.',
          )
        else
          for (final ActivityLogEntry entry in logs.take(100))
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Container(
                padding: const EdgeInsets.fromLTRB(9, 7, 9, 7),
                decoration: BoxDecoration(
                  color: context.pField,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: context.pLine.withValues(alpha: 0.7)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Padding(
                      padding: EdgeInsets.only(top: 1),
                      child: Icon(Icons.bolt_rounded, size: 13, color: PimpoColors.violet),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(entry.summary, style: context.pStyle(size: 9.8, weight: FontWeight.w600, height: 1.3)),
                          const SizedBox(height: 1),
                          Text(
                            '${entry.handle.isEmpty ? entry.userId : '@${entry.handle}'} · ${entry.category}/${entry.eventType}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.pMono(size: 7.4, color: context.pMuted),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(pimpoAgo(entry.createdAt), style: context.pMono(size: 7.2, color: context.pMuted)),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}

class _AdminUserCard extends StatelessWidget {
  const _AdminUserCard({
    required this.controller,
    required this.user,
    required this.onOpen,
    required this.onPush,
    required this.onHideRadar,
    required this.onRequestLocation,
    required this.onToggleStatus,
    required this.onDm,
  });

  final PimpoController controller;
  final UserProfile user;
  final VoidCallback onOpen;
  final VoidCallback onPush;
  final VoidCallback onHideRadar;
  final VoidCallback onRequestLocation;
  final VoidCallback onToggleStatus;
  final VoidCallback onDm;

  @override
  Widget build(BuildContext context) {
    final String band = controller.adminPresenceBand(user);
    final Color bandTone = band == 'online'
        ? PimpoColors.mint
        : (band == 'active' ? PimpoColors.marigold : context.pMuted);
    final DateTime? seen = user.lastSeen ?? user.realLastSeen;
    final String seenLabel = seen == null ? 'never' : pimpoAgo(seen);
    final bool hasGps = user.lat != null && user.lng != null && user.lat!.abs() > 0.000001 && user.lng!.abs() > 0.000001;
    final String gpsLabel = hasGps ? '${user.lat!.toStringAsFixed(4)}, ${user.lng!.toStringAsFixed(4)}' : 'no GPS';
    final Color statusTone = user.isApproved
        ? PimpoColors.jade
        : (user.isPending ? PimpoColors.marigold : PimpoColors.persimmon);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onOpen,
      child: Container(
        padding: const EdgeInsets.fromLTRB(9, 9, 9, 8),
        decoration: BoxDecoration(
          color: context.pField,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: user.isPending ? PimpoColors.marigold.withValues(alpha: 0.5) : context.pLine,
          ),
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
                      name: user.displayName,
                      size: 38,
                      imageUrl: user.avatarUrl,
                      cacheKey: user.id,
                    ),
                    Positioned(
                      right: -1,
                      bottom: -1,
                      child: Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          color: bandTone,
                          shape: BoxShape.circle,
                          border: Border.all(color: context.pField, width: 2),
                        ),
                      ),
                    ),
                  ],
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
                              user.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.pStyle(size: 12, weight: FontWeight.w800),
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
                        '@${user.handle}${user.email.isEmpty ? '' : ' · ${user.email}'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.pMono(size: 8, color: context.pMuted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 5),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: statusTone.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    user.status.toUpperCase(),
                    style: context.pMono(size: 7, weight: FontWeight.w800, color: statusTone),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 7),
            Wrap(
              spacing: 8,
              runSpacing: 3,
              children: <Widget>[
                _meta(context, Icons.schedule_rounded, 'last_seen: $seenLabel', bandTone),
                _meta(context, Icons.gps_fixed_rounded, 'GPS: $gpsLabel', hasGps ? PimpoColors.mint : context.pMuted),
                _meta(context, Icons.radar_rounded, user.showOnRadar ? 'Radar ON' : 'Radar OFF', user.showOnRadar ? PimpoColors.mint : context.pMuted),
                _meta(context, Icons.system_update_alt_rounded, 'v${user.appVersion.isEmpty ? '?' : user.appVersion}', context.pMuted),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: <Widget>[
                V8PillButton(
                  label: 'Send Notification',
                  icon: Icons.notifications_active_rounded,
                  color: PimpoColors.violet,
                  filled: true,
                  height: 27,
                  fontSize: 8.5,
                  onTap: onPush,
                ),
                V8PillButton(
                  label: user.showOnRadar ? 'Hide from Radar (Turn Off)' : 'Radar Hidden',
                  icon: Icons.location_off_rounded,
                  color: PimpoColors.cobalt,
                  height: 27,
                  fontSize: 8.5,
                  onTap: user.showOnRadar ? onHideRadar : null,
                ),
                V8PillButton(
                  label: 'Request Location',
                  icon: Icons.my_location_rounded,
                  color: PimpoColors.marigold,
                  height: 27,
                  fontSize: 8.5,
                  onTap: onRequestLocation,
                ),
                V8PillButton(
                  label: user.isApproved ? 'Suspend' : 'Activate',
                  icon: user.isApproved ? Icons.block_rounded : Icons.check_circle_rounded,
                  color: user.isApproved ? PimpoColors.vermilion : PimpoColors.jade,
                  height: 27,
                  fontSize: 8.5,
                  onTap: onToggleStatus,
                ),
                V8PillButton(
                  label: 'DM',
                  icon: Icons.chat_bubble_rounded,
                  color: PimpoColors.jade,
                  height: 27,
                  fontSize: 8.5,
                  onTap: onDm,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _meta(BuildContext context, IconData icon, String text, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon, size: 11, color: color),
        const SizedBox(width: 3),
        Text(text, style: context.pMono(size: 7.6, weight: FontWeight.w700, color: context.pMuted)),
      ],
    );
  }
}

class _TurnSetupCard extends StatefulWidget {
  const _TurnSetupCard();

  @override
  State<_TurnSetupCard> createState() => _TurnSetupCardState();
}

class _TurnSetupCardState extends State<_TurnSetupCard> {
  final TextEditingController _urls = TextEditingController();
  final TextEditingController _username = TextEditingController();
  final TextEditingController _password = TextEditingController();
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _urls.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final Map<String, dynamic>? cfg = await SupabaseService.fetchAppConfig('webrtc_turn');
    if (!mounted) return;
    if (cfg != null) {
      final Object? rawUrls = cfg['urls'] ?? cfg['url'];
      if (rawUrls is List) {
        _urls.text = rawUrls.map((Object? e) => e.toString().trim()).where((String e) => e.isNotEmpty).join(', ');
      } else if (rawUrls != null) {
        _urls.text = rawUrls.toString().trim();
      }
      _username.text = (cfg['username'] ?? cfg['user'] ?? '').toString().trim();
      _password.text = (cfg['credential'] ?? cfg['password'] ?? cfg['pass'] ?? '').toString().trim();
    }
    setState(() => _loading = false);
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final List<String> urls = _urls.text
        .split(RegExp(r'[\s,]+'))
        .map((String e) => e.trim())
        .where((String e) => e.isNotEmpty)
        .toSet()
        .toList(growable: false);
    final String username = _username.text.trim();
    final String password = _password.text.trim();
    final Map<String, dynamic> value = <String, dynamic>{
      'urls': urls.length == 1 ? urls.first : urls,
      'username': username,
      'credential': password,
    };
    final bool ok = await SupabaseService.upsertAppConfig('webrtc_turn', value);
    if (ok) {
      await CallService.instance.refreshIceServers();
    }
    if (!mounted) return;
    setState(() => _saving = false);
    showPimpoToast(
      context,
      ok ? 'Call relay saved. Calls now use your TURN relay.' : 'Could not save call relay.',
      coral: !ok,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 12),
      decoration: context.pZineCard(radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(Icons.swap_horiz_rounded, size: 17, color: PimpoColors.mint),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  'CALL RELAY (TURN) SETUP',
                  style: context.pMono(size: 10, weight: FontWeight.w900, color: context.pInk, letterSpacing: 0.8),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Optional TURN relay for calls behind strict networks. Free STUN stays enabled.',
            style: context.pStyle(size: 9.5, color: context.pMuted, height: 1.3),
          ),
          const SizedBox(height: 10),
          if (_loading)
            Text('Loading relay config…', style: context.pMono(size: 9, color: context.pMuted))
          else ...<Widget>[
            TextField(
              controller: _urls,
              decoration: const InputDecoration(
                labelText: 'TURN URL(s)',
                hintText: 'turn:relay.example.com:3478?transport=udp',
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _username,
              decoration: const InputDecoration(
                labelText: 'Username',
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _password,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Password',
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            V8PillButton(
              label: _saving ? 'Saving…' : 'Save Relay',
              icon: Icons.save_rounded,
              color: PimpoColors.cobalt,
              filled: true,
              height: 34,
              fontSize: 10,
              expand: true,
              onTap: _saving ? null : _save,
            ),
          ],
        ],
      ),
    );
  }
}

class _JamendoSetupCard extends StatefulWidget {
  const _JamendoSetupCard();

  @override
  State<_JamendoSetupCard> createState() => _JamendoSetupCardState();
}

class _JamendoSetupCardState extends State<_JamendoSetupCard> {
  final TextEditingController _clientId = TextEditingController();
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _clientId.dispose();
    super.dispose();
  }

  static String _extract(Object? raw) {
    if (raw == null) return '';
    if (raw is Map) {
      return (raw['client_id'] ??
              raw['clientId'] ??
              raw['jamendo_client_id'] ??
              raw['value'] ??
              '')
          .toString()
          .trim();
    }
    final String text = raw.toString().trim();
    if (text.startsWith('{')) {
      try {
        final Object? parsed = jsonDecode(text);
        if (parsed is Map) return _extract(parsed);
      } catch (_) {}
    }
    return text;
  }

  Future<void> _load() async {
    final Map<String, dynamic>? cfg =
        await SupabaseService.fetchAppConfig('jamendo_client_id');
    if (!mounted) return;
    if (cfg != null) {
      _clientId.text = _extract(cfg);
    }
    setState(() => _loading = false);
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final String clientId = _clientId.text.trim();
    final bool ok = await SupabaseService.upsertAppConfig(
      'jamendo_client_id',
      <String, dynamic>{'client_id': clientId},
    );
    ChillPlayerService.instance.invalidateConfigCache();
    if (!mounted) return;
    setState(() => _saving = false);
    showPimpoToast(
      context,
      ok
          ? (clientId.isEmpty
                ? 'Optional full-track source disabled.'
                : 'Full-track source connected.')
          : 'Could not save full-track source.',
      coral: !ok,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 12),
      decoration: context.pZineCard(radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(
                Icons.library_music_rounded,
                size: 17,
                color: PimpoColors.violet,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  'EXTRA FULL-TRACK CATALOG (OPTIONAL)',
                  style: context.pMono(
                    size: 10,
                    weight: FontWeight.w900,
                    color: context.pInk,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Optional catalog client ID for extra full-length tracks. Other full-track sources stay enabled when left blank.',
            style: context.pStyle(size: 9.5, color: context.pMuted, height: 1.3),
          ),
          const SizedBox(height: 10),
          if (_loading)
            Text(
              'Loading full-track config…',
              style: context.pMono(size: 9, color: context.pMuted),
            )
          else ...<Widget>[
            TextField(
              controller: _clientId,
              decoration: const InputDecoration(
                labelText: 'Catalog Client ID',
                hintText: 'Optional — leave blank to disable',
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            V8PillButton(
              label: _saving ? 'Saving…' : 'Save Full-Track Source',
              icon: Icons.save_rounded,
              color: PimpoColors.violet,
              filled: true,
              height: 34,
              fontSize: 10,
              expand: true,
              onTap: _saving ? null : _save,
            ),
          ],
        ],
      ),
    );
  }
}

class _MusicSearchKeyCard extends StatefulWidget {
  const _MusicSearchKeyCard();

  @override
  State<_MusicSearchKeyCard> createState() => _MusicSearchKeyCardState();
}

class _MusicSearchKeyCardState extends State<_MusicSearchKeyCard> {
  final TextEditingController _key = TextEditingController();
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  static String _extract(Object? raw) {
    if (raw == null) return '';
    if (raw is Map) {
      return (raw['key'] ??
              raw['api_key'] ??
              raw['value'] ??
              raw['yt_api_key'] ??
              '')
          .toString()
          .trim();
    }
    final String text = raw.toString().trim();
    if (text.startsWith('{')) {
      try {
        final Object? parsed = jsonDecode(text);
        if (parsed is Map) return _extract(parsed);
      } catch (_) {}
    }
    return text;
  }

  Future<void> _load() async {
    final Map<String, dynamic>? cfg =
        await SupabaseService.fetchAppConfig('yt_api_key');
    if (!mounted) return;
    if (cfg != null) _key.text = _extract(cfg);
    setState(() => _loading = false);
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final String value = _key.text.trim();
    final bool ok = await SupabaseService.upsertAppConfig(
      'yt_api_key',
      <String, dynamic>{'key': value},
    );
    if (!mounted) return;
    setState(() => _saving = false);
    showPimpoToast(
      context,
      ok
          ? (value.isEmpty
                ? 'Music search key cleared.'
                : 'Music search key saved.')
          : 'Could not save music search key.',
      coral: !ok,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 12),
      decoration: context.pZineCard(radius: 20, shadow: false),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.key_outlined, size: 17, color: context.pMuted),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  'MUSIC SEARCH',
                  style: context.pMono(
                    size: 10,
                    weight: FontWeight.w800,
                    color: context.pInk,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Optional key for full-song search. Results are cached for instant repeat playback.',
            style: context.pStyle(size: 9.5, color: context.pMuted, height: 1.3),
          ),
          const SizedBox(height: 10),
          if (_loading)
            Text(
              'Loading music search config…',
              style: context.pMono(size: 9, color: context.pMuted),
            )
          else ...<Widget>[
            TextField(
              controller: _key,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Music Search API Key',
                hintText: 'Optional — leave blank to disable',
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            V8PillButton(
              label: _saving ? 'Saving…' : 'Save Music Search Key',
              icon: Icons.save_outlined,
              color: context.pMuted,
              height: 34,
              fontSize: 10,
              expand: true,
              onTap: _saving ? null : _save,
            ),
          ],
        ],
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
        color: context.pField,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: PimpoColors.violet.withValues(alpha: 0.35)),
      ),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              AvatarCircle(
                name: profile.displayName,
                size: 34,
                imageUrl: profile.avatarUrl,
                cacheKey: profile.id,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      profile.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.pStyle(size: 11, weight: FontWeight.w800),
                    ),
                    Text(
                      '@${profile.handle}${profile.email.isEmpty ? '' : ' · ${profile.email}'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.pMono(size: 7.6, color: context.pMuted),
                    ),
                  ],
                ),
              ),
              Text(pimpoAgo(profile.lastSeen ?? DateTime.now()), style: context.pMono(size: 7.3, color: context.pMuted)),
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
                  height: 27,
                  fontSize: 8.5,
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
                  height: 27,
                  fontSize: 8.5,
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
                    height: 27,
                    fontSize: 8.5,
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
