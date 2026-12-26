import 'dart:async';
import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'supabase_service.dart';

const String appVersion = '1.0.2';

class UpdateInfo {
  const UpdateInfo({
    required this.tagName,
    required this.name,
    required this.notes,
    required this.htmlUrl,
    required this.apkUrl,
    this.apkAssets = const <Map<String, String>>[],
  });

  final String tagName;
  final String name;
  final String notes;
  final String htmlUrl;
  final String apkUrl;
  final List<Map<String, String>> apkAssets;

  String get downloadUrl => apkUrl.trim().isNotEmpty ? apkUrl.trim() : htmlUrl.trim();
}

class UpdateInstallResult {
  const UpdateInstallResult({required this.ok, required this.message, this.fallbackUrl = ''});

  final bool ok;
  final String message;
  final String fallbackUrl;
}

class _InstallResumeObserver with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(UpdateChecker._onAppResumed());
    }
  }
}

class UpdateChecker {
  UpdateChecker._();

  static const String releasesUrl = 'https://api.github.com/repos/1viz3r0/pimpo/releases/latest';
  static const MethodChannel _installer = MethodChannel('com.pimpo.app/apk_installer');
  static const String _apkFileName = 'pimpo_update.apk';
  static const int _minApkBytes = 5 * 1024 * 1024;

  static GlobalKey<NavigatorState>? navigatorKey;
  static String? pendingInstallPath;
  static String? pendingInstallTag;

  static final _InstallResumeObserver _resumeObserver = _InstallResumeObserver();
  static bool _observerRegistered = false;
  static bool _awaitingSettings = false;
  static bool _installing = false;
  static bool _permissionDialogShowing = false;

  static void _ensureObserver() {
    if (_observerRegistered) return;
    _observerRegistered = true;
    try {
      WidgetsBinding.instance.addObserver(_resumeObserver);
    } catch (_) {}
  }

  /// Always reads the live installed version from Android's package manager.
  static Future<String> installedVersion() async {
    try {
      final String? value = await _installer.invokeMethod<String>('getInstalledVersion');
      final String clean = (value ?? '').trim();
      if (clean.isNotEmpty && clean != '0.0.0') return clean;
    } catch (_) {}
    return '1.0.2';
  }

  /// Returns the device's primary ABI from the native channel (arm64-v8a,
  /// armeabi-v7a, x86_64, x86) with a dart:ffi fallback for other platforms.
  static Future<String> primaryAbi() async {
    try {
      final String? value = await _installer.invokeMethod<String>('getPrimaryAbi');
      final String clean = (value ?? '').trim().toLowerCase();
      if (clean.isNotEmpty) return clean;
    } catch (_) {}
    try {
      final Abi abi = Abi.current();
      if (abi == Abi.androidArm64) return 'arm64-v8a';
      if (abi == Abi.androidArm) return 'armeabi-v7a';
      if (abi == Abi.androidX64) return 'x86_64';
      if (abi == Abi.androidIA32) return 'x86';
    } catch (_) {}
    return 'arm64-v8a';
  }

  static Future<UpdateInfo?> fetchLatest() async {
    final HttpClient client = HttpClient();
    Map<String, dynamic>? decoded;
    try {
      final HttpClientRequest request = await client.getUrl(Uri.parse(releasesUrl));
      request.headers.set(HttpHeaders.userAgentHeader, 'pimpo-app/$appVersion');
      request.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      final HttpClientResponse response = await request.close().timeout(const Duration(seconds: 10));
      if (response.statusCode == 200) {
        final String body = await response.transform(utf8.decoder).join().timeout(const Duration(seconds: 10));
        final Object? raw = jsonDecode(body);
        if (raw is Map) decoded = Map<String, dynamic>.from(raw);
      }
    } catch (_) {
      decoded = null;
    } finally {
      client.close(force: true);
    }
    if (decoded != null) {
      final UpdateInfo? direct = await _parseReleaseInfo(decoded);
      if (direct != null) return direct;
    }
    try {
      final Map<String, dynamic>? fallback = await SupabaseService.fetchAppConfig('latest_release');
      if (fallback != null) {
        final UpdateInfo? info = await _parseReleaseInfo(fallback);
        if (info != null) return info;
      }
    } catch (_) {}
    return null;
  }

  static Future<UpdateInfo?> _parseReleaseInfo(Map<String, dynamic> raw) async {
    Map<String, dynamic> decoded = raw;
    final Object? nested = decoded['value'];
    if (nested is Map) {
      decoded = Map<String, dynamic>.from(nested);
    } else if (nested is String && nested.trim().isNotEmpty) {
      try {
        final Object? parsed = jsonDecode(nested);
        if (parsed is Map) decoded = Map<String, dynamic>.from(parsed);
      } catch (_) {}
    }
    final String tag = _firstText(<Object?>[
      decoded['tag_name'],
      decoded['tag'],
      decoded['version'],
      decoded['latest_version'],
    ]);
    if (tag.isEmpty) return null;
    if (pendingInstallTag != null && pendingInstallTag != tag) {
      pendingInstallPath = null;
      pendingInstallTag = null;
    }
    final String htmlUrl = _firstText(<Object?>[
      decoded['html_url'],
      decoded['htmlUrl'],
      decoded['url'],
      decoded['release_url'],
      decoded['page_url'],
    ]);
    String apkUrl = _firstText(<Object?>[
      decoded['apk_url'],
      decoded['apkUrl'],
      decoded['download_url'],
      decoded['downloadUrl'],
    ]);
    if (apkUrl.isEmpty) apkUrl = htmlUrl;
    final List<Map<String, String>> apks = <Map<String, String>>[];
    final Object? assets = decoded['assets'];
    if (assets is List) {
      for (final Object? asset in assets) {
        if (asset is! Map) continue;
        final String assetName = (asset['name'] ?? '').toString().trim();
        final String download = _firstText(<Object?>[
          asset['browser_download_url'],
          asset['download_url'],
          asset['url'],
        ]);
        if (download.isEmpty || !assetName.toLowerCase().endsWith('.apk')) continue;
        apks.add(<String, String>{'name': assetName, 'url': download});
      }
      if (apks.isNotEmpty) {
        final String abi = await primaryAbi();
        final String? matched = _matchingApkUrl(apks, abi);
        if (matched != null && matched.isNotEmpty) apkUrl = matched;
      }
    }
    final String name = _firstText(<Object?>[decoded['name'], decoded['title'], tag]);
    final String notes = _firstText(<Object?>[decoded['body'], decoded['notes'], decoded['changelog']]);
    return UpdateInfo(
      tagName: tag,
      name: name.isEmpty ? tag : name,
      notes: notes,
      htmlUrl: htmlUrl,
      apkUrl: apkUrl,
      apkAssets: apks,
    );
  }

  static String _firstText(List<Object?> values) {
    for (final Object? value in values) {
      final String text = (value ?? '').toString().trim();
      if (text.isNotEmpty) return text;
    }
    return '';
  }

  /// Picks the exact split APK matching the device's primary ABI, falling
  /// back to a universal APK or the first `.apk` asset.
  static String? _matchingApkUrl(List<Map<String, String>> apks, String abi) {
    if (apks.isEmpty) return null;
    final String target = abi.trim().toLowerCase();
    final bool wantArm64 =
        target.contains('arm64') || target.contains('aarch64') || target.contains('v8a');
    final bool wantArm32 = !wantArm64 &&
        (target.contains('armeabi') ||
            target.contains('armv7') ||
            target.contains('arm-v7') ||
            target.contains('v7a'));
    final bool wantX64 = target.contains('x86_64') || target.contains('x64');
    final bool wantX86 = !wantX64 && (target.contains('x86') || target.contains('i686'));
    String? universal;
    for (final Map<String, String> apk in apks) {
      final String name = (apk['name'] ?? '').toLowerCase();
      final String url = (apk['url'] ?? '').trim();
      if (url.isEmpty) continue;
      if (target.isNotEmpty && name.contains(target)) return url;
      final bool isArm64 = name.contains('arm64') || name.contains('aarch64') || name.contains('v8a');
      final bool isArm32 = !isArm64 &&
          (name.contains('armeabi') ||
              name.contains('arm-v7') ||
              name.contains('armv7') ||
              name.contains('v7a'));
      final bool isX64 = name.contains('x86_64') || name.contains('x64');
      final bool isX86 = !isX64 && (name.contains('x86') || name.contains('i686'));
      final bool hasAbi = isArm64 || isArm32 || isX64 || isX86;
      if (!hasAbi) {
        universal ??= url;
        continue;
      }
      if ((wantArm64 && isArm64) ||
          (wantArm32 && isArm32) ||
          (wantX64 && isX64) ||
          (wantX86 && isX86)) {
        return url;
      }
    }
    for (final Map<String, String> apk in apks) {
      final String name = (apk['name'] ?? '').toLowerCase();
      final String url = (apk['url'] ?? '').trim();
      if (url.isNotEmpty && (name.contains('universal') || name.contains('all'))) return url;
    }
    return universal ?? (apks.first['url'] ?? '');
  }

  static Future<bool> canInstallPackages() async {
    try {
      final bool? allowed = await _installer.invokeMethod<bool>('canInstallPackages');
      if (allowed != null) return allowed;
    } catch (_) {}
    return true;
  }

  static Future<bool> openInstallSettings() async {
    _awaitingSettings = true;
    try {
      final bool? opened = await _installer.invokeMethod<bool>('openInstallSettings');
      if (opened == true) return true;
      _awaitingSettings = false;
      return false;
    } on PlatformException catch (error) {
      _awaitingSettings = false;
      final String message = (error.message ?? '').trim();
      _showErrorSnackbar(message.isEmpty ? 'Could not open install settings.' : message);
      return false;
    } catch (_) {
      _awaitingSettings = false;
      return false;
    }
  }

  static Future<UpdateInstallResult> installApk(String path, {String fallbackUrl = ''}) async {
    try {
      final bool? ok = await _installer.invokeMethod<bool>(
        'installApk',
        <String, dynamic>{'path': path},
      );
      if (ok == true) {
        return UpdateInstallResult(
          ok: true,
          message: 'Opening Android installer…',
          fallbackUrl: fallbackUrl,
        );
      }
      return UpdateInstallResult(
        ok: false,
        message: 'Could not open the installer.',
        fallbackUrl: fallbackUrl,
      );
    } on PlatformException catch (error) {
      final String message = (error.message ?? '').trim();
      return UpdateInstallResult(
        ok: false,
        message: message.isEmpty ? 'Could not open the installer.' : message,
        fallbackUrl: fallbackUrl,
      );
    } on MissingPluginException {
      return UpdateInstallResult(
        ok: false,
        message: 'Installer is unavailable on this device.',
        fallbackUrl: fallbackUrl,
      );
    } catch (_) {
      return UpdateInstallResult(
        ok: false,
        message: 'Could not open the installer.',
        fallbackUrl: fallbackUrl,
      );
    }
  }

  static Future<UpdateInstallResult> _launchInstaller(File file, {String fallbackUrl = ''}) async {
    if (_installing) {
      return UpdateInstallResult(
        ok: false,
        message: 'Installer is already opening…',
        fallbackUrl: fallbackUrl,
      );
    }
    _installing = true;
    try {
      return await installApk(file.path, fallbackUrl: fallbackUrl);
    } finally {
      _installing = false;
    }
  }

  /// Retries installing the already-downloaded APK (inline Install Now button).
  static Future<UpdateInstallResult> installPending() async {
    final String path = (pendingInstallPath ?? '').trim();
    if (path.isEmpty) {
      return const UpdateInstallResult(
        ok: false,
        message: 'No downloaded update is ready. Check for updates again.',
      );
    }
    final File file = File(path);
    if (!file.existsSync()) {
      pendingInstallPath = null;
      pendingInstallTag = null;
      return const UpdateInstallResult(
        ok: false,
        message: 'Downloaded update file is missing. Please download again.',
      );
    }
    _ensureObserver();
    final bool allowed = await canInstallPackages();
    if (!allowed) {
      await _showAllowInstallDialog();
      return const UpdateInstallResult(
        ok: true,
        message: 'Allow Pimpo to install updates, then tap Install Now.',
      );
    }
    return _launchInstaller(file);
  }

  static Future<void> _onAppResumed() async {
    if (!_awaitingSettings) return;
    _awaitingSettings = false;
    final String path = (pendingInstallPath ?? '').trim();
    if (path.isEmpty) return;
    final File file = File(path);
    if (!file.existsSync()) {
      pendingInstallPath = null;
      pendingInstallTag = null;
      return;
    }
    final bool allowed = await canInstallPackages();
    if (!allowed) return;
    await _launchInstaller(file);
  }

  /// Streams the release APK directly to cache/pimpo_update.apk, validates the
  /// ZIP header + size, then launches the native installer with permission flow.
  static Future<UpdateInstallResult> downloadAndInstall(
    UpdateInfo info, {
    void Function(double progress)? onProgress,
  }) async {
    String url = info.downloadUrl;
    if (info.apkAssets.isNotEmpty) {
      final String abi = await primaryAbi();
      final String? matched = _matchingApkUrl(info.apkAssets, abi);
      if (matched != null && matched.isNotEmpty) url = matched;
    }
    if (url.isEmpty) {
      return const UpdateInstallResult(ok: false, message: 'No download link found.');
    }
    if (!Platform.isAndroid) {
      return UpdateInstallResult(ok: false, message: 'Automatic install is Android-only.', fallbackUrl: url);
    }
    if (!url.toLowerCase().contains('.apk')) {
      return UpdateInstallResult(ok: false, message: 'No APK asset was attached to this release.', fallbackUrl: url);
    }
    _ensureObserver();
    final HttpClient client = HttpClient();
    IOSink? sink;
    try {
      final Directory tempDir = await getTemporaryDirectory();
      final File file = File('${tempDir.path}/$_apkFileName');
      if (await file.exists()) {
        try {
          await file.delete();
        } catch (_) {}
      }
      final HttpClientRequest request = await client.getUrl(Uri.parse(url));
      request.headers.set(HttpHeaders.userAgentHeader, 'pimpo-app/$appVersion');
      request.followRedirects = true;
      final HttpClientResponse response = await request.close().timeout(const Duration(seconds: 30));
      if (response.statusCode != 200) {
        return UpdateInstallResult(
          ok: false,
          message: 'Download failed (${response.statusCode}).',
          fallbackUrl: url,
        );
      }
      sink = file.openWrite();
      final int total = response.contentLength;
      int received = 0;
      await for (final List<int> chunk in response.timeout(const Duration(seconds: 60))) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) {
          onProgress?.call((received / total).clamp(0.0, 1.0).toDouble());
        }
      }
      await sink.flush();
      await sink.close();
      sink = null;
      onProgress?.call(1.0);
      if (received <= 0) {
        try {
          await file.delete();
        } catch (_) {}
        return UpdateInstallResult(ok: false, message: 'Downloaded file was empty.', fallbackUrl: url);
      }
      String? invalid;
      try {
        final int length = file.lengthSync();
        if (length <= _minApkBytes) {
          invalid =
              'Downloaded APK is too small (${(length / (1024 * 1024)).toStringAsFixed(1)} MB). Please try again.';
        } else {
          final RandomAccessFile raf = file.openSync();
          List<int> header;
          try {
            header = raf.readSync(2);
          } finally {
            raf.closeSync();
          }
          if (header.length < 2 || header[0] != 0x50 || header[1] != 0x4B) {
            invalid = 'Downloaded file is not a valid APK (missing PK header). Please try again.';
          }
        }
      } catch (_) {
        invalid = 'Could not verify the downloaded APK. Please try again.';
      }
      if (invalid != null) {
        try {
          if (file.existsSync()) file.deleteSync();
        } catch (_) {}
        if (pendingInstallTag == info.tagName) {
          pendingInstallPath = null;
          pendingInstallTag = null;
        }
        _showErrorSnackbar(invalid);
        return UpdateInstallResult(ok: false, message: invalid, fallbackUrl: url);
      }
      pendingInstallPath = file.path;
      pendingInstallTag = info.tagName;
      final bool allowed = await canInstallPackages();
      if (!allowed) {
        await _showAllowInstallDialog();
        return const UpdateInstallResult(
          ok: true,
          message: 'Allow Pimpo to install updates, then tap Install Now.',
        );
      }
      return await _launchInstaller(file, fallbackUrl: url);
    } catch (_) {
      return UpdateInstallResult(ok: false, message: 'Update download failed.', fallbackUrl: url);
    } finally {
      try {
        await sink?.close();
      } catch (_) {}
      client.close(force: true);
    }
  }

  static Future<void> _showAllowInstallDialog() async {
    if (_permissionDialogShowing) return;
    final BuildContext? context = navigatorKey?.currentContext;
    if (context == null || !context.mounted) return;
    _permissionDialogShowing = true;
    try {
      await showDialog<void>(
        context: context,
        builder: (BuildContext dialogContext) => AlertDialog(
          title: const Text('Allow Pimpo to install updates'),
          content: const Text(
            'Android needs your permission to install updates from Pimpo. Tap Open Settings, enable "Allow from this source", then come back to finish installing.',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Not Now'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
                unawaited(openInstallSettings());
              },
              child: const Text('Open Settings'),
            ),
          ],
        ),
      );
    } catch (_) {
    } finally {
      _permissionDialogShowing = false;
    }
  }

  static void _showErrorSnackbar(String message) {
    final BuildContext? context = navigatorKey?.currentContext;
    if (context == null || !context.mounted) return;
    try {
      final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
      if (messenger == null) return;
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: const Color(0xFF141418),
          content: Row(
            children: <Widget>[
              const Icon(Icons.error_outline_rounded, size: 18, color: Color(0xFFF43F5E)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: const TextStyle(color: Color(0xFFEDEAE2), fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          duration: const Duration(seconds: 4),
        ),
      );
    } catch (_) {}
  }

  /// Strict integer SemVer comparison: returns true ONLY when remote > local.
  /// Strips leading v/V and trailing +build/-pre release metadata, compares
  /// [major, minor, patch] as integers.
  static bool isRemoteNewer(String remoteTag, String localVer) {
    final List<int> remote = _semverParts(remoteTag);
    final List<int> local = _semverParts(localVer);
    for (int i = 0; i < 3; i++) {
      if (remote[i] != local[i]) return remote[i] > local[i];
    }
    return false;
  }

  static bool isNewer(String tagName, String current) => isRemoteNewer(tagName, current);

  static List<int> _semverParts(String raw) {
    String clean = raw.trim();
    clean = clean.replaceFirst(RegExp(r'^[vV]'), '');
    clean = clean.replaceFirst(RegExp(r'[+\-].*$'), '');
    final List<String> segments = clean.split('.');
    final List<int> parts = <int>[0, 0, 0];
    for (int i = 0; i < 3 && i < segments.length; i++) {
      final String digits = segments[i].replaceAll(RegExp(r'[^0-9]'), '');
      parts[i] = int.tryParse(digits) ?? 0;
    }
    return parts;
  }
}
