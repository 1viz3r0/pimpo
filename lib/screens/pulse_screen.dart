import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/app_state.dart';
import '../core/supabase_service.dart';
import '../core/theme.dart';
import '../core/user_profile_sheet.dart';
import '../core/widgets.dart';
import 'admin_screen.dart';
import 'auth_screens.dart' show pimpoFieldDecoration;

const int _kMaxPhotoBase64Bytes = 75 * 1024;

Uint8List? _decodePhotoBytes(String? raw) {
  if (raw == null) return null;
  String value = raw.trim();
  if (value.isEmpty) return null;
  if (value.toLowerCase().startsWith('data:')) {
    final int comma = value.indexOf(',');
    if (comma > 0) value = value.substring(comma + 1);
  }
  value = value.replaceAll(RegExp(r'\s+'), '').replaceAll('-', '+').replaceAll('_', '/');
  if (value.isEmpty) return null;
  while (value.length % 4 != 0) {
    value += '=';
  }
  try {
    final Uint8List bytes = base64Decode(value);
    return bytes.isEmpty ? null : bytes;
  } catch (_) {
    return null;
  }
}

Widget _photoBroken(BuildContext context) {
  return Container(
    width: double.infinity,
    height: 110,
    decoration: BoxDecoration(
      color: context.pField,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: context.pLine),
    ),
    alignment: Alignment.center,
    child: Icon(Icons.broken_image_rounded, size: 22, color: context.pMuted),
  );
}

class PulseScreen extends StatefulWidget {
  const PulseScreen({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<PulseScreen> createState() => _PulseScreenState();
}

class _PulseScreenState extends State<PulseScreen> {
  String _filter = 'For You';

  @override
  Widget build(BuildContext context) {
    final PimpoController controller = widget.controller;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool wide = constraints.maxWidth >= 1040;
        return RefreshIndicator(
          color: PimpoColors.teal,
          onRefresh: controller.refresh,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(wide ? 28 : 14, 22, wide ? 28 : 14, 36),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1220),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    _PulseHeader(controller: controller),
                    const SizedBox(height: 18),
                    _StoriesStrip(controller: controller),
                    const SizedBox(height: 18),
                    if (wide)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Expanded(
                            child: _PulseMainColumn(
                              controller: controller,
                              filter: _filter,
                              onFilter: (String value) => setState(() => _filter = value),
                            ),
                          ),
                          const SizedBox(width: 22),
                          SizedBox(width: 320, child: _PulseSidebar(controller: controller)),
                        ],
                      )
                    else
                      _PulseMainColumn(
                        controller: controller,
                        filter: _filter,
                        onFilter: (String value) => setState(() => _filter = value),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PulseHeader extends StatelessWidget {
  const _PulseHeader({required this.controller});

  final PimpoController controller;

  @override
  Widget build(BuildContext context) {
    final bool digestOn = controller.pulseDigest;
    return Wrap(
      spacing: 14,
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
                  child: const Icon(Icons.dynamic_feed_rounded, size: 19, color: PimpoColors.mint),
                ),
                const SizedBox(width: 10),
                Text(
                  'Home',
                  style: context.pStyle(size: 24, weight: FontWeight.w800, letterSpacing: -0.4),
                ),
                if (controller.backgroundScanEnabled) ...<Widget>[
                  const SizedBox(width: 9),
                  const PimpoScanningPill(),
                ],
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'See what is happening around you.',
              style: context.pStyle(size: 12.5, color: context.pMuted),
            ),
          ],
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 9, 10, 9),
          decoration: BoxDecoration(
            color: context.pCard,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: context.pLine),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.auto_awesome_rounded, size: 17, color: digestOn ? PimpoColors.mint : context.pMuted),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text('AI Digest', style: context.pStyle(size: 12.5, weight: FontWeight.w700)),
                  Text(
                    digestOn ? 'Summarising on-device' : 'Tap to summarise feed',
                    style: context.pStyle(size: 10.5, color: context.pMuted),
                  ),
                ],
              ),
              const SizedBox(width: 12),
              PimpoToggle(value: digestOn, onChanged: controller.setPulseDigest),
            ],
          ),
        ),
      ],
    );
  }
}

const List<List<Color>> _storyPalettes = <List<Color>>[
  <Color>[PimpoColors.teal, PimpoColors.mint],
  <Color>[PimpoColors.coral, PimpoColors.warmCoral],
  <Color>[PimpoColors.sky, PimpoColors.mint],
  <Color>[Color(0xFFFFC857), PimpoColors.warmCoral],
  <Color>[Color(0xFF9B8CFF), PimpoColors.teal],
];

class _StoriesStrip extends StatelessWidget {
  const _StoriesStrip({required this.controller});

  final PimpoController controller;

  Future<void> _openAddStory(BuildContext context) async {
    final _StoryDraft? draft = await showModalBottomSheet<_StoryDraft>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) => const _AddStorySheet(),
    );
    if (draft == null) return;
    String? imageUrl;
    if (draft.photoBase64 != null && SupabaseService.online) {
      final Uint8List? bytes = _decodePhotoBytes(draft.photoBase64);
      if (bytes != null) imageUrl = await SupabaseService.uploadPulsePhoto(bytes);
    }
    await controller.createStory(
      rawCaption: draft.caption,
      mood: draft.mood,
      imageUrl: imageUrl,
      photoBase64: draft.photoBase64,
    );
    if (!context.mounted) return;
    showPimpoToast(context, 'Story live for 24 hours.');
  }

  void _openStory(BuildContext context, PulseStory story) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.72),
      builder: (BuildContext dialogContext) => _StoryViewerDialog(
        controller: controller,
        initialStory: story,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final int count = controller.stories.length + 1;
    return SizedBox(
      height: 118,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: count,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (BuildContext context, int index) {
          if (index == 0) {
            return MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                onTap: () => _openAddStory(context),
                child: Container(
                  width: 128,
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
                  decoration: BoxDecoration(
                    color: PimpoColors.teal.withValues(alpha: context.pDark ? 0.18 : 0.12),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: PimpoColors.teal.withValues(alpha: 0.45)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: PimpoColors.teal.withValues(alpha: 0.24),
                          border: Border.all(color: PimpoColors.teal.withValues(alpha: 0.55), width: 1.5),
                        ),
                        child: const Icon(Icons.add_rounded, size: 24, color: PimpoColors.mint),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Add Story',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.pStyle(size: 12, weight: FontWeight.w800),
                      ),
                      Text(
                        '24h • photo',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.pStyle(size: 10.5, color: context.pMuted),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }
          final PulseStory story = controller.stories[index - 1];
          final List<Color> palette = _storyPalettes[story.accent % _storyPalettes.length];
          return MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: () => _openStory(context, story),
              child: Container(
                width: 128,
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
                decoration: BoxDecoration(
                  color: context.pCard,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: context.pLine),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    GradientRingAvatar(
                      name: story.name,
                      size: 44,
                      ringWidth: 2.5,
                      ringColors: palette,
                      palette: palette,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      story.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.pStyle(size: 12, weight: FontWeight.w700),
                    ),
                    Text(
                      story.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.pStyle(size: 10.5, color: context.pMuted),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _StoryViewerDialog extends StatefulWidget {
  const _StoryViewerDialog({required this.controller, required this.initialStory});

  final PimpoController controller;
  final PulseStory initialStory;

  @override
  State<_StoryViewerDialog> createState() => _StoryViewerDialogState();
}

class _StoryViewerDialogState extends State<_StoryViewerDialog> {
  late List<PulseStory> _stories;
  late int _index;
  final Set<String> _viewed = <String>{};

  @override
  void initState() {
    super.initState();
    _stories = List<PulseStory>.of(widget.controller.stories);
    _index = _stories.indexWhere((PulseStory s) => s.id == widget.initialStory.id);
    if (_index < 0) {
      _stories = <PulseStory>[widget.initialStory];
      _index = 0;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _markViewed());
  }

  void _markViewed() {
    if (!mounted || _stories.isEmpty) return;
    final PulseStory story = _stories[_index];
    if (_viewed.contains(story.id)) return;
    _viewed.add(story.id);
    widget.controller.viewStory(story.id);
  }

  void _go(int delta) {
    if (_stories.isEmpty) return;
    final int next = (_index + delta).clamp(0, _stories.length - 1);
    if (next == _index) return;
    setState(() => _index = next);
    _markViewed();
  }

  String _timestamp(PulseStory story) {
    final DateTime? expires = story.expiresAt;
    if (expires != null) {
      final DateTime created = expires.subtract(const Duration(hours: 24));
      final DateTime now = DateTime.now();
      return pimpoAgo(created.isAfter(now) ? now : created, now);
    }
    final String fallback = story.timeLabel.trim();
    return fallback.isEmpty ? 'just now' : fallback;
  }

  UserProfile _storyProfile(PulseStory story) {
    final PimpoController c = widget.controller;
    final String id = story.authorId.trim();
    if (id.isNotEmpty) {
      final UserProfile? direct = c.profiles[id];
      if (direct != null) return direct;
      if (id == c.selfId) {
        final UserProfile? own = c.myProfile;
        if (own != null) return own;
      }
    }
    String handle = story.authorHandle.trim();
    while (handle.startsWith('@')) {
      handle = handle.substring(1);
    }
    final String lower = handle.toLowerCase();
    if (lower.isNotEmpty) {
      for (final UserProfile p in c.profiles.values) {
        if (p.handle.toLowerCase() == lower) return p;
      }
    }
    final bool own = id.isNotEmpty && id == c.selfId;
    return UserProfile(
      id: id.isNotEmpty ? id : (own ? c.selfId : ''),
      handle: handle,
      displayName: story.name.trim().isEmpty ? 'Neighbour' : story.name.trim(),
      bio: own ? (c.myProfile?.bio ?? '') : '',
      area: own ? c.myArea : '',
      avatarBase64: own ? (c.myProfile?.avatarBase64 ?? '') : '',
      presenceMode: own ? c.presenceMode : 'online',
      realOnline: own ? c.myRealOnline : false,
    );
  }

  Widget _storyPhotoBroken(BuildContext context) {
    return Container(
      width: double.infinity,
      height: 150,
      decoration: BoxDecoration(
        color: context.pField,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.pLine),
      ),
      alignment: Alignment.center,
      child: Icon(Icons.broken_image_rounded, size: 24, color: context.pMuted),
    );
  }

  Widget _media(BuildContext context, PulseStory story) {
    final String url = (story.imageUrl ?? '').trim();
    final Uint8List? bytes = _decodePhotoBytes(story.photoBase64);
    if (url.isEmpty && bytes == null) return const SizedBox.shrink();
    final Widget fallback = bytes != null
        ? Image.memory(
            bytes,
            width: double.infinity,
            height: 240,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => _storyPhotoBroken(context),
          )
        : _storyPhotoBroken(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: url.isNotEmpty
          ? Image.network(
              url,
              width: double.infinity,
              height: 240,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => fallback,
            )
          : fallback,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_stories.isEmpty) return const SizedBox.shrink();
    final PulseStory story = _stories[_index];
    final List<Color> palette = _storyPalettes[story.accent.abs() % _storyPalettes.length];
    final UserProfile profile = _storyProfile(story);
    final String caption = story.text.trim();
    final String title = story.title.trim();
    final String mood = story.mood.trim();
    final String tag = story.tag.trim();
    final String timestamp = _timestamp(story);
    final Widget media = _media(context, story);
    final bool hasMedia = media is! SizedBox;
    final String cleanHandle = story.authorHandle.trim().replaceFirst(RegExp(r'^@+'), '');
    final String displayHandle = cleanHandle.isNotEmpty
        ? '@$cleanHandle'
        : (profile.handle.isNotEmpty ? '@${profile.handle}' : (tag.isEmpty ? 'Story' : tag));

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(14),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 460,
          maxHeight: MediaQuery.sizeOf(context).height * 0.86,
        ),
        child: PimpoCard(
          radius: 24,
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      'STORY ${_index + 1}/${_stories.length}',
                      style: context.pMono(
                        size: 10,
                        weight: FontWeight.w800,
                        letterSpacing: 0.8,
                        color: context.pMuted,
                      ),
                    ),
                  ),
                  PimpoIconButton(
                    icon: Icons.close_rounded,
                    tooltip: 'Close story',
                    size: 32,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => showUserProfileSheet(context, widget.controller, profile),
                    child: Container(
                      padding: const EdgeInsets.all(2.5),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(colors: palette),
                      ),
                      child: AvatarCircle(
                        name: story.name,
                        size: 42,
                        imageBase64: profile.avatarBase64,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => showUserProfileSheet(context, widget.controller, profile),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            story.name.trim().isEmpty ? 'Neighbour' : story.name.trim(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.pStyle(size: 14, weight: FontWeight.w800),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '$displayHandle • $timestamp',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.pStyle(size: 11, weight: FontWeight.w600, color: context.pMuted),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Flexible(
                child: SingleChildScrollView(
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: context.pField,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: palette.first.withValues(alpha: 0.42)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        if (hasMedia) ...<Widget>[
                          media,
                          const SizedBox(height: 12),
                        ],
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: <Widget>[
                            if (mood.isNotEmpty)
                              PimpoBadge(
                                label: mood.toUpperCase(),
                                color: PimpoColors.lime,
                                icon: Icons.mood_rounded,
                                fontSize: 9.5,
                              )
                            else if (tag.isNotEmpty)
                              PimpoBadge(label: tag.toUpperCase(), color: palette.first, fontSize: 9.5),
                            if (story.views > 0)
                              PimpoBadge(
                                label: '${story.views} VIEW${story.views == 1 ? '' : 'S'}',
                                color: PimpoColors.sky,
                                icon: Icons.visibility_rounded,
                                fontSize: 9.5,
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        if (title.isNotEmpty &&
                            title != caption &&
                            title != 'Story' &&
                            title != 'Photo story') ...<Widget>[
                          Text(title, style: context.pStyle(size: 17, weight: FontWeight.w800)),
                          const SizedBox(height: 5),
                        ],
                        if (caption.isNotEmpty)
                          Text(caption, style: context.pStyle(size: 13.5, height: 1.55))
                        else if (title.isEmpty || title == 'Story' || title == 'Photo story')
                          Text(
                            'Shared a story',
                            style: context.pStyle(size: 13, color: context.pMuted, height: 1.5),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  PimpoIconButton(
                    icon: Icons.chevron_left_rounded,
                    tooltip: 'Previous story',
                    size: 38,
                    onTap: _index > 0 ? () => _go(-1) : null,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Center(
                      child: Text(
                        '${_index + 1} / ${_stories.length}',
                        style: context.pMono(size: 10.5, weight: FontWeight.w700, color: context.pMuted),
                      ),
                    ),
                  ),
                  PimpoIconButton(
                    icon: Icons.bolt_rounded,
                    tooltip: 'Boost story',
                    size: 38,
                    color: PimpoColors.lime,
                    onTap: () => showPimpoToast(context, 'Story boosted — relayed to neighbours in range.'),
                  ),
                  const SizedBox(width: 8),
                  PimpoIconButton(
                    icon: Icons.chevron_right_rounded,
                    tooltip: 'Next story',
                    size: 38,
                    onTap: _index < _stories.length - 1 ? () => _go(1) : null,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StoryDraft {
  const _StoryDraft({required this.caption, required this.mood, this.photoBase64});
  final String caption;
  final String mood;
  final String? photoBase64;
}

class _AddStorySheet extends StatefulWidget {
  const _AddStorySheet();

  @override
  State<_AddStorySheet> createState() => _AddStorySheetState();
}

class _AddStorySheetState extends State<_AddStorySheet> {
  final TextEditingController _caption = TextEditingController();
  String _mood = 'Live';
  String? _photoBase64;
  bool _picking = false;

  static const List<String> _moods = <String>['Live', 'Local', 'Alert', 'Offer', 'Mood'];

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    if (_picking) return;
    final ImageSource? source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) {
        Widget option(IconData icon, String label, String hint, ImageSource source) {
          return MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.of(sheetContext).pop(source),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: context.pField,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: context.pLine),
                ),
                child: Row(
                  children: <Widget>[
                    Icon(icon, size: 18, color: PimpoColors.mint),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(label, style: context.pStyle(size: 13, weight: FontWeight.w700)),
                          const SizedBox(height: 2),
                          Text(hint, style: context.pStyle(size: 11, color: context.pMuted)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: PimpoCard(
              radius: 20,
              padding: const EdgeInsets.all(12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 2, 4, 10),
                    child: Text('Story photo', style: context.pStyle(size: 14, weight: FontWeight.w800)),
                  ),
                  option(Icons.photo_camera_rounded, 'Camera', 'Take a new photo now', ImageSource.camera),
                  const SizedBox(height: 8),
                  option(Icons.photo_library_rounded, 'Gallery', 'Choose from your photos', ImageSource.gallery),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (!mounted || source == null) return;
    setState(() => _picking = true);
    try {
      final XFile? file = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1080,
        imageQuality: 62,
      );
      if (!mounted || file == null) return;
      final Uint8List bytes = await file.readAsBytes();
      if (!mounted) return;
      if (bytes.isEmpty) {
        showPimpoToast(context, 'That photo could not be read.', coral: true);
        return;
      }
      final String encoded = base64Encode(bytes);
      if (encoded.length >= 1200 * 1024) {
        showPimpoToast(context, 'Photo is too large — try another image.', coral: true);
        return;
      }
      setState(() => _photoBase64 = encoded);
    } catch (_) {
      if (!mounted) return;
      showPimpoToast(
        context,
        source == ImageSource.camera
            ? 'Camera unavailable — try Gallery or check camera permission.'
            : 'Could not open the photo picker.',
        coral: true,
      );
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  void _submit() {
    final String caption = _caption.text.trim();
    if (caption.isEmpty && _photoBase64 == null) {
      showPimpoToast(context, 'Add a caption or photo for your story.', coral: true);
      return;
    }
    Navigator.of(context).pop(
      _StoryDraft(caption: caption, mood: _mood, photoBase64: _photoBase64),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Uint8List? bytes = _decodePhotoBytes(_photoBase64);
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: PimpoCard(
          radius: 24,
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Text('Add Story', style: context.pStyle(size: 17, weight: FontWeight.w800)),
                  const Spacer(),
                  PimpoBadge(label: '24h expiry', color: PimpoColors.teal, fontSize: 9.5),
                  const SizedBox(width: 6),
                  PimpoIconButton(
                    icon: Icons.close_rounded,
                    size: 30,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _caption,
                minLines: 2,
                maxLines: 4,
                style: context.pStyle(size: 13.5, height: 1.45),
                decoration: InputDecoration(
                  hintText: 'Short caption for neighbours…',
                  hintStyle: context.pStyle(size: 13.5, color: context.pMuted),
                  filled: true,
                  fillColor: context.pField,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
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
                    borderSide: const BorderSide(color: PimpoColors.mint, width: 1.4),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final String mood in _moods)
                    MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        onTap: () => setState(() => _mood = mood),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                          decoration: BoxDecoration(
                            color: _mood == mood
                                ? PimpoColors.teal.withValues(alpha: 0.18)
                                : context.pField,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: _mood == mood
                                  ? PimpoColors.teal.withValues(alpha: 0.55)
                                  : context.pLine,
                            ),
                          ),
                          child: Text(
                            mood,
                            style: context.pStyle(
                              size: 11.5,
                              weight: FontWeight.w700,
                              color: _mood == mood ? context.pAccent : context.pInk,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (bytes != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Image.memory(
                      bytes,
                      width: double.infinity,
                      height: 130,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => _photoBroken(context),
                    ),
                  ),
                ),
              Row(
                children: <Widget>[
                  _ComposerChip(
                    icon: bytes == null ? Icons.image_rounded : Icons.photo_library_rounded,
                    label: _picking ? 'Opening…' : (bytes == null ? 'Add photo' : 'Replace photo'),
                    onTap: _picking ? null : _pickPhoto,
                  ),
                  const Spacer(),
                  GradientButton(
                    label: 'Share story',
                    icon: Icons.auto_awesome_rounded,
                    height: 42,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    onPressed: _submit,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PulseMainColumn extends StatelessWidget {
  const _PulseMainColumn({required this.controller, required this.filter, required this.onFilter});

  final PimpoController controller;
  final String filter;
  final ValueChanged<String> onFilter;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _DigestBanner(controller: controller),
        const SizedBox(height: 14),
        _PulseComposer(controller: controller),
        if (controller.visibleActivityItems.isNotEmpty) ...<Widget>[
          const SizedBox(height: 14),
          _ActivityFeedCard(controller: controller),
        ],
        const SizedBox(height: 14),
        _FeedFilterRow(filter: filter, onChanged: onFilter),
        const SizedBox(height: 14),
        _FeedList(controller: controller, filter: filter),
      ],
    );
  }
}

class _FeedFilterRow extends StatelessWidget {
  const _FeedFilterRow({required this.filter, required this.onChanged});

  final String filter;
  final ValueChanged<String> onChanged;

  static const List<String> _filters = <String>['For You', 'All', 'Photos'];

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: <Widget>[
        for (final String option in _filters)
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: () => onChanged(option),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: filter == option
                      ? PimpoColors.teal.withValues(alpha: context.pDark ? 0.24 : 0.16)
                      : context.pField,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: filter == option
                        ? PimpoColors.teal.withValues(alpha: 0.55)
                        : context.pLine,
                  ),
                ),
                child: Text(
                  option,
                  style: context.pStyle(
                    size: 11.5,
                    weight: FontWeight.w700,
                    color: filter == option ? context.pAccent : context.pMuted,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _DigestBanner extends StatelessWidget {
  const _DigestBanner({required this.controller});

  final PimpoController controller;

  @override
  Widget build(BuildContext context) {
    final bool on = controller.pulseDigest;
    final PulseDigest digest = controller.buildPulseDigest();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: on
              ? <Color>[
                  PimpoColors.teal.withValues(alpha: context.pDark ? 0.20 : 0.22),
                  PimpoColors.mint.withValues(alpha: context.pDark ? 0.08 : 0.08),
                ]
              : <Color>[context.pCard, context.pCard],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: on ? PimpoColors.teal.withValues(alpha: 0.45) : context.pLine,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              gradient: on ? PimpoColors.tealGradient : null,
              color: on ? null : context.pField,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              Icons.auto_awesome_rounded,
              size: 18,
              color: on ? PimpoColors.ink : context.pMuted,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Text(
                      on ? 'AI DIGEST • ON-DEVICE' : 'AI DIGEST • OFF',
                      style: context.pStyle(
                        size: 10.5,
                        weight: FontWeight.w800,
                        letterSpacing: 0.9,
                        color: on ? context.pAccent : context.pMuted,
                      ),
                    ),
                    const Spacer(),
                    if (on)
                      PimpoBadge(
                        label: 'No cloud',
                        color: PimpoColors.mint,
                        icon: Icons.lock_rounded,
                        fontSize: 9.5,
                      ),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  on ? digest.title : 'Summary paused',
                  style: context.pStyle(size: 14.5, weight: FontWeight.w800),
                ),
                const SizedBox(height: 3),
                Text(
                  on
                      ? digest.detail
                      : 'Switch on AI Digest above to compress stories, posts and replies into a local brief. Nothing leaves this device.',
                  style: context.pStyle(size: 12.5, color: context.pMuted, height: 1.45),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ActivityFeedCard extends StatelessWidget {
  const _ActivityFeedCard({required this.controller});

  final PimpoController controller;

  IconData _iconFor(String category) {
    switch (category) {
      case 'messages':
        return Icons.chat_bubble_rounded;
      case 'radar':
        return Icons.radar_rounded;
      case 'admin':
        return Icons.shield_rounded;
      case 'social':
        return Icons.people_alt_rounded;
      default:
        return Icons.bolt_rounded;
    }
  }

  Color _colorFor(String category) {
    switch (category) {
      case 'admin':
        return PimpoColors.coral;
      case 'radar':
        return PimpoColors.lime;
      case 'social':
        return PimpoColors.mint;
      case 'messages':
        return PimpoColors.lime;
      default:
        return PimpoColors.sky;
    }
  }

  Future<void> _acceptFriendRequest(ActivityItem item) async {
    if (item.friendRequestId.isNotEmpty) {
      await controller.respondToFriendRequest(item.friendRequestId, true);
    }
    controller.dismissActivity(item.id);
  }

  void _open(ActivityItem item, BuildContext context) {
    controller.openActivity(item);
    if (item.type == 'approval') {
      controller.dismissActivity(item.id);
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => AdminScreen(controller: controller)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<ActivityItem> items = controller.visibleActivityItems;
    if (items.isEmpty) return const SizedBox.shrink();
    final List<ActivityItem> shown = items.take(6).toList();
    return PimpoCard(
      radius: 20,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: PimpoColors.lime.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.notifications_active_rounded, size: 17, color: PimpoColors.lime),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text('ACTIVITY', style: context.pMono(size: 12, weight: FontWeight.w800, letterSpacing: 0.8)),
              ),
              PimpoBadge(label: '${items.length}', color: PimpoColors.lime, filled: true, fontSize: 9.5),
              if (controller.notificationsMuted) ...<Widget>[
                const SizedBox(width: 6),
                const PimpoBadge(label: 'DND', color: PimpoColors.coral, icon: Icons.dark_mode_rounded, fontSize: 9.5),
              ],
            ],
          ),
          if (controller.notificationsMuted) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              'Do Not Disturb is on — local alerts are muted, activity is still recorded here.',
              style: context.pStyle(size: 10.5, color: PimpoColors.textMuted, height: 1.35),
            ),
          ],
          const SizedBox(height: 10),
          for (final ActivityItem item in shown) ...<Widget>[
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: context.pField,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: context.pLine),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Icon(_iconFor(item.category), size: 15, color: _colorFor(item.category)),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.pStyle(size: 12.5, weight: FontWeight.w800),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              item.body,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: context.pStyle(size: 11.5, color: PimpoColors.textMuted, height: 1.35),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        pimpoAgo(item.createdAt),
                        style: context.pMono(size: 9, weight: FontWeight.w600, color: PimpoColors.textMuted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: <Widget>[
                      if (item.type == 'friend_request') ...<Widget>[
                        GradientButton(
                          label: 'ACCEPT',
                          icon: Icons.check_rounded,
                          height: 30,
                          fontSize: 10,
                          radius: 10,
                          padding: const EdgeInsets.symmetric(horizontal: 11),
                          onPressed: () => _acceptFriendRequest(item),
                        ),
                        const SizedBox(width: 7),
                      ] else ...<Widget>[
                        GradientButton(
                          label: 'OPEN',
                          icon: Icons.open_in_new_rounded,
                          height: 30,
                          fontSize: 10,
                          radius: 10,
                          padding: const EdgeInsets.symmetric(horizontal: 11),
                          onPressed: () => _open(item, context),
                        ),
                        const SizedBox(width: 7),
                      ],
                      PimpoOutlineButton(
                        label: 'SKIP',
                        icon: Icons.close_rounded,
                        color: PimpoColors.textMuted,
                        height: 30,
                        fontSize: 9.5,
                        radius: 10,
                        onPressed: () => controller.dismissActivity(item.id),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PulseComposer extends StatefulWidget {
  const _PulseComposer({required this.controller});

  final PimpoController controller;

  @override
  State<_PulseComposer> createState() => _PulseComposerState();
}

class _PulseComposerState extends State<_PulseComposer> {
  final TextEditingController _text = TextEditingController();
  final List<TextEditingController> _pollChoices = <TextEditingController>[
    TextEditingController(),
    TextEditingController(),
  ];
  bool _pollEnabled = false;
  int? _voiceSeconds;
  String? _photoBase64;
  bool _pickingPhoto = false;
  bool _sending = false;
  String _location = 'Riverside Market';

  static const List<String> _locations = <String>[
    'Riverside Market',
    'Community Hall',
    'Old Bridge',
    'Clock Tower',
    'Hilltop Relay',
  ];

  @override
  void dispose() {
    _text.dispose();
    for (final TextEditingController controller in _pollChoices) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _recordVoice() async {
    final int? seconds = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) => _VoiceNoteSheet(
        heading: 'Record a voice post',
        subtitle: 'Recorded locally and shared with your post.',
      ),
    );
    if (!mounted || seconds == null) return;
    setState(() => _voiceSeconds = seconds);
    showPimpoToast(context, 'Voice note attached • ${seconds}s');
  }

  Future<ImageSource?> _choosePhotoSource() {
    return showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) {
        Widget option(IconData icon, String label, String hint, ImageSource source) {
          return MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.of(sheetContext).pop(source),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: context.pField,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: context.pLine),
                ),
                child: Row(
                  children: <Widget>[
                    Icon(icon, size: 18, color: PimpoColors.mint),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(label, style: context.pStyle(size: 13, weight: FontWeight.w700)),
                          const SizedBox(height: 2),
                          Text(hint, style: context.pStyle(size: 11, color: context.pMuted)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: PimpoCard(
              radius: 20,
              padding: const EdgeInsets.all(12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 2, 4, 10),
                    child: Text(
                      'Add a photo',
                      style: context.pStyle(size: 14, weight: FontWeight.w800),
                    ),
                  ),
                  option(Icons.photo_camera_rounded, 'Camera', 'Take a new photo now', ImageSource.camera),
                  const SizedBox(height: 8),
                  option(Icons.photo_library_rounded, 'Gallery', 'Choose from your photos', ImageSource.gallery),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _pickPhoto() async {
    if (_pickingPhoto) return;
    final ImageSource? source = await _choosePhotoSource();
    if (!mounted || source == null) return;
    setState(() => _pickingPhoto = true);
    final bool cloudOnline = SupabaseService.online;
    try {
      final XFile? file = await ImagePicker().pickImage(
        source: source,
        maxWidth: cloudOnline ? 1080 : 480,
        imageQuality: cloudOnline ? 62 : 45,
      );
      if (!mounted) return;
      if (file == null) return;
      final Uint8List bytes = await file.readAsBytes();
      if (!mounted) return;
      if (bytes.isEmpty) {
        showPimpoToast(context, 'That photo could not be read.', coral: true);
        return;
      }
      final String encoded = base64Encode(bytes);
      if (encoded.length >= (cloudOnline ? 1200 * 1024 : _kMaxPhotoBase64Bytes)) {
        showPimpoToast(
          context,
          cloudOnline
              ? 'Photo is too large — try another image.'
              : 'Pick a smaller image — offline photos must stay under 75 KB.',
          coral: true,
        );
        return;
      }
      setState(() => _photoBase64 = encoded);
      showPimpoToast(
        context,
        cloudOnline ? 'Photo attached — it will upload when you post.' : 'Photo attached.',
      );
    } catch (_) {
      if (!mounted) return;
      showPimpoToast(
        context,
        source == ImageSource.camera
            ? 'Camera unavailable — try Gallery or check camera permission.'
            : (Platform.isLinux
                ? 'Photo picker unavailable on this Linux session.'
                : 'Could not open the photo picker.'),
        coral: true,
      );
    } finally {
      if (mounted) setState(() => _pickingPhoto = false);
    }
  }

  Future<void> _post() async {
    if (_sending) return;
    final String text = _text.text.trim();
    final List<String> pollOptions = _pollEnabled
        ? _pollChoices
            .map((TextEditingController c) => c.text.trim())
            .where((String value) => value.isNotEmpty)
            .toList()
        : const <String>[];
    if (_pollEnabled && pollOptions.length < 2) {
      showPimpoToast(context, 'Add at least 2 poll choices.', coral: true);
      return;
    }
    if (text.isEmpty && _voiceSeconds == null && _photoBase64 == null && !_pollEnabled) {
      showPimpoToast(context, 'Write an update or attach a voice note or photo first.', coral: true);
      return;
    }
    setState(() => _sending = true);
    String? imageUrl;
    if (_photoBase64 != null && SupabaseService.online) {
      final Uint8List? bytes = _decodePhotoBytes(_photoBase64);
      if (bytes != null) {
        imageUrl = await SupabaseService.uploadPulsePhoto(bytes);
      }
    }
    await widget.controller.createPulse(
      text,
      voiceSeconds: _voiceSeconds,
      location: _location,
      photoBase64: _photoBase64,
      imageUrl: imageUrl,
      pollOptions: pollOptions,
    );
    if (!mounted) return;
    _text.clear();
    for (final TextEditingController controller in _pollChoices) {
      controller.clear();
    }
    setState(() {
      _sending = false;
      _voiceSeconds = null;
      _photoBase64 = null;
      _pollEnabled = false;
    });
    showPimpoToast(context, 'Pulse sent — live on Supabase and syncing to neighbours.');
  }

  @override
  Widget build(BuildContext context) {
    final Uint8List? photoBytes = _decodePhotoBytes(_photoBase64);
    return PimpoCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              AvatarCircle(name: widget.controller.identity.name, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _text,
                  minLines: 2,
                  maxLines: 5,
                  style: context.pStyle(size: 13.5, height: 1.45),
                  decoration: InputDecoration(
                    hintText: 'Share an update with neighbours…',
                    hintStyle: context.pStyle(size: 13.5, color: context.pMuted),
                    filled: true,
                    fillColor: context.pField,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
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
                      borderSide: const BorderSide(color: PimpoColors.mint, width: 1.4),
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (_voiceSeconds != null) ...<Widget>[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
              decoration: BoxDecoration(
                color: PimpoColors.teal.withValues(alpha: context.pDark ? 0.14 : 0.12),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: PimpoColors.teal.withValues(alpha: 0.4)),
              ),
              child: Row(
                children: <Widget>[
                  const Icon(Icons.graphic_eq_rounded, size: 18, color: PimpoColors.mint),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Voice note attached • ${_voiceSeconds}s',
                      style: context.pStyle(size: 12.5, weight: FontWeight.w700),
                    ),
                  ),
                  PimpoIconButton(
                    icon: Icons.close_rounded,
                    size: 30,
                    onTap: () => setState(() => _voiceSeconds = null),
                  ),
                ],
              ),
            ),
          ],
          if (_photoBase64 != null) ...<Widget>[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
              decoration: BoxDecoration(
                color: PimpoColors.teal.withValues(alpha: context.pDark ? 0.14 : 0.12),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: PimpoColors.teal.withValues(alpha: 0.4)),
              ),
              child: Row(
                children: <Widget>[
                  if (photoBytes != null)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.memory(
                        photoBytes,
                        width: 52,
                        height: 52,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Container(
                          width: 52,
                          height: 52,
                          color: context.pField,
                          child: const Icon(Icons.broken_image_rounded, size: 18, color: PimpoColors.mint),
                        ),
                      ),
                    )
                  else
                    const Icon(Icons.image_rounded, size: 18, color: PimpoColors.mint),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _photoBase64 != null && SupabaseService.online
                          ? 'Photo attached — ready to upload'
                          : 'Photo attached',
                      style: context.pStyle(size: 12.5, weight: FontWeight.w700),
                    ),
                  ),
                  PimpoIconButton(
                    icon: Icons.close_rounded,
                    size: 30,
                    onTap: () => setState(() => _photoBase64 = null),
                  ),
                ],
              ),
            ),
          ],
          if (_pollEnabled) ...<Widget>[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: context.pField,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: PimpoColors.teal.withValues(alpha: 0.35)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const Icon(Icons.poll_rounded, size: 16, color: PimpoColors.mint),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text('Live poll', style: context.pStyle(size: 12.5, weight: FontWeight.w800)),
                      ),
                      Text(
                        '${_pollChoices.length}/4 choices',
                        style: context.pStyle(size: 10.5, color: context.pMuted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  for (int i = 0; i < _pollChoices.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: TextField(
                              controller: _pollChoices[i],
                              style: context.pStyle(size: 12.5),
                              decoration: InputDecoration(
                                hintText: 'Choice ${i + 1}',
                                hintStyle: context.pStyle(size: 12.5, color: context.pMuted),
                                isDense: true,
                                filled: true,
                                fillColor: context.pCard,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(color: context.pLine),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(color: context.pLine),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(color: PimpoColors.mint, width: 1.3),
                                ),
                              ),
                            ),
                          ),
                          if (_pollChoices.length > 2) ...<Widget>[
                            const SizedBox(width: 6),
                            PimpoIconButton(
                              icon: Icons.close_rounded,
                              size: 30,
                              onTap: () => setState(() {
                                final TextEditingController removed = _pollChoices.removeAt(i);
                                removed.dispose();
                              }),
                            ),
                          ],
                        ],
                      ),
                    ),
                  if (_pollChoices.length < 4)
                    MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        onTap: () => setState(() => _pollChoices.add(TextEditingController())),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              const Icon(Icons.add_rounded, size: 15, color: PimpoColors.mint),
                              const SizedBox(width: 5),
                              Text(
                                'Add choice',
                                style: context.pStyle(size: 11.5, weight: FontWeight.w700, color: context.pAccent),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              _ComposerChip(
                icon: _photoBase64 == null ? Icons.image_rounded : Icons.photo_library_rounded,
                label: _pickingPhoto
                    ? 'Opening…'
                    : (_photoBase64 == null ? 'Add photo' : 'Replace photo'),
                onTap: _pickingPhoto ? null : _pickPhoto,
              ),
              _ComposerChip(
                icon: Icons.mic_rounded,
                label: _voiceSeconds == null ? 'Voice note' : 'Re-record',
                onTap: _recordVoice,
              ),
              _ComposerChip(
                icon: Icons.poll_rounded,
                label: _pollEnabled ? 'Poll on' : 'Add Poll',
                onTap: () => setState(() => _pollEnabled = !_pollEnabled),
              ),
              _ComposerChip(
                icon: Icons.location_on_rounded,
                label: _location,
                onTap: () {
                  final int next = (_locations.indexOf(_location) + 1) % _locations.length;
                  setState(() => _location = _locations[next]);
                },
              ),
              const _ComposerChip(
                icon: Icons.photo_rounded,
                label: 'Add photo',
              ),
              GradientButton(
                label: _sending ? 'Sending…' : 'Post pulse',
                icon: Icons.send_rounded,
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                onPressed: _sending ? null : _post,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ComposerChip extends StatelessWidget {
  const _ComposerChip({required this.icon, required this.label, this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final Widget chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: context.pField,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.pLine),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 15, color: onTap == null ? context.pMuted : PimpoColors.mint),
          const SizedBox(width: 6),
          Text(label, style: context.pStyle(size: 11.5, weight: FontWeight.w600, color: context.pInk)),
        ],
      ),
    );
    if (onTap == null) return chip;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(onTap: onTap, child: chip),
    );
  }
}

class _VoiceNoteSheet extends StatefulWidget {
  const _VoiceNoteSheet({required this.heading, required this.subtitle});

  final String heading;
  final String subtitle;

  @override
  State<_VoiceNoteSheet> createState() => _VoiceNoteSheetState();
}

class _VoiceNoteSheetState extends State<_VoiceNoteSheet> {
  Timer? _timer;
  int _seconds = 0;
  bool _recording = true;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        if (_seconds < 90) {
          _seconds += 1;
        } else {
          _recording = false;
          _timer?.cancel();
        }
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _toggle() {
    setState(() {
      _recording = !_recording;
      if (_recording) {
        if (_seconds >= 90) _seconds = 0;
        _timer?.cancel();
        _timer = Timer.periodic(const Duration(seconds: 1), (_) {
          if (!mounted) return;
          setState(() {
            if (_seconds < 90) {
              _seconds += 1;
            } else {
              _recording = false;
              _timer?.cancel();
            }
          });
        });
      } else {
        _timer?.cancel();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final int shown = _seconds == 0 ? 1 : _seconds;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: PimpoCard(
          radius: 24,
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: context.pLine,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(height: 18),
              Text(widget.heading, style: context.pStyle(size: 18, weight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(
                widget.subtitle,
                textAlign: TextAlign.center,
                style: context.pStyle(size: 12, color: context.pMuted),
              ),
              const SizedBox(height: 22),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _recording ? PimpoColors.coral : context.pMuted,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _recording ? 'RECORDING' : 'PAUSED',
                    style: context.pStyle(
                      size: 11,
                      weight: FontWeight.w800,
                      letterSpacing: 1.0,
                      color: _recording ? PimpoColors.coral : context.pMuted,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    pimpoDuration(_seconds),
                    style: context.pStyle(size: 26, weight: FontWeight.w800, letterSpacing: -0.5),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 64,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: List<Widget>.generate(27, (int i) {
                    final double wave = (math.sin(i * 0.7) * 0.5 + 0.5) * (0.35 + (i % 5) * 0.14);
                    final double factor = _recording ? wave : 0.22;
                    return Container(
                      width: 4,
                      height: 8 + 44 * factor,
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      decoration: BoxDecoration(
                        color: (i + _seconds) % 4 == 0
                            ? PimpoColors.coral
                            : PimpoColors.mint.withValues(alpha: 0.75),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    );
                  }),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: <Widget>[
                  Expanded(
                    child: GradientButton(
                      label: _recording ? 'Pause' : 'Resume',
                      icon: _recording ? Icons.pause_rounded : Icons.mic_rounded,
                      height: 46,
                      expand: true,
                      gradient: LinearGradient(
                        colors: <Color>[context.pField, context.pField],
                      ),
                      foreground: context.pInk,
                      onPressed: _toggle,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: GradientButton(
                      label: 'Attach note',
                      icon: Icons.check_rounded,
                      height: 46,
                      expand: true,
                      onPressed: () => Navigator.of(context).pop(shown),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FeedList extends StatelessWidget {
  const _FeedList({required this.controller, required this.filter});

  final PimpoController controller;
  final String filter;

  List<PulsePost> _filteredPosts() {
    final List<PulsePost> all = controller.pulsePosts;
    switch (filter) {
      case 'Photos':
        return all
            .where((PulsePost p) =>
                p.photoBase64 != null || (p.imageUrl != null && p.imageUrl!.trim().isNotEmpty))
            .toList();
      case 'For You':
        final List<PulsePost> ranked = List<PulsePost>.of(all)
          ..sort((PulsePost a, PulsePost b) {
            final int scoreA = a.likes + a.comments.length * 2 + (a.photoBase64 != null || (a.imageUrl ?? '').isNotEmpty ? 2 : 0);
            final int scoreB = b.likes + b.comments.length * 2 + (b.photoBase64 != null || (b.imageUrl ?? '').isNotEmpty ? 2 : 0);
            if (scoreA != scoreB) return scoreB.compareTo(scoreA);
            return b.createdAt.compareTo(a.createdAt);
          });
        return ranked;
      default:
        return all;
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<PulsePost> posts = _filteredPosts();
    if (posts.isEmpty) {
      return PimpoEmptyState(
        title: filter == 'All' || filter == 'For You' ? 'No posts yet' : 'No $filter posts yet',
        message: filter == 'All' || filter == 'For You'
            ? 'Share the first update with your community.'
            : 'Try another filter or pull down to refresh the feed.',
        icon: Icons.dynamic_feed_rounded,
      );
    }
    return Column(
      children: <Widget>[
        for (int i = 0; i < posts.length; i++) ...<Widget>[
          _PulsePostCard(controller: controller, post: posts[i]),
          if (i != posts.length - 1) const SizedBox(height: 14),
        ],
      ],
    );
  }
}

class _PulsePostCard extends StatefulWidget {
  const _PulsePostCard({required this.controller, required this.post});

  final PimpoController controller;
  final PulsePost post;

  @override
  State<_PulsePostCard> createState() => _PulsePostCardState();
}

class _PulsePostCardState extends State<_PulsePostCard> {
  final TextEditingController _comment = TextEditingController();
  bool _showAllComments = false;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  void _submitComment() {
    final String text = _comment.text.trim();
    if (text.isEmpty) return;
    widget.controller.addPulseComment(widget.post.id, text);
    _comment.clear();
    setState(() => _showAllComments = true);
  }

  bool get _isOwn => widget.post.authorId == widget.controller.selfId;

  bool get _canDelete => _isOwn || widget.controller.isAdmin;

  void _openAuthorProfile() {
    final PimpoController c = widget.controller;
    final PulsePost post = widget.post;
    String handle = post.authorHandle.trim();
    while (handle.startsWith('@')) {
      handle = handle.substring(1);
    }
    UserProfile? profile;
    final String id = post.authorId.trim();
    if (id.isNotEmpty) {
      profile = c.profiles[id];
      if (profile == null && id == c.selfId) profile = c.myProfile;
    }
    if (profile == null && handle.isNotEmpty) {
      for (final UserProfile p in c.profiles.values) {
        if (p.handle.toLowerCase() == handle.toLowerCase()) {
          profile = p;
          break;
        }
      }
    }
    if (profile == null) {
      final bool own = id.isNotEmpty && id == c.selfId;
      profile = UserProfile(
        id: id,
        handle: handle,
        displayName: post.authorName.trim().isEmpty ? 'Neighbour' : post.authorName.trim(),
        bio: own ? (c.myProfile?.bio ?? '') : '',
        area: own ? c.myArea : '',
        avatarBase64: own ? (c.myProfile?.avatarBase64 ?? '') : '',
        presenceMode: own ? c.presenceMode : 'online',
        realOnline: own ? c.myRealOnline : false,
      );
    }
    showUserProfileSheet(context, c, profile);
  }

  Future<void> _showActions(BuildContext context) async {
    final PimpoController c = widget.controller;
    final PulsePost post = widget.post;
    final String? action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: PimpoCard(
            radius: 20,
            padding: const EdgeInsets.all(10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
                  child: Text(
                    'Post actions',
                    style: context.pStyle(size: 13.5, weight: FontWeight.w800),
                  ),
                ),
                _actionRow(
                  sheetContext,
                  icon: Icons.copy_rounded,
                  label: 'Copy',
                  value: 'copy',
                  color: context.pInk,
                ),
                if (_isOwn)
                  _actionRow(
                    sheetContext,
                    icon: Icons.edit_rounded,
                    label: 'Edit',
                    value: 'edit',
                    color: PimpoColors.mint,
                  ),
                if (_canDelete)
                  _actionRow(
                    sheetContext,
                    icon: Icons.delete_outline_rounded,
                    label: 'Delete',
                    value: 'delete',
                    color: PimpoColors.coral,
                  ),
                _actionRow(
                  sheetContext,
                  icon: Icons.flag_rounded,
                  label: 'Report',
                  value: 'report',
                  color: PimpoColors.amber,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case 'copy':
        await c.copyToClipboard(post.text);
        if (!context.mounted) return;
        showPimpoToast(context, 'Post copied.');
      case 'edit':
        await _editPost(context);
      case 'delete':
        await _deletePost(context);
      case 'report':
        await _reportPost(context);
    }
  }

  Widget _actionRow(
    BuildContext sheetContext, {
    required IconData icon,
    required String label,
    required String value,
    required Color color,
  }) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.of(sheetContext).pop(value),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          margin: const EdgeInsets.only(bottom: 6),
          decoration: BoxDecoration(
            color: context.pField,
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: context.pLine),
          ),
          child: Row(
            children: <Widget>[
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 10),
              Text(label, style: context.pStyle(size: 13, weight: FontWeight.w700)),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _editPost(BuildContext context) async {
    final TextEditingController field = TextEditingController(text: widget.post.text);
    final String? updated = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: context.pCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Edit post', style: context.pStyle(size: 16, weight: FontWeight.w800)),
        content: TextField(
          controller: field,
          autofocus: true,
          minLines: 2,
          maxLines: 6,
          style: context.pStyle(size: 13.5),
          decoration: pimpoFieldDecoration(dialogContext, 'What’s on your mind?', maxLines: 4),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text('Cancel', style: context.pStyle(size: 12.5, weight: FontWeight.w700, color: context.pMuted)),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(field.text.trim()),
            child: Text('Save', style: context.pStyle(size: 12.5, weight: FontWeight.w800, color: PimpoColors.mint)),
          ),
        ],
      ),
    );
    field.dispose();
    if (updated == null || updated.isEmpty || !context.mounted) return;
    final bool ok = await widget.controller.editPulse(widget.post.id, updated);
    if (!context.mounted) return;
    showPimpoToast(
      context,
      ok ? 'Post updated.' : 'Could not update this post.',
      coral: !ok,
    );
  }

  Future<void> _deletePost(BuildContext context) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: context.pCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Delete post?', style: context.pStyle(size: 16, weight: FontWeight.w800)),
        content: Text(
          'This removes the post for everyone and syncs the deletion live.',
          style: context.pStyle(size: 12.5, color: context.pMuted, height: 1.45),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text('Cancel', style: context.pStyle(size: 12.5, weight: FontWeight.w700, color: context.pMuted)),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text('Delete', style: context.pStyle(size: 12.5, weight: FontWeight.w800, color: PimpoColors.coral)),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final bool ok = await widget.controller.deletePulse(widget.post.id);
    if (!context.mounted) return;
    if (ok) {
      showPimpoToast(context, 'Post deleted.');
    } else {
      showPimpoToast(context, 'Could not delete this post.', coral: true);
    }
  }

  Future<void> _reportPost(BuildContext context) async {
    const List<String> reasons = <String>[
      'Spam or scam',
      'Harassment or bullying',
      'Misinformation',
      'Inappropriate content',
    ];
    final String? reason = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: PimpoCard(
            radius: 20,
            padding: const EdgeInsets.all(10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
                  child: Text('Report post', style: context.pStyle(size: 13.5, weight: FontWeight.w800)),
                ),
                for (final String r in reasons)
                  _actionRow(
                    sheetContext,
                    icon: Icons.flag_outlined,
                    label: r,
                    value: r,
                    color: PimpoColors.amber,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (reason == null || !context.mounted) return;
    await widget.controller.reportPost(widget.post.id, reason);
    if (!context.mounted) return;
    showPimpoToast(context, 'Report sent to admins.');
  }

  @override
  Widget build(BuildContext context) {
    final PulsePost post = widget.post;
    final bool relayed = post.delivery == DeliveryState.relayed;
    final Uint8List? photoBytes = _decodePhotoBytes(post.photoBase64);
    final String? imageUrl = post.imageUrl;
    final bool hasImage = (imageUrl != null && imageUrl.trim().isNotEmpty) || photoBytes != null;
    final List<PulseComment> comments = post.comments;
    final bool hasMore = comments.length > 2 && !_showAllComments;
    final List<PulseComment> visible = hasMore ? comments.sublist(comments.length - 2) : comments;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onLongPress: () => _showActions(context),
      child: PimpoCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _openAuthorProfile,
                child: AvatarCircle(name: post.authorName, size: 42),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Wrap(
                      spacing: 7,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _openAuthorProfile,
                          child: Text(post.authorName, style: context.pStyle(size: 14, weight: FontWeight.w800)),
                        ),
                        if (post.humanPosted)
                          PimpoBadge(
                            label: 'HUMAN-POSTED',
                            color: PimpoColors.mint,
                            icon: Icons.person_rounded,
                            fontSize: 9,
                          )
                        else
                          PimpoBadge(
                            label: 'PIMP.BOT',
                            color: PimpoColors.sky,
                            icon: Icons.smart_toy_rounded,
                            fontSize: 9,
                          ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: <Widget>[
                        Icon(Icons.place_rounded, size: 13, color: context.pMuted),
                        const SizedBox(width: 3),
                        Expanded(
                          child: Text(
                            '${post.location.isEmpty ? 'Nearby' : post.location} • ${pimpoAgo(post.createdAt)}${post.editedAt != null ? ' • Edited' : ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.pStyle(size: 11.5, color: context.pMuted),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              if (post.location.trim().isNotEmpty && post.location.length < 28) ...<Widget>[
                PimpoBadge(label: post.location, color: PimpoColors.teal, fontSize: 9.5),
                const SizedBox(width: 4),
              ],
              PimpoIconButton(
                icon: Icons.more_vert_rounded,
                tooltip: 'Post actions',
                size: 32,
                background: Colors.transparent,
                borderColor: Colors.transparent,
                color: context.pMuted,
                onTap: () => _showActions(context),
              ),
            ],
          ),
          if (post.text.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            Text(post.text, style: context.pStyle(size: 13.5, height: 1.55)),
          ],
          if (post.poll != null) ...<Widget>[
            const SizedBox(height: 12),
            _PostPoll(controller: widget.controller, post: post),
          ],
          if (hasImage) ...<Widget>[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: (imageUrl != null && imageUrl.trim().isNotEmpty)
                  ? Image.network(
                      imageUrl,
                      width: double.infinity,
                      height: 220,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                      errorBuilder: (_, __, ___) => photoBytes != null
                          ? Image.memory(
                              photoBytes,
                              width: double.infinity,
                              height: 220,
                              fit: BoxFit.cover,
                              gaplessPlayback: true,
                              errorBuilder: (_, __, ___) => _photoBroken(context),
                            )
                          : _photoBroken(context),
                    )
                  : Image.memory(
                      photoBytes!,
                      width: double.infinity,
                      height: 220,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                      errorBuilder: (_, __, ___) => _photoBroken(context),
                    ),
            ),
          ],
          if (post.voiceSeconds != null) ...<Widget>[
            const SizedBox(height: 12),
            WaveformPlayer(
              seconds: post.voiceSeconds!,
              seed: post.voiceSeed,
              activeColor: PimpoColors.teal,
              inactiveColor: context.pLine,
              labelColor: context.pInk,
              background: context.pField,
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Icon(
                relayed ? Icons.check_circle_rounded : Icons.sensors_rounded,
                size: 14,
                color: relayed ? PimpoColors.mint : PimpoColors.amber,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  relayed
                      ? 'Sent • ${post.hops} hop${post.hops == 1 ? '' : 's'}'
                      : 'Sending…',
                  style: context.pStyle(
                    size: 11,
                    weight: FontWeight.w600,
                    color: relayed ? context.pAccent : context.pMuted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final String emoji in PimpoController.quickReactions)
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: () => widget.controller.toggleReaction(post.id, emoji),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: post.myReactions.contains(emoji)
                            ? PimpoColors.teal.withValues(alpha: context.pDark ? 0.22 : 0.14)
                            : context.pField,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: post.myReactions.contains(emoji)
                              ? PimpoColors.teal.withValues(alpha: 0.55)
                              : context.pLine,
                        ),
                      ),
                      child: Text(
                        '$emoji ${post.reactions[emoji] ?? 0}',
                        style: context.pStyle(
                          size: 12,
                          weight: FontWeight.w700,
                          color: post.myReactions.contains(emoji) ? context.pAccent : context.pInk,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Container(height: 1, color: context.pLine),
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              _PostAction(
                icon: post.likedByMe ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                label: '${post.likes}',
                color: post.likedByMe ? PimpoColors.coral : context.pMuted,
                onTap: () => widget.controller.toggleLike(post.id),
              ),
              const SizedBox(width: 4),
              _PostAction(
                icon: Icons.chat_bubble_outline_rounded,
                label: '${post.comments.length}',
                color: context.pMuted,
                onTap: () => setState(() => _showAllComments = !_showAllComments),
              ),
              const SizedBox(width: 4),
              _PostAction(
                icon: Icons.bolt_rounded,
                label: post.boostedByMe ? 'Boosted • ${post.relays}' : 'Boost • ${post.relays}',
                color: post.boostedByMe ? PimpoColors.mint : context.pMuted,
                onTap: () async {
                  if (post.boostedByMe) {
                    showPimpoToast(context, 'Already boosted on this device.');
                    return;
                  }
                  await widget.controller.boostPost(post.id);
                  if (!context.mounted) return;
                  showPimpoToast(context, 'Boosted — relay priority raised for this pulse.');
                },
              ),
            ],
          ),
          if (visible.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
              decoration: BoxDecoration(
                color: context.pField,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (hasMore)
                    Padding(
                      padding: const EdgeInsets.only(top: 8, bottom: 2),
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                          onTap: () => setState(() => _showAllComments = true),
                          child: Text(
                            'View all ${comments.length} comments',
                            style: context.pStyle(size: 11.5, weight: FontWeight.w700, color: context.pAccent),
                          ),
                        ),
                      ),
                    ),
                  for (final PulseComment comment in visible)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          AvatarCircle(name: comment.author, size: 24),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  '${comment.author} • ${pimpoAgo(comment.createdAt)}',
                                  style: context.pStyle(size: 10.5, weight: FontWeight.w700, color: context.pMuted),
                                ),
                                const SizedBox(height: 2),
                                Text(comment.text, style: context.pStyle(size: 12.5, height: 1.4)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              AvatarCircle(name: widget.controller.identity.name, size: 28),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _comment,
                  style: context.pStyle(size: 12.5),
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _submitComment(),
                  decoration: InputDecoration(
                    hintText: 'Add a comment…',
                    hintStyle: context.pStyle(size: 12.5, color: context.pMuted),
                    isDense: true,
                    filled: true,
                    fillColor: context.pField,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(13),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              PimpoIconButton(
                icon: Icons.send_rounded,
                size: 34,
                background: PimpoColors.teal.withValues(alpha: 0.16),
                color: PimpoColors.mint,
                onTap: _submitComment,
              ),
            ],
          ),
        ],
      ),
      ),
    );
  }
}

class _PostPoll extends StatelessWidget {
  const _PostPoll({required this.controller, required this.post});

  final PimpoController controller;
  final PulsePost post;

  @override
  Widget build(BuildContext context) {
    final PulsePoll poll = post.poll!;
    final int total = poll.totalVotes;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.pField,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.pLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(Icons.poll_rounded, size: 15, color: PimpoColors.mint),
              const SizedBox(width: 6),
              Text(
                'LIVE POLL',
                style: context.pStyle(
                  size: 10,
                  weight: FontWeight.w800,
                  letterSpacing: 0.8,
                  color: context.pAccent,
                ),
              ),
              const Spacer(),
              Text(
                '$total vote${total == 1 ? '' : 's'}',
                style: context.pStyle(size: 10.5, weight: FontWeight.w600, color: context.pMuted),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (int i = 0; i < poll.options.length; i++)
            Padding(
              padding: EdgeInsets.only(bottom: i == poll.options.length - 1 ? 0 : 8),
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  final double pct = total == 0 ? 0 : poll.votes[i] / total;
                  final bool selected = post.myVoteIndex == i;
                  return MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => controller.votePoll(post.id, i),
                      child: Container(
                        height: 38,
                        decoration: BoxDecoration(
                          color: context.pCard,
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(
                            color: selected ? PimpoColors.teal : context.pLine,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Stack(
                          children: <Widget>[
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              width: constraints.maxWidth * pct,
                              decoration: BoxDecoration(
                                color: PimpoColors.teal.withValues(alpha: selected ? 0.34 : 0.18),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              child: Row(
                                children: <Widget>[
                                  Icon(
                                    selected
                                        ? Icons.check_circle_rounded
                                        : Icons.radio_button_unchecked_rounded,
                                    size: 14,
                                    color: selected ? PimpoColors.mint : context.pMuted,
                                  ),
                                  const SizedBox(width: 7),
                                  Expanded(
                                    child: Text(
                                      poll.options[i],
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.pStyle(
                                        size: 12.5,
                                        weight: selected ? FontWeight.w800 : FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    '${(pct * 100).round()}%',
                                    style: context.pStyle(
                                      size: 11.5,
                                      weight: FontWeight.w800,
                                      color: selected ? context.pAccent : context.pInk,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _PostAction extends StatelessWidget {
  const _PostAction({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 17, color: color),
              const SizedBox(width: 5),
              Text(label, style: context.pStyle(size: 11.5, weight: FontWeight.w700, color: color)),
            ],
          ),
        ),
      ),
    );
  }
}

class _PulseSidebar extends StatelessWidget {
  const _PulseSidebar({required this.controller});

  final PimpoController controller;

  @override
  Widget build(BuildContext context) {
    final int comments = controller.pulsePosts.fold<int>(0, (int s, PulsePost p) => s + p.comments.length);
    final int voices = controller.pulsePosts.where((PulsePost p) => p.voiceSeconds != null).length;
    return Column(
      children: <Widget>[
        PimpoCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const Icon(Icons.sensors_rounded, size: 17, color: PimpoColors.mint),
                  const SizedBox(width: 8),
                  Text('Community pulse', style: context.pStyle(size: 13, weight: FontWeight.w800)),
                ],
              ),
              const SizedBox(height: 14),
              _SidebarStat(label: 'Active people', value: '${controller.nearbyActiveUsers.length}', icon: Icons.people_alt_rounded),
              _SidebarStat(label: 'Pulse posts', value: '${controller.pulsePosts.length} • $comments replies', icon: Icons.forum_rounded),
              _SidebarStat(label: 'Photo posts', value: '${controller.pulsePosts.where((PulsePost p) => p.photoBase64 != null || (p.imageUrl ?? '').isNotEmpty).length}', icon: Icons.photo_rounded),
              _SidebarStat(label: 'Voice updates', value: '$voices', icon: Icons.graphic_eq_rounded),
            ],
          ),
        ),
        const SizedBox(height: 14),
        PimpoCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('Trending locally', style: context.pStyle(size: 13, weight: FontWeight.w800)),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: const <Widget>[
                  PimpoBadge(label: '#water', color: PimpoColors.sky, filled: false),
                  PimpoBadge(label: '#oldbridge', color: PimpoColors.mint, filled: false),
                  PimpoBadge(label: '#charging', color: PimpoColors.amber, filled: false),
                  PimpoBadge(label: '#rides', color: PimpoColors.coral, filled: false),
                  PimpoBadge(label: '#swap', color: PimpoColors.teal, filled: false),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                'Pulses stay as human-posted unless pimp.bot drafts them — and drafts always wait for your approval.',
                style: context.pStyle(size: 11.5, color: context.pMuted, height: 1.45),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        PimpoCard(
          gradient: LinearGradient(
            colors: <Color>[
              PimpoColors.midnight,
              PimpoColors.darkCardAlt,
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderColor: PimpoColors.darkBorder,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  PimpoBot(size: 46),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'pimp.bot tip',
                          style: context.pStyle(size: 13, weight: FontWeight.w800, color: Colors.white),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Short, specific pulses relay faster and use fewer hops.',
                          style: context.pStyle(size: 11.5, color: PimpoColors.darkMuted, height: 1.4),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SidebarStat extends StatelessWidget {
  const _SidebarStat({required this.label, required this.value, required this.icon});

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 11),
      child: Row(
        children: <Widget>[
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: context.pField,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 15, color: PimpoColors.mint),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(label, style: context.pStyle(size: 12, color: context.pMuted)),
          ),
          Text(value, style: context.pStyle(size: 12, weight: FontWeight.w800)),
        ],
      ),
    );
  }
}
