import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/media_storage_service.dart';
import '../core/notification_service.dart';
import '../core/photo_picker.dart';
import '../core/see_more_widgets.dart';
import '../core/supabase_service.dart';
import '../core/theme.dart';
import '../core/v8_widgets.dart';
import '../core/widgets.dart';
import '../features/v1_pack/chill_social_pack.dart';
import '../features/v1_pack/compliance_hub.dart';
import '../features/v1_pack/motion_kit.dart';
import '../features/v1_pack/safety_privacy_pack.dart';
import '../features/v1_pack/security_ux_pack.dart';
import '../features/v1_pack/self_heal_pack.dart';
import 'admin_console.dart';
import 'chats_screen.dart';
import 'contacts_screen.dart';
import 'permissions_screen.dart';
import 'qr_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> with WidgetsBindingObserver {
  bool _uploadingAvatar = false;
  int _notifTick = 0;

  PimpoController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(V1ChillService.instance.evaluateBadges(controller));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(V1ChillService.instance.evaluateBadges(controller));
    }
  }

  Future<void> _edit(BuildContext context) async {
    final UserProfile? own = controller.myProfile;
    final ({String displayName, String handle, String bio})? result = await showV8EditUserSheet(
      context,
      initialName: own?.displayName ?? controller.displayName,
      initialHandle: own?.handle ?? controller.handle,
      initialBio: own?.bio ?? '',
    );
    if (result == null) return;
    final bool ok = await controller.updateFullProfile(
      displayName: result.displayName,
      handle: result.handle,
      bio: result.bio,
      statusText: own?.statusText ?? '',
      accentColor: own?.accentColor ?? '',
      interests: own?.interests ?? const <String>[],
      area: own?.area ?? controller.myArea,
      avatarUrl: own?.avatarUrl ?? '',
    );
    if (context.mounted) {
      showPimpoToast(context, ok ? 'Profile updated.' : 'Saved locally — cloud sync will retry.', coral: !ok);
    }
  }

  Future<void> _pickAvatar() async {
    if (_uploadingAvatar) return;
    final Uint8List? bytes = await pickPimpoPhotoBytes(
      context,
      avatar: true,
      avatarSheet: true,
    );
    if (bytes == null || bytes.isEmpty || !mounted) return;
    setState(() => _uploadingAvatar = true);
    final bool ok = await controller.updateAvatarBytes(bytes);
    if (!mounted) return;
    setState(() => _uploadingAvatar = false);
    showPimpoToast(
      context,
      ok ? 'Profile photo updated.' : 'Upload failed — photo saved locally and will retry.',
      coral: !ok,
    );
  }

  Future<void> _toggleAutoSave(bool value) async {
    await controller.setAutoSaveMedia(value);
    if (!mounted) return;
    if (!value) return;
    final bool granted = await MediaStorageService.hasGalleryPermission();
    if (!mounted) return;
    if (granted) {
      showPimpoToast(context, 'Auto-save enabled for received chat photos.');
    } else {
      showPimpoToast(
        context,
        'Allow Photos & Storage in Permissions to auto-save received chat photos.',
        coral: true,
      );
    }
  }

  Future<void> _setBroadcastsUnsubscribed(bool value) async {
    await controller.setBroadcastsUnsubscribed(value);
    if (!mounted) return;
    showPimpoToast(
      context,
      value ? 'Unsubscribed from Broadcasts & Alerts.' : 'Broadcasts and alerts re-enabled.',
    );
  }

  Future<bool> _deleteMyAccountDirect() async {
    final PimpoController c = controller;
    if (!c.isLoggedIn) return false;
    final dynamic client = SupabaseService.client;
    if (client == null) {
      c.deleteAccountError = 'Service unavailable. Check your connection and try again.';
      return false;
    }
    try {
      await client.rpc('delete_my_account').timeout(const Duration(seconds: 15));
    } catch (_) {
      c.deleteAccountError = 'Could not delete your account. Check your connection and try again.';
      return false;
    }
    try {
      await c.signOut();
    } catch (_) {}
    try {
      await c.prefs.clear();
    } catch (_) {}
    try {
      MediaStorageService.clearLocalCache();
    } catch (_) {}
    return true;
  }

  Future<void> _openDeleteAccount(BuildContext context) async {
    final bool deleted = await showDeleteAccountFlow(
      context,
      controller,
      onDelete: _deleteMyAccountDirect,
    );
    if (deleted && context.mounted) {
      showMotionCheckmark(
        context,
        label: 'Account deleted',
        message: 'Local preferences and cache were wiped.',
      );
    }
  }

  Future<void> _signOut(BuildContext context) async {
    final bool confirm = await showV8Confirm(
      context,
      title: 'Sign out?',
      message: 'Your local data stays on this device. You can sign back in anytime.',
      confirmLabel: 'Sign out',
      destructive: false,
    );
    if (!confirm) return;
    await controller.signOut();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[controller, V1SafetyService.instance]),
      builder: (BuildContext context, Widget? _) {
        final PimpoController c = controller;
        final UserProfile? own = c.myProfile;
        final V1SafetyService safety = V1SafetyService.instance;
        final int presenceIndex = c.presenceMode == 'dnd' ? 1 : (c.presenceMode == 'offline' ? 2 : 0);
        return ListView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 26),
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: <Widget>[
                        Container(width: 5, height: 20, color: PimpoColors.cobalt),
                        const SizedBox(width: 7),
                        Text(
                          'PIMPO // ME',
                          style: context.pMono(size: 13, weight: FontWeight.w900, color: context.pInk, letterSpacing: 1.1),
                        ),
                      ],
                    ),
                  ),
                ),
                if (c.isAdmin)
                  ZineStamp(
                    label: c.adminMode ? 'ADMIN ON' : 'ADMIN',
                    color: PimpoColors.violet,
                    filled: c.adminMode,
                    fontSize: 8,
                    onTap: () => c.setAdminMode(!c.adminMode),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
              decoration: context.pZineCard(
                radius: 4,
                borderColor: c.adminMode ? PimpoColors.violet : null,
              ),
              child: Column(
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Semantics(
                        button: true,
                        label: 'Change profile photo',
                        child: GestureDetector(
                        onTap: _uploadingAvatar ? null : _pickAvatar,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: <Widget>[
                            Opacity(
                              opacity: _uploadingAvatar ? 0.55 : 1,
                              child: AvatarCircle(
                                name: own?.displayName ?? c.displayName,
                                size: 64,
                                imageUrl: own?.avatarUrl ?? '',
                                cacheKey: c.selfId,
                              ),
                            ),
                            if (_uploadingAvatar)
                              Positioned.fill(
                                child: Center(
                                  child: SizedBox(
                                    width: 24,
                                    height: 24,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.4,
                                      color: PimpoColors.cobalt,
                                    ),
                                  ),
                                ),
                              ),
                            Positioned(
                              right: -2,
                              bottom: -2,
                              child: Container(
                                padding: const EdgeInsets.all(4),
                                decoration: BoxDecoration(
                                  color: PimpoColors.cobalt,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: context.pCard, width: 2),
                                ),
                                child: const Icon(Icons.photo_camera_rounded, size: 11, color: Colors.white),
                              ),
                            ),
                          ],
                        ),
                      ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Flexible(
                                  child: Text(
                                    own?.displayName ?? c.displayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.pStyle(size: 18, weight: FontWeight.w800, letterSpacing: -0.3),
                                  ),
                                ),
                                if (c.isAdmin) ...<Widget>[
                                  const SizedBox(width: 5),
                                  const PimpoBadge(label: 'ADMIN', color: PimpoColors.violet, filled: true, fontSize: 8),
                                ],
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              c.handle.isEmpty ? '@pimpo' : '@${c.handle}',
                              style: context.pMono(size: 10.5, color: context.pMuted),
                            ),
                            const SizedBox(height: 6),
                            PresenceBadge(profile: own),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if ((own?.bio ?? '').trim().isNotEmpty) ...<Widget>[
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: ExpandableText(
                        own!.bio,
                        maxLines: 3,
                        style: context.pStyle(size: 11.5, color: context.pMuted, height: 1.4),
                      ),
                    ),
                  ],
                  const SizedBox(height: 11),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: <Widget>[
                              if ((own?.area ?? c.myArea).trim().isNotEmpty)
                                PimpoBadge(label: (own?.area ?? c.myArea).toUpperCase(), color: PimpoColors.mint, icon: Icons.place_rounded)
                              else
                                const PimpoBadge(label: 'AREA NOT SET', color: PimpoColors.marigold, icon: Icons.place_outlined),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      V8PillButton(
                        label: 'Edit',
                        icon: Icons.edit_rounded,
                        color: PimpoColors.cobalt,
                        filled: true,
                        height: 32,
                        fontSize: 10,
                        onTap: () => _edit(context),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (own != null) V1AnthemCard(profile: own, controller: c),
            if ((own?.badges ?? const <String>[]).isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: V1BadgePills(badges: own!.badges),
                ),
              ),
            const SizedBox(height: 10),
            V8PillButton(
              label: 'Weekly Wrapped',
              icon: Icons.auto_awesome_rounded,
              color: PimpoColors.marigold,
              height: 34,
              fontSize: 10,
              expand: true,
              onTap: () => unawaited(showWeeklyWrapped(context, c)),
            ),
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                Expanded(child: _Stat(label: 'Friends', value: '${c.friends.length}', tone: PimpoColors.mint)),
                const SizedBox(width: 7),
                Expanded(child: _Stat(label: 'Stories', value: '${c.activeStories.length}', tone: PimpoColors.vermilion)),
                const SizedBox(width: 7),
                Expanded(child: _Stat(label: 'Queued', value: '${c.outboxCount}', tone: PimpoColors.cobalt)),
              ],
            ),
            const SizedBox(height: 14),
            const V8SectionHeader(title: 'Presence', accent: PimpoColors.mint, icon: Icons.circle_rounded),
            const SizedBox(height: 7),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: context.pZineCard(radius: 4, shadow: false),
              child: Column(
                children: <Widget>[
                  PimpoSegmented(
                    labels: const <String>['Online', 'DND', 'Offline'],
                    selectedIndex: presenceIndex,
                    expand: true,
                    onChanged: (int index) => c.setPresenceMode(
                      <String>['online', 'dnd', 'offline'][index],
                    ),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    presenceIndex == 0
                        ? 'Online'
                        : (presenceIndex == 1 ? 'Do not disturb' : 'Offline'),
                    style: context.pStyle(size: 10, color: context.pMuted, height: 1.35),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            const V8SectionHeader(title: 'SYSTEM & SYNC', accent: PimpoColors.cobalt, icon: Icons.tune_rounded),
            const SizedBox(height: 7),
            Container(
              decoration: context.pZineCard(radius: 4),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: <Widget>[
                  _SettingRow(
                    icon: Icons.dark_mode_rounded,
                    title: 'Dark mode',
                    subtitle: c.isDarkMode ? 'Obsidian · #0B0B0E' : 'Newsprint · #F2EFE9',
                    trailing: PimpoToggle(
                      value: c.isDarkMode,
                      activeColor: PimpoColors.cobalt,
                      onChanged: (_) => c.toggleTheme(),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
                    child: Row(
                      children: <Widget>[
                        const Icon(Icons.text_fields_rounded, size: 18, color: PimpoColors.cobalt),
                        const SizedBox(width: 8),
                        Text('Text size', style: context.pStyle(size: 11.5, weight: FontWeight.w700)),
                        Expanded(
                          child: Slider(
                            value: c.fontScale,
                            min: 0.85,
                            max: 1.25,
                            divisions: 16,
                            activeColor: PimpoColors.cobalt,
                            inactiveColor: context.pLine,
                            label: '${(c.fontScale * 100).round()}%',
                            onChanged: (double value) => unawaited(c.setFontScale(value)),
                          ),
                        ),
                        SizedBox(
                          width: 38,
                          child: Text(
                            '${(c.fontScale * 100).round()}%',
                            textAlign: TextAlign.right,
                            style: context.pMono(size: 9.5, weight: FontWeight.w800, color: context.pInk),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SelfHealDiagnosticsCard(controller: c),
                  _SettingRow(
                    icon: Icons.privacy_tip_rounded,
                    title: 'Privacy & Safety Hub',
                    subtitle: 'Screenshot shield, blocked users, cache & crash log',
                    accent: PimpoColors.cobalt,
                    onTap: () => unawaited(
                      showPrivacySafetyHub(
                        context,
                        c,
                        onAppLock: () => showV1AppLockDialog(context),
                        onLocationPrecision: () => showLocationPrecisionSheet(context, c),
                      ),
                    ),
                  ),
                  _SettingRow(
                    icon: Icons.balance_rounded,
                    title: 'Legal & Privacy Hub',
                    subtitle: 'Privacy, terms, refund, cookies, operator, SDK audit & licenses',
                    accent: PimpoColors.cobalt,
                    onTap: () => unawaited(
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => LegalHubScreen(controller: c),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: <Widget>[
                        for (final (String id, String label) in <(String, String)>[
                          ('privacy', 'Privacy Policy'),
                          ('terms', 'Terms'),
                          ('refund', 'Refund/Free Policy'),
                          ('cookies', 'Cookie Policy'),
                          ('operator', 'Operator Details'),
                          ('sdk_permissions', 'SDK Audit'),
                          ('licenses', 'Asset License Notice'),
                        ])
                          _LegalQuickButton(
                            label: label,
                            onTap: () => unawaited(showLegalDocument(context, id, controller: c)),
                          ),
                      ],
                    ),
                  ),
                  _SettingRow(
                    icon: Icons.unsubscribe_rounded,
                    title: 'Unsubscribe Broadcasts',
                    subtitle: c.broadcastsUnsubscribed
                        ? 'Unsubscribed · optional broadcasts are off'
                        : 'Optional broadcasts and alerts are on',
                    accent: PimpoColors.vermilion,
                    trailing: PimpoToggle(
                      value: c.broadcastsUnsubscribed,
                      activeColor: PimpoColors.vermilion,
                      onChanged: (bool value) => unawaited(_setBroadcastsUnsubscribed(value)),
                    ),
                  ),
                  _SettingRow(
                    icon: Icons.delete_forever_rounded,
                    title: 'Delete My Account & Data',
                    subtitle: 'Two-step confirmation · wipes account, preferences, cache & signs out',
                    accent: PimpoColors.vermilion,
                    onTap: () => unawaited(_openDeleteAccount(context)),
                  ),
                  _SettingRow(
                    icon: Icons.lock_rounded,
                    title: 'App Lock',
                    subtitle: safety.appLockEnabled
                        ? 'ON · biometrics or 4-digit PIN'
                        : 'OFF · protect Pimpo when opened or resumed',
                    accent: PimpoColors.cobalt,
                    onTap: () => unawaited(showV1AppLockDialog(context)),
                  ),
                  _SettingRow(
                    icon: Icons.my_location_rounded,
                    title: 'Location Precision',
                    subtitle: 'Radar sharing: ${safety.locationPrecisionLabel}',
                    accent: PimpoColors.mint,
                    onTap: () => unawaited(showLocationPrecisionSheet(context, c)),
                  ),
                  _SettingRow(
                    icon: Icons.visibility_off_rounded,
                    title: 'Hidden Chats',
                    subtitle: '${safety.hiddenChats.length} hidden · unlock to view',
                    accent: PimpoColors.violet,
                    onTap: () async {
                      if (!await requireV1Auth(context)) return;
                      if (!context.mounted) return;
                      await showHiddenChatsSheet(
                        context,
                        c,
                        onOpen: (CircleThread thread) {
                          openChatDetail(context, c, thread);
                        },
                      );
                    },
                  ),
                  _SettingRow(
                    icon: Icons.radar_rounded,
                    title: 'Visible on Radar',
                    subtitle: c.showOnRadar ? 'Visible' : 'Hidden',
                    trailing: PimpoToggle(
                      value: c.showOnRadar,
                      activeColor: PimpoColors.mint,
                      onChanged: (bool value) => c.setShowOnRadar(value),
                    ),
                  ),
                  _SettingRow(
                    icon: Icons.save_alt_rounded,
                    title: 'Auto-Save Received Media',
                    subtitle: c.autoSaveMedia
                        ? 'ON · received chat photos save to Pictures/Pimpo'
                        : 'OFF · requires manual Photos & Storage permission',
                    trailing: PimpoToggle(
                      value: c.autoSaveMedia,
                      activeColor: PimpoColors.cobalt,
                      onChanged: (bool value) => unawaited(_toggleAutoSave(value)),
                    ),
                  ),
                  _SettingRow(
                    icon: Icons.qr_code_2_rounded,
                    title: 'QR Invite Pass',
                    subtitle: 'QR pass',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => QrScreen(controller: c)),
                    ),
                  ),
                  _SettingRow(
                    icon: Icons.contacts_rounded,
                    title: 'Contacts',
                    subtitle: '${c.contacts.length} saved',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => ContactsScreen(controller: c)),
                    ),
                  ),
                  _SettingRow(
                    icon: Icons.verified_user_rounded,
                    title: 'Permissions',
                    subtitle: 'App permissions',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => PermissionsScreen(controller: c)),
                    ),
                  ),
                  if (c.isAdmin)
                    _SettingRow(
                      icon: Icons.admin_panel_settings_rounded,
                      title: 'Admin Console',
                      subtitle: c.adminMode ? 'Admin mode // ON' : 'Admin mode // OFF',
                      accent: PimpoColors.violet,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(builder: (_) => AdminConsole(controller: c)),
                      ),
                    ),
                  FutureBuilder<bool>(
                    key: ValueKey<int>(_notifTick),
                    future: NotificationService.hasPermission(),
                    builder: (BuildContext context, AsyncSnapshot<bool> snapshot) {
                      final bool on = snapshot.data ?? false;
                      final String status = snapshot.connectionState == ConnectionState.waiting
                          ? 'checking…'
                          : (on ? 'ON' : 'OFF');
                      return _SettingRow(
                        icon: Icons.notifications_active_rounded,
                        title: 'Send Test Notification',
                        subtitle: 'Play test sound · Notifications: $status',
                        accent: PimpoColors.vermilion,
                        onTap: () async {
                          await NotificationService.showTest();
                          if (!context.mounted) return;
                          if (mounted) setState(() => _notifTick++);
                          showPimpoToast(context, 'Test notification sent.');
                        },
                      );
                    },
                  ),
                  _SettingRow(
                    icon: Icons.info_outline_rounded,
                    title: 'About Pimpo',
                    subtitle: 'Version ${c.installedVersion} · features, privacy & more',
                    accent: PimpoColors.violet,
                    onTap: () => unawaited(_showAboutPimpoSheet(context, c.installedVersion)),
                  ),
                  _SettingRow(
                    icon: Icons.system_update_alt_rounded,
                    title: 'Check for updates',
                    subtitle: c.availableUpdate == null
                        ? 'Up to date (v${c.installedVersion})'
                        : 'v${c.availableUpdate!.tagName} available',
                    onTap: () async {
                      await c.checkForUpdates();
                      if (context.mounted) {
                        showPimpoToast(context, c.updateMessage ?? 'Update check finished.');
                      }
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            PimpoOutlineButton(
              label: 'SIGN OUT',
              icon: Icons.logout_rounded,
              color: PimpoColors.cobalt,
              expand: true,
              onPressed: () => _signOut(context),
            ),
            const SizedBox(height: 10),
            Center(
              child: Text(
                'PIMPO v${c.installedVersion}+29',
                style: context.pMono(size: 8.5, color: context.pMuted),
              ),
            ),
          ],
        );
      },
    );
  }
}

Future<void> _showAboutPimpoSheet(BuildContext context, String version) async {
  final String cleanVersion = version.trim().isEmpty ? '1.0.3' : version.trim();
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) {
      bool expanded = false;
      return StatefulBuilder(
        builder: (BuildContext context, StateSetter setSheetState) {
          Widget feature(IconData icon, String title, String body, Color tone) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: tone.withValues(alpha: context.pDark ? 0.16 : 0.10),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(icon, size: 16, color: tone),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(title, style: context.pStyle(size: 11.5, weight: FontWeight.w800)),
                        const SizedBox(height: 2),
                        Text(
                          body,
                          style: context.pStyle(size: 10.5, color: context.pMuted, height: 1.4),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }

          return SafeArea(
            top: false,
            child: Container(
              margin: const EdgeInsets.all(12),
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.84),
              decoration: context.pZineCard(radius: 16),
              clipBehavior: Clip.antiAlias,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: <Widget>[
                        ClipRRect(
                          borderRadius: BorderRadius.circular(20),
                          child: Image.asset(
                            'assets/images/pimpo_logo.jpg',
                            width: 72,
                            height: 72,
                            fit: BoxFit.cover,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Row(
                                children: <Widget>[
                                  Text(
                                    'Pimpo',
                                    style: context.pStyle(size: 20, weight: FontWeight.w900),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: PimpoColors.cobalt.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                        color: PimpoColors.cobalt.withValues(alpha: 0.35),
                                      ),
                                    ),
                                    child: Text(
                                      'v$cleanVersion',
                                      style: context.pMono(
                                        size: 8.5,
                                        weight: FontWeight.w900,
                                        color: PimpoColors.cobalt,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Your hyperlocal & close-friends social hub.',
                                style: context.pStyle(
                                  size: 11,
                                  color: context.pMuted,
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Container(height: 1, color: context.pLine.withValues(alpha: 0.7)),
                    const SizedBox(height: 12),
                    Text(
                      'Pimpo brings your neighbourhood and close friends together in one private, ad-free space.',
                      style: context.pStyle(size: 11.5, color: context.pInk, height: 1.45),
                    ),
                    const SizedBox(height: 12),
                    feature(
                      Icons.radar_rounded,
                      'Live Social Radar',
                      'Nearby Alerts, Fuzzy/Ghost privacy, Shake-to-Connect, Walk Me Home.',
                      PimpoColors.vermilion,
                    ),
                    feature(
                      Icons.forum_rounded,
                      'Chats & Hangouts',
                      'DMs, Swipe-to-Reply, Voice Note speed, Hidden Chats, Flash Stories, Auto Hangout Group Chat & Live ETA.',
                      PimpoColors.cobalt,
                    ),
                    if (expanded) ...<Widget>[
                      feature(
                        Icons.music_note_rounded,
                        'Chill Audio',
                        'All-in-one music search, offline downloads, Synced Chill Rooms, Shared Playlists, Profile Anthems, Song Dedications, Sleep Timer & Drive Mode.',
                        PimpoColors.mint,
                      ),
                      feature(
                        Icons.video_call_rounded,
                        'HD Calls & Extras',
                        'Audio/Video & Group calls, Screen Sharing, Call Soundboard & Floating Reactions, Weekly Wrapped, Zine Badges, Biometric Lock, Home Screen Widget.',
                        PimpoColors.violet,
                      ),
                    ],
                    Align(
                      alignment: Alignment.center,
                      child: TextButton.icon(
                        onPressed: () => setSheetState(() => expanded = !expanded),
                        icon: Icon(
                          expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                          size: 18,
                          color: PimpoColors.cobalt,
                        ),
                        label: Text(
                          expanded ? 'See less' : 'See more',
                          style: context.pMono(
                            size: 9.5,
                            weight: FontWeight.w900,
                            color: PimpoColors.cobalt,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, required this.tone});

  final String label;
  final String value;
  final Color tone;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: context.pZineCard(radius: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(value, style: context.pMono(size: 17, weight: FontWeight.w800, color: tone)),
          const SizedBox(height: 1),
          Text(label, style: context.pStyle(size: 9.5, color: context.pMuted)),
        ],
      ),
    );
  }
}

class _LegalQuickButton extends StatelessWidget {
  const _LegalQuickButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Open $label',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: context.pField,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: PimpoColors.cobalt.withValues(alpha: 0.55)),
            ),
            child: Text(
              label,
              style: context.pMono(size: 8.6, weight: FontWeight.w800, color: PimpoColors.cobalt),
            ),
          ),
        ),
      ),
    );
  }
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.onTap,
    this.accent,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final Color tone = accent ?? PimpoColors.cobalt;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
        child: Row(
          children: <Widget>[
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: tone.withValues(alpha: context.pDark ? 0.15 : 0.10),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 16, color: tone),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(title, style: context.pStyle(size: 11.5, weight: FontWeight.w700)),
                  Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.pMono(size: 8, color: context.pMuted)),
                ],
              ),
            ),
            if (trailing != null)
              trailing!
            else
              Icon(Icons.chevron_right_rounded, size: 18, color: context.pMuted),
          ],
        ),
      ),
    );
  }
}
