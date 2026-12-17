import 'dart:convert';
import 'dart:io';

const String appVersion = '0.5.0';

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
      final Object? assets = decoded['assets'];
      if (assets is List) {
        for (final Object? asset in assets) {
          if (asset is! Map) continue;
          final String assetName = (asset['name'] ?? '').toString().toLowerCase();
          final String download = (asset['browser_download_url'] ?? '').toString().trim();
          if (download.isEmpty || !assetName.endsWith('.apk')) continue;
          if (apkUrl == htmlUrl || assetName.contains('arm64')) {
            apkUrl = download;
            if (assetName.contains('arm64')) break;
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
