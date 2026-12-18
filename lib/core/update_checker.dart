import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:open_filex/open_filex.dart';

const String appVersion = '0.7.1';

class UpdateInfo {
  const UpdateInfo({
    required this.tagName,
    required this.name,
    required this.notes,
    required this.htmlUrl,
    required this.apkUrl,
  });

  final String tagName;
  final String name;
  final String notes;
  final String htmlUrl;
  final String apkUrl;

  String get downloadUrl => apkUrl.trim().isNotEmpty ? apkUrl.trim() : htmlUrl.trim();
}

class UpdateInstallResult {
  const UpdateInstallResult({required this.ok, required this.message, this.fallbackUrl = ''});

  final bool ok;
  final String message;
  final String fallbackUrl;
}

class UpdateChecker {
  UpdateChecker._();

  static const String releasesUrl = 'https://api.github.com/repos/1viz3r0/pimpo/releases/latest';

  static Future<UpdateInfo?> fetchLatest() async {
    final HttpClient client = HttpClient();
    try {
      final HttpClientRequest request = await client.getUrl(Uri.parse(releasesUrl));
      request.headers.set(HttpHeaders.userAgentHeader, 'pimpo-app/$appVersion');
      request.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      final HttpClientResponse response = await request.close().timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return null;
      final String body = await response.transform(utf8.decoder).join().timeout(const Duration(seconds: 10));
      final Object? decoded = jsonDecode(body);
      if (decoded is! Map) return null;
      final String tag = (decoded['tag_name'] ?? '').toString().trim();
      if (tag.isEmpty) return null;
      final String htmlUrl = (decoded['html_url'] ?? '').toString().trim();
      String apkUrl = htmlUrl;
      bool apkFound = false;
      final Object? assets = decoded['assets'];
      if (assets is List) {
        for (final Object? asset in assets) {
          if (asset is! Map) continue;
          final String assetName = (asset['name'] ?? '').toString().toLowerCase();
          final String download = (asset['browser_download_url'] ?? '').toString().trim();
          if (download.isEmpty || !assetName.endsWith('.apk')) continue;
          if (!apkFound || assetName.contains('arm64') || assetName.contains('v8a')) {
            apkUrl = download;
            apkFound = true;
            if (assetName.contains('arm64') || assetName.contains('v8a')) break;
          }
        }
      }
      return UpdateInfo(
        tagName: tag,
        name: (decoded['name'] ?? tag).toString().trim(),
        notes: (decoded['body'] ?? '').toString().trim(),
        htmlUrl: htmlUrl,
        apkUrl: apkUrl,
      );
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Downloads the release APK to temp storage and launches Android's installer.
  /// Returns a fallback URL on non-Android platforms or any failure.
  static Future<UpdateInstallResult> downloadAndInstall(
    UpdateInfo info, {
    void Function(double progress)? onProgress,
  }) async {
    final String url = info.downloadUrl;
    if (url.isEmpty) {
      return const UpdateInstallResult(ok: false, message: 'No download link found.');
    }
    if (!Platform.isAndroid) {
      return UpdateInstallResult(ok: false, message: 'Automatic install is Android-only.', fallbackUrl: url);
    }
    if (!url.toLowerCase().contains('.apk')) {
      return UpdateInstallResult(ok: false, message: 'No APK asset was attached to this release.', fallbackUrl: url);
    }
    final HttpClient client = HttpClient();
    IOSink? sink;
    try {
      final HttpClientRequest request = await client.getUrl(Uri.parse(url));
      request.headers.set(HttpHeaders.userAgentHeader, 'pimpo-app/$appVersion');
      request.followRedirects = true;
      final HttpClientResponse response = await request.close().timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        return UpdateInstallResult(ok: false, message: 'Download failed (${response.statusCode}).', fallbackUrl: url);
      }
      final Directory dir = await Directory.systemTemp.createTemp('pimpo_update_');
      final File file = File('${dir.path}/pimpo-${info.tagName.replaceAll(RegExp(r'[^0-9A-Za-z._-]'), '')}.apk');
      sink = file.openWrite();
      final int total = response.contentLength;
      int received = 0;
      await for (final List<int> chunk in response.timeout(const Duration(seconds: 30))) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) onProgress?.call((received / total).clamp(0.0, 1.0));
      }
      await sink.flush();
      await sink.close();
      sink = null;
      onProgress?.call(1.0);
      if (received <= 0) {
        return UpdateInstallResult(ok: false, message: 'Downloaded file was empty.', fallbackUrl: url);
      }
      final OpenResult opened = await OpenFilex.open(file.path);
      if (opened.type == ResultType.done) {
        return UpdateInstallResult(ok: true, message: 'Opening Android installer…');
      }
      return UpdateInstallResult(
        ok: false,
        message: opened.message.trim().isEmpty ? 'Could not open the installer.' : opened.message,
        fallbackUrl: url,
      );
    } catch (_) {
      return UpdateInstallResult(ok: false, message: 'Update download failed.', fallbackUrl: url);
    } finally {
      try {
        await sink?.close();
      } catch (_) {}
      client.close(force: true);
    }
  }

  static bool isNewer(String tagName, String current) {
    final List<int> latest = _parts(tagName);
    final List<int> mine = _parts(current);
    final int length = latest.length > mine.length ? latest.length : mine.length;
    for (int i = 0; i < length; i++) {
      final int a = i < latest.length ? latest[i] : 0;
      final int b = i < mine.length ? mine[i] : 0;
      if (a != b) return a > b;
    }
    return false;
  }

  static List<int> _parts(String raw) {
    final String clean = raw.trim().replaceAll(RegExp(r'^[vV]'), '');
    return clean
        .split('.')
        .map((String part) => int.tryParse(part.replaceAll(RegExp(r'[^0-9].*$'), '')) ?? 0)
        .toList();
  }
}
