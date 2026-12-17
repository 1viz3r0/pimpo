import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../core/app_state.dart';
import '../core/platform_links.dart';
import '../core/theme.dart';
import '../core/update_checker.dart';
import '../core/widgets.dart';
import 'auth_screens.dart' show pimpoFieldDecoration;

const int _kMaxAvatarBytes = 40 * 1024;

class _AccentOption {
  const _AccentOption(this.hex, this.label, this.color);

  final String hex;
  final String label;
  final Color color;
}

const List<_AccentOption> _kAccentOptions = <_AccentOption>[
  _AccentOption('#00F0C8', 'Teal', PimpoColors.teal),
  _AccentOption('#02C39A', 'Mint', PimpoColors.mint),
  _AccentOption('#FF6B4A', 'Coral', PimpoColors.coral),
  _AccentOption('#FF8A5B', 'Warm', PimpoColors.warmCoral),
  _AccentOption('#5CC8FF', 'Sky', PimpoColors.sky),
  _AccentOption('#FFC857', 'Amber', PimpoColors.amber),
  _AccentOption('#9B8CFF', 'Violet', Color(0xFF9B8CFF)),
  _AccentOption('#5B7CFA', 'Blue', Color(0xFF5B7CFA)),
];

Color _accentColorFromHex(String raw) {
  final String clean = raw.trim().replaceFirst('#', '');
  if (clean.length == 6) {
    final int? value = int.tryParse('FF$clean', radix: 16);
    if (value != null) return Color(value);
  }
  return PimpoColors.mint;
}

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late final TextEditingController _name;
  late final TextEditingController _handle;
  late final TextEditingController _bio;
  late final TextEditingController _statusText;
  late final TextEditingController _area;
  late final TextEditingController _interests;
  String _avatarBase64 = '';
  String _accentColor = '#02C39A';
  bool _saving = false;
  bool _pickingAvatar = false;
  final Set<String> _reviewing = <String>{};

  @override
  void initState() {
    super.initState();
    final UserProfile? own = widget.controller.myProfile;
    _name = TextEditingController(text: own?.displayName ?? widget.controller.displayName);
    _handle = TextEditingController(text: own?.handle ?? widget.controller.handle);
    _bio = TextEditingController(text: own?.bio ?? '');
    _statusText = TextEditingController(text: own?.statusText ?? '');
    _area = TextEditingController(text: own?.area ?? widget.controller.myArea);
    _interests = TextEditingController(text: (own?.interests ?? const <String>[]).join(', '));
    _avatarBase64 = own?.avatarBase64 ?? '';
    _accentColor = (own?.accentColor.trim().isNotEmpty == true) ? own!.accentColor.trim() : '#02C39A';
  }

  @override
  void dispose() {
    _name.dispose();
    _handle.dispose();
    _bio.dispose();
    _statusText.dispose();
    _area.dispose();
    _interests.dispose();
    super.dispose();
  }

  Uint8List? _decodeAvatar(String raw) {
    if (raw.trim().isEmpty) return null;
    try {
      return base64Decode(raw);
    } catch (_) {
      return null;
    }
  }

  Future<void> _pickAvatar() async {
    if (_pickingAvatar) return;
    final ImageSource? source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) => SafeArea(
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
                    'Choose profile photo',
                    style: context.pStyle(size: 14, weight: FontWeight.w800),
                  ),
                ),
                _sourceOption(
                  sheetContext,
                  Icons.photo_library_rounded,
                  'Gallery',
                  'Pick from your photos',
                  ImageSource.gallery,
                ),
                const SizedBox(height: 8),
                _sourceOption(
                  sheetContext,
                  Icons.photo_camera_rounded,
                  'Camera',
                  'Take a new photo',
                  ImageSource.camera,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted || source == null) return;
    setState(() => _pickingAvatar = true);
    try {
      final XFile? file = await ImagePicker().pickImage(
        source: source,
        maxWidth: 256,
        maxHeight: 256,
        imageQuality: 55,
      );
      if (!mounted) return;
      if (file == null) return;
      final Uint8List bytes = await file.readAsBytes();
      if (!mounted) return;
      if (bytes.isEmpty) {
        showPimpoToast(context, 'That photo could not be read.', coral: true);
        return;
      }
      if (bytes.length > _kMaxAvatarBytes) {
        showPimpoToast(
          context,
          'Photo is ${(bytes.length / 1024).toStringAsFixed(0)} KB — avatars must be under 40 KB. Try another.',
          coral: true,
        );
        return;
      }
      setState(() => _avatarBase64 = base64Encode(bytes));
      showPimpoToast(context, 'Photo ready (${(bytes.length / 1024).toStringAsFixed(0)} KB). Tap Save Changes.');
    } catch (_) {
      if (!mounted) return;
      showPimpoToast(
        context,
        source == ImageSource.camera ? 'Camera unavailable — try Gallery.' : 'Could not open the photo picker.',
        coral: true,
      );
    } finally {
      if (mounted) setState(() => _pickingAvatar = false);
    }
  }

  Widget _sourceOption(BuildContext sheetContext, IconData icon, String title, String hint, ImageSource source) {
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
                    Text(title, style: context.pStyle(size: 13, weight: FontWeight.w700)),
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

  Future<void> _saveProfile() async {
    if (_saving) return;
    final String cleanHandle = _handle.text.trim().replaceFirst(RegExp(r'^@+'), '').toLowerCase();
    if (cleanHandle.isEmpty) {
      showPimpoToast(context, 'Choose an @handle with letters, numbers, _ or .', coral: true);
      return;
    }
    if (_name.text.trim().isEmpty) {
      showPimpoToast(context, 'Enter a display name.', coral: true);
      return;
    }
    final List<String> interests = _interests.text
        .split(RegExp(r'[,\n;]'))
        .map((String item) => item.trim())
        .where((String item) => item.isNotEmpty)
        .toSet()
        .take(12)
        .toList();
    setState(() => _saving = true);
    final bool synced = await widget.controller.updateFullProfile(
      displayName: _name.text,
      handle: cleanHandle,
      bio: _bio.text,
      statusText: _statusText.text,
      accentColor: _accentColor,
      interests: interests,
      area: _area.text,
      avatarBase64: _avatarBase64,
    );
    if (!mounted) return;
    setState(() {
      _saving = false;
      _handle.text = cleanHandle;
      _interests.text = interests.join(', ');
    });
    if (cleanHandle.isEmpty) {
      showPimpoToast(context, 'Handle could not be saved — use letters, numbers, _ or .', coral: true);
      return;
    }
    showPimpoToast(
      context,
      synced ? 'Profile saved.' : 'Profile saved locally — will sync when online.',
    );
  }

  Future<void> _signOut() async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: context.pCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Sign out?', style: context.pStyle(size: 17, weight: FontWeight.w800)),
        content: Text(
          'You will need your email and password to log back in.',
          style: context.pStyle(size: 13, color: context.pMuted, height: 1.45),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text('Cancel', style: context.pStyle(size: 12.5, weight: FontWeight.w700, color: context.pMuted)),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text('Sign Out', style: context.pStyle(size: 12.5, weight: FontWeight.w800, color: PimpoColors.coral)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await widget.controller.signOut();
  }

  Future<void> _reviewProfile(UserProfile profile, String status) async {
    if (_reviewing.contains(profile.id)) return;
    setState(() => _reviewing.add(profile.id));
    final bool ok = await widget.controller.setProfileStatus(profile.id, status);
    if (!mounted) return;
    setState(() => _reviewing.remove(profile.id));
    if (ok) {
      showPimpoToast(context, status == 'approved' ? '${profile.displayName} approved.' : '${profile.displayName} rejected.');
    } else {
      showPimpoToast(context, 'Could not update approval — check connection and try again.', coral: true);
    }
  }

  Future<void> _copyUpdateLink() async {
    final UpdateInfo? info = widget.controller.availableUpdate;
    if (info == null) return;
    final String link = info.apkUrl.trim().isNotEmpty ? info.apkUrl : info.htmlUrl;
    await Clipboard.setData(ClipboardData(text: link));
    if (!mounted) return;
    showPimpoToast(context, 'Download link copied.');
  }

  Future<void> _openUpdateLink() async {
    final UpdateInfo? info = widget.controller.availableUpdate;
    if (info == null) return;
    final String link = info.apkUrl.trim().isNotEmpty ? info.apkUrl : info.htmlUrl;
    final bool opened = await openExternalUrl(link);
    if (!mounted) return;
    if (!opened) {
      await Clipboard.setData(ClipboardData(text: link));
      if (!mounted) return;
      showPimpoToast(context, 'Could not open browser — link copied instead.', coral: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final PimpoController c = widget.controller;
    final Color accent = _accentColorFromHex(_accentColor);
    final Uint8List? avatarBytes = _decodeAvatar(_avatarBase64);
    final String status = c.accountStatus;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(14, 22, 14, 40),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(Icons.person_rounded, size: 19, color: accent),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text('Profile', style: context.pStyle(size: 24, weight: FontWeight.w800, letterSpacing: -0.4)),
                        const SizedBox(height: 2),
                        Text(
                          'Make your profile yours and manage your account.',
                          style: context.pStyle(size: 12.5, color: context.pMuted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              PimpoCard(
                radius: 22,
                padding: EdgeInsets.zero,
                child: Column(
                  children: <Widget>[
                    Container(
                      height: 86,
                      decoration: BoxDecoration(
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
                        gradient: LinearGradient(
                          colors: <Color>[
                            accent.withValues(alpha: context.pDark ? 0.36 : 0.28),
                            PimpoColors.midnight.withValues(alpha: context.pDark ? 0.2 : 0.08),
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                      ),
                    ),
                    Transform.translate(
                      offset: const Offset(0, -36),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
                        child: Column(
                          children: <Widget>[
                            Stack(
                              clipBehavior: Clip.none,
                              children: <Widget>[
                                Container(
                                  padding: const EdgeInsets.all(3),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: context.pCard,
                                    boxShadow: <BoxShadow>[
                                      BoxShadow(
                                        color: accent.withValues(alpha: 0.32),
                                        blurRadius: 18,
                                        offset: const Offset(0, 6),
                                      ),
                                    ],
                                  ),
                                  child: avatarBytes != null
                                      ? ClipOval(
                                          child: Image.memory(
                                            avatarBytes,
                                            width: 86,
                                            height: 86,
                                            fit: BoxFit.cover,
                                            gaplessPlayback: true,
                                            errorBuilder: (_, __, ___) => AvatarCircle(name: _name.text, size: 86),
                                          ),
                                        )
                                      : AvatarCircle(name: _name.text.isEmpty ? c.displayName : _name.text, size: 86),
                                ),
                                Positioned(
                                  right: -4,
                                  bottom: -2,
                                  child: PimpoIconButton(
                                    icon: Icons.camera_alt_rounded,
                                    tooltip: 'Change profile photo',
                                    size: 34,
                                    background: accent,
                                    borderColor: context.pCard,
                                    color: PimpoColors.ink,
                                    onTap: _pickingAvatar ? null : _pickAvatar,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              _name.text.trim().isEmpty ? c.displayName : _name.text.trim(),
                              textAlign: TextAlign.center,
                              style: context.pStyle(size: 19, weight: FontWeight.w800),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '@${_handle.text.trim().replaceFirst(RegExp(r'^@+'), '')}',
                              style: context.pStyle(size: 12.5, weight: FontWeight.w700, color: accent),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              alignment: WrapAlignment.center,
                              children: <Widget>[
                                PimpoBadge(
                                  label: status == 'approved' ? 'Approved' : (status == 'rejected' ? 'Rejected' : 'Pending'),
                                  color: status == 'approved'
                                      ? PimpoColors.mint
                                      : (status == 'rejected' ? PimpoColors.coral : PimpoColors.amber),
                                  icon: status == 'approved'
                                      ? Icons.verified_rounded
                                      : (status == 'rejected' ? Icons.block_rounded : Icons.hourglass_top_rounded),
                                  fontSize: 10,
                                ),
                                if (c.isAdmin)
                                  const PimpoBadge(
                                    label: 'Owner',
                                    color: PimpoColors.teal,
                                    icon: Icons.shield_rounded,
                                    fontSize: 10,
                                  ),
                                if (c.accountEmail.isNotEmpty)
                                  PimpoBadge(
                                    label: c.accountEmail,
                                    color: PimpoColors.sky,
                                    icon: Icons.mail_rounded,
                                    fontSize: 10,
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '${(_avatarBase64.isEmpty ? 0 : (avatarBytes?.length ?? 0) / 1024).toStringAsFixed(1)} KB / 40 KB avatar limit',
                              style: context.pStyle(size: 10.5, color: context.pMuted),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              alignment: WrapAlignment.center,
                              children: <Widget>[
                                GradientButton(
                                  label: _pickingAvatar ? 'Choosing…' : (_avatarBase64.isEmpty ? 'Upload Photo' : 'Change Photo'),
                                  icon: Icons.photo_camera_rounded,
                                  height: 40,
                                  fontSize: 12,
                                  padding: const EdgeInsets.symmetric(horizontal: 14),
                                  onPressed: _pickingAvatar ? null : _pickAvatar,
                                ),
                                if (_avatarBase64.isNotEmpty)
                                  GradientButton(
                                    label: 'Remove Photo',
                                    icon: Icons.delete_outline_rounded,
                                    height: 40,
                                    fontSize: 12,
                                    padding: const EdgeInsets.symmetric(horizontal: 14),
                                    gradient: LinearGradient(colors: <Color>[context.pField, context.pField]),
                                    foreground: context.pInk,
                                    onPressed: () => setState(() => _avatarBase64 = ''),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              PimpoCard(
                radius: 20,
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('Edit Profile', style: context.pStyle(size: 15, weight: FontWeight.w800)),
                    const SizedBox(height: 12),
                    _label(context, 'Display name'),
                    TextField(
                      controller: _name,
                      style: context.pStyle(size: 13.5),
                      decoration: pimpoFieldDecoration(context, 'How people see you'),
                    ),
                    const SizedBox(height: 12),
                    _label(context, 'Handle'),
                    TextField(
                      controller: _handle,
                      style: context.pStyle(size: 13.5),
                      decoration: pimpoFieldDecoration(context, 'your_handle', prefixText: '@'),
                    ),
                    const SizedBox(height: 12),
                    _label(context, 'Bio'),
                    TextField(
                      controller: _bio,
                      maxLines: 3,
                      maxLength: 220,
                      style: context.pStyle(size: 13.5),
                      decoration: pimpoFieldDecoration(context, 'A little about you', maxLines: 3),
                    ),
                    const SizedBox(height: 4),
                    _label(context, 'Status text'),
                    TextField(
                      controller: _statusText,
                      maxLength: 80,
                      style: context.pStyle(size: 13.5),
                      decoration: pimpoFieldDecoration(context, 'What are you up to?'),
                    ),
                    const SizedBox(height: 4),
                    _label(context, 'Area'),
                    TextField(
                      controller: _area,
                      style: context.pStyle(size: 13.5),
                      decoration: pimpoFieldDecoration(context, 'e.g. Riverside'),
                    ),
                    const SizedBox(height: 12),
                    _label(context, 'Interests (comma separated)'),
                    TextField(
                      controller: _interests,
                      style: context.pStyle(size: 13.5),
                      onChanged: (_) => setState(() {}),
                      decoration: pimpoFieldDecoration(context, 'music, football, coffee, coding'),
                    ),
                    const SizedBox(height: 8),
                    Builder(
                      builder: (BuildContext context) {
                        final List<String> chips = _interests.text
                            .split(RegExp(r'[,\n;]'))
                            .map((String item) => item.trim())
                            .where((String item) => item.isNotEmpty)
                            .toSet()
                            .take(12)
                            .toList();
                        if (chips.isEmpty) return const SizedBox.shrink();
                        return Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: <Widget>[
                            for (final String chip in chips)
                              PimpoBadge(label: chip, color: accent, fontSize: 10),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    _label(context, 'Accent color'),
                    Wrap(
                      spacing: 9,
                      runSpacing: 9,
                      children: <Widget>[
                        for (final _AccentOption option in _kAccentOptions)
                          _AccentSwatch(
                            option: option,
                            selected: _accentColor.toUpperCase() == option.hex.toUpperCase(),
                            onTap: () => setState(() => _accentColor = option.hex),
                          ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    GradientButton(
                      label: _saving ? 'Saving…' : 'Save Changes',
                      icon: Icons.check_rounded,
                      height: 46,
                      expand: true,
                      onPressed: _saving ? null : _saveProfile,
                    ),
                  ],
                ),
              ),
              if (c.isAdmin) ...<Widget>[
                const SizedBox(height: 12),
                _OwnerApprovalsPanel(
                  controller: c,
                  reviewing: _reviewing,
                  onReview: _reviewProfile,
                ),
              ],
              const SizedBox(height: 12),
              PimpoCard(
                radius: 20,
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: PimpoColors.sky.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.system_update_rounded, size: 18, color: PimpoColors.sky),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text('App Updates', style: context.pStyle(size: 14, weight: FontWeight.w800)),
                              Text(
                                'Installed version: v$appVersion',
                                style: context.pStyle(size: 11.5, color: context.pMuted),
                              ),
                            ],
                          ),
                        ),
                        PimpoBadge(
                          label: c.availableUpdate != null ? 'Update Available' : 'v$appVersion',
                          color: c.availableUpdate != null ? PimpoColors.amber : PimpoColors.mint,
                          fontSize: 9.5,
                        ),
                      ],
                    ),
                    if (c.updateMessage != null) ...<Widget>[
                      const SizedBox(height: 10),
                      Text(
                        c.updateMessage!,
                        style: context.pStyle(
                          size: 12,
                          weight: FontWeight.w600,
                          color: c.availableUpdate != null ? PimpoColors.coral : context.pMuted,
                        ),
                      ),
                    ],
                    if (c.availableUpdate != null) ...<Widget>[
                      const SizedBox(height: 10),
                      _UpdateNotesCard(
                        info: c.availableUpdate!,
                        onCopy: _copyUpdateLink,
                        onOpen: _openUpdateLink,
                      ),
                    ],
                    const SizedBox(height: 12),
                    GradientButton(
                      label: c.updateChecking ? 'Checking…' : 'Check for Updates',
                      icon: Icons.refresh_rounded,
                      height: 42,
                      expand: true,
                      onPressed: c.updateChecking ? null : () => unawaited(c.checkForUpdates()),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              GradientButton(
                label: 'Sign Out',
                icon: Icons.logout_rounded,
                height: 46,
                expand: true,
                gradient: LinearGradient(colors: <Color>[context.pField, context.pField]),
                foreground: PimpoColors.coral,
                onPressed: _signOut,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _label(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(text, style: context.pStyle(size: 11.5, weight: FontWeight.w800)),
    );
  }
}

class _AccentSwatch extends StatelessWidget {
  const _AccentSwatch({
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final _AccentOption option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Tooltip(
          message: option.label,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: option.color,
              border: Border.all(
                color: selected ? context.pInk : Colors.transparent,
                width: 2.5,
              ),
              boxShadow: selected
                  ? <BoxShadow>[
                      BoxShadow(
                        color: option.color.withValues(alpha: 0.45),
                        blurRadius: 10,
                        spreadRadius: 1,
                      ),
                    ]
                  : null,
            ),
            child: selected ? const Icon(Icons.check_rounded, size: 20, color: PimpoColors.ink) : null,
          ),
        ),
      ),
    );
  }
}

class _UpdateNotesCard extends StatelessWidget {
  const _UpdateNotesCard({
    required this.info,
    required this.onCopy,
    required this.onOpen,
  });

  final UpdateInfo info;
  final VoidCallback onCopy;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final String notes = info.notes.trim();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: PimpoColors.amber.withValues(alpha: context.pDark ? 0.14 : 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: PimpoColors.amber.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '${info.name.isEmpty ? info.tagName : info.name} available',
            style: context.pStyle(size: 13, weight: FontWeight.w800),
          ),
          if (notes.isNotEmpty) ...<Widget>[
            const SizedBox(height: 5),
            Text(notes, style: context.pStyle(size: 11.5, color: context.pMuted, height: 1.4)),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              GradientButton(
                label: 'Copy Link',
                icon: Icons.copy_rounded,
                height: 38,
                fontSize: 11.5,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                onPressed: onCopy,
              ),
              GradientButton(
                label: 'Open Download',
                icon: Icons.open_in_new_rounded,
                height: 38,
                fontSize: 11.5,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                gradient: LinearGradient(colors: <Color>[context.pField, context.pField]),
                foreground: context.pInk,
                onPressed: onOpen,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _OwnerApprovalsPanel extends StatelessWidget {
  const _OwnerApprovalsPanel({
    required this.controller,
    required this.reviewing,
    required this.onReview,
  });

  final PimpoController controller;
  final Set<String> reviewing;
  final void Function(UserProfile profile, String status) onReview;

  @override
  Widget build(BuildContext context) {
    final List<UserProfile> pending = controller.pendingProfiles;
    return PimpoCard(
      radius: 20,
      padding: const EdgeInsets.all(16),
      borderColor: PimpoColors.teal.withValues(alpha: 0.35),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: PimpoColors.teal.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: const Icon(Icons.admin_panel_settings_rounded, size: 19, color: PimpoColors.mint),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('Owner Approvals', style: context.pStyle(size: 15, weight: FontWeight.w800)),
                    Text(
                      'Approve or reject new sign-up requests.',
                      style: context.pStyle(size: 11.5, color: context.pMuted),
                    ),
                  ],
                ),
              ),
              PimpoBadge(
                label: '${pending.length} pending',
                color: pending.isEmpty ? PimpoColors.mint : PimpoColors.amber,
                icon: Icons.hourglass_top_rounded,
                fontSize: 9.5,
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (pending.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: context.pField,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: context.pLine),
              ),
              child: Text(
                'No pending sign-up requests right now.',
                style: context.pStyle(size: 12.5, color: context.pMuted),
              ),
            )
          else
            for (final UserProfile profile in pending) ...<Widget>[
              Container(
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsets.only(bottom: 8),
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
                                style: context.pStyle(size: 13.5, weight: FontWeight.w800),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '@${profile.handle}${profile.area.isEmpty ? '' : ' • ${profile.area}'}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.pStyle(size: 11.5, weight: FontWeight.w600, color: context.pAccent),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (profile.bio.trim().isNotEmpty) ...<Widget>[
                      const SizedBox(height: 7),
                      Text(
                        profile.bio.trim(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.pStyle(size: 11.5, color: context.pMuted, height: 1.35),
                      ),
                    ],
                    if (profile.interests.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 7),
                      Wrap(
                        spacing: 5,
                        runSpacing: 5,
                        children: <Widget>[
                          for (final String interest in profile.interests.take(5))
                            PimpoBadge(label: interest, color: PimpoColors.sky, fontSize: 9),
                        ],
                      ),
                    ],
                    const SizedBox(height: 10),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: GradientButton(
                            label: reviewing.contains(profile.id) ? 'Working…' : 'Approve',
                            icon: Icons.check_rounded,
                            height: 40,
                            fontSize: 12,
                            expand: true,
                            onPressed: reviewing.contains(profile.id) ? null : () => onReview(profile, 'approved'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: GradientButton(
                            label: 'Reject',
                            icon: Icons.close_rounded,
                            height: 40,
                            fontSize: 12,
                            expand: true,
                            gradient: PimpoColors.coralGradient,
                            foreground: Colors.white,
                            onPressed: reviewing.contains(profile.id) ? null : () => onReview(profile, 'rejected'),
                          ),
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
