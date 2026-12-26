import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/theme.dart';
import '../core/v8_widgets.dart';
import '../core/widgets.dart';
import '../features/v1_pack/motion_kit.dart';

/// Daily time-spent user leaderboard: pinned personal rank card, 3 ranking
/// tabs, Top 3 podium and full ranked list updated live from controller.
class LeaderboardScreen extends StatefulWidget {
  const LeaderboardScreen({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends State<LeaderboardScreen>
    with SingleTickerProviderStateMixin {
  static const List<String> _tabs = <String>[
    'Daily Time',
    'Top Listeners',
    'Streaks',
  ];

  late final TabController _tabsController = TabController(
    length: 3,
    vsync: this,
  );
  int _tabIndex = 0;

  @override
  void initState() {
    super.initState();
    unawaited(widget.controller.refreshLeaderboard());
  }

  @override
  void dispose() {
    _tabsController.dispose();
    super.dispose();
  }

  int _valueFor(PimpoController controller, UserProfile profile, int tab) {
    if (profile.id == controller.selfId) {
      switch (tab) {
        case 1:
          return controller.todayListenSec;
        case 2:
          return controller.todayStreakDays;
        default:
          return controller.todayActiveSec;
      }
    }
    switch (tab) {
      case 1:
        return profile.dailyListenSec;
      case 2:
        return profile.streakDays;
      default:
        return profile.dailyActiveSec;
    }
  }

  List<UserProfile> _sortedProfiles(PimpoController controller, int tab) {
    final List<UserProfile> list = controller.profiles.values
        .where(
          (UserProfile p) =>
              p.isApproved &&
              (p.id != controller.identity.id || p.id == controller.selfId),
        )
        .toList();
    if (!list.any((UserProfile p) => p.id == controller.selfId)) {
      list.add(
        UserProfile(
          id: controller.selfId,
          handle: controller.handle,
          displayName: controller.displayName,
          dailyActiveSec: controller.todayActiveSec,
          dailyListenSec: controller.todayListenSec,
          streakDays: controller.todayStreakDays,
        ),
      );
    }
    list.sort((UserProfile a, UserProfile b) {
      final int av = _valueFor(controller, a, tab);
      final int bv = _valueFor(controller, b, tab);
      if (av != bv) return bv.compareTo(av);
      final String ah = (a.handle.isEmpty ? a.displayName : a.handle)
          .toLowerCase();
      final String bh = (b.handle.isEmpty ? b.displayName : b.handle)
          .toLowerCase();
      return ah.compareTo(bh);
    });
    return list;
  }

  String _formatSpan(int seconds) {
    final int s = seconds < 0 ? 0 : seconds;
    final int h = s ~/ 3600;
    final int m = (s % 3600) ~/ 60;
    if (h > 0) return m > 0 ? '${h}h ${m}m' : '${h}h';
    return '${m}m';
  }

  String _formatValue(int tab, int value) {
    if (tab == 2) return value == 1 ? '1 day' : '$value days';
    return _formatSpan(value);
  }

  String _handleOf(UserProfile profile) {
    final String h = profile.handle.trim();
    return '@${h.isEmpty ? profile.displayName.trim() : h}';
  }

  @override
  Widget build(BuildContext context) {
    final PimpoController controller = widget.controller;
    return Scaffold(
      backgroundColor: context.pBg,
      appBar: AppBar(
        backgroundColor: context.pBg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: Text(
          'LEADERBOARD',
          style: context.pMono(
            size: 12.5,
            weight: FontWeight.w900,
            color: context.pInk,
            letterSpacing: 1.0,
          ),
        ),
      ),
      body: ListenableBuilder(
        listenable: controller,
        builder: (BuildContext context, Widget? _) {
          final List<UserProfile> ranked = _sortedProfiles(
            controller,
            _tabIndex,
          );
          final int myIndex = ranked.indexWhere(
            (UserProfile p) => p.id == controller.selfId,
          );
          final int myRank = myIndex >= 0 ? myIndex + 1 : ranked.length + 1;
          return Column(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
                child: _YourRankCard(
                  rank: myRank,
                  activeSec: controller.todayActiveSec,
                  streakDays: controller.todayStreakDays,
                  handle: controller.handle.trim().isEmpty
                      ? controller.displayName
                      : controller.handle.trim(),
                  displayName: controller.displayName,
                  avatarUrl: controller.myProfile?.avatarUrl ?? '',
                  userId: controller.selfId,
                  formatSpan: _formatSpan,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 2),
                child: Container(
                  decoration: BoxDecoration(
                    color: context.pCard,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: context.pLine),
                  ),
                  child: TabBar(
                    controller: _tabsController,
                    onTap: (int index) => setState(() => _tabIndex = index),
                    labelColor: PimpoColors.cobalt,
                    unselectedLabelColor: context.pMuted,
                    indicatorColor: PimpoColors.cobalt,
                    indicatorSize: TabBarIndicatorSize.tab,
                    dividerColor: Colors.transparent,
                    labelStyle: context.pStyle(
                      size: 11,
                      weight: FontWeight.w800,
                    ),
                    unselectedLabelStyle: context.pStyle(
                      size: 11,
                      weight: FontWeight.w600,
                    ),
                    tabs: <Widget>[
                      for (final String tab in _tabs)
                        Tab(height: 36, text: tab),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: controller.refreshLeaderboard,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(
                      parent: BouncingScrollPhysics(),
                    ),
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
                    children: <Widget>[
                      if (ranked.isEmpty)
                        const V8EmptyHint(
                          icon: Icons.emoji_events_rounded,
                          title: 'No rankings yet',
                          message:
                              'Keep Pimpo open to start tracking your daily time.',
                        )
                      else ...<Widget>[
                        _Podium(
                          ranked: ranked,
                          valueFor: (UserProfile p) =>
                              _valueFor(controller, p, _tabIndex),
                          formatValue: (int value) =>
                              _formatValue(_tabIndex, value),
                          handleOf: _handleOf,
                          selfId: controller.selfId,
                        ),
                        const V8SectionHeader(
                          title: 'FULL RANKINGS',
                          subtitle: 'Updates live as everyone listens',
                          accent: PimpoColors.cobalt,
                          icon: Icons.format_list_numbered_rounded,
                        ),
                        for (int i = 0; i < ranked.length; i++)
                          _RankRow(
                            rank: i + 1,
                            profile: ranked[i],
                            value: _formatValue(
                              _tabIndex,
                              _valueFor(controller, ranked[i], _tabIndex),
                            ),
                            handle: _handleOf(ranked[i]),
                            isSelf: ranked[i].id == controller.selfId,
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _YourRankCard extends StatelessWidget {
  const _YourRankCard({
    required this.rank,
    required this.activeSec,
    required this.streakDays,
    required this.handle,
    required this.displayName,
    required this.avatarUrl,
    required this.userId,
    required this.formatSpan,
  });

  final int rank;
  final int activeSec;
  final int streakDays;
  final String handle;
  final String displayName;
  final String avatarUrl;
  final String userId;
  final String Function(int seconds) formatSpan;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: context.pDark
              ? const <Color>[Color(0xFF1B2438), Color(0xFF15151C)]
              : const <Color>[Color(0xFFEAF1FF), Color(0xFFFFFFFF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: PimpoColors.cobalt.withValues(alpha: 0.55),
          width: 1.2,
        ),
      ),
      child: Row(
        children: <Widget>[
          AvatarCircle(
            name: displayName,
            size: 42,
            imageUrl: avatarUrl,
            cacheKey: userId,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'YOUR RANK',
                  style: context.pMono(
                    size: 9,
                    weight: FontWeight.w900,
                    color: PimpoColors.cobalt,
                    letterSpacing: 1.0,
                  ),
                ),
                const SizedBox(height: 3),
                Row(
                  children: <Widget>[
                    OdometerNumber(
                      value: rank,
                      prefix: '#',
                      style: context.pStyle(
                        size: 12,
                        weight: FontWeight.w800,
                        color: context.pInk,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        ' · ${formatSpan(activeSec)} today · $streakDays-day streak',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.pStyle(
                          size: 12,
                          weight: FontWeight.w800,
                          color: context.pInk,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '@$handle',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.pMono(size: 9, color: context.pMuted),
                ),
              ],
            ),
          ),
          const Icon(
            Icons.emoji_events_rounded,
            size: 26,
            color: PimpoColors.cobalt,
          ),
        ],
      ),
    );
  }
}

class _Podium extends StatelessWidget {
  const _Podium({
    required this.ranked,
    required this.valueFor,
    required this.formatValue,
    required this.handleOf,
    required this.selfId,
  });

  final List<UserProfile> ranked;
  final int Function(UserProfile profile) valueFor;
  final String Function(int value) formatValue;
  final String Function(UserProfile profile) handleOf;
  final String selfId;

  static const Color _gold = Color(0xFFF5C542);
  static const Color _silver = Color(0xFFB8C0CC);
  static const Color _bronze = Color(0xFFCD7F32);

  Widget _card(
    BuildContext context,
    int rank,
    UserProfile profile,
    Color medal,
  ) {
    final bool isSelf = profile.id == selfId;
    final bool first = rank == 1;
    return Container(
      height: first ? 176 : 154,
      padding: EdgeInsets.fromLTRB(6, first ? 11 : 9, 6, 9),
      decoration: BoxDecoration(
        color: medal.withValues(alpha: context.pDark ? 0.14 : 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isSelf ? PimpoColors.cobalt : medal.withValues(alpha: 0.75),
          width: isSelf ? 1.8 : 1.2,
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: medal,
              borderRadius: BorderRadius.circular(999),
            ),
            child: OdometerNumber(
              value: rank,
              prefix: '#',
              style: context.pMono(
                size: 9,
                weight: FontWeight.w900,
                color: const Color(0xFF111111),
              ),
            ),
          ),
          const SizedBox(height: 6),
          AvatarCircle(
            name: profile.displayName,
            size: first ? 44 : 38,
            imageUrl: profile.avatarUrl,
            cacheKey: profile.id,
          ),
          const SizedBox(height: 5),
          Text(
            handleOf(profile),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.pStyle(
              size: first ? 11 : 10,
              weight: FontWeight.w800,
              color: context.pInk,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            formatValue(valueFor(profile)),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.pMono(
              size: first ? 10.5 : 9.5,
              weight: FontWeight.w900,
              color: medal,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<Widget> cards = <Widget>[];
    if (ranked.length >= 2) {
      cards.add(Expanded(child: _card(context, 2, ranked[1], _silver)));
    } else {
      cards.add(const Expanded(child: SizedBox.shrink()));
    }
    if (ranked.isNotEmpty) {
      cards.add(const SizedBox(width: 8));
      cards.add(Expanded(child: _card(context, 1, ranked[0], _gold)));
    }
    if (ranked.length >= 3) {
      cards.add(const SizedBox(width: 8));
      cards.add(Expanded(child: _card(context, 3, ranked[2], _bronze)));
    } else if (ranked.length == 2) {
      cards.add(const SizedBox(width: 8));
      cards.add(const Expanded(child: SizedBox.shrink()));
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: cards),
    );
  }
}

class _RankRow extends StatelessWidget {
  const _RankRow({
    required this.rank,
    required this.profile,
    required this.value,
    required this.handle,
    required this.isSelf,
  });

  final int rank;
  final UserProfile profile;
  final String value;
  final String handle;
  final bool isSelf;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 7),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: isSelf
            ? PimpoColors.cobalt.withValues(alpha: context.pDark ? 0.18 : 0.10)
            : (context.pDark ? const Color(0xFF141418) : context.pCard),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isSelf
              ? PimpoColors.cobalt.withValues(alpha: 0.65)
              : (context.pDark ? const Color(0xFF26262E) : context.pLine),
        ),
      ),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 30,
            child: OdometerNumber(
              value: rank,
              prefix: '#',
              style: context.pMono(
                size: 10,
                weight: FontWeight.w900,
                color: isSelf ? PimpoColors.cobalt : context.pMuted,
              ),
            ),
          ),
          AvatarCircle(
            name: profile.displayName,
            size: 34,
            imageUrl: profile.avatarUrl,
            cacheKey: profile.id,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  profile.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.pStyle(
                    size: 11.5,
                    weight: FontWeight.w800,
                    color: context.pInk,
                  ),
                ),
                Text(
                  handle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.pMono(size: 8.5, color: context.pMuted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Text(
            value,
            style: context.pMono(
              size: 10.5,
              weight: FontWeight.w900,
              color: isSelf ? PimpoColors.cobalt : context.pInk,
            ),
          ),
        ],
      ),
    );
  }
}
