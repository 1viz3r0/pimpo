import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/media_storage_service.dart';
import '../core/photo_picker.dart';
import '../core/see_more_widgets.dart';
import '../core/theme.dart';
import '../core/user_profile_sheet.dart';
import '../core/v8_widgets.dart';
import '../core/widgets.dart';
import '../features/v1_pack/comms_pack.dart';
import '../features/v1_pack/motion_kit.dart';
import '../features/v1_pack/safety_privacy_pack.dart';
import 'chats_screen.dart';
import 'social_sections.dart';

/// v0.9.5 Home: public Hangout Drops, 60-char Vibe Notes, feed and deep links.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final ScrollController _scroll = ScrollController();
  final Map<String, GlobalKey> _postKeys = <String, GlobalKey>{};
  final Map<String, GlobalKey> _dropKeys = <String, GlobalKey>{};
  int _lastFocusTick = 0;
  String? _highlightPostId;
  String? _highlightDropId;
  Timer? _highlightTimer;

  PimpoController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _lastFocusTick = controller.homeFocusTick;
    controller.addListener(_onController);
    if (controller.homeFocusPostId != null || controller.homeFocusDropId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _applyFocus());
    }
  }

  @override
  void dispose() {
    controller.removeListener(_onController);
    _highlightTimer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _onController() {
    if (controller.homeFocusTick == _lastFocusTick) return;
    _lastFocusTick = controller.homeFocusTick;
    WidgetsBinding.instance.addPostFrameCallback((_) => _applyFocus());
  }

  void _applyFocus() {
    if (!mounted) return;
    final String? postId = controller.homeFocusPostId;
    final String? dropId = controller.homeFocusDropId;
    setState(() {
      _highlightPostId = postId;
      _highlightDropId = dropId;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final GlobalKey? key = postId != null
          ? _postKeys[postId]
          : (dropId != null ? _dropKeys[dropId] : null);
      final BuildContext? targetContext = key?.currentContext;
      if (targetContext != null && targetContext.mounted) {
        unawaited(Scrollable.ensureVisible(
          targetContext,
          alignment: 0.15,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
        ));
      }
    });
    _highlightTimer?.cancel();
    _highlightTimer = Timer(const Duration(seconds: 4), () {
      if (!mounted) return;
      setState(() {
        _highlightPostId = null;
        _highlightDropId = null;
      });
      controller.clearHomeFocus();
    });
  }

  GlobalKey _postKey(String id) => _postKeys.putIfAbsent(id, () => GlobalKey());

  void _openProfile(BuildContext context, UserProfile? profile) {
    if (profile == null) return;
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
        final List<PulsePost> posts = controller.pulsePosts;
        return Stack(
          children: <Widget>[
            RefreshIndicator(
              color: PimpoColors.cobalt,
              backgroundColor: context.pCard,
              onRefresh: controller.refresh,
              child: CustomScrollView(
                controller: _scroll,
                physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                slivers: <Widget>[
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              Container(width: 5, height: 20, color: PimpoColors.cobalt),
                              const SizedBox(width: 7),
                              TextDecodeWidget(
                                text: 'PIMPO // HOME',
                                style: context.pMono(size: 13, weight: FontWeight.w900, color: context.pInk, letterSpacing: 1.1),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          _Greeting(controller: controller),
                          const SizedBox(height: 14),
                          StoriesRail(controller: controller, onOpenProfile: _openProfile),
                          const SizedBox(height: 14),
                          _HangoutDropsSection(
                            controller: controller,
                            onOpenProfile: _openProfile,
                            dropKeys: _dropKeys,
                            highlightDropId: _highlightDropId,
                          ),
                          const SizedBox(height: 16),
                          const V8SectionHeader(
                            title: 'NEARBY PEOPLE',
                            accent: PimpoColors.cobalt,
                            icon: Icons.dynamic_feed_rounded,
                          ),
                          const SizedBox(height: 8),
                        ],
                      ),
                    ),
                  ),
                  if (posts.isEmpty)
                    const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(14, 4, 14, 20),
                        child: V8EmptyHint(
                          icon: Icons.waves_rounded,
                          title: 'No posts',
                        ),
                      ),
                    )
                  else
                    SliverToBoxAdapter(
                      child: Column(
                        children: <Widget>[
                          for (int index = 0; index < posts.length; index++)
                            Padding(
                              padding: EdgeInsets.fromLTRB(14, 0, 14, index == posts.length - 1 ? 18 : 10),
                              child: KeyedSubtree(
                                key: _postKey(posts[index].id),
                                child: _PostCard(
                                  controller: controller,
                                  post: posts[index],
                                  onOpenProfile: _openProfile,
                                  highlighted: _highlightPostId == posts[index].id,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  const SliverToBoxAdapter(child: SizedBox(height: 92)),
                ],
              ),
            ),
            Positioned(
              right: 16,
              bottom: 16,
              child: _QuickDropFab(controller: controller),
            ),
          ],
        );
      },
    );
  }
}

Future<void> showQuickDropSheet(BuildContext context, PimpoController controller) async {
  final String? action = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext sheetContext) {
      final bool dark = sheetContext.pDark;
      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheetContext).bottom),
        child: SafeArea(
          top: false,
          child: Container(
            margin: const EdgeInsets.all(12),
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            decoration: BoxDecoration(
              color: sheetContext.pCard,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: sheetContext.pLine, width: sheetContext.pBorderWidth),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Container(width: 5, height: 18, color: PimpoColors.cobalt),
                    const SizedBox(width: 8),
                    Text(
                      'QUICK DROP',
                      style: sheetContext.pMono(size: 11, weight: FontWeight.w900, color: sheetContext.pInk, letterSpacing: 1.0),
                    ),
                    const Spacer(),
                    InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => Navigator.of(sheetContext).pop(),
                      child: Padding(
                        padding: const EdgeInsets.all(5),
                        child: Icon(Icons.close_rounded, size: 18, color: sheetContext.pMuted),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 1.42,
                  children: <Widget>[
                    _QuickDropTile(
                      icon: Icons.auto_awesome_rounded,
                      label: 'Flash Story',
                      subtitle: 'Quick timer story',
                      color: PimpoColors.marigold,
                      dark: dark,
                      onTap: () => Navigator.of(sheetContext).pop('story'),
                    ),
                    _QuickDropTile(
                      icon: Icons.local_fire_department_rounded,
                      label: 'Hangout Drop',
                      subtitle: 'Invite people out',
                      color: PimpoColors.vermilion,
                      dark: dark,
                      onTap: () => Navigator.of(sheetContext).pop('hangout'),
                    ),
                    _QuickDropTile(
                      icon: Icons.music_note_rounded,
                      label: 'Vibe Note',
                      subtitle: '60-char status',
                      color: PimpoColors.highlighter,
                      dark: dark,
                      onTap: () => Navigator.of(sheetContext).pop('vibe'),
                    ),
                    _QuickDropTile(
                      icon: Icons.photo_camera_rounded,
                      label: 'Photo Post',
                      subtitle: 'Share to the feed',
                      color: PimpoColors.cobalt,
                      dark: dark,
                      onTap: () => Navigator.of(sheetContext).pop('post'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
  if (!context.mounted || action == null) return;
  switch (action) {
    case 'story':
      await _composeStory(context, controller);
      break;
    case 'hangout':
      await _composeHangout(context, controller);
      break;
    case 'vibe':
      await _composeVibeNote(context, controller);
      break;
    case 'post':
      await _composePhotoPost(context, controller);
      break;
  }
}

Future<void> _composeHangout(BuildContext context, PimpoController controller) async {
  final ({String title, String place, String note, int ttl})? result =
      await showModalBottomSheet<({String title, String place, String note, int ttl})>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext sheetContext) => _DropComposer(controller: controller),
  );
  if (result == null) return;
  final HangoutDrop? drop = await controller.createHangoutDrop(
    title: result.title,
    place: result.place,
    note: result.note,
    ttlHours: result.ttl,
  );
  if (!context.mounted) return;
  showPimpoToast(context, drop == null ? 'Could not drop this hangout.' : 'Hangout drop is live.', coral: drop == null);
}

Future<void> _composeVibeNote(BuildContext context, PimpoController controller) async {
  final String? text = await showV8TextSheet(
    context,
    title: 'Set a Vibe Note',
    hint: 'Write a vibe note',
    maxLength: 60,
    maxLines: 2,
    saveLabel: 'Post note',
  );
  if (text == null || text.trim().isEmpty) return;
  final VibeNote? note = await controller.addVibeNote(text);
  if (!context.mounted) return;
  showPimpoToast(context, note == null ? 'Could not add note.' : 'Vibe Note posted.', coral: note == null);
}

Future<void> _composePhotoPost(BuildContext context, PimpoController controller) async {
  final bool? posted = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext sheetContext) => _Composer(controller: controller),
  );
  if (posted == true && context.mounted) showPimpoToast(context, 'Posted.');
}

Future<void> _composeStory(BuildContext context, PimpoController controller) async {
  final TextEditingController caption = TextEditingController();
  Uint8List? photoBytes;
  int ttl = 60;
  const List<(String, int)> options = <(String, int)>[
    ('1 min', 1),
    ('5 min', 5),
    ('15 min', 15),
    ('1 hour', 60),
    ('6 hours', 360),
    ('24 hours', 1440),
  ];
  final bool? save = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext sheetContext) {
      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheetContext).bottom),
        child: SafeArea(
          top: false,
          child: Container(
            margin: const EdgeInsets.all(12),
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            decoration: BoxDecoration(
              color: sheetContext.pCard,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: sheetContext.pLine, width: sheetContext.pBorderWidth),
            ),
            child: StatefulBuilder(
              builder: (BuildContext context, StateSetter setSheetState) {
                return SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          const Icon(Icons.auto_awesome_rounded, size: 18, color: PimpoColors.marigold),
                          const SizedBox(width: 7),
                          Text('Flash Story', style: context.pStyle(size: 16, weight: FontWeight.w800)),
                          const Spacer(),
                          Text('${caption.text.length}/180', style: context.pMono(size: 9.5, color: context.pMuted)),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: caption,
                        maxLength: 180,
                        maxLines: 3,
                        autofocus: true,
                        onChanged: (_) => setSheetState(() {}),
                        decoration: const InputDecoration(
                          hintText: 'What is happening right now?',
                          counterText: '',
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: <Widget>[
                          V8PillButton(
                            label: photoBytes == null ? 'ADD PHOTO' : 'CHANGE PHOTO',
                            icon: Icons.add_a_photo_rounded,
                            color: PimpoColors.cobalt,
                            height: 34,
                            fontSize: 10,
                            onTap: () async {
                              final Uint8List? picked = await pickPimpoPhotoBytes(sheetContext);
                              if (picked != null && sheetContext.mounted) {
                                setSheetState(() => photoBytes = picked);
                              }
                            },
                          ),
                          if (photoBytes != null) ...<Widget>[
                            const SizedBox(width: 8),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(3),
                              child: SizedBox(
                                width: 52,
                                height: 40,
                                child: Image.memory(
                                  photoBytes!,
                                  fit: BoxFit.cover,
                                  gaplessPlayback: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            InkWell(
                              onTap: () => setSheetState(() => photoBytes = null),
                              child: Icon(Icons.close_rounded, size: 18, color: sheetContext.pMuted),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text('Expires after', style: context.pMono(size: 9.5, weight: FontWeight.w700, color: context.pMuted)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: <Widget>[
                          for (final (String label, int minutes) in options)
                            V8PillButton(
                              label: label,
                              color: PimpoColors.marigold,
                              filled: ttl == minutes,
                              height: 30,
                              fontSize: 10,
                              onTap: () => setSheetState(() => ttl = minutes),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      GradientButton(
                        label: 'POST STORY',
                        icon: Icons.bolt_rounded,
                        height: 44,
                        expand: true,
                        onPressed: () => Navigator.of(context).pop(true),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      );
    },
  );
  final String text = caption.text.trim();
  caption.dispose();
  if (save == true && (text.isNotEmpty || photoBytes != null)) {
    await controller.createStory(rawCaption: text, ttlMinutes: ttl, photoBytes: photoBytes);
    if (context.mounted) showPimpoToast(context, 'Story posted.');
  }
}

class _QuickDropFab extends StatelessWidget {
  const _QuickDropFab({required this.controller});

  final PimpoController controller;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: PimpoColors.cobalt,
      shape: const CircleBorder(),
      elevation: 4,
      shadowColor: Colors.black54,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () => showQuickDropSheet(context, controller),
        child: const SizedBox(
          width: 56,
          height: 56,
          child: Icon(Icons.add_rounded, size: 30, color: Colors.white),
        ),
      ),
    );
  }
}

class _QuickDropTile extends StatelessWidget {
  const _QuickDropTile({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.color,
    required this.dark,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String subtitle;
  final Color color;
  final bool dark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: dark ? const Color(0xFF1C1C22) : context.pCardAlt,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: context.pLine, width: context.pBorderWidth),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: dark ? 0.2 : 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 18, color: color),
              ),
              const Spacer(),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.pStyle(size: 12.5, weight: FontWeight.w800, color: context.pInk),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.pMono(size: 8, color: context.pMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Greeting extends StatelessWidget {
  const _Greeting({required this.controller});

  final PimpoController controller;

  @override
  Widget build(BuildContext context) {
    final int hour = DateTime.now().hour;
    final String part = hour < 12 ? 'morning' : (hour < 18 ? 'afternoon' : 'evening');
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Good $part,',
                style: context.pMono(size: 10.5, weight: FontWeight.w600, color: context.pMuted, letterSpacing: 0.4),
              ),
              const SizedBox(height: 2),
              Text(
                controller.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.pStyle(size: 22, weight: FontWeight.w800, letterSpacing: -0.5),
              ),
              const SizedBox(height: 3),
              Row(
                children: <Widget>[
                  OdometerNumber(
                    value: controller.connectedFriends
                        .where((UserProfile p) => p.isApproved && !p.isDnd && !p.isPresenceOffline)
                        .length,
                    style: context.pMono(size: 9.5, weight: FontWeight.w900, color: PimpoColors.mint),
                  ),
                  Text(
                    ' online · ',
                    style: context.pMono(size: 9.2, weight: FontWeight.w700, color: context.pMuted),
                  ),
                  OdometerNumber(
                    value: controller.activeStories.length,
                    style: context.pMono(size: 9.5, weight: FontWeight.w900, color: PimpoColors.vermilion),
                  ),
                  Text(
                    ' active',
                    style: context.pMono(size: 9.2, weight: FontWeight.w700, color: context.pMuted),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (controller.outboxCount > 0)
          GestureDetector(
            onTap: () async {
              await controller.retryOutbox();
              if (!context.mounted) return;
              final String? error = controller.lastSyncError;
              showPimpoToast(
                context,
                error ?? 'Queued changes synced.',
                coral: error != null,
              );
            },
            child: PimpoBadge(
              label: '${controller.outboxCount} QUEUED',
              color: PimpoColors.marigold,
              icon: Icons.cloud_upload_rounded,
            ),
          )
        else
          PimpoBadge(
            label: controller.notificationsMuted ? 'DND' : 'LIVE',
            color: controller.notificationsMuted ? PimpoColors.marigold : PimpoColors.jade,
            icon: controller.notificationsMuted ? Icons.do_not_disturb_on_rounded : Icons.bolt_rounded,
          ),
      ],
    );
  }
}

class _HangoutDropsSection extends StatelessWidget {
  const _HangoutDropsSection({
    required this.controller,
    required this.onOpenProfile,
    required this.dropKeys,
    this.highlightDropId,
  });

  final PimpoController controller;
  final void Function(BuildContext, UserProfile?) onOpenProfile;
  final Map<String, GlobalKey> dropKeys;
  final String? highlightDropId;

  Widget _wrapDrop(HangoutDrop drop, Widget child) {
    final GlobalKey key = dropKeys.putIfAbsent(drop.id, () => GlobalKey());
    final bool highlighted = highlightDropId == drop.id;
    return Container(
      key: key,
      decoration: highlighted
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: PimpoColors.marigold, width: 2),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: PimpoColors.marigold.withValues(alpha: 0.35),
                  blurRadius: 14,
                  spreadRadius: 1,
                ),
              ],
            )
          : null,
      child: child,
    );
  }

  Future<void> _create(BuildContext context) => _composeHangout(context, controller);

  Future<void> _edit(BuildContext context, HangoutDrop drop) async {
    final ({String title, String place, String note, int ttl})? result =
        await showModalBottomSheet<({String title, String place, String note, int ttl})>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) => _DropComposer(drop: drop, controller: controller),
    );
    if (result == null) return;
    final bool ok = await controller.editHangoutDrop(
      drop.id,
      title: result.title,
      place: result.place,
      note: result.note,
    );
    if (context.mounted) showPimpoToast(context, ok ? 'Hangout updated.' : 'Could not update hangout.', coral: !ok);
  }

  @override
  Widget build(BuildContext context) {
    final List<HangoutDrop> drops = List<HangoutDrop>.from(controller.activeHangoutDrops)
      ..sort((HangoutDrop a, HangoutDrop b) => b.createdAt.compareTo(a.createdAt));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        V8SectionHeader(
          title: 'Hangout Drops',
          accent: PimpoColors.vermilion,
          icon: Icons.local_fire_department_rounded,
          actionLabel: 'Drop',
          onAction: () => _create(context),
        ),
        const SizedBox(height: 8),
        if (drops.isEmpty)
          const V8EmptyHint(
            icon: Icons.place_rounded,
            title: 'No hangouts',
          )
        else
          Column(
            children: <Widget>[
              _wrapDrop(
                drops.first,
                _DropHeroCard(
                  controller: controller,
                  drop: drops.first,
                  onEdit: () => _edit(context, drops.first),
                  onOpenProfile: onOpenProfile,
                ),
              ),
              for (final HangoutDrop drop in drops.skip(1))
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: _wrapDrop(
                    drop,
                    _DropCard(
                      controller: controller,
                      drop: drop,
                      onEdit: () => _edit(context, drop),
                      onOpenProfile: onOpenProfile,
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

class _DropHeroCard extends StatelessWidget {
  const _DropHeroCard({
    required this.controller,
    required this.drop,
    required this.onEdit,
    required this.onOpenProfile,
  });

  final PimpoController controller;
  final HangoutDrop drop;
  final VoidCallback onEdit;
  final void Function(BuildContext, UserProfile?) onOpenProfile;

  @override
  Widget build(BuildContext context) {
    final bool joined = drop.hasAttendee(controller.selfId);
    final bool own = drop.authorId == controller.selfId;
    final bool canManage = own || controller.adminMode;
    final bool dark = context.pDark;
    final Color accent = PimpoColors.vermilion;
    return ZineTicket(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      notchY: 0.85,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: dark ? 0.2 : 0.12),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: accent.withValues(alpha: 0.65), width: 1),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(Icons.local_fire_department_rounded, size: 12, color: accent),
                    const SizedBox(width: 4),
                    Text(
                      'LATEST PUBLIC DROP',
                      style: context.pMono(size: 7.5, weight: FontWeight.w900, color: accent, letterSpacing: 0.5),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              if (canManage) ...<Widget>[
                ZineStamp(label: 'EDIT', color: PimpoColors.violet, fontSize: 7.5, onTap: onEdit),
                const SizedBox(width: 4),
                ZineStamp(
                  label: 'DEL',
                  color: PimpoColors.vermilion,
                  fontSize: 7.5,
                  onTap: () async {
                    final bool confirm = await showV8Confirm(
                      context,
                      title: 'Delete hangout?',
                      message: 'Remove this hangout for everyone.',
                      confirmLabel: 'Delete',
                    );
                    if (!confirm) return;
                    final bool ok = await controller.deleteHangoutDrop(drop.id);
                    if (context.mounted) {
                      showPimpoToast(context, ok ? 'Hangout removed.' : 'Could not remove hangout.', coral: !ok);
                    }
                  },
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Text(
            drop.title.toUpperCase(),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: context.pStyle(size: 20, weight: FontWeight.w900, letterSpacing: -0.3, height: 1.05),
          ),
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              Icon(Icons.place_rounded, size: 13, color: context.pMuted),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  drop.place,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.pStyle(size: 12, weight: FontWeight.w700, color: context.pMuted),
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: () => onOpenProfile(context, controller.profiles[drop.authorId]),
                child: Text(
                  'by ${drop.authorName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.pMono(size: 8.5, weight: FontWeight.w700, color: context.pMuted),
                ),
              ),
            ],
          ),
          if (drop.note.trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            ExpandableText(
              drop.note,
              maxLines: 3,
              style: context.pStyle(size: 12.5, color: context.pInk, height: 1.35),
            ),
          ],
          const SizedBox(height: 10),
          Container(height: 1, color: context.pLine),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              PimpoBadge(label: '${drop.attendeeCount} going', color: PimpoColors.mint, icon: Icons.groups_rounded),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'ends ${pimpoClock(drop.expiresAt.toLocal())}',
                  style: context.pMono(size: 8.5, color: context.pMuted),
                ),
              ),
              if (joined)
                const Padding(
                  padding: EdgeInsets.only(right: 6),
                  child: AnimatedCheckmark(size: 18, color: PimpoColors.mint),
                ),
              V8PillButton(
                label: "I'm In",
                color: joined ? PimpoColors.mint : PimpoColors.cobalt,
                filled: true,
                height: 34,
                fontSize: 10.5,
                onTap: () async {
                  if (joined) return;
                  final bool ok = await controller.toggleHangoutJoin(drop.id);
                  if (!ok) {
                    if (context.mounted) {
                      showPimpoToast(context, 'Could not update hangout.', coral: true);
                    }
                    return;
                  }
                  if (context.mounted) {
                    await showMotionCheckmark(
                      context,
                      label: "You're in",
                      message: drop.title,
                    );
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          V8PillButton(
            label: 'Group Chat',
            icon: Icons.forum_rounded,
            color: PimpoColors.violet,
            height: 34,
            fontSize: 10.5,
            expand: true,
            onTap: () => unawaited(openHangoutChat(context, controller, drop)),
          ),
          const SizedBox(height: 8),
          _HangoutAttendees(
            controller: controller,
            drop: drop,
            onOpenProfile: onOpenProfile,
          ),
        ],
      ),
    );
  }
}

class _DropCard extends StatelessWidget {
  const _DropCard({
    required this.controller,
    required this.drop,
    required this.onEdit,
    required this.onOpenProfile,
  });

  final PimpoController controller;
  final HangoutDrop drop;
  final VoidCallback onEdit;
  final void Function(BuildContext, UserProfile?) onOpenProfile;

  @override
  Widget build(BuildContext context) {
    final bool joined = drop.hasAttendee(controller.selfId);
    final bool own = drop.authorId == controller.selfId;
    final bool canManage = own || controller.adminMode;
    return ZineTicket(
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 14),
      notchY: 0.82,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: PimpoColors.vermilion.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(3),
                  border: Border.all(color: PimpoColors.vermilion, width: 1.5),
                ),
                child: const Icon(Icons.confirmation_number_rounded, size: 18, color: PimpoColors.vermilion),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      drop.title.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.pStyle(size: 13.5, weight: FontWeight.w900, letterSpacing: 0.2),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${drop.place} · ${drop.authorName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.pMono(size: 9.2, color: context.pMuted),
                    ),
                  ],
                ),
              ),
              if (canManage) ...<Widget>[
                ZineStamp(label: 'EDIT', color: PimpoColors.violet, fontSize: 7.5, onTap: onEdit),
                const SizedBox(width: 4),
                ZineStamp(
                  label: 'DEL',
                  color: PimpoColors.vermilion,
                  fontSize: 7.5,
                  onTap: () async {
                    final bool confirm = await showV8Confirm(
                      context,
                      title: 'Delete hangout?',
                      message: 'Remove this hangout for everyone.',
                      confirmLabel: 'Delete',
                    );
                    if (!confirm) return;
                    final bool ok = await controller.deleteHangoutDrop(drop.id);
                    if (context.mounted) {
                      showPimpoToast(context, ok ? 'Hangout removed.' : 'Could not remove hangout.', coral: !ok);
                    }
                  },
                ),
              ],
            ],
          ),
          if (drop.note.trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: 7),
            ExpandableText(
              drop.note,
              maxLines: 3,
              style: context.pStyle(size: 11.5, color: context.pMuted, height: 1.3),
            ),
          ],
          const SizedBox(height: 8),
          Container(height: 1, color: context.pLine.withValues(alpha: 0.35)),
          const SizedBox(height: 7),
          Row(
            children: <Widget>[
              PimpoBadge(label: '${drop.attendeeCount} going', color: PimpoColors.mint, icon: Icons.groups_rounded),
              const SizedBox(width: 6),
              Text('ends ${pimpoClock(drop.expiresAt.toLocal())}', style: context.pMono(size: 8.5, color: context.pMuted)),
              const Spacer(),
              if (joined)
                const Padding(
                  padding: EdgeInsets.only(right: 5),
                  child: AnimatedCheckmark(size: 16, color: PimpoColors.mint),
                ),
              V8PillButton(
                label: "I'm In",
                color: joined ? PimpoColors.mint : PimpoColors.cobalt,
                filled: true,
                height: 30,
                fontSize: 10,
                onTap: () async {
                  if (joined) return;
                  final bool ok = await controller.toggleHangoutJoin(drop.id);
                  if (!ok) {
                    if (context.mounted) {
                      showPimpoToast(context, 'Could not update hangout.', coral: true);
                    }
                    return;
                  }
                  if (context.mounted) {
                    await showMotionCheckmark(
                      context,
                      label: "You're in",
                      message: drop.title,
                    );
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 7),
          V8PillButton(
            label: 'Group Chat',
            icon: Icons.forum_rounded,
            color: PimpoColors.violet,
            height: 30,
            fontSize: 10,
            expand: true,
            onTap: () => unawaited(openHangoutChat(context, controller, drop)),
          ),
          const SizedBox(height: 7),
          _HangoutAttendees(
            controller: controller,
            drop: drop,
            onOpenProfile: onOpenProfile,
          ),
        ],
      ),
    );
  }
}

class _DropComposer extends StatefulWidget {
  const _DropComposer({this.drop, this.controller});

  final HangoutDrop? drop;
  final PimpoController? controller;

  @override
  State<_DropComposer> createState() => _DropComposerState();
}

class _DropComposerState extends State<_DropComposer> {
  late final TextEditingController _title = TextEditingController(text: widget.drop?.title ?? '');
  late final TextEditingController _place = TextEditingController(text: widget.drop?.place ?? '');
  late final TextEditingController _note = TextEditingController(text: widget.drop?.note ?? '');
  int _ttl = 6;

  @override
  void dispose() {
    _title.dispose();
    _place.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.all(12),
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          decoration: BoxDecoration(
            color: context.pCard,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: context.pLine),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const Icon(Icons.local_fire_department_rounded, size: 18, color: PimpoColors.persimmon),
                    const SizedBox(width: 7),
                    Text(widget.drop == null ? 'Drop a hangout' : 'Edit hangout', style: context.pStyle(size: 16, weight: FontWeight.w800)),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _title,
                  maxLength: 48,
                  decoration: const InputDecoration(hintText: 'Title', counterText: ''),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _place,
                  maxLength: 48,
                  decoration: const InputDecoration(hintText: 'Place', counterText: ''),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _note,
                  maxLength: 120,
                  maxLines: 2,
                  decoration: const InputDecoration(hintText: 'Note', counterText: ''),
                ),
                if (widget.drop == null) ...<Widget>[
                  const SizedBox(height: 10),
                  Text('Expires after', style: context.pMono(size: 9.5, weight: FontWeight.w700, color: context.pMuted)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: <Widget>[
                      for (final (String label, int hours) in const <(String, int)>[
                        ('1 h', 1),
                        ('3 h', 3),
                        ('6 h', 6),
                        ('12 h', 12),
                        ('24 h', 24),
                      ])
                        V8PillButton(
                          label: label,
                          color: PimpoColors.persimmon,
                          filled: _ttl == hours,
                          height: 30,
                          fontSize: 10,
                          onTap: () => setState(() => _ttl = hours),
                        ),
                    ],
                  ),
                ],
                if (widget.controller != null) ...<Widget>[
                  const SizedBox(height: 12),
                  V8PillButton(
                    label: 'Walk Me Home',
                    icon: Icons.directions_walk_rounded,
                    color: PimpoColors.violet,
                    height: 36,
                    fontSize: 10.5,
                    expand: true,
                    onTap: () => unawaited(showWalkMeHomeSheet(context, widget.controller!)),
                  ),
                ],
                const SizedBox(height: 14),
                GradientButton(
                  label: widget.drop == null ? 'DROP IT' : 'SAVE CHANGES',
                  icon: Icons.send_rounded,
                  height: 44,
                  expand: true,
                  onPressed: () {
                    final String title = _title.text.trim();
                    final String place = _place.text.trim();
                    if (title.isEmpty || place.isEmpty) {
                      showPimpoToast(context, 'Add a title and a place.', coral: true);
                      return;
                    }
                    Navigator.of(context).pop((
                      title: title,
                      place: place,
                      note: _note.text.trim(),
                      ttl: _ttl,
                    ));
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Composer extends StatefulWidget {
  const _Composer({required this.controller});

  final PimpoController controller;

  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  final TextEditingController _text = TextEditingController();
  Uint8List? _photoBytes;
  bool _posting = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _post() async {
    final String text = _text.text.trim();
    if (_posting) return;
    if (text.isEmpty && _photoBytes == null) {
      showPimpoToast(context, 'Add a caption or photo.', coral: true);
      return;
    }
    setState(() => _posting = true);
    await widget.controller.createPulse(
      text,
      location: widget.controller.myArea.trim().isEmpty ? 'Nearby' : widget.controller.myArea.trim(),
      photoBytes: _photoBytes,
    );
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.all(12),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          decoration: BoxDecoration(
            color: context.pCard,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: context.pLine, width: context.pBorderWidth),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const Icon(Icons.photo_camera_rounded, size: 18, color: PimpoColors.cobalt),
                    const SizedBox(width: 7),
                    Text('Photo post', style: context.pStyle(size: 16, weight: FontWeight.w800)),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _text,
                  maxLength: 400,
                  maxLines: 4,
                  minLines: 2,
                  autofocus: true,
                  decoration: const InputDecoration(
                    hintText: 'Add a caption…',
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    V8PillButton(
                      label: _photoBytes == null ? 'ADD PHOTO' : 'CHANGE PHOTO',
                      icon: Icons.add_a_photo_rounded,
                      color: PimpoColors.cobalt,
                      height: 34,
                      fontSize: 10,
                      onTap: () async {
                        final Uint8List? picked = await pickPimpoPhotoBytes(context);
                        if (picked != null && mounted) setState(() => _photoBytes = picked);
                      },
                    ),
                    if (_photoBytes != null) ...<Widget>[
                      const SizedBox(width: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: SizedBox(
                          width: 52,
                          height: 40,
                          child: Image.memory(
                            _photoBytes!,
                            fit: BoxFit.cover,
                            gaplessPlayback: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      InkWell(
                        onTap: () => setState(() => _photoBytes = null),
                        child: Icon(Icons.close_rounded, size: 18, color: context.pMuted),
                      ),
                    ],
                  ],
                ),
                if (_photoBytes != null) ...<Widget>[
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: SizedBox(
                      width: double.infinity,
                      height: 150,
                      child: Image.memory(
                        _photoBytes!,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                GradientButton(
                  label: _posting ? 'POSTING…' : 'POST PHOTO',
                  icon: Icons.send_rounded,
                  height: 44,
                  expand: true,
                  onPressed: _posting ? null : _post,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PostCard extends StatelessWidget {
  const _PostCard({
    required this.controller,
    required this.post,
    required this.onOpenProfile,
    this.highlighted = false,
  });

  final PimpoController controller;
  final PulsePost post;
  final void Function(BuildContext, UserProfile?) onOpenProfile;
  final bool highlighted;

  Future<void> _comments(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) => _CommentsSheet(controller: controller, postId: post.id),
    );
  }

  Future<void> _quickReact(BuildContext context) async {
    final String? emoji = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) => SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.all(12),
          padding: const EdgeInsets.fromLTRB(10, 12, 10, 12),
          decoration: BoxDecoration(
            color: sheetContext.pCard,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: sheetContext.pLine),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: <Widget>[
              for (final String emoji in PimpoController.quickReactions)
                InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: () => Navigator.of(sheetContext).pop(emoji),
                  child: Container(
                    width: 48,
                    height: 48,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: sheetContext.pField,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: post.myReactions.contains(emoji)
                            ? PimpoColors.vermilion
                            : sheetContext.pLine,
                      ),
                    ),
                    child: Text(emoji, style: const TextStyle(fontSize: 22)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (emoji == null) return;
    controller.toggleReaction(post.id, emoji);
  }

  Future<void> _adminEdit(BuildContext context) async {
    final String? next = await showV8TextSheet(
      context,
      title: 'Edit pulse',
      initial: post.text,
      maxLength: 400,
      maxLines: 4,
    );
    if (next == null) return;
    final bool ok = await controller.editPulse(post.id, next);
    if (context.mounted) showPimpoToast(context, ok ? 'Pulse updated.' : 'Could not update pulse.', coral: !ok);
  }

  Future<void> _adminDelete(BuildContext context) async {
    final bool confirm = await showV8Confirm(
      context,
      title: 'Delete pulse?',
      message: 'Remove this post for everyone?',
      confirmLabel: 'Delete',
    );
    if (!confirm) return;
    final bool ok = await controller.deletePulse(post.id);
    if (context.mounted) showPimpoToast(context, ok ? 'Pulse deleted.' : 'Could not delete pulse.', coral: !ok);
  }

  @override
  Widget build(BuildContext context) {
    final UserProfile? author = controller.profiles[post.authorId];
    final bool hasPhoto = (post.photoBase64 ?? '').isNotEmpty ||
        (post.imageUrl ?? '').isNotEmpty ||
        (post.mediaUrl ?? '').isNotEmpty ||
        MediaStorageService.hasMedia(post.id, ext: 'jpg');
    final BoxDecoration baseCard = context.pZineCard(radius: 4);
    final BoxDecoration cardDecoration = highlighted
        ? baseCard.copyWith(
            border: Border.all(color: PimpoColors.marigold, width: 2),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: PimpoColors.marigold.withValues(alpha: 0.35),
                blurRadius: 14,
                spreadRadius: 1,
              ),
            ],
          )
        : baseCard;
    return GestureDetector(
      onLongPress: () => _quickReact(context),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: cardDecoration,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
              child: Row(
                children: <Widget>[
                  InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => onOpenProfile(context, author),
                    child: AvatarCircle(
                      name: post.authorName,
                      size: 36,
                      imageUrl: author?.avatarUrl ?? '',
                      cacheKey: author?.id ?? post.authorId,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: InkWell(
                      onTap: () => onOpenProfile(context, author),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              Flexible(
                                child: Text(
                                  post.authorName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.pStyle(size: 13, weight: FontWeight.w800),
                                ),
                              ),
                              if (author?.isAdmin == true) ...<Widget>[
                                const SizedBox(width: 5),
                                const PimpoBadge(label: 'ADMIN', color: PimpoColors.violet, filled: true, fontSize: 8),
                              ],
                            ],
                          ),
                          const SizedBox(height: 1),
                          Text(
                            '${post.authorHandle.isEmpty ? '@${post.authorId}' : '@${post.authorHandle}'} · ${pimpoAgo(post.createdAt)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.pMono(size: 8.8, color: context.pMuted),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (controller.adminMode || post.authorId == controller.selfId) ...<Widget>[
                    ZineStamp(label: 'EDIT', color: PimpoColors.violet, fontSize: 7.5, onTap: () => _adminEdit(context)),
                    const SizedBox(width: 4),
                    ZineStamp(label: 'DEL', color: PimpoColors.vermilion, fontSize: 7.5, onTap: () => _adminDelete(context)),
                  ],
                ],
              ),
            ),
            if (post.text.trim().isNotEmpty) ...<Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 9, 12, 0),
                child: ExpandableText(
                  post.text,
                  maxLines: 3,
                  style: context.pStyle(size: 13, height: 1.4),
                ),
              ),
            ],
            if (hasPhoto) ...<Widget>[
              const SizedBox(height: 10),
              _PostImage(post: post),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (post.poll != null) ...<Widget>[
                    const SizedBox(height: 9),
                    _PollView(controller: controller, post: post),
                  ],
                  const SizedBox(height: 9),
                  Wrap(
                    spacing: 5,
                    runSpacing: 5,
                    children: <Widget>[
                      _ReactionPill(
                        emoji: '❤️',
                        count: post.reactions['❤️'] ?? 0,
                        active: post.myReactions.contains('❤️'),
                        onTap: () => controller.toggleReaction(post.id, '❤️'),
                      ),
                      _ReactionPill(
                        emoji: '🔥',
                        count: post.reactions['🔥'] ?? 0,
                        active: post.myReactions.contains('🔥'),
                        onTap: () => controller.toggleReaction(post.id, '🔥'),
                      ),
                      _ReactionPill(
                        emoji: '⚡',
                        count: post.reactions['⚡'] ?? 0,
                        active: post.myReactions.contains('⚡'),
                        onTap: () => controller.toggleReaction(post.id, '⚡'),
                      ),
                      _ReactionPill(
                        emoji: '💬',
                        count: post.comments.length,
                        active: false,
                        onTap: () => _comments(context),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: <Widget>[
                      _FeedAction(
                        icon: post.likedByMe ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                        label: '${post.likes}',
                        color: post.likedByMe ? PimpoColors.vermilion : context.pMuted,
                        onTap: () => controller.toggleLike(post.id),
                      ),
                      _FeedAction(
                        icon: Icons.mode_comment_outlined,
                        label: '${post.comments.length}',
                        color: context.pMuted,
                        onTap: () => _comments(context),
                      ),
                      _FeedAction(
                        icon: Icons.repeat_rounded,
                        label: '${post.relays}',
                        color: post.boostedByMe ? PimpoColors.jade : context.pMuted,
                        onTap: () => controller.boostPost(post.id),
                      ),
                      const Spacer(),
                      if (post.location.trim().isNotEmpty)
                        Text(
                          post.location.toUpperCase(),
                          style: context.pMono(size: 7.8, weight: FontWeight.w700, color: context.pMuted, letterSpacing: 0.4),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReactionPill extends StatelessWidget {
  const _ReactionPill({
    required this.emoji,
    required this.count,
    required this.active,
    required this.onTap,
  });

  final String emoji;
  final int count;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bool dark = context.pDark;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: active ? PimpoColors.cobalt.withValues(alpha: dark ? 0.24 : 0.12) : context.pField,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: active ? PimpoColors.cobalt : context.pLine,
            width: 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(emoji, style: const TextStyle(fontSize: 11.5, height: 1)),
            if (count > 0) ...<Widget>[
              const SizedBox(width: 4),
              Text(
                '$count',
                style: context.pMono(
                  size: 8.5,
                  weight: FontWeight.w800,
                  color: active ? PimpoColors.cobalt : context.pMuted,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PostImage extends StatelessWidget {
  const _PostImage({required this.post});

  final PulsePost post;

  @override
  Widget build(BuildContext context) {
    final Widget? image = buildPimpoPhoto(
      photoBase64: post.photoBase64,
      imageUrl: post.imageUrl,
      mediaUrl: post.mediaUrl,
      cacheId: post.id,
      width: double.infinity,
      height: 240,
    );
    return image ?? const SizedBox.shrink();
  }
}

class _PollView extends StatelessWidget {
  const _PollView({required this.controller, required this.post});

  final PimpoController controller;
  final PulsePost post;

  @override
  Widget build(BuildContext context) {
    final PulsePoll poll = post.poll!;
    return Column(
      children: <Widget>[
        for (int i = 0; i < poll.options.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => controller.votePoll(post.id, i),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                decoration: BoxDecoration(
                  color: context.pField,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: poll.myVoteIndex == i ? PimpoColors.persimmon : context.pLine),
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(child: Text(poll.options[i], style: context.pStyle(size: 11, weight: FontWeight.w600))),
                    Text('${poll.votes.length > i ? poll.votes[i] : 0}', style: context.pMono(size: 9, color: context.pMuted)),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _FeedAction extends StatelessWidget {
  const _FeedAction({required this.icon, required this.label, required this.color, required this.onTap});

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(9),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 4),
            Text(label, style: context.pMono(size: 9.5, weight: FontWeight.w700, color: color)),
          ],
        ),
      ),
    );
  }
}

class _CommentsSheet extends StatefulWidget {
  const _CommentsSheet({required this.controller, required this.postId});

  final PimpoController controller;
  final String postId;

  @override
  State<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State<_CommentsSheet> {
  final TextEditingController _text = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final String text = _text.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    await widget.controller.addPulseComment(widget.postId, text);
    if (!mounted) return;
    _text.clear();
    setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: Container(
          height: MediaQuery.sizeOf(context).height * 0.66,
          margin: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: context.pCard,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: context.pLine),
          ),
          child: ListenableBuilder(
            listenable: widget.controller,
            builder: (BuildContext context, Widget? _) {
              final PulsePost? post = widget.controller.postById(widget.postId);
              final List<PulseComment> comments = post?.comments ?? const <PulseComment>[];
              return Column(
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 10, 8),
                    child: Row(
                      children: <Widget>[
                        Text('Comments', style: context.pStyle(size: 15, weight: FontWeight.w800)),
                        const SizedBox(width: 6),
                        Text('${comments.length}', style: context.pMono(size: 10, color: context.pMuted)),
                        const Spacer(),
                        IconButton(
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.close_rounded, size: 20),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: comments.isEmpty
                        ? const V8EmptyHint(icon: Icons.chat_bubble_outline_rounded, title: 'No comments')
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                            itemCount: comments.length,
                            itemBuilder: (BuildContext context, int index) {
                              final PulseComment comment = comments[index];
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 9),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    AvatarCircle(name: comment.author, size: 26),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: <Widget>[
                                          Row(
                                            children: <Widget>[
                                              Flexible(
                                                child: Text(comment.author, style: context.pStyle(size: 11, weight: FontWeight.w700)),
                                              ),
                                              const SizedBox(width: 5),
                                              Text(pimpoAgo(comment.createdAt), style: context.pMono(size: 8, color: context.pMuted)),
                                            ],
                                          ),
                                          const SizedBox(height: 2),
                                          Text(comment.text, style: context.pStyle(size: 11.5, height: 1.35)),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 8, 10),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: TextField(
                            controller: _text,
                            maxLength: 240,
                            decoration: const InputDecoration(hintText: 'Write a comment…', counterText: '', isDense: true),
                            onSubmitted: (_) => _send(),
                          ),
                        ),
                        const SizedBox(width: 6),
                        PimpoIconButton(
                          icon: Icons.send_rounded,
                          size: 38,
                          color: PimpoColors.persimmon,
                          background: PimpoColors.persimmon.withValues(alpha: 0.12),
                          onTap: _send,
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}


/// v0.9.12: Hangout attendee avatar stack + expandable "Who's In" list built
/// from attendee objects (`{id, handle, name, avatar_url}`) with profile
/// fallbacks for legacy rows.
class _HangoutAttendees extends StatefulWidget {
  const _HangoutAttendees({
    required this.controller,
    required this.drop,
    required this.onOpenProfile,
  });

  final PimpoController controller;
  final HangoutDrop drop;
  final void Function(BuildContext, UserProfile?) onOpenProfile;

  @override
  State<_HangoutAttendees> createState() => _HangoutAttendeesState();
}

class _HangoutAttendeesState extends State<_HangoutAttendees> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final List<HangoutAttendee> attendees = widget.drop.attendees;
    if (attendees.isEmpty) return const SizedBox.shrink();
    final List<AvatarFanItem> fanItems = <AvatarFanItem>[
      for (final HangoutAttendee a in attendees)
        AvatarFanItem(
          id: a.id,
          name: a.name.isNotEmpty
              ? a.name
              : (widget.controller.profiles[a.id]?.displayName ?? 'Neighbour'),
          imageUrl: a.avatarUrl.isNotEmpty
              ? a.avatarUrl
              : (widget.controller.profiles[a.id]?.avatarUrl ?? ''),
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            AvatarFanOut(
              items: fanItems,
              size: 24,
              maxVisible: 5,
              label: '${attendees.length} hangout attendees',
            ),
            const SizedBox(width: 7),
            InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: () => setState(() => _open = !_open),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      "Who's In",
                      style: context.pMono(
                        size: 8.5,
                        weight: FontWeight.w900,
                        color: PimpoColors.cobalt,
                      ),
                    ),
                    Icon(
                      _open
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: 14,
                      color: PimpoColors.cobalt,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        if (_open) ...<Widget>[
          const SizedBox(height: 6),
          SeeMoreList(
            visibleCount: 5,
            spacing: 6,
            children: <Widget>[
              for (final HangoutAttendee a in attendees)
                Builder(
                  builder: (BuildContext context) {
                    final UserProfile? p = widget.controller.profiles[a.id];
                    final String name = a.name.isNotEmpty
                        ? a.name
                        : (p?.displayName ?? 'Neighbour');
                    final String handle =
                        a.handle.isNotEmpty ? a.handle : (p?.handle ?? '');
                    final String avatar = a.avatarUrl.isNotEmpty
                        ? a.avatarUrl
                        : (p?.avatarUrl ?? '');
                    return InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => widget.onOpenProfile(context, p),
                      child: Row(
                        children: <Widget>[
                          AvatarCircle(
                            name: name,
                            size: 26,
                            imageUrl: avatar,
                            cacheKey: a.id,
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.pStyle(size: 10.5, weight: FontWeight.w700),
                            ),
                          ),
                          if (handle.isNotEmpty) ...<Widget>[
                            const SizedBox(width: 6),
                            Text(
                              '@$handle',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.pMono(size: 8, color: context.pMuted),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
            ],
          ),
        ],
      ],
    );
  }
}
