import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/app_state.dart';
import '../../core/media_storage_service.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'motion_kit.dart';

// -----------------------------------------------------------------------------
// Consent preferences (on-device, optional categories default to OFF)
// -----------------------------------------------------------------------------

class PimpoConsent {
  PimpoConsent({
    this.analytics = false,
    this.personalization = false,
    this.marketing = false,
    this.decided = false,
    this.savedAt = '',
  });

  static const String _kDecided = 'pimpo_consent_decided_v1';
  static const String _kAnalytics = 'pimpo_consent_analytics_v1';
  static const String _kPersonalization = 'pimpo_consent_personalization_v1';
  static const String _kMarketing = 'pimpo_consent_marketing_v1';
  static const String _kSavedAt = 'pimpo_consent_saved_at_v1';

  final bool analytics;
  final bool personalization;
  final bool marketing;
  final bool decided;
  final String savedAt;

  static Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  static Future<PimpoConsent> load() async {
    try {
      final SharedPreferences prefs = await _prefs;
      return PimpoConsent(
        analytics: prefs.getBool(_kAnalytics) ?? false,
        personalization: prefs.getBool(_kPersonalization) ?? false,
        marketing: prefs.getBool(_kMarketing) ?? false,
        decided: prefs.getBool(_kDecided) ?? false,
        savedAt: prefs.getString(_kSavedAt) ?? '',
      );
    } catch (_) {
      return PimpoConsent();
    }
  }

  Future<void> save() async {
    try {
      final SharedPreferences prefs = await _prefs;
      await prefs.setBool(_kAnalytics, analytics);
      await prefs.setBool(_kPersonalization, personalization);
      await prefs.setBool(_kMarketing, marketing);
      await prefs.setBool(_kDecided, true);
      await prefs.setString(_kSavedAt, DateTime.now().toUtc().toIso8601String());
    } catch (_) {
      // Consent still applies for this session even if disk storage fails.
    }
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
        'analytics': analytics,
        'personalization': personalization,
        'marketing': marketing,
        'decided': decided,
        'saved_at': savedAt,
      };

  PimpoConsent copyWith({
    bool? analytics,
    bool? personalization,
    bool? marketing,
    bool? decided,
    String? savedAt,
  }) {
    return PimpoConsent(
      analytics: analytics ?? this.analytics,
      personalization: personalization ?? this.personalization,
      marketing: marketing ?? this.marketing,
      decided: decided ?? this.decided,
      savedAt: savedAt ?? this.savedAt,
    );
  }
}

/// First-launch consent banner. Essential storage is always on; every optional
/// category starts unchecked and requires an explicit choice.
class ConsentBanner extends StatefulWidget {
  const ConsentBanner({super.key, this.onSaved});

  final VoidCallback? onSaved;

  @override
  State<ConsentBanner> createState() => _ConsentBannerState();
}

class _ConsentBannerState extends State<ConsentBanner> {
  PimpoConsent _prefs = PimpoConsent();
  bool _loading = true;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final PimpoConsent loaded = await PimpoConsent.load();
    if (!mounted) return;
    setState(() {
      _prefs = loaded;
      _loading = false;
      _visible = !loaded.decided;
    });
  }

  Future<void> _save(PimpoConsent next) async {
    final PimpoConsent stamped = next.copyWith(
      decided: true,
      savedAt: DateTime.now().toUtc().toIso8601String(),
    );
    await stamped.save();
    if (!mounted) return;
    setState(() {
      _prefs = stamped;
      _visible = false;
    });
    widget.onSaved?.call();
    if (mounted) {
      unawaited(showMotionCheckmark(context, label: 'Consent saved', message: 'You can change this anytime in Legal & Policy Hub.'));
    }
  }

  Future<void> _manage() async {
    final PimpoConsent? result = await showConsentPreferencesSheet(
      context,
      initial: _prefs,
    );
    if (result == null) return;
    await _save(result);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading || !_visible) return const SizedBox.shrink();
    final BoxDecoration card = context.pDark
        ? BoxDecoration(
            color: const Color(0xFF14161A),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: PimpoColors.cobalt.withValues(alpha: 0.55)),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.45),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          )
        : context.pZineCard(radius: 6);
    return Positioned(
      left: 12,
      right: 12,
      bottom: 12,
      child: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Material(
              color: Colors.transparent,
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                decoration: card,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        const Icon(Icons.privacy_tip_rounded, size: 17, color: PimpoColors.cobalt),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            'YOUR PRIVACY CHOICES',
                            style: context.pMono(size: 10, weight: FontWeight.w900, color: context.pInk),
                          ),
                        ),
                        InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () => unawaited(showLegalDocument(context, 'cookies')),
                          child: Padding(
                            padding: const EdgeInsets.all(3),
                            child: Text(
                              'Policy',
                              style: context.pMono(size: 8.5, weight: FontWeight.w900, color: PimpoColors.cobalt),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Pimpo works without optional tracking. Essential storage keeps you signed in and remembers your settings. Optional choices are off unless you turn them on.',
                      style: context.pStyle(size: 10.5, color: context.pMuted, height: 1.35),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: _ConsentChoiceButton(
                            label: 'Essential Only',
                            semanticLabel: 'Essential Only. Continue with optional choices off.',
                            onTap: () => unawaited(_save(PimpoConsent(
                              analytics: false,
                              personalization: false,
                              marketing: false,
                            ))),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: _ConsentChoiceButton(
                            label: 'Accept All',
                            semanticLabel: 'Accept All optional choices.',
                            onTap: () => unawaited(_save(PimpoConsent(
                              analytics: true,
                              personalization: true,
                              marketing: true,
                            ))),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: _ConsentChoiceButton(
                            label: 'Manage',
                            semanticLabel: 'Manage privacy preferences.',
                            onTap: () => unawaited(_manage()),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ConsentChoiceButton extends StatelessWidget {
  const _ConsentChoiceButton({
    required this.label,
    required this.semanticLabel,
    required this.onTap,
  });

  final String label;
  final String semanticLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticLabel,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Container(
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: context.pField,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: PimpoColors.cobalt.withValues(alpha: 0.6)),
            ),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.pStyle(size: 11.5, weight: FontWeight.w800, color: context.pInk),
            ),
          ),
        ),
      ),
    );
  }
}

Future<PimpoConsent?> showConsentPreferencesSheet(
  BuildContext context, {
  PimpoConsent? initial,
}) async {
  PimpoConsent draft = initial ?? await PimpoConsent.load();
  if (!context.mounted) return null;
  return showModalBottomSheet<PimpoConsent>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) {
      return StatefulBuilder(
        builder: (BuildContext context, StateSetter setSheetState) {
          Widget option({
            required String title,
            required String subtitle,
            required bool value,
            required ValueChanged<bool>? onChanged,
            bool locked = false,
          }) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: onChanged == null ? null : () => onChanged(!value),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(8, 7, 8, 7),
                  decoration: BoxDecoration(
                    color: context.pField,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: context.pLine),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Checkbox(
                        value: value,
                        onChanged: onChanged == null
                            ? null
                            : (bool? next) => onChanged(next ?? false),
                        activeColor: PimpoColors.cobalt,
                        semanticLabel: title,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 5),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Row(
                                children: <Widget>[
                                  Flexible(
                                    child: Text(
                                      title,
                                      style: context.pStyle(size: 12, weight: FontWeight.w800),
                                    ),
                                  ),
                                  if (locked) ...<Widget>[
                                    const SizedBox(width: 6),
                                    PimpoBadge(
                                      label: 'ALWAYS ON',
                                      color: PimpoColors.mint,
                                      fontSize: 7.5,
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                subtitle,
                                style: context.pStyle(size: 10.2, color: context.pMuted, height: 1.3),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }

          return SafeArea(
            top: false,
            child: Container(
              margin: const EdgeInsets.all(12),
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.84),
              decoration: context.pZineCard(radius: 10),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        const Icon(Icons.tune_rounded, size: 18, color: PimpoColors.cobalt),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            'MANAGE CONSENT',
                            style: context.pMono(size: 11, weight: FontWeight.w900),
                          ),
                        ),
                        PimpoIconButton(
                          icon: Icons.close_rounded,
                          tooltip: 'Close consent preferences',
                          size: 28,
                          onTap: () => Navigator.of(sheetContext).pop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Choose what Pimpo may use beyond essential app functionality. Optional choices are never pre-selected.',
                      style: context.pStyle(size: 10.5, color: context.pMuted, height: 1.35),
                    ),
                    const SizedBox(height: 10),
                    option(
                      title: 'Essential storage & security',
                      subtitle: 'Sign-in session, settings, local cache, safety and security preferences. Required for Pimpo to work.',
                      value: true,
                      onChanged: null,
                      locked: true,
                    ),
                    option(
                      title: 'Analytics & diagnostics',
                      subtitle: 'Anonymous feature usage counts and on-device crash diagnostics to fix bugs. Off by default.',
                      value: draft.analytics,
                      onChanged: (bool value) => setSheetState(() => draft = draft.copyWith(analytics: value)),
                    ),
                    option(
                      title: 'Personalisation',
                      subtitle: 'Local ranking of nearby posts, music and hangouts based on your activity on this device. Off by default.',
                      value: draft.personalization,
                      onChanged: (bool value) => setSheetState(() => draft = draft.copyWith(personalization: value)),
                    ),
                    option(
                      title: 'Broadcasts & product updates',
                      subtitle: 'Optional admin broadcasts and feature announcements. Account security notices still appear. Off by default.',
                      value: draft.marketing,
                      onChanged: (bool value) => setSheetState(() => draft = draft.copyWith(marketing: value)),
                    ),
                    const SizedBox(height: 8),
                    GradientButton(
                      label: 'Save Preferences',
                      icon: Icons.check_rounded,
                      height: 42,
                      expand: true,
                      onPressed: () {
                        final PimpoConsent saved = draft.copyWith(decided: true);
                        Navigator.of(sheetContext).pop(saved);
                      },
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

// -----------------------------------------------------------------------------
// Legal documents
// -----------------------------------------------------------------------------

class _LegalDoc {
  const _LegalDoc({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.sections,
  });

  final String id;
  final String title;
  final String subtitle;
  final IconData icon;
  final List<MapEntry<String, String>> sections;
}

const List<_LegalDoc> _legalDocs = <_LegalDoc>[
  _LegalDoc(
    id: 'privacy',
    title: 'Privacy Policy',
    subtitle: 'What we collect, why, and your choices',
    icon: Icons.privacy_tip_rounded,
    sections: <MapEntry<String, String>>[
      MapEntry('Data we use', 'Account email and password hash, your chosen @handle, profile photo or bio you add, content you post or send, nearby location only when you enable Radar, device diagnostics you opt into, and the preferences stored on this device.'),
      MapEntry('Why we use it', 'To sign you in, show your friends and neighbourhood feed, deliver chats and calls, run Radar and hangouts, provide music features, keep accounts safe, and respond to support or legal requests.'),
      MapEntry('Location', 'Exact or fuzzy location is shared only while “Show on Radar” is on. You can choose exact, approximate (~1 km), or hidden at any time. Location is never sold.'),
      MapEntry('Sharing', 'We do not sell personal data. Data is shared only with infrastructure providers that host our service, when you ask us to share something, or when required by law.'),
      MapEntry('Your choices', 'Turn optional consent categories on or off, unsubscribe from broadcasts, clear local cache, or delete your account and data from Privacy & Safety Hub or Legal & Policy Hub.'),
      MapEntry('Security reality', 'Traffic is protected with TLS in transit and access controls are applied to stored data. Pimpo does not claim end-to-end encryption for chats or calls.'),
      MapEntry('Contact', 'Privacy questions: support@pimpo.app (Dehradun, Uttarakhand, India). We aim to respond within 7 business days.'),
    ],
  ),
  _LegalDoc(
    id: 'terms',
    title: 'Terms of Service',
    subtitle: 'Rules for using Pimpo',
    icon: Icons.gavel_rounded,
    sections: <MapEntry<String, String>>[
      MapEntry('Using Pimpo', 'Pimpo is a neighbourhood and close-friends social app for people aged 13 and older. You agree to provide accurate signup details and keep your password private.'),
      MapEntry('No fees', 'Pimpo is free to use. There are no subscriptions, in-app charges, auto-renewing plans, or hidden fees. We never invent ratings, testimonials, or activity counts.'),
      MapEntry('Acceptable use', 'Do not harass, impersonate, spam, scrape, distribute illegal content, share someone’s location without permission, or attempt to disrupt the service or other people’s devices.'),
      MapEntry('Your content', 'You keep ownership of content you post. You give Pimpo a limited licence to store, display, and transmit it to operate the features you use. You can delete your content or account at any time.'),
      MapEntry('Moderation', 'Reports are reviewed by the operator. Accounts that break these rules may be limited, suspended, or removed. You can block users and report content from the app.'),
      MapEntry('Termination', 'You may stop using Pimpo and delete your account from Privacy & Safety Hub. You may also contact support@pimpo.app to request deletion.'),
      MapEntry('Liability', 'Pimpo is provided as-is. Nearby features, location accuracy, and delivery over local or offline transports are best-effort and not guaranteed. This does not limit rights that cannot be limited by law.'),
    ],
  ),
  _LegalDoc(
    id: 'refund',
    title: 'Refund Policy',
    subtitle: 'No charges, no subscriptions, no traps',
    icon: Icons.receipt_long_rounded,
    sections: <MapEntry<String, String>>[
      MapEntry('Free app', 'Pimpo does not charge for accounts, features, Radar, messaging, calls, or music controls. There is no paywall and no automatic renewal.'),
      MapEntry('No stored payment details', 'Pimpo does not collect card numbers, UPI IDs, or bank credentials inside the app.'),
      MapEntry('If you see a charge', 'If a charge appears with Pimpo’s name, contact support@pimpo.app with the date and amount. We will help investigate and coordinate a reversal if a charge was made in error.'),
      MapEntry('Future paid features', 'If a paid feature is ever introduced, its price, billing period, cancellation, and refund terms will be shown clearly before purchase and will never be pre-selected.'),
    ],
  ),
  _LegalDoc(
    id: 'cookies',
    title: 'Cookie & Local Storage Policy',
    subtitle: 'What stays on your device',
    icon: Icons.storage_rounded,
    sections: <MapEntry<String, String>>[
      MapEntry('No ad cookies', 'Pimpo does not use advertising cookies, cross-site trackers, or third-party ad identifiers.'),
      MapEntry('On-device preferences', 'SharedPreferences stores your theme, font scale, consent choices, profile snapshot, notification and privacy settings, and local session state.'),
      MapEntry('Local cache', 'pimpo_cache stores cached photos, voice notes, feed and chat snapshots, playlists, and downloaded music you requested. You can clear it from Privacy & Safety Hub.'),
      MapEntry('Essential vs optional', 'Essential storage is required for sign-in and app safety. Optional analytics, personalisation, and broadcast preferences are off unless you opt in.'),
      MapEntry('Deletion', 'Clearing local cache removes cached files immediately. Deleting your account wipes app preferences and pimpo_cache on this device and removes your account data from our service.'),
    ],
  ),
  _LegalDoc(
    id: 'community',
    title: 'Community Guidelines',
    subtitle: 'Keeping neighbourhoods useful and safe',
    icon: Icons.diversity_1_rounded,
    sections: <MapEntry<String, String>>[
      MapEntry('Be real', 'Use your real identity or a consistent handle. Do not impersonate neighbours, businesses, or moderators.'),
      MapEntry('Respect boundaries', 'Ask before sharing someone’s location, photo, or contact details. Honor blocks and requests to stop contact.'),
      MapEntry('No harmful content', 'No threats, hate, sexual content involving minors, non-consensual imagery, scams, or illegal goods.'),
      MapEntry('Report and block', 'Use report or block on profiles, chats, stories, and activity. Reports include only the content you choose to send for review.'),
      MapEntry('Safety first', 'Pimpo is not an emergency service. For immediate danger, contact local emergency services and trusted people directly.'),
    ],
  ),
  _LegalDoc(
    id: 'copyright',
    title: 'Music, Media & Copyright',
    subtitle: 'How audio, artwork and content are handled',
    icon: Icons.library_music_rounded,
    sections: <MapEntry<String, String>>[
      MapEntry('Your media', 'Photos, voice notes, stories, and playlists you create remain yours. Only share media you have the right to share.'),
      MapEntry('Music sources', 'Chill audio comes from configured catalogues, radio links, or files on your device. Pimpo does not bypass DRM or paywalls.'),
      MapEntry('Downloaded content', 'Downloads are stored locally for offline listening and can be removed from Downloads at any time.'),
      MapEntry('Copyright complaints', 'If you believe content infringes your rights, email support@pimpo.app with the content details, your contact information, and a good-faith statement so we can review and remove it.'),
    ],
  ),
  _LegalDoc(
    id: 'security',
    title: 'Security & Encryption Reality',
    subtitle: 'Plain-language security commitments',
    icon: Icons.verified_user_rounded,
    sections: <MapEntry<String, String>>[
      MapEntry('In transit', 'Network traffic between the app and our hosted service is protected with TLS. Calls use encrypted media transport where supported by the calling stack.'),
      MapEntry('At rest', 'Account records and media are protected by access controls and row-level permissions. Access is limited to what is needed to operate and moderate the service.'),
      MapEntry('Not end-to-end encrypted', 'Pimpo does not claim end-to-end encryption or perfect forward secrecy for chats, calls, or backups. Do not use Pimpo for secrets that require E2EE.'),
      MapEntry('Local and nearby features', 'Offline or nearby sharing uses local device transports and is best-effort. It is not anonymous, not a guarantee of delivery, and not a replacement for mobile data.'),
      MapEntry('Device safety', 'Use a device lock, keep your account password private, enable Biometric Lock, and review active permissions in Settings.'),
    ],
  ),
  _LegalDoc(
    id: 'location',
    title: 'Location & Radar Notice',
    subtitle: 'Exact, fuzzy or hidden — you choose',
    icon: Icons.my_location_rounded,
    sections: <MapEntry<String, String>>[
      MapEntry('When location is used', 'Location is requested for Radar, nearby hangouts, Walk Me Home, and optional local discovery. You can keep Radar off.'),
      MapEntry('Precision controls', 'Choose exact coordinates, approximate (~1 km grid), or hidden. Hidden removes your coordinates from Radar and stops nearby visibility.'),
      MapEntry('Who can see it', 'Approved and visible neighbours can see your distance on Radar while you are visible. Other users never receive your raw coordinates.'),
      MapEntry('No sale', 'Precise location is not sold, rented, or used for advertising.'),
      MapEntry('Permissions', 'You can revoke location permission in system settings at any time. Radar features will pause until permission returns.'),
    ],
  ),
  _LegalDoc(
    id: 'broadcast',
    title: 'Broadcast & Notification Policy',
    subtitle: 'Unsubscribe in one tap',
    icon: Icons.notifications_active_rounded,
    sections: <MapEntry<String, String>>[
      MapEntry('What you receive', 'Direct messages, waves, calls, safety alerts, and admin notices. Some admin messages are broadcasts to everyone; others are direct or radar requests.'),
      MapEntry('One-tap control', 'Use “Unsubscribe from Broadcasts & Alerts” in Settings or the footer link on broadcast banners. Your preference is saved to your profile and suppresses future non-essential broadcasts.'),
      MapEntry('Essential notices', 'Security, account, moderation, and emergency safety notices may still be delivered even when optional broadcasts are off.'),
      MapEntry('Device permissions', 'You can disable system notifications in device settings without losing in-app alerts.'),
    ],
  ),
  _LegalDoc(
    id: 'age',
    title: 'Age & Children Policy',
    subtitle: 'Pimpo is strictly 13+',
    icon: Icons.escalator_warning_rounded,
    sections: <MapEntry<String, String>>[
      MapEntry('Minimum age', 'You must be at least 13 years old to create an account. Signup blocks submission until the 13+ confirmation and Terms/Privacy agreement are checked.'),
      MapEntry('No children under 13', 'We do not knowingly allow accounts for children under 13. If we learn such an account exists, we remove it and its data.'),
      MapEntry('Reporting', 'Parents or guardians can email support@pimpo.app to request review or deletion of a suspected underage account.'),
    ],
  ),
  _LegalDoc(
    id: 'operator',
    title: 'Operator & Grievance Card',
    subtitle: 'Who runs Pimpo and how to reach us',
    icon: Icons.badge_rounded,
    sections: <MapEntry<String, String>>[
      MapEntry('Operator', 'Pimpo is operated by the independent Pimpo team, Dehradun, Uttarakhand, India.'),
      MapEntry('Support & grievances', 'Email: support@pimpo.app. Include your @handle, device model, and a short description. Privacy, safety, and legal requests are prioritised.'),
      MapEntry('Response window', 'We aim to acknowledge privacy and safety requests within 7 business days and resolve them as quickly as verification allows.'),
      MapEntry('Moderation contact', 'Reports submitted inside the app reach the operator’s admin review queue. For urgent offline safety issues, contact local emergency services first.'),
    ],
  ),
  _LegalDoc(
    id: 'sdk_permissions',
    title: 'SDK & Permissions Audit',
    subtitle: 'Every permission and embedded SDK explained',
    icon: Icons.admin_panel_settings_rounded,
    sections: <MapEntry<String, String>>[
      MapEntry('Tracking SDKs', 'None. Pimpo embeds no third-party advertising, analytics, or crash-reporting SDKs. The local crash log stores up to 50 entries on-device only.'),
      MapEntry('Location', 'Approximate and precise location are used for Radar, nearby hangouts, and Walk Me Home only when you enable those features.'),
      MapEntry('Camera & microphone', 'Camera powers QR scanning, avatars, chat photos, stories, and calls. Microphone powers voice notes and audio/video calls.'),
      MapEntry('Bluetooth & nearby Wi-Fi', 'Used for local peer discovery and offline nearby sharing. Android may label this as “Nearby devices”.'),
      MapEntry('Photos & media', 'Read media images and audio for choosing avatars, chat photos, stories, and device music. Auto-save writes only when explicitly enabled.'),
      MapEntry('Notifications & full-screen alerts', 'Local notifications and call/full-screen alerts for messages, waves, calls, admin notices, and Walk Me Home alerts.'),
      MapEntry('Foreground services', 'Ongoing notification, media playback, location tracking during Walk Me Home, and screen sharing/call projection keep active tasks alive.'),
      MapEntry('Biometrics, boot & install', 'Biometrics unlock App Lock. Boot-completed restarts scheduled safety/scan services. Install packages supports optional in-app update of the APK. Ignore battery optimisations and vibrate support alerts and haptics.'),
      MapEntry('Network', 'Internet and network state support sign-in, sync, calls, notifications, updates, radio, and local peer connectivity.'),
    ],
  ),
  _LegalDoc(
    id: 'licenses',
    title: 'Open-Source & Asset Licenses',
    subtitle: 'Fonts, artwork and software notices',
    icon: Icons.article_rounded,
    sections: <MapEntry<String, String>>[
      MapEntry('Bundled fonts', 'Bricolage Grotesque, Space Grotesk, Plus Jakarta Sans, and JetBrains Mono are distributed under the SIL Open Font License 1.1.'),
      MapEntry('Icons & framework', 'UI icons and framework components are used under their respective open-source licences (including Apache 2.0 for bundled icon assets).'),
      MapEntry('Pimpo artwork', 'The Pimpo logo and in-app illustrations are original Pimpo assets and may not be reused to impersonate Pimpo.'),
      MapEntry('Source notices', 'Full licence texts for open-source components are available from the standard software licence page and on request at support@pimpo.app.'),
    ],
  ),
  _LegalDoc(
    id: 'data_rights',
    title: 'Data & Account Rights',
    subtitle: 'Access, correct, export or delete your data',
    icon: Icons.fact_check_rounded,
    sections: <MapEntry<String, String>>[
      MapEntry('Your rights', 'You can access and edit your profile, correct your details, clear local cache, unsubscribe from broadcasts, and delete your account and data.'),
      MapEntry('Delete My Account & Data', 'Deletion is a two-step confirmation. Your profile, posts, messages, friend connections, media, and local app data are removed. This cannot be undone.'),
      MapEntry('Device wipe', 'Deletion wipes SharedPreferences and pimpo_cache on this device and signs you out.'),
      MapEntry('Other requests', 'For copies or correction requests email support@pimpo.app from your registered email address. We may verify account ownership before acting.'),
    ],
  ),
  _LegalDoc(
    id: 'retention',
    title: 'Data Retention & Caching',
    subtitle: 'How long data lives',
    icon: Icons.hourglass_bottom_rounded,
    sections: <MapEntry<String, String>>[
      MapEntry('Account data', 'Profile and account records stay while your account is active. Deleting your account removes them from the service.'),
      MapEntry('Expiring content', 'Stories expire on their chosen timer. Activity items can be dismissed at any time. Chats and posts remain until you delete them or delete your account.'),
      MapEntry('Local cache', 'Cached media and snapshots stay in pimpo_cache until cache cleanup, storage pressure, manual clear, or account deletion.'),
      MapEntry('Logs', 'On-device crash logs keep at most 50 entries. Operational logs are kept only as long as needed for security and abuse prevention.'),
    ],
  ),
  _LegalDoc(
    id: 'providers',
    title: 'Service Providers',
    subtitle: 'Who helps run the infrastructure',
    icon: Icons.hub_rounded,
    sections: <MapEntry<String, String>>[
      MapEntry('Infrastructure', 'Pimpo uses hosted infrastructure providers for authentication, database, file storage, and notification delivery. They process data on our instructions.'),
      MapEntry('No data brokers', 'We do not share personal data with data brokers or advertising networks.'),
      MapEntry('Device services', 'Location, camera, media playback, and local connectivity use your device’s operating-system capabilities under your permission settings.'),
      MapEntry('Transparency', 'Material changes to providers or data practices will be reflected in this policy and the in-app change log.'),
    ],
  ),
  _LegalDoc(
    id: 'legal_requests',
    title: 'Legal Requests & Safety',
    subtitle: 'How lawful requests are handled',
    icon: Icons.policy_rounded,
    sections: <MapEntry<String, String>>[
      MapEntry('Lawful requests', 'We review legal requests for validity and scope before disclosing account data, unless prohibited by law or faced with an emergency.'),
      MapEntry('Emergency safety', 'We may act on credible threats to life or safety by notifying appropriate authorities or trusted contacts where available.'),
      MapEntry('Transparency', 'We publish policy updates in-app and aim to notify users of requests when legally permitted.'),
      MapEntry('Reporting abuse', 'Use in-app report or email support@pimpo.app. Include evidence such as screenshots that you are permitted to share.'),
    ],
  ),
  _LegalDoc(
    id: 'accessibility',
    title: 'Accessibility Statement',
    subtitle: 'WCAG AA contrast, keyboard and screen readers',
    icon: Icons.accessibility_new_rounded,
    sections: <MapEntry<String, String>>[
      MapEntry('Visual contrast', 'Muted text and secondary labels use WCAG AA contrast tokens: #A1A1AA on dark surfaces and #4B5563 on light surfaces.'),
      MapEntry('Screen readers', 'Logos, avatars, story images, and icon buttons expose descriptive labels via Semantics. Toasts announce as live regions.'),
      MapEntry('Keyboard support', 'Forms are grouped for logical focus traversal, Enter submits sign-in and signup, and Esc closes modals, sheets, and dialogs.'),
      MapEntry('Text scaling', 'Pimpo respects in-app text scaling up to 125% while keeping layouts scrollable.'),
      MapEntry('Feedback', 'Report accessibility barriers to support@pimpo.app and include the screen and action involved.'),
    ],
  ),
  _LegalDoc(
    id: 'contact',
    title: 'Contact & Escalation',
    subtitle: 'Support, privacy and grievance escalation',
    icon: Icons.support_agent_rounded,
    sections: <MapEntry<String, String>>[
      MapEntry('First contact', 'Email support@pimpo.app with your @handle and issue. Most account, safety, and sync questions are resolved there.'),
      MapEntry('Escalation', 'If a privacy or safety response does not resolve your concern, reply with “Escalate” and the previous reference so it reaches the grievance reviewer.'),
      MapEntry('Operator location', 'Pimpo, Dehradun, Uttarakhand, India.'),
    ],
  ),
  _LegalDoc(
    id: 'changes',
    title: 'Version & Change Log',
    subtitle: 'What changed in Pimpo 1.2.0',
    icon: Icons.history_rounded,
    sections: <MapEntry<String, String>>[
      MapEntry('Version 1.2.0', 'Obsidian Studio Dark + Paper Studio White UI overhaul, 3-layer Indian/global full-length music engine with cached full-song search, 24/7 Indian Live Radio, Shared Pimpo MP3 Vault uploads, and native embedded player card.'),
      MapEntry('Version 1.1.0', 'Obsidian Dark UI/UX overhaul, floating capsule dock and animated tab transitions, backward-compatible cross-version messaging and sync, all-activity notifications and upgraded Activity timeline with deep links, plus redirect-safe full-song download and local playback.'),
      MapEntry('Version 1.0.5', 'Full-length music engine wired live into Chill, real Music/Pimpo local downloads via MediaStore, swipeable mini-player with equalizer, Hero Now Playing sheet, seek/skip/shuffle/repeat, and aligned 4-tab UI.'),
      MapEntry('Version 1.0.4', 'Full-length music search priority, working seek slider, -10s/+10s, Next/Prev queue engine, shuffle/repeat, Up-Next reorder, offline downloads, and Android lock-screen media controls.'),
      MapEntry('Version 1.0.3', 'Fixed native channels (biometric, shake, widget, screen share), call FX, voice speed, swipe-to-reply, chill rooms, hangout ETA, dark-mode wipe, and compliance triggers.'),
      MapEntry('Version 1.0.2', 'Added Legal & Policy Hub, first-launch consent banner with equal choices, minimal 13+ signup gates, one-tap broadcast unsubscribe, two-step account deletion, WCAG AA muted text, semantics, and keyboard shortcuts.'),
      MapEntry('Motion & polish', 'Added theme wipe reveal, odometer numbers, text decode headers, drag-lift reordering, avatar fan-out, stacked toasts, swipe actions, animated checkmarks, depth carousel, and delete-collapse transitions.'),
      MapEntry('Policy updates', 'New policies take effect when published in-app. Material changes are highlighted in this change log.'),
    ],
  ),
];

const List<String> _legalDocOrder = <String>[
  'privacy', 'terms', 'refund', 'cookies', 'community', 'copyright', 'security',
  'location', 'broadcast', 'age', 'operator', 'sdk_permissions', 'licenses',
  'data_rights', 'retention', 'providers', 'legal_requests', 'accessibility',
  'contact', 'changes',
];

_LegalDoc _docById(String id) {
  for (final _LegalDoc doc in _legalDocs) {
    if (doc.id == id) return doc;
  }
  return _legalDocs.first;
}

Future<void> showLegalDocument(BuildContext context, String id, {PimpoController? controller}) async {
  final _LegalDoc doc = _docById(id);
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) {
      return SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.all(12),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.86),
          decoration: sheetContext.pZineCard(radius: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(doc.icon, size: 18, color: PimpoColors.cobalt),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      doc.title.toUpperCase(),
                      style: sheetContext.pMono(size: 11, weight: FontWeight.w900),
                    ),
                  ),
                  PimpoIconButton(
                    icon: Icons.close_rounded,
                    tooltip: 'Close ${doc.title}',
                    size: 28,
                    onTap: () => Navigator.of(sheetContext).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                doc.subtitle,
                style: sheetContext.pStyle(size: 10.5, color: sheetContext.pMuted),
              ),
              const SizedBox(height: 10),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      for (final MapEntry<String, String> section in doc.sections) ...<Widget>[
                        Text(
                          section.key.toUpperCase(),
                          style: sheetContext.pMono(
                            size: 9,
                            weight: FontWeight.w900,
                            color: PimpoColors.cobalt,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          section.value,
                          style: sheetContext.pStyle(size: 11.5, height: 1.45),
                        ),
                        const SizedBox(height: 10),
                      ],
                      if (doc.id == 'data_rights') ...<Widget>[
                        OutlinedButton.icon(
                          onPressed: () {
                            final NavigatorState nav = Navigator.of(sheetContext);
                            nav.pop();
                            unawaited(showDeleteAccountFlow(context, controller));
                          },
                          icon: const Icon(Icons.delete_forever_rounded, size: 18, color: PimpoColors.vermilion),
                          label: Text(
                            'Delete My Account & Data',
                            style: sheetContext.pStyle(
                              size: 11.5,
                              weight: FontWeight.w800,
                              color: PimpoColors.vermilion,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(42),
                            side: const BorderSide(color: PimpoColors.vermilion),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> showLegalPolicyHub(
  BuildContext context,
  PimpoController controller,
) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) {
      final List<_LegalDoc> docs = _legalDocOrder.map(_docById).toList(growable: false);
      Widget groupTitle(String label) => Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 5),
            child: Text(
              label,
              style: sheetContext.pMono(
                size: 8.8,
                weight: FontWeight.w900,
                color: PimpoColors.cobalt,
                letterSpacing: 0.7,
              ),
            ),
          );
      Widget tile(_LegalDoc doc) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => unawaited(showLegalDocument(context, doc.id, controller: controller)),
            child: Container(
              padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
              decoration: BoxDecoration(
                color: sheetContext.pField,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: sheetContext.pLine),
              ),
              child: Row(
                children: <Widget>[
                  Icon(doc.icon, size: 18, color: PimpoColors.cobalt),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(doc.title, style: sheetContext.pStyle(size: 11.5, weight: FontWeight.w800)),
                        Text(
                          doc.subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: sheetContext.pStyle(size: 9.8, color: sheetContext.pMuted, height: 1.25),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 5),
                  Icon(Icons.chevron_right_rounded, size: 18, color: sheetContext.pMuted),
                ],
              ),
            ),
          ),
        );
      }

      return SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.all(12),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.88),
          decoration: sheetContext.pZineCard(radius: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const Icon(Icons.balance_rounded, size: 18, color: PimpoColors.cobalt),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      'LEGAL & POLICY HUB',
                      style: sheetContext.pMono(size: 11, weight: FontWeight.w900),
                    ),
                  ),
                  PimpoIconButton(
                    icon: Icons.close_rounded,
                    tooltip: 'Close Legal and Policy Hub',
                    size: 28,
                    onTap: () => Navigator.of(sheetContext).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                '20 plain-language trust, legal, safety and accessibility items. Pimpo is free, has no fake social proof, and does not claim end-to-end encryption.',
                style: sheetContext.pStyle(size: 10.2, color: sheetContext.pMuted, height: 1.35),
              ),
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        Navigator.of(sheetContext).pop();
                        final PimpoConsent? result = await showConsentPreferencesSheet(context);
                        if (result != null && context.mounted) {
                          final PimpoConsent saved = result.copyWith(decided: true);
                          await saved.save();
                          await controller.setConsentPrefs(saved.toMap());
                          if (context.mounted) {
                            showMotionCheckmark(context, label: 'Consent saved');
                          }
                        }
                      },
                      icon: const Icon(Icons.tune_rounded, size: 16, color: PimpoColors.cobalt),
                      label: Text(
                        'Manage Preferences',
                        style: sheetContext.pStyle(size: 10.2, weight: FontWeight.w800, color: PimpoColors.cobalt),
                      ),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(38),
                        side: BorderSide(color: PimpoColors.cobalt.withValues(alpha: 0.6)),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        unawaited(showDeleteAccountFlow(context, controller));
                      },
                      icon: const Icon(Icons.delete_outline_rounded, size: 16, color: PimpoColors.vermilion),
                      label: Text(
                        'Delete Account',
                        style: sheetContext.pStyle(size: 10.2, weight: FontWeight.w800, color: PimpoColors.vermilion),
                      ),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(38),
                        side: BorderSide(color: PimpoColors.vermilion.withValues(alpha: 0.65)),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      groupTitle('LEGAL & SAFETY'),
                      for (final _LegalDoc doc in docs.take(10)) tile(doc),
                      groupTitle('TRUST, DATA & PERMISSIONS'),
                      for (final _LegalDoc doc in docs.skip(10).take(7)) tile(doc),
                      groupTitle('ACCESSIBILITY & SUPPORT'),
                      for (final _LegalDoc doc in docs.skip(17)) tile(doc),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

// -----------------------------------------------------------------------------
// Full-screen Legal & Privacy Hub
// -----------------------------------------------------------------------------

/// Full-screen legal hub with visible quick buttons for the core policies,
/// the complete 20-document library, consent controls and account deletion.
class LegalHubScreen extends StatelessWidget {
  const LegalHubScreen({super.key, required this.controller});

  final PimpoController controller;

  static const List<(String, String, IconData)> _quickDocs = <(String, String, IconData)>[
    ('privacy', 'Privacy Policy', Icons.privacy_tip_rounded),
    ('terms', 'Terms', Icons.gavel_rounded),
    ('refund', 'Refund/Free Policy', Icons.receipt_long_rounded),
    ('cookies', 'Cookie Policy', Icons.storage_rounded),
    ('operator', 'Operator Details', Icons.badge_rounded),
    ('sdk_permissions', 'SDK Audit', Icons.admin_panel_settings_rounded),
    ('licenses', 'Asset License Notice', Icons.article_rounded),
  ];

  Future<void> _manageConsent(BuildContext context) async {
    final PimpoConsent? result = await showConsentPreferencesSheet(context);
    if (result == null) return;
    final PimpoConsent saved = result.copyWith(decided: true);
    await saved.save();
    await controller.setConsentPrefs(saved.toMap());
    if (context.mounted) {
      showMotionCheckmark(context, label: 'Consent saved');
      showPimpoToast(context, 'Privacy preferences saved.');
    }
  }

  Widget _quickButton(BuildContext context, (String, String, IconData) entry) {
    final (String id, String label, IconData icon) = entry;
    return Semantics(
      button: true,
      label: 'Open $label',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => unawaited(showLegalDocument(context, id, controller: controller)),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
            decoration: BoxDecoration(
              color: context.pField,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: PimpoColors.cobalt.withValues(alpha: 0.55)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(icon, size: 14, color: PimpoColors.cobalt),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: context.pStyle(size: 10.2, weight: FontWeight.w800, color: context.pInk),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _docTile(BuildContext context, _LegalDoc doc) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => unawaited(showLegalDocument(context, doc.id, controller: controller)),
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
          decoration: BoxDecoration(
            color: context.pField,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: context.pLine),
          ),
          child: Row(
            children: <Widget>[
              Icon(doc.icon, size: 18, color: PimpoColors.cobalt),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(doc.title, style: context.pStyle(size: 11.5, weight: FontWeight.w800)),
                    Text(
                      doc.subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.pStyle(size: 9.8, color: context.pMuted, height: 1.25),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, size: 18, color: context.pMuted),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<_LegalDoc> docs = _legalDocOrder.map(_docById).toList(growable: false);
    return Scaffold(
      backgroundColor: context.pBg,
      appBar: AppBar(
        backgroundColor: context.pBg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: Semantics(
          button: true,
          label: 'Back from Legal and Privacy Hub',
          child: IconButton(
            icon: const Icon(Icons.arrow_back_rounded, size: 21),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
        title: Text(
          'LEGAL & PRIVACY HUB',
          style: context.pMono(size: 12.5, weight: FontWeight.w900, color: context.pInk, letterSpacing: 1.0),
        ),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 28),
          children: <Widget>[
            Text(
              '20 plain-language trust, legal, safety and accessibility items. Pimpo is free, has no fake social proof, and does not claim end-to-end encryption.',
              style: context.pStyle(size: 10.8, color: context.pMuted, height: 1.35),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: <Widget>[
                for (final (String, String, IconData) entry in _quickDocs)
                  _quickButton(context, entry),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => unawaited(_manageConsent(context)),
                    icon: const Icon(Icons.tune_rounded, size: 16, color: PimpoColors.cobalt),
                    label: Text(
                      'Manage Preferences',
                      style: context.pStyle(size: 10.2, weight: FontWeight.w800, color: PimpoColors.cobalt),
                    ),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(38),
                      side: BorderSide(color: PimpoColors.cobalt.withValues(alpha: 0.6)),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => unawaited(showDeleteAccountFlow(context, controller)),
                    icon: const Icon(Icons.delete_outline_rounded, size: 16, color: PimpoColors.vermilion),
                    label: Text(
                      'Delete Account',
                      style: context.pStyle(size: 10.2, weight: FontWeight.w800, color: PimpoColors.vermilion),
                    ),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(38),
                      side: BorderSide(color: PimpoColors.vermilion.withValues(alpha: 0.65)),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'LEGAL & SAFETY',
              style: context.pMono(size: 8.8, weight: FontWeight.w900, color: PimpoColors.cobalt, letterSpacing: 0.7),
            ),
            const SizedBox(height: 5),
            for (final _LegalDoc doc in docs.take(10)) _docTile(context, doc),
            const SizedBox(height: 6),
            Text(
              'TRUST, DATA & PERMISSIONS',
              style: context.pMono(size: 8.8, weight: FontWeight.w900, color: PimpoColors.cobalt, letterSpacing: 0.7),
            ),
            const SizedBox(height: 5),
            for (final _LegalDoc doc in docs.skip(10).take(7)) _docTile(context, doc),
            const SizedBox(height: 6),
            Text(
              'ACCESSIBILITY & SUPPORT',
              style: context.pMono(size: 8.8, weight: FontWeight.w900, color: PimpoColors.cobalt, letterSpacing: 0.7),
            ),
            const SizedBox(height: 5),
            for (final _LegalDoc doc in docs.skip(17)) _docTile(context, doc),
          ],
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Signup consent gates
// -----------------------------------------------------------------------------

/// Two unchecked gates: Terms/Privacy agreement and 13+ confirmation.
class SignupConsentGates extends StatelessWidget {
  const SignupConsentGates({
    super.key,
    required this.acceptedTerms,
    required this.confirmedAge,
    required this.onTermsChanged,
    required this.onAgeChanged,
  });

  final bool acceptedTerms;
  final bool confirmedAge;
  final ValueChanged<bool> onTermsChanged;
  final ValueChanged<bool> onAgeChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _GateRow(
          value: acceptedTerms,
          onChanged: onTermsChanged,
          semanticsLabel: 'Agree to Terms of Service and Privacy Policy',
          richText: TextSpan(
            style: context.pStyle(size: 10.8, color: context.pInk, height: 1.35),
            children: <InlineSpan>[
              const TextSpan(text: 'I agree to the '),
              TextSpan(
                text: 'Terms of Service',
                style: context.pStyle(
                  size: 10.8,
                  weight: FontWeight.w800,
                  color: PimpoColors.cobalt,
                  height: 1.35,
                ).copyWith(decoration: TextDecoration.underline),
                recognizer: TapGestureRecognizer()
                  ..onTap = () => unawaited(showLegalDocument(context, 'terms')),
              ),
              const TextSpan(text: ' and '),
              TextSpan(
                text: 'Privacy Policy',
                style: context.pStyle(
                  size: 10.8,
                  weight: FontWeight.w800,
                  color: PimpoColors.cobalt,
                  height: 1.35,
                ).copyWith(decoration: TextDecoration.underline),
                recognizer: TapGestureRecognizer()
                  ..onTap = () => unawaited(showLegalDocument(context, 'privacy')),
              ),
              const TextSpan(text: '.'),
            ],
          ),
        ),
        const SizedBox(height: 5),
        _GateRow(
          value: confirmedAge,
          onChanged: onAgeChanged,
          semanticsLabel: 'Confirm I am 13 years old or older',
          richText: TextSpan(
            style: context.pStyle(size: 10.8, color: context.pInk, height: 1.35),
            children: <InlineSpan>[
              const TextSpan(text: 'I confirm I am '),
              TextSpan(
                text: '13 years or older',
                style: context.pStyle(
                  size: 10.8,
                  weight: FontWeight.w800,
                  color: context.pInk,
                  height: 1.35,
                ),
              ),
              const TextSpan(text: ' and understand Pimpo is only for ages 13+.'),
            ],
          ),
        ),
      ],
    );
  }
}

class _GateRow extends StatelessWidget {
  const _GateRow({
    required this.value,
    required this.onChanged,
    required this.semanticsLabel,
    required this.richText,
  });

  final bool value;
  final ValueChanged<bool> onChanged;
  final String semanticsLabel;
  final InlineSpan richText;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticsLabel,
      checked: value,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => onChanged(!value),
        child: Container(
          padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
          decoration: BoxDecoration(
            color: context.pField,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: value ? PimpoColors.cobalt.withValues(alpha: 0.55) : context.pLine,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Checkbox(
                value: value,
                onChanged: (bool? next) => onChanged(next ?? false),
                activeColor: PimpoColors.cobalt,
                semanticLabel: semanticsLabel,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              Expanded(child: Text.rich(richText)),
            ],
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Two-step Delete My Account & Data flow
// -----------------------------------------------------------------------------

Future<bool> showDeleteAccountFlow(
  BuildContext context,
  PimpoController? controller, {
  Future<bool> Function()? onDelete,
}) async {
  final PimpoController? target = controller;
  if (target == null || !target.isLoggedIn) {
    if (context.mounted) {
      showPimpoToast(context, 'Sign in to delete your account.', coral: true);
    }
    return false;
  }
  final bool? deleted = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    builder: (BuildContext sheetContext) => _DeleteAccountSheet(
      controller: target,
      onDelete: onDelete,
    ),
  );
  if (deleted == true && context.mounted) {
    final NavigatorState nav = Navigator.of(context, rootNavigator: true);
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
    nav.popUntil((Route<dynamic> route) => route.isFirst);
    messenger?.showSnackBar(
      const SnackBar(content: Text('Account and local data deleted.')),
    );
  }
  return deleted == true;
}

class _DeleteAccountSheet extends StatefulWidget {
  const _DeleteAccountSheet({required this.controller, this.onDelete});

  final PimpoController controller;
  final Future<bool> Function()? onDelete;

  @override
  State<_DeleteAccountSheet> createState() => _DeleteAccountSheetState();
}

class _DeleteAccountSheetState extends State<_DeleteAccountSheet> {
  final TextEditingController _confirm = TextEditingController();
  int _step = 0;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _runDelete() async {
    if (_busy) return;
    if (_confirm.text.trim().toUpperCase() != 'DELETE') {
      setState(() => _error = 'Type DELETE exactly to confirm.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final bool ok = widget.onDelete != null
        ? await widget.onDelete!()
        : await widget.controller.deleteMyAccount();
    if (!mounted) return;
    if (!ok) {
      setState(() {
        _busy = false;
        _error = widget.controller.deleteAccountError ?? 'Could not delete account. Check your connection and try again.';
      });
      return;
    }
    MediaStorageService.clearLocalCache();
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Container(
          margin: const EdgeInsets.all(12),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          decoration: context.pZineCard(radius: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const Icon(Icons.delete_forever_rounded, size: 21, color: PimpoColors.vermilion),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      'DELETE MY ACCOUNT & DATA',
                      style: context.pMono(size: 11, weight: FontWeight.w900, color: PimpoColors.vermilion),
                    ),
                  ),
                  PimpoIconButton(
                    icon: Icons.close_rounded,
                    tooltip: 'Cancel account deletion',
                    size: 28,
                    onTap: _busy ? null : () => Navigator.of(context).pop(false),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (_step == 0) ...<Widget>[
                Text(
                  'Step 1 of 2 · This is permanent.',
                  style: context.pMono(size: 9, weight: FontWeight.w900, color: context.pMuted),
                ),
                const SizedBox(height: 6),
                Text(
                  'Deleting your account removes your profile, posts, stories, messages, friend connections, media, and Radar presence. It also wipes local preferences and pimpo_cache on this device and signs you out. This cannot be undone.',
                  style: context.pStyle(size: 11.5, height: 1.45),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: PimpoColors.vermilion.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: PimpoColors.vermilion.withValues(alpha: 0.45)),
                  ),
                  child: Text(
                    'You will be asked to type DELETE on the next step. Shared playlists and group content you contributed may be removed for everyone.',
                    style: context.pStyle(size: 10.5, color: context.pInk, height: 1.35),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _busy ? null : () => Navigator.of(context).pop(false),
                        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(42)),
                        child: const Text('Keep My Account'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => setState(() => _step = 1),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(42),
                          backgroundColor: PimpoColors.vermilion,
                        ),
                        child: const Text('Continue'),
                      ),
                    ),
                  ],
                ),
              ] else ...<Widget>[
                Text(
                  'Step 2 of 2 · Type DELETE to confirm',
                  style: context.pMono(size: 9, weight: FontWeight.w900, color: PimpoColors.vermilion),
                ),
                const SizedBox(height: 6),
                Text(
                  'This final step calls the account deletion service, wipes local data on this device, and signs you out immediately.',
                  style: context.pStyle(size: 11.5, height: 1.45),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _confirm,
                  autofocus: true,
                  textCapitalization: TextCapitalization.characters,
                  textInputAction: TextInputAction.done,
                  enabled: !_busy,
                  onChanged: (_) {
                    if (_error != null) setState(() => _error = null);
                  },
                  onSubmitted: (_) => unawaited(_runDelete()),
                  decoration: InputDecoration(
                    hintText: 'Type DELETE',
                    filled: true,
                    fillColor: context.pField,
                    hintStyle: context.pStyle(size: 12.5, color: context.pMuted),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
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
                      borderSide: const BorderSide(color: PimpoColors.cobalt, width: 1.5),
                    ),
                  ),
                ),
                if (_error != null) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    _error!,
                    style: context.pStyle(size: 10.8, weight: FontWeight.w700, color: PimpoColors.vermilion),
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _busy ? null : () => setState(() => _step = 0),
                        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(42)),
                        child: const Text('Back'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _busy ? null : () => unawaited(_runDelete()),
                        icon: _busy
                            ? const SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.delete_forever_rounded, size: 17),
                        label: Text(_busy ? 'Deleting…' : 'Delete Everything'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(42),
                          backgroundColor: PimpoColors.vermilion,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
