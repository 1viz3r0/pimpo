import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

typedef SupabaseRowHandler = void Function(String table, Map<String, dynamic> row);

class AuthOutcome {
  const AuthOutcome.ok([this.userId, this.needsVerification = false, this.warning])
      : ok = true,
        error = null;
  const AuthOutcome.failure(this.error, {this.needsVerification = false})
      : ok = false,
        userId = null,
        warning = null;

  final bool ok;
  final String? error;
  final String? userId;
  final bool needsVerification;
  final String? warning;
}

/// Result of an insert-if-missing profile write.
///
/// [inserted] means the row was created now. [existing] means a row already
/// existed and was deliberately left untouched (so an approved profile can
/// never be reset to pending by a retrying client).
class ProfileSyncResult {
  const ProfileSyncResult._(this.ok, this.inserted, this.error);

  const ProfileSyncResult.inserted() : this._(true, true, null);
  const ProfileSyncResult.existing() : this._(true, false, null);
  const ProfileSyncResult.failed(this.error) : ok = false, inserted = false;

  final bool ok;
  final bool inserted;
  final String? error;
}

/// Result of an admin profile fetch. [error] is user-facing and non-null when
/// the list could not be loaded (for example because RLS blocked it).
class ProfilesFetchResult {
  const ProfilesFetchResult({this.rows = const <Map<String, dynamic>>[], this.error});

  final List<Map<String, dynamic>> rows;
  final String? error;

  bool get ok => error == null;
}

/// Result of an admin Activity Log fetch.
class ActivityLogFetchResult {
  const ActivityLogFetchResult({this.rows = const <Map<String, dynamic>>[], this.error});

  final List<Map<String, dynamic>> rows;
  final String? error;

  bool get ok => error == null;
}

/// Thin, fail-safe wrapper around Supabase REST + Auth + Realtime + Storage.
/// Every network path catches errors so the app boots and works offline.
class SupabaseService {
  SupabaseService._();

  static const String url = 'https://hitgjxfmqatrqwvtgpmb.supabase.co';
  static const String anonKey = 'sb_publishable_eDYu4CFCKo8DxSVvVGAtuQ_d6mYK3fv';
  static const String mediaBucket = 'pimpo-media';

  static const List<String> tables = <String>[
    'profiles',
    'pulse_posts',
    'pulse_comments',
    'circle_messages',
    'swaps',
    'sos_alerts',
    'stories',
    'rooms',
    'friend_requests',
    'reports',
    'activity_logs',
    // v0.8.0 (safe: missing tables fall back to local cache).
    'vibe_notes',
    'hangout_drops',
    // v0.9.5: shared music library + admin push notifications.
    'music_tracks',
    'admin_notifications',
  ];

  static final RegExp _emailPattern = RegExp(
    r"^[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+@[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?(?:\.[A-Za-z]{2,})+$",
  );

  static const Set<String> _disposableDomains = <String>{
    'mailinator.com',
    'mailinator.net',
    'mailinator.org',
    'tempmail.com',
    'temp-mail.org',
    'temp-mail.io',
    'tempmail.net',
    'tempmailaddress.com',
    'guerrillamail.com',
    'guerrillamail.net',
    'guerrillamail.org',
    'guerrillamail.biz',
    'guerrillamail.de',
    'sharklasers.com',
    '10minutemail.com',
    '10minutemail.net',
    '10minutemail.org',
    '10minemail.com',
    'yopmail.com',
    'yopmail.fr',
    'yopmail.net',
    'throwawaymail.com',
    'trashmail.com',
    'trashmail.net',
    'dispostable.com',
    'mintemail.com',
    'getnada.com',
    'maildrop.cc',
    'fakeinbox.com',
    'tempinbox.com',
    'mailnesia.com',
    'spam4.me',
    'getairmail.com',
    'emailondeck.com',
    'mohmal.com',
    'burnermail.io',
    'mailcatch.com',
    'mytemp.email',
  };

  static String? validateEmail(String raw) {
    final String email = raw.trim().toLowerCase();
    if (email.isEmpty) return 'Enter your email address.';
    if (email.length > 254 || !_emailPattern.hasMatch(email)) {
      return 'Enter a valid email address.';
    }
    final List<String> parts = email.split('@');
    if (parts.length != 2 || parts[1].startsWith('.') || parts[1].endsWith('.') || parts[1].contains('..')) {
      return 'Enter a valid email address.';
    }
    final String domain = parts[1];
    for (final String blocked in _disposableDomains) {
      if (domain == blocked || domain.endsWith('.$blocked')) {
        return 'Disposable email addresses are not allowed. Use a permanent email.';
      }
    }
    return null;
  }

  static SupabaseClient? _client;
  static bool _initialized = false;
  static bool _online = false;
  static bool _realtimeStarted = false;
  static String? _lastProfileError;

  /// User-facing error from the most recent profile write attempt, if any.
  static String? get lastProfileError => _lastProfileError;
  static final List<RealtimeChannel> _channels = <RealtimeChannel>[];
  static final Map<String, RealtimeChannel> _typingChannels = <String, RealtimeChannel>{};
  static RealtimeChannel? _wavesChannel;
  static String? _wavesUserId;
  static final List<RealtimeChannel> _signalChannels = <RealtimeChannel>[];
  static final List<RealtimeChannel> _adminChannels = <RealtimeChannel>[];
  static String? _adminNotifyUserId;
  static SupabaseRowHandler? onRow;
  static void Function(bool online)? onStatusChanged;

  static bool get isInitialized => _initialized;
  static bool get online => _initialized && _online;
  static bool get realtimeConnected {
    try {
      return _client?.realtime.isConnected ?? false;
    } catch (_) {
      return false;
    }
  }

  static void ensureRealtimeConnected() {
    try {
      final dynamic realtime = _client?.realtime;
      if (realtime != null && realtime.isConnected != true) {
        unawaited(realtime.connect() as Future<void>);
      }
    } catch (_) {}
  }

  /// v1.1: refreshes an expiring auth session and pushes the fresh access token
  /// into the Realtime socket so subscriptions survive long background sleeps.
  static Future<String?> refreshRealtimeAuth() async {
    try {
      final SupabaseClient? client = _client;
      if (client == null) return null;
      Session? session = client.auth.currentSession;
      final int? expiresAt = session?.expiresAt;
      final bool expiring = expiresAt == null ||
          DateTime.fromMillisecondsSinceEpoch(expiresAt * 1000)
              .isBefore(DateTime.now().add(const Duration(seconds: 30)));
      if (expiring && (session?.refreshToken ?? '').isNotEmpty) {
        try {
          final AuthResponse response = await client.auth.refreshSession();
          session = response.session ?? client.auth.currentSession;
        } catch (_) {
          session = client.auth.currentSession ?? session;
        }
      }
      final String token = (session?.accessToken ?? '').trim();
      if (token.isNotEmpty) {
        try {
          await client.realtime.setAuth(token);
        } catch (_) {}
        return token;
      }
    } catch (_) {}
    return null;
  }

  /// v1.1: drops cached realtime channels and re-opens them on resume.
  static void resubscribeRealtime() {
    final SupabaseClient? client = _client;
    final SupabaseRowHandler? handler = onRow;
    if (client == null || handler == null) return;
    final List<RealtimeChannel> old = List<RealtimeChannel>.from(_channels);
    _channels.clear();
    _realtimeStarted = false;
    for (final RealtimeChannel channel in old) {
      try {
        unawaited(client.removeChannel(channel));
      } catch (_) {}
    }
    subscribeRealtime(handler: handler);
  }
  static SupabaseClient? get client => _client;
  static User? get currentUser => _ready ? _client!.auth.currentUser : null;
  static String? get currentUserId => currentUser?.id;
  static bool get isSignedIn => currentUserId != null;
  static bool get emailConfirmed => currentUser?.emailConfirmedAt != null;
  static String get currentEmail => currentUser?.email ?? '';

  static void _setOnline(bool value) {
    if (_online == value) return;
    _online = value;
    try {
      onStatusChanged?.call(value);
    } catch (_) {
      // Status listeners are best-effort.
    }
  }

  static Future<void> init() async {
    if (_initialized) return;
    try {
      await Supabase.initialize(url: url, anonKey: anonKey);
      _client = Supabase.instance.client;
      _initialized = true;
      _setOnline(true);
    } catch (_) {
      _client = null;
      _initialized = false;
      _online = false;
    }
  }

  static bool get _ready => _initialized && _client != null;

  static String _friendlyAuthError(Object error) {
    final String raw = error.toString().toLowerCase();
    if (raw.contains('invalid login credentials')) return 'Incorrect email or password.';
    if (raw.contains('already registered') || raw.contains('already been registered')) {
      return 'That email is already registered. Try logging in.';
    }
    if (raw.contains('duplicate key') || raw.contains('profiles_handle') || raw.contains('handle')) {
      return 'That @handle is already taken. Try another.';
    }
    if (raw.contains('password') && raw.contains('at least')) return 'Password must be at least 6 characters.';
    if (raw.contains('not confirmed') || raw.contains('email not confirmed')) {
      return 'Verify your email first. Check your inbox for the confirmation link.';
    }
    if (raw.contains('invalid email') || raw.contains('email address')) return 'Enter a valid email address.';
    if (raw.contains('rate limit') || raw.contains('too many')) return 'Too many attempts. Please wait a moment.';
    if (raw.contains('network') || raw.contains('socket') || raw.contains('failed host lookup')) {
      return 'No internet connection. Check your network and try again.';
    }
    if (raw.contains('timeout') || raw.contains('timed out')) {
      return 'Connection timed out. Check your network and try again.';
    }
    final String cleaned = error
        .toString()
        .replaceFirst(RegExp(r'^[A-Za-z0-9_.]+Exception:\s*'), '')
        .replaceFirst(RegExp(r'^AuthException\([^)]*\):\s*'), '')
        .trim();
    if (cleaned.isNotEmpty && cleaned.length <= 160 && !cleaned.toLowerCase().startsWith('exception')) {
      return cleaned;
    }
    return 'Something went wrong. Please try again.';
  }

  static String _friendlyProfileError(Object error) {
    final String raw = error.toString().toLowerCase();
    if (raw.contains('infinite recursion')) {
      return 'Profile sync blocked by recursive RLS on profiles. Apply the public.is_admin() helper policies.';
    }
    if (raw.contains('row-level security') ||
        raw.contains('permission denied') ||
        raw.contains('violates row-level security')) {
      return 'Profile could not be saved. Check your connection and try again.';
    }
    if (raw.contains('duplicate key') && raw.contains('handle')) {
      return 'That @handle is already taken. Choose another handle.';
    }
    if (raw.contains('duplicate key')) {
      return 'Profile already exists for this account. Retrying sync…';
    }
    if (raw.contains('network') ||
        raw.contains('socket') ||
        raw.contains('failed host lookup') ||
        raw.contains('timeout') ||
        raw.contains('timed out')) {
      return 'No internet connection. Your profile will sync automatically when you are back online.';
    }
    return 'Profile sync failed. Retrying will try again.';
  }

  static String _friendlyProfilesFetchError(Object error) {
    final String raw = error.toString().toLowerCase();
    if (raw.contains('infinite recursion')) {
      return 'Admin user list blocked by recursive RLS on profiles. Replace it with the admin SELECT policy using public.is_admin().';
    }
    if (raw.contains('row-level security') || raw.contains('permission denied')) {
      return 'Could not load users right now. Check your connection and try again.';
    }
    if (raw.contains('network') ||
        raw.contains('socket') ||
        raw.contains('failed host lookup') ||
        raw.contains('timeout') ||
        raw.contains('timed out')) {
      return 'No internet connection. Could not load users.';
    }
    return 'Could not load users. Check your connection and try again.';
  }

  static Future<AuthOutcome> signUpWithEmail({
    required String email,
    required String password,
    required String handle,
    required String displayName,
    String bio = '',
    String statusText = '',
    String accentColor = '#02C39A',
    String interests = '',
    String area = '',
    String publicKey = '',
    String deviceName = '',
    String deviceOs = '',
    String appVersion = '0.7.1',
  }) async {
    final String? emailError = validateEmail(email);
    if (emailError != null) return AuthOutcome.failure(emailError);
    if (!_ready) return const AuthOutcome.failure('Service unavailable. Please check your internet and restart.');
    try {
      final AuthResponse response = await _client!.auth
          .signUp(
            email: email.trim(),
            password: password,
            data: <String, dynamic>{
              'handle': handle,
              'display_name': displayName,
              'bio': bio,
              'status_text': statusText,
              'accent_color': accentColor,
              'interests': interests,
              'area': area,
              'public_key': publicKey,
              'app_version': appVersion,
            },
          )
          .timeout(const Duration(seconds: 12));
      final User? user = response.user ?? _client!.auth.currentUser;
      if (user == null) {
        return const AuthOutcome.failure('Check your email to confirm your account, then log in.');
      }
      final bool confirmed = user.emailConfirmedAt != null;
      ProfileSyncResult profile = const ProfileSyncResult.failed(
        'Profile will be created on first login.',
      );
      if (confirmed) {
        // Session exists: create the pending profile right away. If RLS blocks
        // it, surface the error and keep the local signup data for retry.
        profile = await ensureOwnProfile(
          id: user.id,
          handle: handle,
          displayName: displayName,
          bio: bio,
          publicKey: publicKey,
          area: area,
          status: 'pending',
          statusText: statusText,
          accentColor: accentColor,
          interests: interests,
          deviceName: deviceName,
          deviceOs: deviceOs,
          appVersionValue: appVersion,
        );
      }
      _setOnline(true);
      return AuthOutcome.ok(
        user.id,
        !confirmed,
        confirmed && !profile.ok ? profile.error : null,
      );
    } catch (error) {
      _setOnline(false);
      return AuthOutcome.failure(_friendlyAuthError(error));
    }
  }

  static Future<AuthOutcome> signInWithPassword({required String email, required String password}) async {
    final String? emailError = validateEmail(email);
    if (emailError != null) return AuthOutcome.failure(emailError);
    if (!_ready) return const AuthOutcome.failure('Service unavailable. Please check your internet and restart.');
    try {
      final AuthResponse response = await _client!.auth
          .signInWithPassword(email: email.trim(), password: password)
          .timeout(const Duration(seconds: 12));
      _setOnline(true);
      final User? user = response.user ?? _client!.auth.currentUser;
      final String? userId = user?.id;
      if (userId == null) return const AuthOutcome.failure('Could not sign in. Please try again.');
      if (user?.emailConfirmedAt == null) {
        try {
          await _client!.auth.signOut();
        } catch (_) {}
        return const AuthOutcome.failure(
          'Verify your email first. Check your inbox for the confirmation link.',
          needsVerification: true,
        );
      }
      return AuthOutcome.ok(userId);
    } catch (error) {
      final String message = _friendlyAuthError(error);
      final bool needsVerification = message.toLowerCase().contains('verify your email');
      return AuthOutcome.failure(message, needsVerification: needsVerification);
    }
  }

  static Future<String?> resendVerificationEmail(String email) async {
    final String clean = email.trim();
    if (clean.isEmpty) return 'Enter the email you signed up with.';
    if (!_ready) return 'Service unavailable. Check your internet and try again.';
    try {
      await _client!.auth.resend(email: clean, type: OtpType.signup).timeout(const Duration(seconds: 12));
      _setOnline(true);
      return null;
    } catch (error) {
      _setOnline(false);
      final String raw = error.toString().toLowerCase();
      if (raw.contains('rate limit') || raw.contains('too many') || raw.contains('security')) {
        return 'Please wait a moment before requesting another link.';
      }
      if (raw.contains('network') || raw.contains('socket') || raw.contains('failed host lookup')) {
        return 'No internet connection. Check your network and try again.';
      }
      return 'Could not resend the verification link. Please try again.';
    }
  }

  static Future<void> signOut() async {
    if (!_ready) return;
    try {
      await _client!.auth.signOut().timeout(const Duration(seconds: 8));
    } catch (_) {
      // Local state is cleared by the controller even if network sign-out fails.
    }
  }

  /// Calls the account deletion RPC for the signed-in user. Returns an error
  /// message on failure, or null when the server purge succeeded.
  static Future<String?> deleteMyAccount() async {
    if (!_ready) return 'Service unavailable. Check your connection and try again.';
    final User? user = _client!.auth.currentUser;
    if (user == null) return 'Sign in to delete your account.';
    try {
      await _client!.rpc('delete_my_account').timeout(const Duration(seconds: 15));
      _setOnline(true);
      return null;
    } catch (error) {
      final String raw = error.toString().toLowerCase();
      if (raw.contains('network') ||
          raw.contains('socket') ||
          raw.contains('failed host lookup') ||
          raw.contains('timeout')) {
        _setOnline(false);
        return 'No internet connection. Reconnect and try again.';
      }
      return 'Could not delete your account. Please try again or email support@pimpo.app.';
    }
  }

  static Future<Map<String, dynamic>?> fetchProfile(String id) async {
    if (!_ready || id.isEmpty) return null;
    try {
      final List<dynamic> rows = await _client!
          .from('profiles')
          .select()
          .eq('id', id)
          .limit(1)
          .timeout(const Duration(seconds: 6));
      _setOnline(true);
      for (final dynamic row in rows) {
        if (row is Map) return Map<String, dynamic>.from(row);
      }
      return null;
    } catch (_) {
      _setOnline(false);
      return null;
    }
  }

  static Future<Map<String, dynamic>?> fetchProfileByHandle(String handle) async {
    final String clean = handle.trim().toLowerCase().replaceFirst(RegExp(r'^@+'), '');
    if (!_ready || clean.isEmpty) return null;
    try {
      final List<dynamic> rows = await _client!
          .from('profiles')
          .select()
          .eq('handle', clean)
          .limit(1)
          .timeout(const Duration(seconds: 6));
      _setOnline(true);
      for (final dynamic row in rows) {
        if (row is Map) return Map<String, dynamic>.from(row);
      }
      return null;
    } catch (_) {
      _setOnline(false);
      return null;
    }
  }

  /// v0.9.6: fetches ALL rows from public.profiles (paginated) so Radar can
  /// see every user, not just approved/active rows.
  static Future<List<Map<String, dynamic>>> fetchProfiles() async {
    if (!_ready) return const <Map<String, dynamic>>[];
    const int pageSize = 500;
    const int maxPages = 20;
    final List<Map<String, dynamic>> out = <Map<String, dynamic>>[];
    try {
      for (int page = 0; page < maxPages; page++) {
        final int from = page * pageSize;
        final List<dynamic> rows = await _client!
            .from('profiles')
            .select()
            .order('last_seen', ascending: false)
            .order('id', ascending: true)
            .range(from, from + pageSize - 1)
            .timeout(const Duration(seconds: 8));
        out.addAll(rows.whereType<Map>().map((Map row) => Map<String, dynamic>.from(row)));
        if (rows.length < pageSize) break;
      }
      _setOnline(true);
      return out;
    } catch (_) {
      _setOnline(false);
      return out;
    }
  }

  /// v0.9.6: ALL profiles for the Admin Push Center user picker.
  static Future<List<Map<String, dynamic>>> fetchPushProfiles() async {
    if (!_ready) return const <Map<String, dynamic>>[];
    const int pageSize = 500;
    const int maxPages = 20;
    final List<Map<String, dynamic>> out = <Map<String, dynamic>>[];
    try {
      for (int page = 0; page < maxPages; page++) {
        final int from = page * pageSize;
        final List<dynamic> rows = await _client!
            .from('profiles')
            .select('id, handle, display_name, is_admin')
            .order('id', ascending: true)
            .range(from, from + pageSize - 1)
            .timeout(const Duration(seconds: 8));
        out.addAll(rows.whereType<Map>().map((Map row) => Map<String, dynamic>.from(row)));
        if (rows.length < pageSize) break;
      }
      _setOnline(true);
      return out;
    } catch (_) {
      _setOnline(false);
      return out;
    }
  }

  /// Fetches every visible profile for an admin, paginating past the REST
  /// default limit so pending signups are never cut off. Returns null/empty
  /// rows with an error when RLS or the network blocks the query.
  static Future<ProfilesFetchResult> fetchProfilesForAdmin() async {
    if (!_ready) {
      return const ProfilesFetchResult(
        error: 'Service unavailable. Check your internet and restart.',
      );
    }
    const int pageSize = 500;
    const int maxPages = 20;
    final List<Map<String, dynamic>> out = <Map<String, dynamic>>[];
    try {
      for (int page = 0; page < maxPages; page++) {
        final int from = page * pageSize;
        final List<dynamic> rows = await _client!
            .from('profiles')
            .select()
            .order('last_seen', ascending: false)
            .order('id', ascending: true)
            .range(from, from + pageSize - 1)
            .timeout(const Duration(seconds: 8));
        out.addAll(
          rows.whereType<Map>().map((Map row) => Map<String, dynamic>.from(row)),
        );
        if (rows.length < pageSize) break;
      }
      _setOnline(true);
      return ProfilesFetchResult(rows: out);
    } catch (error) {
      _setOnline(false);
      return ProfilesFetchResult(rows: out, error: _friendlyProfilesFetchError(error));
    }
  }

  static Future<bool> updateProfileFields(String id, Map<String, dynamic> fields) async {
    if (!_ready || id.isEmpty) {
      _lastProfileError = 'Service unavailable. Check your internet and restart.';
      return false;
    }
    final Map<String, dynamic> row = Map<String, dynamic>.from(fields);
    for (int attempt = 0; attempt < 12; attempt++) {
      try {
        final List<dynamic> rows = await _client!
            .from('profiles')
            .update(row)
            .eq('id', id)
            .select()
            .timeout(const Duration(seconds: 6));
        _setOnline(true);
        // RLS can silently filter an UPDATE to 0 rows; only report success when
        // the row was actually updated and returned.
        if (rows.isEmpty) {
          _lastProfileError =
              'Profile update did not save. Retrying sync will try again.';
          return false;
        }
        _lastProfileError = null;
        return true;
      } catch (error) {
        final RegExpMatch? missing =
            RegExp(r"Could not find the '([^']+)' column").firstMatch(error.toString());
        final String? column = missing?.group(1);
        if (column != null && column != 'id' && row.length >= 1 && row.containsKey(column)) {
          row.remove(column);
          continue;
        }
        _setOnline(false);
        _lastProfileError = _friendlyProfileError(error);
        return false;
      }
    }
    _lastProfileError = 'Profile update failed.';
    return false;
  }

  static Future<bool> updateProfileStatus(String id, String status) async {
    if (id.isEmpty) return false;
    return updateProfileFields(id, <String, dynamic>{'status': status});
  }

  /// Best-effort presence heartbeat. Never touches the profile outbox/error
  /// state, so a not-yet-applied `presence_mode`/`real_online` SQL migration
  /// can never break existing profile syncing.
  static Future<bool> syncPresence({
    required String id,
    required String presenceMode,
    required bool realOnline,
    DateTime? realLastSeen,
    String? appVersionValue,
  }) async {
    if (!_ready || id.isEmpty) return false;
    final DateTime now = DateTime.now().toUtc();
    try {
      await _client!
          .from('profiles')
          .update(<String, dynamic>{
            'presence_mode': presenceMode,
            'real_online': realOnline,
            'real_last_seen': (realLastSeen ?? now.toLocal()).toUtc().toIso8601String(),
            'last_seen': now.toIso8601String(),
            if (appVersionValue != null && appVersionValue.trim().isNotEmpty)
              'app_version': appVersionValue.trim(),
          })
          .eq('id', id)
          .timeout(const Duration(seconds: 5));
      _setOnline(true);
      return true;
    } catch (_) {
      // Missing columns or RLS are tolerated until the SQL migration runs.
      return false;
    }
  }

  /// Best-effort daily leaderboard heartbeat. Tolerates missing columns until
  /// the SQL migration is applied, and never touches profile error state.
  static Future<bool> syncDailyStats({
    required String id,
    required int dailyActiveSec,
    required int dailyListenSec,
    required int streakDays,
    DateTime? lastSeen,
  }) async {
    if (!_ready || id.isEmpty) return false;
    final Map<String, dynamic> row = <String, dynamic>{
      'daily_active_sec': dailyActiveSec,
      'daily_listen_sec': dailyListenSec,
      'streak_days': streakDays,
      'last_seen': (lastSeen ?? DateTime.now()).toUtc().toIso8601String(),
    };
    for (int attempt = 0; attempt < 8; attempt++) {
      try {
        await _client!
            .from('profiles')
            .update(row)
            .eq('id', id)
            .timeout(const Duration(seconds: 5));
        _setOnline(true);
        return true;
      } catch (error) {
        final RegExpMatch? missing =
            RegExp(r"Could not find the '([^']+)' column").firstMatch(error.toString());
        final String? column = missing?.group(1);
        if (column != null && row.containsKey(column) && row.length > 1) {
          row.remove(column);
          continue;
        }
        return false;
      }
    }
    return false;
  }

  /// Appends an admin-visible activity log row. Best-effort: failures (for
  /// example before the activity_logs SQL is applied) are silently ignored.
  static Future<void> logActivity({
    required String eventType,
    required String category,
    required String summary,
    String? userId,
    String? handle,
    bool? realOnline,
    String? presenceMode,
    String? deviceName,
    String? id,
  }) async {
    if (!_ready) return;
    final String cleanEvent = eventType.trim();
    final String cleanCategory = category.trim().toLowerCase();
    final String cleanSummary = summary.trim();
    if (cleanEvent.isEmpty || cleanCategory.isEmpty || cleanSummary.isEmpty) return;
    try {
      await safeInsert('activity_logs', <String, dynamic>{
        'id': id != null && id.isNotEmpty ? id : _uuidV4(),
        'user_id': (userId ?? '').trim(),
        'handle': (handle ?? '').trim(),
        'event_type': cleanEvent,
        'category': cleanCategory,
        'summary': cleanSummary,
        'real_online': realOnline,
        'presence_mode': presenceMode,
        'device_name': deviceName,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      }, upsert: false);
    } catch (_) {
      // Activity logging must never break user actions.
    }
  }

  /// Admin-only Activity Log fetch (RLS restricts SELECT to public.is_admin()).
  static Future<ActivityLogFetchResult> fetchActivityLogs({int limit = 300}) async {
    if (!_ready) {
      return const ActivityLogFetchResult(
        error: 'Service unavailable. Check your internet and restart.',
      );
    }
    try {
      final List<dynamic> rows = await _client!
          .from('activity_logs')
          .select()
          .order('created_at', ascending: false)
          .limit(limit)
          .timeout(const Duration(seconds: 8));
      _setOnline(true);
      return ActivityLogFetchResult(
        rows: rows
            .whereType<Map>()
            .map((Map row) => Map<String, dynamic>.from(row))
            .toList(growable: false),
      );
    } catch (error) {
      final String raw = error.toString().toLowerCase();
      final String message;
      if (raw.contains('row-level security') || raw.contains('permission denied')) {
        message = 'Activity Log blocked by RLS. Apply the admin-only SELECT policy on public.activity_logs.';
      } else if (raw.contains('does not exist') || raw.contains('undefined table')) {
        message = 'Activity Log is unavailable right now.';
      } else if (raw.contains('network') ||
          raw.contains('socket') ||
          raw.contains('failed host lookup') ||
          raw.contains('timeout') ||
          raw.contains('timed out')) {
        message = 'No internet connection. Could not load the Activity Log.';
      } else {
        message = 'Could not load the Activity Log. Check your connection and try again.';
      }
      return ActivityLogFetchResult(error: message);
    }
  }

  static Future<bool> pingHealth() async {
    if (!_ready) return false;
    try {
      await _client!
          .from('profiles')
          .select('id')
          .limit(1)
          .timeout(const Duration(seconds: 5));
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static Future<Map<String, List<Map<String, dynamic>>>> fetchInitialData() async {
    if (!_ready) return <String, List<Map<String, dynamic>>>{};
    final Map<String, List<Map<String, dynamic>>> out = <String, List<Map<String, dynamic>>>{};
    bool anySuccess = false;
    await Future.wait<void>(
      tables.map((String table) async {
        try {
          final List<Map<String, dynamic>> rows = table == 'profiles'
              ? await fetchProfiles().timeout(const Duration(seconds: 20))
              : await _select(
                  table,
                  order: 'created_at',
                  expiresAfterNow: table == 'stories' || table == 'vibe_notes' || table == 'hangout_drops',
                ).timeout(const Duration(seconds: 20));
          out[table] = rows;
          anySuccess = true;
        } catch (_) {
          out[table] = const <Map<String, dynamic>>[];
        }
      }),
    ).timeout(const Duration(seconds: 25), onTimeout: () => <void>[]);
    _setOnline(anySuccess);
    return out;
  }

  static Future<List<Map<String, dynamic>>> _select(
    String table, {
    required String order,
    bool expiresAfterNow = false,
  }) async {
    const int pageSize = 500;
    const int maxPages = 20;
    final List<Map<String, dynamic>> out = <Map<String, dynamic>>[];
    for (int page = 0; page < maxPages; page++) {
      final int from = page * pageSize;
      var query = _client!.from(table).select();
      if (expiresAfterNow) {
        query = query.gt('expires_at', DateTime.now().toUtc().toIso8601String());
      }
      final List<dynamic> rows = await query
          .order(order, ascending: false)
          .order('id', ascending: true)
          .range(from, from + pageSize - 1)
          .timeout(const Duration(seconds: 5));
      out.addAll(rows.whereType<Map>().map((Map row) => Map<String, dynamic>.from(row)));
      if (rows.length < pageSize) break;
    }
    return out;
  }

  static void subscribeRealtime({required SupabaseRowHandler handler}) {
    onRow = handler;
    final SupabaseClient? client = _client;
    if (client == null || _realtimeStarted) return;
    _realtimeStarted = true;
    for (final String table in tables) {
      if (table == 'admin_notifications') continue;
      try {
        final RealtimeChannel channel = client.channel('pimpo-$table');
        channel.onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: table,
          callback: (PostgresChangePayload payload) {
            if (payload.eventType == PostgresChangeEvent.delete) {
              final Map<String, dynamic> old = Map<String, dynamic>.from(payload.oldRecord);
              if (old.isEmpty) return;
              old['_deleted'] = true;
              onRow?.call(table, old);
              return;
            }
            if (payload.newRecord.isEmpty) return;
            onRow?.call(table, Map<String, dynamic>.from(payload.newRecord));
          },
        );
        channel.subscribe();
        _channels.add(channel);
      } catch (_) {
        // Realtime is best-effort; REST + offline mesh still work.
      }
    }
  }

  static Future<void> unsubscribeRealtime() async {
    for (final RealtimeChannel channel in _channels) {
      try {
        await _client?.removeChannel(channel);
      } catch (_) {}
    }
    _channels.clear();
    _realtimeStarted = false;
    final RealtimeChannel? waves = _wavesChannel;
    _wavesChannel = null;
    _wavesUserId = null;
    if (waves != null) {
      try {
        await _client?.removeChannel(waves);
      } catch (_) {}
    }
    for (final RealtimeChannel channel in _typingChannels.values) {
      try {
        await _client?.removeChannel(channel);
      } catch (_) {}
    }
    _typingChannels.clear();
    final List<RealtimeChannel> adminChannels = List<RealtimeChannel>.from(_adminChannels);
    _adminChannels.clear();
    _adminNotifyUserId = null;
    for (final RealtimeChannel channel in adminChannels) {
      try {
        await _client?.removeChannel(channel);
      } catch (_) {}
    }
  }

  /// Inserts an end-to-end Wave row (best-effort, never throws).
  static Future<bool> insertWave({
    required String id,
    required String fromUserId,
    required String fromName,
    required String fromHandle,
    required String toUserId,
    DateTime? createdAt,
  }) async {
    if (!_ready || id.isEmpty || fromUserId.isEmpty || toUserId.isEmpty) return false;
    try {
      await safeInsert('waves', <String, dynamic>{
        'id': id,
        'from_user_id': fromUserId,
        'from_name': fromName,
        'from_handle': fromHandle,
        'to_user_id': toUserId,
        'created_at': (createdAt ?? DateTime.now()).toUtc().toIso8601String(),
      }, upsert: false);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  /// Recent incoming + outgoing waves for a user (loaded on sync).
  static Future<List<Map<String, dynamic>>> fetchWavesForUser(String userId, {int limit = 60}) async {
    if (!_ready || userId.isEmpty) return const <Map<String, dynamic>>[];
    try {
      final List<dynamic> rows = await _client!
          .from('waves')
          .select()
          .or('from_user_id.eq.$userId,to_user_id.eq.$userId')
          .order('created_at', ascending: false)
          .limit(limit)
          .timeout(const Duration(seconds: 8));
      _setOnline(true);
      return rows
          .whereType<Map>()
          .map((Map row) => Map<String, dynamic>.from(row))
          .toList(growable: false);
    } catch (_) {
      return const <Map<String, dynamic>>[];
    }
  }

  /// Realtime INSERT subscription for waves addressed to [userId].
  static void subscribeWaves({
    required String userId,
    required void Function(Map<String, dynamic> row) onInsert,
  }) {
    final SupabaseClient? client = _client;
    if (client == null || userId.isEmpty) return;
    if (_wavesChannel != null && _wavesUserId == userId) return;
    final RealtimeChannel? previous = _wavesChannel;
    _wavesChannel = null;
    _wavesUserId = null;
    if (previous != null) {
      try {
        unawaited(client.removeChannel(previous));
      } catch (_) {}
    }
    try {
      final RealtimeChannel channel = client.channel('pimpo-waves-$userId');
      channel.onPostgresChanges(
        event: PostgresChangeEvent.insert,
        schema: 'public',
        table: 'waves',
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'to_user_id',
          value: userId,
        ),
        callback: (PostgresChangePayload payload) {
          if (payload.newRecord.isEmpty) return;
          onInsert(Map<String, dynamic>.from(payload.newRecord));
        },
      );
      channel.subscribe();
      _wavesChannel = channel;
      _wavesUserId = userId;
    } catch (_) {
      // Realtime is best-effort; REST sync still loads recent waves.
    }
  }

  /// Inserts a WebRTC signaling row into `call_signals`.
  static Future<bool> insertCallSignal({
    required String id,
    required String callId,
    required String callerId,
    required String calleeId,
    required String type,
    required Map<String, dynamic> payload,
    List<String>? participants,
  }) async {
    if (!_ready || id.isEmpty || callId.isEmpty || callerId.isEmpty || calleeId.isEmpty) {
      return false;
    }
    final Map<String, dynamic> row = <String, dynamic>{
      'id': id,
      'call_id': callId,
      'caller_id': callerId,
      'callee_id': calleeId,
      'type': type,
      'signal_type': type,
      'payload': payload,
      if (participants != null && participants.isNotEmpty) 'participants': participants,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    };
    for (int attempt = 0; attempt < 5; attempt++) {
      try {
        await _client!.from('call_signals').insert(row).timeout(const Duration(seconds: 6));
        _setOnline(true);
        return true;
      } catch (error) {
        final RegExpMatch? missing =
            RegExp(r"Could not find the '([^']+)' column").firstMatch(error.toString());
        final String? column = missing?.group(1);
        if (column != null && row.length > 4 && row.containsKey(column)) {
          row.remove(column);
          continue;
        }
        _setOnline(false);
        return false;
      }
    }
    return false;
  }

  /// Global listener for call signals addressed to or initiated by [userId].
  static void subscribeCallSignals({
    required String userId,
    required void Function(Map<String, dynamic> row) onSignal,
  }) {
    final SupabaseClient? client = _client;
    if (client == null || userId.isEmpty) return;
    unawaited(unsubscribeCallSignals());
    for (final (String tag, String column) in <(String, String)>[
      ('callee', 'callee_id'),
      ('caller', 'caller_id'),
    ]) {
      try {
        final RealtimeChannel channel = client.channel('pimpo-call-$tag-$userId');
        channel.onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'call_signals',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: column,
            value: userId,
          ),
          callback: (PostgresChangePayload payload) {
            if (payload.eventType == PostgresChangeEvent.delete) return;
            if (payload.newRecord.isEmpty) return;
            onSignal(Map<String, dynamic>.from(payload.newRecord));
          },
        );
        channel.subscribe();
        _signalChannels.add(channel);
      } catch (_) {
        // Calling is best-effort; UI reports connection failures.
      }
    }
  }

  static Future<void> unsubscribeCallSignals() async {
    final List<RealtimeChannel> channels = List<RealtimeChannel>.from(_signalChannels);
    _signalChannels.clear();
    for (final RealtimeChannel channel in channels) {
      try {
        await _client?.removeChannel(channel);
      } catch (_) {}
    }
  }

  /// Lightweight Realtime Broadcast typing channel for a DM/room thread.
  static RealtimeChannel? subscribeTyping({
    required String threadId,
    required void Function(String userId, String name) onTyping,
  }) {
    final SupabaseClient? client = _client;
    if (client == null || threadId.isEmpty) return null;
    try {
      final RealtimeChannel? previous = _typingChannels.remove(threadId);
      if (previous != null) {
        try {
          unawaited(client.removeChannel(previous));
        } catch (_) {}
      }
      final RealtimeChannel channel = client.channel('pimpo-typing-$threadId');
      channel.onBroadcast(
        event: 'typing',
        callback: (Map<String, dynamic> payload) {
          final String userId = (payload['user_id'] ?? '').toString();
          final String name = (payload['name'] ?? '').toString();
          if (userId.isNotEmpty) onTyping(userId, name);
        },
      );
      channel.subscribe();
      _typingChannels[threadId] = channel;
      return channel;
    } catch (_) {
      return null;
    }
  }

  static Future<void> sendTyping({
    required String threadId,
    required String userId,
    required String name,
  }) async {
    final RealtimeChannel? channel = _typingChannels[threadId];
    if (!_ready || channel == null || userId.isEmpty) return;
    try {
      await channel
          .sendBroadcastMessage(
            event: 'typing',
            payload: <String, dynamic>{
              'user_id': userId,
              'name': name,
              'at': DateTime.now().millisecondsSinceEpoch,
            },
          )
          .timeout(const Duration(seconds: 4));
    } catch (_) {
      // Typing is best-effort and never blocks messaging.
    }
  }

  static Future<void> unsubscribeTyping(String threadId, RealtimeChannel? channel) async {
    if (channel == null) return;
    if (identical(_typingChannels[threadId], channel)) _typingChannels.remove(threadId);
    try {
      await _client?.removeChannel(channel);
    } catch (_) {}
  }

  static Future<String?> uploadPulsePhoto(Uint8List bytes) async {
    if (!_ready || bytes.isEmpty) return null;
    try {
      final String path = 'pulse-${DateTime.now().microsecondsSinceEpoch}.jpg';
      await _client!.storage.from(mediaBucket).uploadBinary(
            path,
            bytes,
            fileOptions: const FileOptions(contentType: 'image/jpeg', upsert: true),
          );
      final String publicUrl = _client!.storage.from(mediaBucket).getPublicUrl(path);
      _setOnline(true);
      return publicUrl;
    } catch (_) {
      _setOnline(false);
      return null;
    }
  }

  /// v1.x-only optional columns that older app versions or older Supabase
  /// schemas may not know about. They are stripped automatically on retry.
  static const List<String> _optionalV1Keys = <String>[
    'msg_type',
    'meta_json',
    'reply_to_id',
    'reply_preview',
    'category',
    'target_id',
    'target_user_id',
  ];

  static bool _isUnknownColumnError(Object error) {
    final String raw = error.toString();
    if (raw.contains('42703') || raw.contains('PGRST204')) return true;
    final String lower = raw.toLowerCase();
    return lower.contains("could not find the '") && lower.contains('column');
  }

  static String? _missingColumnName(Object error) {
    final RegExpMatch? missing =
        RegExp(r"Could not find the '([^']+)' column").firstMatch(error.toString());
    return missing?.group(1);
  }

  /// v1.1: ensures every payload keeps the legacy core fields populated next
  /// to v1.x-only fields so older clients can still parse the row.
  static Map<String, dynamic> _withLegacyCoreFields(String table, Map<String, dynamic> payload) {
    final Map<String, dynamic> row = Map<String, dynamic>.from(payload);
    final String now = DateTime.now().toUtc().toIso8601String();
    row['created_at'] ??= now;
    switch (table) {
      case 'circle_messages':
        if ((row['kind'] ?? '').toString().trim().isEmpty) row['kind'] = 'dm';
        row['room_id'] ??= '';
        row['sender_id'] ??= '';
        row['sender_name'] ??= '';
        row['recipient_id'] ??= null;
        row['content'] ??= '';
        break;
      case 'waves':
        row['from_name'] ??= '';
        row['from_handle'] ??= '';
        row['from_user_id'] ??= '';
        row['to_user_id'] ??= '';
        break;
      case 'activity_logs':
        row['id'] ??= _uuidV4();
        row['category'] ??= 'social';
        row['event_type'] ??= 'activity';
        row['summary'] ??= '';
        row['user_id'] ??= '';
        row['handle'] ??= '';
        break;
      case 'admin_notifications':
        row['sender_id'] ??= '';
        row['title'] ??= '';
        row['body'] ??= '';
        row['target_type'] ??= row['target_user_id'] == null ? 'broadcast' : 'direct';
        row['user_id'] ??= row['target_user_id'];
        row['recipient_id'] ??= row['target_user_id'];
        row['message'] ??= row['body'];
        break;
      case 'hangout_drops':
        row['note'] ??= '';
        row['attendees'] ??= <Map<String, dynamic>>[];
        row['expires_at'] ??= DateTime.now()
            .toUtc()
            .add(const Duration(hours: 24))
            .toIso8601String();
        break;
      case 'stories':
        row['caption'] ??= '';
        row['mood'] ??= '';
        row['views_count'] ??= 0;
        row['expires_at'] ??= DateTime.now()
            .toUtc()
            .add(const Duration(hours: 24))
            .toIso8601String();
        break;
      case 'music_tracks':
        row['audio_url'] ??= row['url'] ?? row['public_url'] ?? '';
        row['url'] ??= row['audio_url'];
        row['public_url'] ??= row['audio_url'];
        break;
    }
    return row;
  }

  /// v1.1: cross-version safe insert/upsert. Populates legacy core fields,
  /// retries after stripping optional v1.x keys on 42703/PGRST204 errors.
  static Future<void> safeInsert(
    String table,
    Map<String, dynamic> payload, {
    bool upsert = true,
    String? onConflict,
  }) async {
    if (!_ready) throw StateError('Supabase unavailable');
    final Map<String, dynamic> row = _withLegacyCoreFields(table, payload);
    for (int attempt = 0; attempt < 20; attempt++) {
      try {
        if (upsert) {
          if (onConflict != null && onConflict.trim().isNotEmpty) {
            await _client!
                .from(table)
                .upsert(row, onConflict: onConflict.trim())
                .timeout(const Duration(seconds: 6));
          } else {
            await _client!.from(table).upsert(row).timeout(const Duration(seconds: 6));
          }
        } else {
          await _client!.from(table).insert(row).timeout(const Duration(seconds: 6));
        }
        _setOnline(true);
        return;
      } catch (error) {
        if (!_isUnknownColumnError(error)) rethrow;
        final String? missing = _missingColumnName(error);
        bool removed = false;
        if (missing != null &&
            missing != 'id' &&
            row.containsKey(missing) &&
            row.length > 1) {
          row.remove(missing);
          removed = true;
        }
        if (!removed) {
          for (final String key in _optionalV1Keys) {
            if (row.containsKey(key) && row.length > 1) {
              row.remove(key);
              removed = true;
              break;
            }
          }
        }
        if (!removed) rethrow;
      }
    }
    throw StateError('Could not write $table row.');
  }

  /// Upserts a row, dropping columns that older schemas do not have yet.
  static Future<void> _upsertWithFallback(String table, Map<String, dynamic> row) async {
    await safeInsert(table, row);
  }

  /// Inserts the user's profile only if it does not already exist.
  ///
  /// Uses `ignoreDuplicates` so a retrying client can never overwrite an
  /// already-approved row with `status = 'pending'`. The `.select()` result
  /// distinguishes an insert from an existing row and propagates RLS errors.
  static Future<ProfileSyncResult> ensureOwnProfile({
    required String id,
    required String handle,
    required String displayName,
    String bio = '',
    String publicKey = '',
    double? lat,
    double? lng,
    String area = '',
    String status = 'pending',
    String? statusText,
    String? accentColor,
    String? interests,
    String? deviceName,
    String? deviceOs,
    String? appVersionValue,
    bool? showOnRadar,
    String? avatarUrl,
  }) async {
    if (!_ready) {
      return const ProfileSyncResult.failed(
        'Service unavailable. Check your internet and restart.',
      );
    }
    try {
      final Map<String, dynamic> row = <String, dynamic>{
        'id': id,
        'handle': handle,
        'display_name': displayName,
        'bio': bio,
        'public_key': publicKey,
        'status': status,
        'last_seen': DateTime.now().toUtc().toIso8601String(),
        if (statusText != null) 'status_text': statusText,
        if (accentColor != null) 'accent_color': accentColor,
        if (interests != null) 'interests': interests,
        if (deviceName != null && deviceName.isNotEmpty) 'device_name': deviceName,
        if (deviceOs != null && deviceOs.isNotEmpty) 'device_os': deviceOs,
        if (appVersionValue != null && appVersionValue.isNotEmpty) 'app_version': appVersionValue,
        if (showOnRadar != null) 'show_on_radar': showOnRadar,
        if (showOnRadar != null) 'radar_visible': showOnRadar,
        if (avatarUrl != null && avatarUrl.trim().isNotEmpty) 'avatar_url': avatarUrl.trim(),
      };
      if (lat != null && lng != null) {
        row['lat'] = lat;
        row['lng'] = lng;
        row['area'] = area;
        row['location_updated_at'] = DateTime.now().toUtc().toIso8601String();
      } else if (area.isNotEmpty) {
        row['area'] = area;
      }
      final Map<String, dynamic> current = Map<String, dynamic>.from(row);
      for (int attempt = 0; attempt < 12; attempt++) {
        try {
          final List<dynamic> inserted = await _client!
              .from('profiles')
              .upsert(current, ignoreDuplicates: true)
              .select()
              .timeout(const Duration(seconds: 8));
          _setOnline(true);
          _lastProfileError = null;
          return inserted.isEmpty
              ? const ProfileSyncResult.existing()
              : const ProfileSyncResult.inserted();
        } catch (error) {
          final RegExpMatch? missing =
              RegExp(r"Could not find the '([^']+)' column").firstMatch(error.toString());
          final String? column = missing?.group(1);
          if (column != null && column != 'id' && current.length > 1 && current.containsKey(column)) {
            current.remove(column);
            continue;
          }
          rethrow;
        }
      }
      return const ProfileSyncResult.failed('Could not sync profile.');
    } catch (error) {
      _setOnline(false);
      _lastProfileError = _friendlyProfileError(error);
      return ProfileSyncResult.failed(_lastProfileError!);
    }
  }

  static Future<bool> upsertProfile({
    required String id,
    required String handle,
    required String displayName,
    String bio = '',
    String publicKey = '',
    double? lat,
    double? lng,
    String area = '',
    String? status,
    String? statusText,
    String? accentColor,
    String? interests,
    String? avatarUrl,
    String? deviceName,
    String? deviceOs,
    String? appVersionValue,
    bool? showOnRadar,
  }) async {
    if (!_ready) return false;
    try {
      final Map<String, dynamic> row = <String, dynamic>{
        'id': id,
        'handle': handle,
        'display_name': displayName,
        'bio': bio,
        'public_key': publicKey,
        'last_seen': DateTime.now().toUtc().toIso8601String(),
        if (status != null) 'status': status,
        if (statusText != null) 'status_text': statusText,
        if (accentColor != null) 'accent_color': accentColor,
        if (interests != null) 'interests': interests,
        if (deviceName != null && deviceName.isNotEmpty) 'device_name': deviceName,
        if (deviceOs != null && deviceOs.isNotEmpty) 'device_os': deviceOs,
        if (appVersionValue != null && appVersionValue.isNotEmpty) 'app_version': appVersionValue,
        if (showOnRadar != null) 'show_on_radar': showOnRadar,
        if (showOnRadar != null) 'radar_visible': showOnRadar,
        if (avatarUrl != null && avatarUrl.trim().isNotEmpty) 'avatar_url': avatarUrl.trim(),
      };
      if (lat != null && lng != null) {
        row['lat'] = lat;
        row['lng'] = lng;
        row['area'] = area;
        row['location_updated_at'] = DateTime.now().toUtc().toIso8601String();
      } else if (area.isNotEmpty) {
        row['area'] = area;
      }
      await _upsertWithFallback('profiles', row);
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static Future<void> updateProfileLocation(String id, double lat, double lng, String area) async {
    if (!_ready || id.isEmpty) return;
    try {
      await _client!.from('profiles').update(<String, dynamic>{
        'lat': lat,
        'lng': lng,
        'area': area,
        'location_updated_at': DateTime.now().toUtc().toIso8601String(),
        'radar_visible': true,
        'last_seen': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', id).timeout(const Duration(seconds: 5));
      _setOnline(true);
    } catch (_) {
      _setOnline(false);
    }
  }

  static Future<bool> insertPost({
    required String id,
    required String authorId,
    required String authorName,
    required String authorHandle,
    required String content,
    String? imageUrl,
    String? mediaUrl,
    String location = 'Nearby',
    int likesCount = 0,
    int relaysCount = 0,
    Map<String, dynamic>? reactions,
    Map<String, dynamic>? poll,
    DateTime? createdAt,
  }) async {
    if (!_ready) return false;
    try {
      final String? cleanMedia = (mediaUrl ?? '').trim().isEmpty ? null : mediaUrl!.trim();
      final Map<String, dynamic> row = <String, dynamic>{
        'id': id,
        'author_id': authorId,
        'author_name': authorName,
        'author_handle': authorHandle,
        'content': content,
        if (cleanMedia != null) 'media_url': cleanMedia,
        'location': location,
        'likes_count': likesCount,
        'relays_count': relaysCount,
        if (reactions != null) 'reactions': reactions,
        if (poll != null) 'poll': poll,
        'created_at': (createdAt ?? DateTime.now()).toUtc().toIso8601String(),
      };
      await _upsertWithFallback('pulse_posts', row);
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static Future<void> updatePostCounters(String id, {required int likesCount, required int relaysCount}) async {
    if (!_ready) return;
    try {
      await _client!.from('pulse_posts').update(<String, dynamic>{
        'likes_count': likesCount,
        'relays_count': relaysCount,
      }).eq('id', id).timeout(const Duration(seconds: 5));
      _setOnline(true);
    } catch (_) {
      _setOnline(false);
    }
  }

  static Future<void> updatePostReactions(String id, Map<String, dynamic> reactions) async {
    if (!_ready || id.isEmpty) return;
    try {
      await _client!.from('pulse_posts').update(<String, dynamic>{
        'reactions': reactions,
      }).eq('id', id).timeout(const Duration(seconds: 5));
      _setOnline(true);
    } catch (_) {
      _setOnline(false);
    }
  }

  static Future<void> updatePostPoll(String id, Map<String, dynamic> poll) async {
    if (!_ready || id.isEmpty) return;
    try {
      await _client!.from('pulse_posts').update(<String, dynamic>{
        'poll': poll,
      }).eq('id', id).timeout(const Duration(seconds: 5));
      _setOnline(true);
    } catch (_) {
      _setOnline(false);
    }
  }

  static Future<bool> insertComment({
    required String id,
    required String postId,
    required String authorId,
    required String authorName,
    required String content,
    DateTime? createdAt,
  }) async {
    if (!_ready) return false;
    try {
      await safeInsert('pulse_comments', <String, dynamic>{
        'id': id,
        'post_id': postId,
        'author_id': authorId,
        'author_name': authorName,
        'content': content,
        'created_at': (createdAt ?? DateTime.now()).toUtc().toIso8601String(),
      });
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static Future<bool> insertStory({
    required String id,
    required String authorId,
    required String authorName,
    required String authorHandle,
    String caption = '',
    String mood = '',
    String? mediaUrl,
    int viewsCount = 0,
    DateTime? createdAt,
    DateTime? expiresAt,
  }) async {
    if (!_ready) return false;
    try {
      final DateTime created = createdAt ?? DateTime.now();
      final String? cleanMedia = (mediaUrl ?? '').trim().isEmpty ? null : mediaUrl!.trim();
      await _upsertWithFallback('stories', <String, dynamic>{
        'id': id,
        'author_id': authorId,
        'author_name': authorName,
        'author_handle': authorHandle,
        'caption': caption,
        'mood': mood,
        if (cleanMedia != null) 'media_url': cleanMedia,
        'views_count': viewsCount,
        'created_at': created.toUtc().toIso8601String(),
        'expires_at': (expiresAt ?? created.add(const Duration(hours: 24))).toUtc().toIso8601String(),
      });
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static Future<void> incrementStoryViews(String id) async {
    if (!_ready || id.isEmpty) return;
    try {
      final List<Map<String, dynamic>> rows = (await _client!
              .from('stories')
              .select('views_count')
              .eq('id', id)
              .limit(1)
              .timeout(const Duration(seconds: 5)))
          .whereType<Map>()
          .map((Map row) => Map<String, dynamic>.from(row))
          .toList();
      final int current = rows.isEmpty ? 0 : ((rows.first['views_count'] as num?)?.toInt() ?? 0);
      await _client!.from('stories').update(<String, dynamic>{
        'views_count': current + 1,
      }).eq('id', id).timeout(const Duration(seconds: 5));
      _setOnline(true);
    } catch (_) {
      _setOnline(false);
    }
  }

  /// v0.9.12: persists the full viewers array (`{id, handle, name, avatar_url,
  /// viewed_at}`) on a story row.
  static Future<bool> updateStoryViewers(String id, List<Map<String, dynamic>> viewers) async {
    if (!_ready || id.isEmpty) return false;
    try {
      await _client!.from('stories').update(<String, dynamic>{
        'viewers': viewers,
      }).eq('id', id).timeout(const Duration(seconds: 6));
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  /// v0.9.12: reads a JSON value from `public.app_config` by key.
  static Future<Map<String, dynamic>?> fetchAppConfig(String key) async {
    final String clean = key.trim();
    if (!_ready || clean.isEmpty) return null;
    try {
      final List<dynamic> rows = await _client!
          .from('app_config')
          .select()
          .eq('key', clean)
          .limit(1)
          .timeout(const Duration(seconds: 6));
      _setOnline(true);
      for (final dynamic row in rows) {
        if (row is! Map) continue;
        final Map<String, dynamic> map = Map<String, dynamic>.from(row);
        final Object? value = map['value'];
        if (value is Map) return Map<String, dynamic>.from(value);
        if (value is String && value.trim().isNotEmpty) {
          try {
            final Object? decoded = jsonDecode(value);
            if (decoded is Map) return Map<String, dynamic>.from(decoded);
          } catch (_) {}
        }
        return map;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// v0.9.12: upserts a JSON value into `public.app_config` by key.
  static Future<bool> upsertAppConfig(String key, Map<String, dynamic> value) async {
    final String clean = key.trim();
    if (!_ready || clean.isEmpty) return false;
    try {
      await _client!.from('app_config').upsert(<String, dynamic>{
        'key': clean,
        'value': value,
      }, onConflict: 'key').timeout(const Duration(seconds: 6));
      _setOnline(true);
      return true;
    } catch (_) {
      try {
        await _client!.from('app_config').upsert(<String, dynamic>{
          'key': clean,
          'value': jsonEncode(value),
        }, onConflict: 'key').timeout(const Duration(seconds: 6));
        _setOnline(true);
        return true;
      } catch (_) {
        _setOnline(false);
        return false;
      }
    }
  }

  static Future<bool> upsertRoom({
    required String id,
    required String name,
    String topic = '',
    required String createdBy,
    String kind = 'room',
    int members = 1,
    DateTime? createdAt,
  }) async {
    if (!_ready || id.isEmpty) return false;
    try {
      await safeInsert('rooms', <String, dynamic>{
        'id': id,
        'name': name,
        'topic': topic,
        'created_by': createdBy,
        'kind': kind,
        'members': members,
        'created_at': (createdAt ?? DateTime.now()).toUtc().toIso8601String(),
      });
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static Future<Map<String, dynamic>?> fetchRoom(String id) async {
    final String roomId = id.trim();
    if (!_ready || roomId.isEmpty) return null;
    try {
      final List<dynamic> rows = await _client!
          .from('rooms')
          .select()
          .eq('id', roomId)
          .limit(1)
          .timeout(const Duration(seconds: 6));
      _setOnline(true);
      for (final dynamic row in rows) {
        if (row is Map) return Map<String, dynamic>.from(row);
      }
      return null;
    } catch (_) {
      _setOnline(false);
      return null;
    }
  }

  static Future<bool> insertMessage({
    required String id,
    required String roomId,
    required String kind,
    required String senderId,
    required String senderName,
    String? recipientId,
    required String content,
    DateTime? createdAt,
    String? mediaUrl,
    String? audioUrl,
    int? audioDurationMs,
    DateTime? expiresAt,
    Map<String, dynamic>? reactions,
    String? msgType,
    Map<String, dynamic>? metaJson,
    String? replyToId,
    String? replyPreview,
  }) async {
    if (!_ready) return false;
    try {
      final String? cleanMedia = (mediaUrl ?? '').trim().isEmpty ? null : mediaUrl!.trim();
      final String? cleanAudio = (audioUrl ?? '').trim().isEmpty ? null : audioUrl!.trim();
      final Map<String, dynamic> row = <String, dynamic>{
        'id': id,
        'room_id': roomId,
        'kind': kind,
        'sender_id': senderId,
        'sender_name': senderName,
        'recipient_id': recipientId,
        'content': content,
        'created_at': (createdAt ?? DateTime.now()).toUtc().toIso8601String(),
        if (cleanMedia != null) 'media_url': cleanMedia,
        if (cleanAudio != null) 'audio_url': cleanAudio,
        if (audioDurationMs != null) 'audio_duration_ms': audioDurationMs,
        if (expiresAt != null) 'expires_at': expiresAt.toUtc().toIso8601String(),
        if (reactions != null) 'reactions': reactions,
        if (msgType != null && msgType.trim().isNotEmpty && msgType.trim() != 'text')
          'msg_type': msgType.trim(),
        if (metaJson != null && metaJson.isNotEmpty) 'meta_json': metaJson,
        if (replyToId != null && replyToId.trim().isNotEmpty) 'reply_to_id': replyToId.trim(),
        if (replyPreview != null && replyPreview.trim().isNotEmpty)
          'reply_preview': replyPreview.trim(),
      };
      await _upsertWithFallback('circle_messages', row);
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static Future<bool> updateMessageMetaJson(String id, Map<String, dynamic> metaJson) async {
    if (!_ready || id.isEmpty) return false;
    try {
      await _client!
          .from('circle_messages')
          .update(<String, dynamic>{'meta_json': metaJson})
          .eq('id', id)
          .timeout(const Duration(seconds: 5));
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static Future<bool> updateMessageReactions(String id, Map<String, dynamic> reactions) async {
    if (!_ready || id.isEmpty) return false;
    try {
      await _client!
          .from('circle_messages')
          .update(<String, dynamic>{'reactions': reactions})
          .eq('id', id)
          .timeout(const Duration(seconds: 5));
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static Future<void> insertSwap({
    required String id,
    required String ownerId,
    required String ownerName,
    required String category,
    required String title,
    String description = '',
    String lookingFor = '',
    String location = 'Nearby',
    String status = 'open',
    DateTime? createdAt,
  }) async {
    if (!_ready) return;
    try {
      await _client!.from('swaps').upsert(<String, dynamic>{
        'id': id,
        'owner_id': ownerId,
        'owner_name': ownerName,
        'category': category,
        'title': title,
        'description': description,
        'looking_for': lookingFor,
        'location': location,
        'status': status,
        'created_at': (createdAt ?? DateTime.now()).toUtc().toIso8601String(),
      }).timeout(const Duration(seconds: 5));
      _setOnline(true);
    } catch (_) {
      _setOnline(false);
    }
  }

  static Future<void> updateSwapStatus(String id, String status) async {
    if (!_ready) return;
    try {
      await _client!.from('swaps').update(<String, dynamic>{'status': status}).eq('id', id).timeout(
            const Duration(seconds: 5),
          );
      _setOnline(true);
    } catch (_) {
      _setOnline(false);
    }
  }

  static Future<void> insertSos({
    required String id,
    required String senderId,
    required String senderName,
    required String category,
    String note = '',
    bool active = true,
    DateTime? createdAt,
  }) async {
    if (!_ready) return;
    try {
      await _client!.from('sos_alerts').upsert(<String, dynamic>{
        'id': id,
        'sender_id': senderId,
        'sender_name': senderName,
        'category': category,
        'note': note,
        'active': active,
        'created_at': (createdAt ?? DateTime.now()).toUtc().toIso8601String(),
      }).timeout(const Duration(seconds: 5));
      _setOnline(true);
    } catch (_) {
      _setOnline(false);
    }
  }

  static Future<void> standDownSos(String id) async {
    if (!_ready || id.isEmpty) return;
    try {
      await _client!.from('sos_alerts').update(<String, dynamic>{'active': false}).eq('id', id).timeout(
            const Duration(seconds: 5),
          );
      _setOnline(true);
    } catch (_) {
      _setOnline(false);
    }
  }

  // ---------------------------------------------------------------------------
  // v0.6.0 — edit/delete, device info, friend requests, reports, admin
  // ---------------------------------------------------------------------------

  static String _uuidV4() {
    final List<int> bytes = List<int>.generate(16, (int i) => DateTime.now().microsecondsSinceEpoch >> (i % 8) & 0xff);
    final int seed = DateTime.now().microsecondsSinceEpoch ^ identityHashCode(bytes);
    for (int i = 0; i < 16; i++) {
      bytes[i] = (bytes[i] * 31 + (seed >> (i % 8)) + i * 17) & 0xff;
    }
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int b) => b.toRadixString(16).padLeft(2, '0');
    final String raw = bytes.map(hex).join();
    return '${raw.substring(0, 8)}-${raw.substring(8, 12)}-${raw.substring(12, 16)}-${raw.substring(16, 20)}-${raw.substring(20)}';
  }

  static Future<bool> updateDeviceInfo(String id, {
    required String deviceName,
    required String deviceOs,
    required String appVersion,
    bool? showOnRadar,
  }) async {
    if (!_ready || id.isEmpty) return false;
    return updateProfileFields(id, <String, dynamic>{
      'device_name': deviceName,
      'device_os': deviceOs,
      'app_version': appVersion,
      'last_seen': DateTime.now().toUtc().toIso8601String(),
      if (showOnRadar != null) 'show_on_radar': showOnRadar,
      if (showOnRadar != null) 'radar_visible': showOnRadar,
    });
  }

  static Future<bool> updatePostContent(String id, String content, DateTime editedAt) async {
    if (!_ready || id.isEmpty) return false;
    try {
      await _client!.from('pulse_posts').update(<String, dynamic>{
        'content': content,
        'edited_at': editedAt.toUtc().toIso8601String(),
      }).eq('id', id).timeout(const Duration(seconds: 5));
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static Future<bool> deletePost(String id) async {
    if (!_ready || id.isEmpty) return false;
    try {
      await _client!.from('pulse_posts').delete().eq('id', id).timeout(const Duration(seconds: 5));
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static Future<bool> updateMessageContent(String id, String content, DateTime editedAt) async {
    if (!_ready || id.isEmpty) return false;
    try {
      await _client!.from('circle_messages').update(<String, dynamic>{
        'content': content,
        'edited_at': editedAt.toUtc().toIso8601String(),
      }).eq('id', id).timeout(const Duration(seconds: 5));
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static Future<bool> deleteMessage(String id) async {
    if (!_ready || id.isEmpty) return false;
    try {
      await _client!.from('circle_messages').delete().eq('id', id).timeout(const Duration(seconds: 5));
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static Future<Map<String, dynamic>?> insertFriendRequest({
    String? id,
    required String fromUserId,
    required String toUserId,
  }) async {
    if (!_ready || fromUserId.isEmpty || toUserId.isEmpty) return null;
    try {
      final Map<String, dynamic> row = <String, dynamic>{
        'id': id != null && id.isNotEmpty ? id : _uuidV4(),
        'sender_id': fromUserId,
        'receiver_id': toUserId,
        'status': 'pending',
        'created_at': DateTime.now().toUtc().toIso8601String(),
      };
      await safeInsert('friend_requests', row, upsert: false);
      return row;
    } catch (_) {
      _setOnline(false);
      return null;
    }
  }

  static Future<bool> updateFriendRequestStatus(String id, String status) async {
    if (!_ready || id.isEmpty) return false;
    try {
      await _client!.from('friend_requests').update(<String, dynamic>{
        'status': status,
      }).eq('id', id).timeout(const Duration(seconds: 6));
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static Future<bool> deleteFriendRequest(String id) async {
    if (!_ready || id.isEmpty) return false;
    try {
      await _client!.from('friend_requests').delete().eq('id', id).timeout(const Duration(seconds: 6));
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static Future<bool> insertReport({
    String? id,
    required String reporterId,
    required String targetType,
    required String targetId,
    required String reason,
    bool resolved = false,
    DateTime? resolvedAt,
  }) async {
    if (!_ready || reporterId.isEmpty || targetId.isEmpty) return false;
    try {
      await safeInsert('reports', <String, dynamic>{
        'id': id != null && id.isNotEmpty ? id : _uuidV4(),
        'reporter_id': reporterId,
        'target_type': targetType,
        'target_id': targetId,
        'reason': reason,
        'created_at': DateTime.now().toUtc().toIso8601String(),
        if (resolved) 'resolved': true,
        if (resolvedAt != null) 'resolved_at': resolvedAt.toUtc().toIso8601String(),
      }, upsert: false);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static Future<List<Map<String, dynamic>>> fetchReports() async {
    if (!_ready) return const <Map<String, dynamic>>[];
    try {
      final List<dynamic> rows = await _client!
          .from('reports')
          .select()
          .order('created_at', ascending: false)
          .limit(300)
          .timeout(const Duration(seconds: 8));
      _setOnline(true);
      return rows
          .whereType<Map>()
          .map((Map row) => Map<String, dynamic>.from(row))
          .toList(growable: false);
    } catch (_) {
      _setOnline(false);
      return const <Map<String, dynamic>>[];
    }
  }

  static Future<bool> resolveReport(String id, {DateTime? resolvedAt}) async {
    if (!_ready || id.isEmpty) return false;
    try {
      await _client!.from('reports').update(<String, dynamic>{
        'resolved': true,
        'resolved_at': (resolvedAt ?? DateTime.now()).toUtc().toIso8601String(),
      }).eq('id', id).timeout(const Duration(seconds: 6));
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static Future<bool> deleteReport(String id) async {
    if (!_ready || id.isEmpty) return false;
    try {
      await _client!.from('reports').delete().eq('id', id).timeout(const Duration(seconds: 6));
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  // -------------------------------------------------------------------------
  // v0.8.0 additions — every method is fail-safe until its SQL is applied.
  // -------------------------------------------------------------------------

  static Future<bool> upsertVibeNote({
    required String id,
    required String authorId,
    required String authorName,
    required String authorHandle,
    required String content,
    required DateTime createdAt,
    required DateTime expiresAt,
  }) async {
    if (!_ready || id.isEmpty) return false;
    try {
      await _client!.from('vibe_notes').upsert(<String, dynamic>{
        'id': id,
        'author_id': authorId,
        'author_name': authorName,
        'author_handle': authorHandle,
        'content': content,
        'created_at': createdAt.toUtc().toIso8601String(),
        'expires_at': expiresAt.toUtc().toIso8601String(),
      }).timeout(const Duration(seconds: 5));
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static Future<bool> updateVibeNoteContent(String id, String content) async {
    if (!_ready || id.isEmpty) return false;
    try {
      await _client!.from('vibe_notes').update(<String, dynamic>{
        'content': content,
      }).eq('id', id).timeout(const Duration(seconds: 5));
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static Future<bool> deleteVibeNote(String id) async {
    if (!_ready || id.isEmpty) return false;
    try {
      await _client!.from('vibe_notes').delete().eq('id', id).timeout(const Duration(seconds: 5));
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static Future<bool> upsertHangoutDrop({
    required String id,
    required String authorId,
    required String authorName,
    required String authorHandle,
    required String title,
    required String place,
    String note = '',
    required List<Map<String, dynamic>> attendees,
    required DateTime createdAt,
    required DateTime expiresAt,
  }) async {
    if (!_ready || id.isEmpty) return false;
    try {
      await safeInsert('hangout_drops', <String, dynamic>{
        'id': id,
        'author_id': authorId,
        'author_name': authorName,
        'author_handle': authorHandle,
        'title': title,
        'place': place,
        'note': note,
        'attendees': attendees,
        'created_at': createdAt.toUtc().toIso8601String(),
        'expires_at': expiresAt.toUtc().toIso8601String(),
      });
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static Future<bool> updateHangoutDropAttendees(String id, List<Map<String, dynamic>> attendees) async {
    if (!_ready || id.isEmpty) return false;
    try {
      await _client!.from('hangout_drops').update(<String, dynamic>{
        'attendees': attendees,
      }).eq('id', id).timeout(const Duration(seconds: 5));
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static Future<bool> updateHangoutDropContent(
    String id, {
    required String title,
    required String place,
    required String note,
  }) async {
    if (!_ready || id.isEmpty) return false;
    try {
      await _client!.from('hangout_drops').update(<String, dynamic>{
        'title': title,
        'place': place,
        'note': note,
      }).eq('id', id).timeout(const Duration(seconds: 5));
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static Future<bool> deleteHangoutDrop(String id) async {
    if (!_ready || id.isEmpty) return false;
    try {
      await _client!.from('hangout_drops').delete().eq('id', id).timeout(const Duration(seconds: 5));
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static Future<bool> markMessagesSeen(List<String> ids, DateTime seenAt) async {
    final List<String> clean = ids.where((String id) => id.trim().isNotEmpty).toList();
    if (!_ready || clean.isEmpty) return false;
    try {
      await _client!.from('circle_messages').update(<String, dynamic>{
        'seen_at': seenAt.toUtc().toIso8601String(),
      }).inFilter('id', clean).timeout(const Duration(seconds: 5));
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static Future<bool> updateStoryCaption(String id, String caption) async {
    if (!_ready || id.isEmpty) return false;
    try {
      await _client!.from('stories').update(<String, dynamic>{
        'caption': caption,
      }).eq('id', id).timeout(const Duration(seconds: 5));
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static Future<bool> deleteStory(String id) async {
    if (!_ready || id.isEmpty) return false;
    try {
      await _client!.from('stories').delete().eq('id', id).timeout(const Duration(seconds: 5));
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static Future<bool> deleteProfile(String id) async {
    if (!_ready || id.isEmpty) return false;
    try {
      await _client!.from('profiles').delete().eq('id', id).timeout(const Duration(seconds: 6));
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  // -------------------------------------------------------------------------
  // v0.9.5 additions: admin push, music library, call polling & moderation.
  // -------------------------------------------------------------------------

  static void subscribeAdminNotifications({
    required String userId,
    required void Function(Map<String, dynamic> row) onInsert,
  }) {
    final SupabaseClient? client = _client;
    final String clean = userId.trim().toLowerCase();
    if (client == null || clean.isEmpty) return;
    unawaited(unsubscribeAdminNotifications());
    try {
      final RealtimeChannel channel = client.channel('pimpo-admin-$clean');
      channel.onPostgresChanges(
        event: PostgresChangeEvent.insert,
        schema: 'public',
        table: 'admin_notifications',
        callback: (PostgresChangePayload payload) {
          if (payload.newRecord.isEmpty) return;
          final Map<String, dynamic> row = Map<String, dynamic>.from(payload.newRecord);
          final String target = (row['target_user_id'] ??
                  row['user_id'] ??
                  row['recipient_id'] ??
                  row['target_id'] ??
                  '')
              .toString()
              .trim()
              .toLowerCase();
          if (target.isNotEmpty && target != clean) return;
          onInsert(row);
        },
      );
      channel.subscribe();
      _adminChannels.add(channel);
      _adminNotifyUserId = clean;
    } catch (_) {
      // Realtime is best-effort; background polling still delivers notices.
    }
  }

  static Future<void> unsubscribeAdminNotifications() async {
    final List<RealtimeChannel> channels = List<RealtimeChannel>.from(_adminChannels);
    _adminChannels.clear();
    _adminNotifyUserId = null;
    for (final RealtimeChannel channel in channels) {
      try {
        await _client?.removeChannel(channel);
      } catch (_) {}
    }
  }

  static String? _lastAdminNotificationError;
  static String? get lastAdminNotificationError => _lastAdminNotificationError;

  static Future<List<Map<String, dynamic>>> fetchAdminNotifications({
    String? userId,
    int limit = 100,
    DateTime? since,
  }) async {
    if (!_ready) return const <Map<String, dynamic>>[];
    try {
      var query = _client!.from('admin_notifications').select();
      if (since != null) {
        query = query.gte('created_at', since.toUtc().toIso8601String());
      }
      final List<dynamic> rows = await query
          .order('created_at', ascending: false)
          .limit(limit)
          .timeout(const Duration(seconds: 8));
      _setOnline(true);
      final String clean = (userId ?? '').trim().toLowerCase();
      final List<Map<String, dynamic>> out = <Map<String, dynamic>>[];
      for (final dynamic raw in rows) {
        if (raw is! Map) continue;
        final Map<String, dynamic> row = Map<String, dynamic>.from(raw);
        final String target = (row['target_user_id'] ??
                row['user_id'] ??
                row['recipient_id'] ??
                row['target_id'] ??
                '')
            .toString()
            .trim()
            .toLowerCase();
        if (clean.isNotEmpty && target.isNotEmpty && target != clean) continue;
        out.add(row);
      }
      return out;
    } catch (_) {
      return const <Map<String, dynamic>>[];
    }
  }

  static Future<bool> insertAdminNotification({
    required String id,
    required String title,
    required String body,
    String? targetUserId,
    String? senderId,
    String? targetType,
    String? targetId,
  }) async {
    if (!_ready || id.isEmpty) {
      _lastAdminNotificationError = 'Service unavailable. Check your internet and restart.';
      return false;
    }
    final String? target =
        (targetUserId ?? '').trim().isEmpty ? null : targetUserId!.trim().toLowerCase();
    final String type = (targetType ?? '').trim().isNotEmpty
        ? targetType!.trim().toLowerCase()
        : (target == null ? 'broadcast' : 'direct');
    final String? targetRowId =
        (targetId ?? '').trim().isEmpty ? target : targetId!.trim().toLowerCase();
    final Map<String, dynamic> row = <String, dynamic>{
      'id': id,
      'sender_id': (senderId ?? '').trim(),
      'target_user_id': target,
      'title': title.trim(),
      'body': body.trim(),
      'target_type': type,
      'target_id': targetRowId,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    };
    try {
      await _upsertWithFallback('admin_notifications', row);
      _lastAdminNotificationError = null;
      _setOnline(true);
      return true;
    } catch (error) {
      _lastAdminNotificationError = error.toString().trim().isEmpty
          ? 'Could not insert into admin_notifications.'
          : error.toString().trim();
      _setOnline(false);
      return false;
    }
  }

  static Future<List<Map<String, dynamic>>> fetchMusicTracks({int limit = 200}) async {
    if (!_ready) return const <Map<String, dynamic>>[];
    try {
      final List<dynamic> rows = await _client!
          .from('music_tracks')
          .select()
          .order('created_at', ascending: false)
          .limit(limit)
          .timeout(const Duration(seconds: 8));
      _setOnline(true);
      return rows
          .whereType<Map>()
          .map((Map row) => Map<String, dynamic>.from(row))
          .toList(growable: false);
    } catch (_) {
      return const <Map<String, dynamic>>[];
    }
  }

  static Future<bool> upsertMusicTrack({
    required String id,
    required String title,
    required String artist,
    required String audioUrl,
    required String uploadedBy,
    String uploaderName = '',
    int durationMs = 0,
    DateTime? createdAt,
  }) async {
    if (!_ready || id.isEmpty || audioUrl.trim().isEmpty) return false;
    final Map<String, dynamic> row = <String, dynamic>{
      'id': id,
      'title': title.trim(),
      'artist': artist.trim(),
      'audio_url': audioUrl.trim(),
      'url': audioUrl.trim(),
      'public_url': audioUrl.trim(),
      'uploaded_by': uploadedBy,
      'user_id': uploadedBy,
      'uploader_name': uploaderName.trim(),
      'duration_ms': durationMs,
      'created_at': (createdAt ?? DateTime.now()).toUtc().toIso8601String(),
    };
    try {
      await _upsertWithFallback('music_tracks', row);
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static const Set<String> _deletableTables = <String>{
    'pulse_posts',
    'hangout_drops',
    'stories',
    'vibe_notes',
    'music_tracks',
    'circle_messages',
    'admin_notifications',
    'call_signals',
  };

  static Future<bool> deleteTableRow(String table, String id) async {
    if (!_ready || id.isEmpty || !_deletableTables.contains(table)) return false;
    try {
      await _client!.from(table).delete().eq('id', id).timeout(const Duration(seconds: 6));
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  static Future<List<Map<String, dynamic>>> fetchCallSignalsForUser(
    String userId, {
    int limit = 60,
  }) async {
    if (!_ready || userId.trim().isEmpty) return const <Map<String, dynamic>>[];
    try {
      final List<dynamic> rows = await _client!
          .from('call_signals')
          .select()
          .eq('callee_id', userId.trim())
          .order('created_at', ascending: false)
          .limit(limit)
          .timeout(const Duration(seconds: 6));
      _setOnline(true);
      return rows
          .whereType<Map>()
          .map((Map row) => Map<String, dynamic>.from(row))
          .toList(growable: false);
    } catch (_) {
      return const <Map<String, dynamic>>[];
    }
  }

  static Future<bool> flushStaleCallSignals() async {
    if (!_ready) return false;
    final String cutoff = DateTime.now()
        .toUtc()
        .subtract(const Duration(minutes: 15))
        .toIso8601String();
    try {
      await _client!
          .from('call_signals')
          .delete()
          .lt('created_at', cutoff)
          .timeout(const Duration(seconds: 8));
      _setOnline(true);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  /// Inserts a call lifecycle row into `call_logs` (tolerates missing columns
  /// and missing table so calling is never blocked by logging).
  static Future<bool> insertCallLog({
    required String id,
    required String callId,
    required String callerId,
    required String callerName,
    required String calleeId,
    required String calleeName,
    required String callType,
    required String status,
    required int durationSec,
    required List<String> participants,
    required DateTime startedAt,
  }) async {
    if (!_ready || id.isEmpty || callId.isEmpty) return false;
    final Map<String, dynamic> row = <String, dynamic>{
      'id': id,
      'call_id': callId,
      'caller_id': callerId,
      'caller_name': callerName,
      'callee_id': calleeId,
      'callee_name': calleeName,
      'call_type': callType,
      'status': status,
      'duration_sec': durationSec,
      'participants': participants,
      'started_at': startedAt.toUtc().toIso8601String(),
    };
    try {
      await safeInsert('call_logs', row, upsert: false);
      return true;
    } catch (_) {
      _setOnline(false);
      return false;
    }
  }

  /// Updates call lifecycle fields on every `call_logs` row matching [callId].
  static Future<bool> updateCallLog({
    required String callId,
    String? status,
    int? durationSec,
    DateTime? endedAt,
  }) async {
    if (!_ready || callId.trim().isEmpty) return false;
    final Map<String, dynamic> row = <String, dynamic>{
      if (status != null) 'status': status,
      if (durationSec != null) 'duration_sec': durationSec < 0 ? 0 : durationSec,
      if (endedAt != null) 'ended_at': endedAt.toUtc().toIso8601String(),
    };
    if (row.isEmpty) return false;
    for (int attempt = 0; attempt < 5; attempt++) {
      try {
        await _client!
            .from('call_logs')
            .update(row)
            .eq('call_id', callId.trim())
            .timeout(const Duration(seconds: 6));
        _setOnline(true);
        return true;
      } catch (error) {
        final RegExpMatch? missing =
            RegExp(r"Could not find the '([^']+)' column").firstMatch(error.toString());
        final String? column = missing?.group(1);
        if (column != null && row.length > 1 && row.containsKey(column)) {
          row.remove(column);
          continue;
        }
        return false;
      }
    }
    return false;
  }

  /// Fetches incoming + outgoing call logs for [userId], newest first.
  static Future<List<Map<String, dynamic>>> fetchCallLogsForUser(
    String userId, {
    int limit = 100,
  }) async {
    final String clean = userId.trim();
    if (!_ready || clean.isEmpty) return const <Map<String, dynamic>>[];
    try {
      final List<dynamic> rows = await _client!
          .from('call_logs')
          .select()
          .or('caller_id.eq.$clean,callee_id.eq.$clean')
          .order('started_at', ascending: false)
          .limit(limit)
          .timeout(const Duration(seconds: 8));
      _setOnline(true);
      return rows
          .whereType<Map>()
          .map((Map row) => Map<String, dynamic>.from(row))
          .toList(growable: false);
    } catch (_) {
      return const <Map<String, dynamic>>[];
    }
  }

  static Future<List<Map<String, dynamic>>> fetchRecentMessages({int limit = 120}) async {
    if (!_ready) return const <Map<String, dynamic>>[];
    try {
      final List<dynamic> rows = await _client!
          .from('circle_messages')
          .select()
          .order('created_at', ascending: false)
          .limit(limit)
          .timeout(const Duration(seconds: 8));
      _setOnline(true);
      return rows
          .whereType<Map>()
          .map((Map row) => Map<String, dynamic>.from(row))
          .toList(growable: false);
    } catch (_) {
      return const <Map<String, dynamic>>[];
    }
  }
}
