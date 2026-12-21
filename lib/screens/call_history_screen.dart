import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/call_log.dart';
import '../core/call_service.dart';
import '../core/theme.dart';
import '../core/v8_widgets.dart';
import '../core/widgets.dart';
import 'call_screen.dart';

String _fmtDuration(int seconds) {
  final int total = seconds < 0 ? 0 : seconds;
  final int hours = total ~/ 3600;
  final int minutes = (total % 3600) ~/ 60;
  final int secs = total % 60;
  if (hours > 0) {
    return '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
  }
  return '${minutes.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
}

Future<void> _callBackFromLog(
  BuildContext context,
  PimpoController c,
  CallLogEntry entry,
  bool video,
) async {
  final String me = c.selfId;
  final String peerId = entry.peerIdFor(me).trim();
  if (peerId.isEmpty || peerId == me) {
    showPimpoToast(context, 'Cannot call this contact back.', coral: true);
    return;
  }
  final UserProfile? profile = c.profiles[peerId];
  final String stored = entry.peerNameFor(me).trim();
  final String label = profile != null && profile.displayName.trim().isNotEmpty
      ? profile.displayName.trim()
      : (stored.isNotEmpty
          ? stored
          : (profile != null && profile.handle.trim().isNotEmpty
              ? '@${profile.handle.trim()}'
              : 'Pimpo user'));
  final CallService calls = CallService.instance;
  calls.startListening(userId: me, displayName: c.identity.name, handle: c.handle);
  final bool ok = await calls.startCall(
    peerId: peerId,
    peerName: label,
    video: video,
    selfName: c.identity.name,
    selfHandle: c.handle,
  );
  if (!context.mounted) return;
  if (!ok) {
    showPimpoToast(context, calls.lastError ?? 'Could not start the call.', coral: true);
    return;
  }
  await Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => CallScreen(controller: c)),
  );
}

/// Call history list embedded in the Activity `Calls` tab and the standalone
/// Call History screen.
class CallHistoryList extends StatefulWidget {
  const CallHistoryList({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<CallHistoryList> createState() => _CallHistoryListState();
}

class _CallHistoryListState extends State<CallHistoryList> {
  @override
  void initState() {
    super.initState();
    unawaited(CallLogService.instance.refresh(widget.controller.selfId));
  }

  @override
  void didUpdateWidget(covariant CallHistoryList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller.selfId != widget.controller.selfId) {
      unawaited(CallLogService.instance.refresh(widget.controller.selfId, force: true));
    }
  }

  @override
  Widget build(BuildContext context) {
    final PimpoController c = widget.controller;
    return ListenableBuilder(
      listenable: CallLogService.instance,
      builder: (BuildContext context, Widget? _) {
        final CallLogService store = CallLogService.instance;
        final List<CallLogEntry> entries = store.entriesFor(c.selfId);
        if (entries.isEmpty && store.loading) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 22),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          );
        }
        if (entries.isEmpty) {
          return Column(
            children: <Widget>[
              V8EmptyHint(
                icon: Icons.call_rounded,
                title: 'No calls yet',
                message: store.error ??
                    'Incoming, outgoing, missed and declined calls will appear here.',
              ),
              const SizedBox(height: 8),
              V8PillButton(
                label: 'Refresh',
                icon: Icons.refresh_rounded,
                color: PimpoColors.cobalt,
                height: 30,
                fontSize: 10,
                onTap: () => unawaited(store.refresh(c.selfId, force: true)),
              ),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (store.error != null) ...<Widget>[
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  store.error!,
                  style: context.pStyle(size: 10.5, color: PimpoColors.vermilion, weight: FontWeight.w700),
                ),
              ),
            ],
            for (int i = 0; i < entries.length; i++) ...<Widget>[
              _CallLogTile(controller: c, entry: entries[i]),
              if (i != entries.length - 1) const SizedBox(height: 7),
            ],
          ],
        );
      },
    );
  }
}

class CallHistoryScreen extends StatelessWidget {
  const CallHistoryScreen({super.key, required this.controller});

  final PimpoController controller;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.pBg,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 14, 6),
              child: Row(
                children: <Widget>[
                  PimpoIconButton(
                    icon: Icons.arrow_back_rounded,
                    tooltip: 'Back',
                    size: 38,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'CALL HISTORY',
                          style: context.pMono(
                            size: 13,
                            weight: FontWeight.w900,
                            color: context.pInk,
                            letterSpacing: 1.1,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          'Incoming, outgoing, missed & declined calls',
                          style: context.pStyle(size: 10.5, color: context.pMuted),
                        ),
                      ],
                    ),
                  ),
                  PimpoIconButton(
                    icon: Icons.refresh_rounded,
                    tooltip: 'Refresh',
                    size: 38,
                    onTap: () => unawaited(
                      CallLogService.instance.refresh(controller.selfId, force: true),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                color: PimpoColors.cobalt,
                onRefresh: () => CallLogService.instance.refresh(controller.selfId, force: true),
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                  padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
                  children: <Widget>[
                    CallHistoryList(controller: controller),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CallLogTile extends StatelessWidget {
  const _CallLogTile({required this.controller, required this.entry});

  final PimpoController controller;
  final CallLogEntry entry;

  @override
  Widget build(BuildContext context) {
    final String me = controller.selfId;
    final String peerId = entry.peerIdFor(me);
    final UserProfile? profile = controller.profiles[peerId];
    final bool outgoing = entry.isOutgoingFor(me);
    final bool bad = entry.isMissed;
    final Color arrowColor = bad
        ? PimpoColors.vermilion
        : (outgoing ? PimpoColors.cobalt : PimpoColors.mint);
    final IconData arrowIcon = outgoing ? Icons.call_made_rounded : Icons.call_received_rounded;
    final String stored = entry.peerNameFor(me).trim();
    final String displayName = profile != null && profile.displayName.trim().isNotEmpty
        ? profile.displayName.trim()
        : (stored.isNotEmpty ? stored : 'Pimpo call');
    final String handle = profile?.handle.trim() ?? '';
    final String handleLabel = handle.isNotEmpty
        ? '@$handle'
        : (entry.isGroup ? 'Group call' : 'Pimpo call');
    final String chipLabel = entry.isGroup ? 'Group' : (entry.isVideo ? 'Video' : 'Audio');
    final Color chipColor = entry.isGroup
        ? PimpoColors.violet
        : (entry.isVideo ? PimpoColors.cobalt : PimpoColors.mint);
    final String statusLabel = entry.isCompleted
        ? _fmtDuration(entry.durationSec)
        : (entry.isDeclined ? 'Declined' : 'Missed');
    final bool canCallBack = peerId.isNotEmpty && peerId != me;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 9, 8, 9),
      decoration: context.pZineCard(radius: 4),
      child: Row(
        children: <Widget>[
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: arrowColor.withValues(alpha: context.pDark ? 0.16 : 0.10),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(arrowIcon, size: 15, color: arrowColor),
          ),
          const SizedBox(width: 7),
          AvatarCircle(
            name: displayName,
            size: 38,
            imageUrl: profile?.avatarUrl ?? '',
            cacheKey: peerId,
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
                        displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.pStyle(size: 12, weight: FontWeight.w800),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: chipColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: chipColor.withValues(alpha: 0.4)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            entry.isGroup
                                ? Icons.groups_rounded
                                : (entry.isVideo ? Icons.videocam_rounded : Icons.call_rounded),
                            size: 10,
                            color: chipColor,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            chipLabel,
                            style: context.pMono(
                              size: 7.5,
                              weight: FontWeight.w800,
                              color: chipColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        handleLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.pMono(size: 8.5, color: context.pMuted),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text('·', style: context.pMono(size: 8.5, color: context.pMuted)),
                    const SizedBox(width: 5),
                    Text(
                      statusLabel,
                      style: context.pMono(
                        size: 8.5,
                        weight: FontWeight.w800,
                        color: bad ? PimpoColors.vermilion : context.pInk,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 1),
                Text(
                  pimpoAgo(entry.startedAt),
                  style: context.pMono(size: 7.5, color: context.pMuted),
                ),
              ],
            ),
          ),
          if (canCallBack) ...<Widget>[
            const SizedBox(width: 4),
            _CallBackButton(
              icon: Icons.call_rounded,
              color: PimpoColors.mint,
              tooltip: 'Audio call back',
              onTap: () => unawaited(_callBackFromLog(context, controller, entry, false)),
            ),
            const SizedBox(width: 4),
            _CallBackButton(
              icon: Icons.videocam_rounded,
              color: PimpoColors.cobalt,
              tooltip: 'Video call back',
              onTap: () => unawaited(_callBackFromLog(context, controller, entry, true)),
            ),
          ],
        ],
      ),
    );
  }
}

class _CallBackButton extends StatelessWidget {
  const _CallBackButton({
    required this.icon,
    required this.color,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: color.withValues(alpha: context.pDark ? 0.18 : 0.12),
            shape: BoxShape.circle,
            border: Border.all(color: color.withValues(alpha: 0.55)),
          ),
          child: Icon(icon, size: 15, color: color),
        ),
      ),
    );
  }
}
