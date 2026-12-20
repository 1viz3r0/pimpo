import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/photo_picker.dart';
import '../core/theme.dart';
import '../core/v8_widgets.dart';
import '../core/widgets.dart';

class StoriesRail extends StatelessWidget {
  const StoriesRail({super.key, required this.controller, required this.onOpenProfile});

  final PimpoController controller;
  final void Function(BuildContext, UserProfile?) onOpenProfile;

  Future<void> _compose(BuildContext context) async {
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
                Expanded(child: StoryArt(story: story)),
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
    final List<PulseStory> stories = controller.friendStories;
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
                    decoration: BoxDecoration(
                      color: context.pDark ? const Color(0xFF141418) : PimpoColors.highlighter,
                      border: context.pDark
                          ? Border.all(color: PimpoColors.highlighter, width: 1.5)
                          : null,
                    ),
                    child: Center(
                      child: Icon(
                        Icons.add_a_photo_rounded,
                        size: 26,
                        color: context.pDark ? PimpoColors.highlighter : PimpoColors.inkShadow,
                      ),
                    ),
                  ),
                ),
              ),
            );
          }
          final PulseStory story = stories[index - 1];
          final UserProfile? author = controller.profiles[story.authorId];
          final Widget? photo = buildPimpoPhoto(
            photoBase64: story.photoBase64,
            imageUrl: story.imageUrl,
            mediaUrl: story.mediaUrl,
            cacheId: story.id,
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
                              AvatarCircle(
                                name: story.name,
                                size: 38,
                                imageUrl: author?.avatarUrl ?? '',
                                cacheKey: author?.id ?? story.authorId,
                              ),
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

class StoryArt extends StatelessWidget {
  const StoryArt({super.key, required this.story});

  final PulseStory story;

  @override
  Widget build(BuildContext context) {
    final Widget? image = buildPimpoPhoto(
      photoBase64: story.photoBase64,
      imageUrl: story.imageUrl,
      mediaUrl: story.mediaUrl,
      cacheId: story.id,
    );
    return Container(
      width: double.infinity,
      color: image != null ? PimpoColors.inkShadow : PimpoColors.highlighter,
      child: image ??
          Padding(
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

class VibeNotesSection extends StatelessWidget {
  const VibeNotesSection({super.key, required this.controller, required this.onOpenProfile});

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
    final List<VibeNote> notes = controller.friendVibeNotes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        V8SectionHeader(
          title: 'VIBE NOTES',
          accent: context.pDark ? PimpoColors.highlighter : PimpoColors.inkShadow,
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
                final Color noteInk = context.pDark ? Colors.white : PimpoColors.inkShadow;
                final Color noteSub = context.pDark ? const Color(0xFFE5E1D8) : const Color(0xFF3F3D38);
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
                            AvatarCircle(
                              name: note.authorName,
                              size: 18,
                              imageUrl: author?.avatarUrl ?? '',
                              cacheKey: author?.id ?? note.authorId,
                            ),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                own ? 'You' : note.authorName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.pStyle(size: 9.5, weight: FontWeight.w800, color: noteInk),
                              ),
                            ),
                            if (own || controller.adminMode)
                              InkWell(
                                onTap: () => _edit(context, note),
                                child: Padding(
                                  padding: const EdgeInsets.only(right: 4),
                                  child: Icon(Icons.edit_rounded, size: 12, color: noteInk),
                                ),
                              ),
                            if (own || controller.adminMode)
                              InkWell(
                                onTap: () => _delete(context, note),
                                child: Icon(Icons.close_rounded, size: 14, color: noteInk),
                              ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        Expanded(
                          child: Text(
                            note.text,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: context.pStyle(size: 11.5, weight: FontWeight.w800, color: noteInk, height: 1.2),
                          ),
                        ),
                        Text(
                          'ends ${pimpoClock(note.expiresAt.toLocal())}',
                          style: context.pMono(size: 7.5, weight: FontWeight.w800, color: noteSub),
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
