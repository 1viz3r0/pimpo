import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/photo_picker.dart';
import '../core/theme.dart';
import '../core/user_profile_sheet.dart';
import '../core/v8_widgets.dart';
import '../core/widgets.dart';
import 'chats_screen.dart';

/// v0.8.0 Home: Flash Stories, 60-char Vibe Notes, Hangout Drops and the feed.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.controller});

  final PimpoController controller;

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
        return RefreshIndicator(
          color: PimpoColors.cobalt,
          backgroundColor: context.pCard,
          onRefresh: controller.refresh,
          child: CustomScrollView(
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
                        Text(
                          'PIMPO // HOME',
                          style: context.pMono(size: 13, weight: FontWeight.w900, color: context.pInk, letterSpacing: 1.1),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _Greeting(controller: controller),
                    const SizedBox(height: 14),
                    _StoriesRail(controller: controller, onOpenProfile: _openProfile),
                    const SizedBox(height: 16),
                    _VibeNotesSection(controller: controller, onOpenProfile: _openProfile),
                    const SizedBox(height: 16),
                    _HangoutDropsSection(controller: controller, onOpenProfile: _openProfile),
                    const SizedBox(height: 16),
                    _Composer(controller: controller),
                    const SizedBox(height: 16),
                    const V8SectionHeader(
                      title: 'Live feed',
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
              SliverList.builder(
                itemCount: posts.length,
                itemBuilder: (BuildContext context, int index) {
                  final PulsePost post = posts[index];
                  return Padding(
                    padding: EdgeInsets.fromLTRB(14, 0, 14, index == posts.length - 1 ? 18 : 10),
                    child: _PostCard(
                      controller: controller,
                      post: post,
                      onOpenProfile: _openProfile,
                    ),
                  );
                },
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 26)),
          ],
          ),
        );
      },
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
            ],
          ),
        ),
        if (controller.outboxCount > 0)
          PimpoBadge(
            label: '${controller.outboxCount} QUEUED',
            color: PimpoColors.marigold,
            icon: Icons.cloud_upload_rounded,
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

class _StoriesRail extends StatelessWidget {
  const _StoriesRail({required this.controller, required this.onOpenProfile});

  final PimpoController controller;
  final void Function(BuildContext, UserProfile?) onOpenProfile;

  Future<void> _compose(BuildContext context) async {
    final TextEditingController caption = TextEditingController();
    String? photo;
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
                border: Border.all(color: sheetContext.pLine),
              ),
              child: StatefulBuilder(
                builder: (BuildContext context, StateSetter setSheetState) {
                  return Column(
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
                            label: photo == null ? 'ADD PHOTO' : 'CHANGE PHOTO',
                            icon: Icons.add_a_photo_rounded,
                            color: PimpoColors.cobalt,
                            height: 34,
                            fontSize: 10,
                            onTap: () async {
                              final String? picked = await pickPimpoPhotoBase64(sheetContext);
                              if (picked != null && sheetContext.mounted) {
                                setSheetState(() => photo = picked);
                              }
                            },
                          ),
                          if (photo != null) ...<Widget>[
                            const SizedBox(width: 8),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(3),
                              child: SizedBox(
                                width: 52,
                                height: 40,
                                child: buildPimpoPhoto(photoBase64: photo) ?? const SizedBox.shrink(),
                              ),
                            ),
                            const SizedBox(width: 4),
                            InkWell(
                              onTap: () => setSheetState(() => photo = null),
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
    if (save == true && (text.isNotEmpty || photo != null)) {
      await controller.createStory(rawCaption: text, ttlMinutes: ttl, photoBase64: photo);
      if (context.mounted) showPimpoToast(context, 'Story posted.');
    }
  }

  void _view(BuildContext context, PulseStory story) {
    controller.viewStory(story.id);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) {
        return SafeArea(
          top: false,
          child: Container(
            height: MediaQuery.sizeOf(sheetContext).height * 0.72,
            margin: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: sheetContext.pCard,
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: sheetContext.pLine),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: <Widget>[
                Expanded(child: _StoryArt(story: story)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              story.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.pStyle(size: 14.5, weight: FontWeight.w800),
                            ),
                          ),
                          Text(
                            story.expiresAt == null ? story.timeLabel : 'ends ${pimpoClock(story.expiresAt!.toLocal())}',
                            style: context.pMono(size: 9.5, color: context.pMuted),
                          ),
                        ],
                      ),
                      if (story.text.trim().isNotEmpty) ...<Widget>[
                        const SizedBox(height: 6),
                        Text(story.text, style: context.pStyle(size: 13, color: context.pInk, height: 1.4)),
                      ],
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 7,
                        runSpacing: 7,
                        children: <Widget>[
                          PimpoBadge(label: story.tag.isEmpty ? 'STORY' : story.tag.toUpperCase(), color: PimpoColors.marigold),
                          PimpoBadge(label: '${story.views} VIEWS', color: PimpoColors.jade),
                          if ((controller.adminMode && story.authorId != controller.selfId) || story.authorId == controller.selfId)
                            ZineStamp(
                              label: 'EDIT',
                              color: PimpoColors.violet,
                              fontSize: 8.5,
                              onTap: () async {
                                final String? next = await showV8TextSheet(
                                  sheetContext,
                                  title: 'Edit story caption',
                                  initial: story.text,
                                  maxLength: 180,
                                  maxLines: 3,
                                );
                                if (next == null) return;
                                final bool ok = await controller.editStory(story.id, next);
                                if (sheetContext.mounted) {
                                  showPimpoToast(sheetContext, ok ? 'Story updated.' : 'Could not update story.', coral: !ok);
                                }
                              },
                            ),
                          if ((controller.adminMode && story.authorId != controller.selfId) || story.authorId == controller.selfId)
                            ZineStamp(
                              label: 'DEL',
                              color: PimpoColors.vermilion,
                              fontSize: 8.5,
                              onTap: () async {
                                final bool confirm = await showV8Confirm(
                                  sheetContext,
                                  title: 'Delete story?',
                                  message: 'This story disappears for everyone.',
                                  confirmLabel: 'Delete',
                                );
                                if (!confirm) return;
                                final bool ok = await controller.deleteStory(story.id);
                                if (!sheetContext.mounted) return;
                                if (ok) Navigator.of(sheetContext).pop();
                                if (sheetContext.mounted) {
                                  showPimpoToast(sheetContext, ok ? 'Story deleted.' : 'Could not delete story.', coral: !ok);
                                }
                              },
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
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<PulseStory> stories = controller.activeStories;
    return SizedBox(
      height: 132,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        clipBehavior: Clip.none,
        itemCount: stories.length + 1,
        itemBuilder: (BuildContext context, int index) {
          if (index == 0) {
            return Padding(
              padding: const EdgeInsets.only(right: 10),
              child: InkWell(
                onTap: () => _compose(context),
                child: ZinePolaroid(
                  width: 88,
                  height: 130,
                  caption: Text(
                    'ADD STORY',
                    style: context.pMono(size: 8, weight: FontWeight.w900, color: PimpoColors.inkShadow, letterSpacing: 0.3),
                  ),
                  child: Container(
                    color: PimpoColors.highlighter,
                    child: const Center(
                      child: Icon(Icons.add_a_photo_rounded, size: 26, color: PimpoColors.inkShadow),
                    ),
                  ),
                ),
              ),
            );
          }
          final PulseStory story = stories[index - 1];
          final Widget? photo = buildPimpoPhoto(
            photoBase64: story.photoBase64,
            imageUrl: story.imageUrl,
          );
          return Padding(
            padding: EdgeInsets.only(right: index == stories.length ? 0 : 10),
            child: InkWell(
              onTap: () => _view(context, story),
              child: ZinePolaroid(
                width: 92,
                height: 130,
                caption: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      story.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.pStyle(size: 9.5, weight: FontWeight.w800, color: PimpoColors.inkShadow),
                    ),
                    Text(
                      story.expiresAt == null ? story.timeLabel : 'ends ${pimpoClock(story.expiresAt!.toLocal())}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.pMono(size: 7.2, weight: FontWeight.w700, color: const Color(0xFF55524C)),
                    ),
                  ],
                ),
                child: photo != null
                    ? SizedBox.expand(child: photo)
                    : Container(
                        color: PimpoColors.inkShadow,
                        padding: const EdgeInsets.all(8),
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              AvatarCircle(name: story.name, size: 38),
                              const SizedBox(height: 6),
                              Icon(Icons.auto_awesome_rounded, size: 15, color: PimpoColors.highlighter),
                            ],
                          ),
                        ),
                      ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _StoryArt extends StatelessWidget {
  const _StoryArt({required this.story});

  final PulseStory story;

  @override
  Widget build(BuildContext context) {
    final Widget? image = buildPimpoPhoto(
      photoBase64: story.photoBase64,
      imageUrl: story.imageUrl,
    );
    return Container(
      width: double.infinity,
      color: image != null ? PimpoColors.inkShadow : PimpoColors.highlighter,
      child: image != null
          ? image
          : Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  const Icon(Icons.auto_awesome_rounded, size: 32, color: PimpoColors.inkShadow),
                  const SizedBox(height: 10),
                  Text(
                    story.text.trim().isEmpty ? 'FLASH STORY' : story.text.trim(),
                    textAlign: TextAlign.center,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: context.pStyle(size: 20, weight: FontWeight.w900, color: PimpoColors.inkShadow, height: 1.2),
                  ),
                ],
              ),
            ),
    );
  }
}

class _VibeNotesSection extends StatelessWidget {
  const _VibeNotesSection({required this.controller, required this.onOpenProfile});

  final PimpoController controller;
  final void Function(BuildContext, UserProfile?) onOpenProfile;

  Future<void> _add(BuildContext context) async {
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

  Future<void> _edit(BuildContext context, VibeNote note) async {
    final String? text = await showV8TextSheet(
      context,
      title: 'Edit Vibe Note',
      initial: note.text,
      maxLength: 60,
      maxLines: 2,
    );
    if (text == null) return;
    final bool ok = await controller.editVibeNote(note.id, text);
    if (context.mounted) showPimpoToast(context, ok ? 'Vibe Note updated.' : 'Could not update note.', coral: !ok);
  }

  Future<void> _delete(BuildContext context, VibeNote note) async {
    final bool ok = await controller.deleteVibeNote(note.id);
    if (context.mounted) showPimpoToast(context, ok ? 'Vibe Note removed.' : 'Could not remove note.', coral: !ok);
  }

  @override
  Widget build(BuildContext context) {
    final List<VibeNote> notes = controller.activeVibeNotes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        V8SectionHeader(
          title: 'Vibe Notes',
          accent: PimpoColors.inkShadow,
          icon: Icons.music_note_rounded,
          actionLabel: 'Add',
          onAction: () => _add(context),
        ),
        const SizedBox(height: 8),
        if (notes.isEmpty)
          const V8EmptyHint(
            icon: Icons.music_note_rounded,
            title: 'No vibe notes',
          )
        else
          SizedBox(
            height: 112,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              clipBehavior: Clip.none,
              itemCount: notes.length,
              itemBuilder: (BuildContext context, int index) {
                final VibeNote note = notes[index];
                final bool own = note.authorId == controller.selfId;
                final UserProfile? author = controller.profiles[note.authorId];
                return Padding(
                  padding: EdgeInsets.only(right: index == notes.length - 1 ? 0 : 10, bottom: 3),
                  child: ZineHighlighterCard(
                    width: 176,
                    height: 104,
                    padding: const EdgeInsets.fromLTRB(10, 7, 8, 7),
                    onTap: () => onOpenProfile(context, author),
                    onLongPress: own
                        ? () => _edit(context, note)
                        : (controller.adminMode ? () => _edit(context, note) : null),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            AvatarCircle(name: note.authorName, size: 18),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                own ? 'You' : note.authorName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.pStyle(size: 9.5, weight: FontWeight.w800, color: PimpoColors.inkShadow),
                              ),
                            ),
                            if (own || controller.adminMode)
                              InkWell(
                                onTap: () => _edit(context, note),
                                child: const Padding(
                                  padding: EdgeInsets.only(right: 4),
                                  child: Icon(Icons.edit_rounded, size: 12, color: PimpoColors.inkShadow),
                                ),
                              ),
                            if (own || controller.adminMode)
                              InkWell(
                                onTap: () => _delete(context, note),
                                child: const Icon(Icons.close_rounded, size: 14, color: PimpoColors.inkShadow),
                              ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        Expanded(
                          child: Text(
                            note.text,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: context.pStyle(size: 11.5, weight: FontWeight.w800, color: PimpoColors.inkShadow, height: 1.2),
                          ),
                        ),
                        Text(
                          'ends ${pimpoClock(note.expiresAt.toLocal())}',
                          style: context.pMono(size: 7.5, weight: FontWeight.w800, color: const Color(0xFF3F3D38)),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

class _HangoutDropsSection extends StatelessWidget {
  const _HangoutDropsSection({required this.controller, required this.onOpenProfile});

  final PimpoController controller;
  final void Function(BuildContext, UserProfile?) onOpenProfile;

  Future<void> _create(BuildContext context) async {
    final ({String title, String place, String note, int ttl})? result =
        await showModalBottomSheet<({String title, String place, String note, int ttl})>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) => const _DropComposer(),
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

  Future<void> _edit(BuildContext context, HangoutDrop drop) async {
    final ({String title, String place, String note, int ttl})? result =
        await showModalBottomSheet<({String title, String place, String note, int ttl})>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) => _DropComposer(drop: drop),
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
    final List<HangoutDrop> drops = controller.activeHangoutDrops;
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
              for (final HangoutDrop drop in drops.take(3))
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _DropCard(controller: controller, drop: drop, onEdit: () => _edit(context, drop), onOpenProfile: onOpenProfile),
                ),
            ],
          ),
      ],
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
            Text(drop.note, style: context.pStyle(size: 11.5, color: context.pMuted, height: 1.3)),
          ],
          const SizedBox(height: 8),
          Container(height: 1, color: context.pLine.withValues(alpha: 0.35)),
          const SizedBox(height: 7),
          Row(
            children: <Widget>[
              PimpoBadge(label: '${drop.attendeeCount} IN', color: PimpoColors.mint, icon: Icons.groups_rounded),
              const SizedBox(width: 6),
              Text('ends ${pimpoClock(drop.expiresAt.toLocal())}', style: context.pMono(size: 8.5, color: context.pMuted)),
              const Spacer(),
              V8PillButton(
                label: joined ? "I'm in ✓" : "I'm in",
                color: joined ? PimpoColors.mint : PimpoColors.cobalt,
                filled: true,
                height: 30,
                fontSize: 10,
                onTap: () async {
                  final bool ok = await controller.toggleHangoutJoin(drop.id);
                  if (context.mounted) {
                    showPimpoToast(context, ok ? (joined ? 'You are out.' : 'You are in.') : 'Could not update hangout.', coral: !ok);
                  }
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DropComposer extends StatefulWidget {
  const _DropComposer({this.drop});

  final HangoutDrop? drop;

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
  String? _photo;
  bool _posting = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _post() async {
    final String text = _text.text.trim();
    if ((text.isEmpty && _photo == null) || _posting) return;
    setState(() => _posting = true);
    await widget.controller.createPulse(
      text,
      location: widget.controller.myArea.trim().isEmpty ? 'Nearby' : widget.controller.myArea.trim(),
      photoBase64: _photo,
    );
    if (!mounted) return;
    _text.clear();
    setState(() {
      _photo = null;
      _posting = false;
    });
    showPimpoToast(context, 'Posted.');
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 10),
      decoration: context.pZineCard(radius: 4),
      child: Column(
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              AvatarCircle(name: widget.controller.displayName, size: 34),
              const SizedBox(width: 9),
              Expanded(
                child: TextField(
                  controller: _text,
                  maxLength: 400,
                  maxLines: 4,
                  minLines: 1,
                  decoration: const InputDecoration(
                    hintText: 'What is happening nearby?',
                    counterText: '',
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: EdgeInsets.only(top: 7),
                  ),
                ),
              ),
            ],
          ),
          if (_photo != null) ...<Widget>[
            const SizedBox(height: 8),
            Stack(
              children: <Widget>[
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: SizedBox(
                    width: double.infinity,
                    height: 150,
                    child: buildPimpoPhoto(photoBase64: _photo) ?? const SizedBox.shrink(),
                  ),
                ),
                Positioned(
                  right: 6,
                  top: 6,
                  child: InkWell(
                    onTap: () => setState(() => _photo = null),
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      color: PimpoColors.inkShadow,
                      child: const Icon(Icons.close_rounded, size: 15, color: Colors.white),
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              ZineStamp(
                label: (widget.controller.myArea.trim().isEmpty ? 'NEARBY' : widget.controller.myArea.trim()).toUpperCase(),
                color: PimpoColors.mint,
                fontSize: 8,
              ),
              const SizedBox(width: 6),
              V8IconAction(
                icon: _photo == null ? Icons.add_a_photo_rounded : Icons.photo_rounded,
                tooltip: 'Add photo',
                color: PimpoColors.cobalt,
                onTap: () async {
                  final String? picked = await pickPimpoPhotoBase64(context);
                  if (picked != null && mounted) setState(() => _photo = picked);
                },
              ),
              const Spacer(),
              GradientButton(
                label: _posting ? 'POSTING…' : 'POST',
                icon: Icons.send_rounded,
                height: 36,
                fontSize: 11,
                onPressed: _posting ? null : _post,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PostCard extends StatelessWidget {
  const _PostCard({required this.controller, required this.post, required this.onOpenProfile});

  final PimpoController controller;
  final PulsePost post;
  final void Function(BuildContext, UserProfile?) onOpenProfile;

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
    return GestureDetector(
      onLongPress: () => _quickReact(context),
      child: Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      decoration: context.pZineCard(radius: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () => onOpenProfile(context, author),
                child: AvatarCircle(
                  name: post.authorName,
                  size: 36,
                  imageBase64: author?.avatarBase64 ?? '',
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
          if (post.text.trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: 9),
            Text(post.text, style: context.pStyle(size: 13, height: 1.4)),
          ],
          if ((post.photoBase64 ?? '').isNotEmpty || (post.imageUrl ?? '').isNotEmpty) ...<Widget>[
            const SizedBox(height: 9),
            Container(
              decoration: BoxDecoration(
                border: Border.all(color: context.pLine, width: 1.5),
              ),
              child: _PostImage(post: post),
            ),
          ],
          if (post.poll != null) ...<Widget>[
            const SizedBox(height: 9),
            _PollView(controller: controller, post: post),
          ],
          const SizedBox(height: 9),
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
          if (post.reactions.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            Wrap(
              spacing: 5,
              runSpacing: 4,
              children: <Widget>[
                for (final MapEntry<String, int> entry in post.reactions.entries)
                  InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => controller.toggleReaction(post.id, entry.key),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: context.pField,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: post.myReactions.contains(entry.key)
                              ? PimpoColors.vermilion
                              : context.pLine,
                        ),
                      ),
                      child: Text(
                        '${entry.key} ${entry.value}',
                        style: context.pMono(size: 8.5, color: context.pInk),
                      ),
                    ),
                  ),
              ],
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
      width: double.infinity,
      height: 190,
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
