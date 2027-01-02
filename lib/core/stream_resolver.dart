import 'dart:async';
import 'dart:io';

/// Result of resolving a possibly-redirected audio URL.
class ResolvedStream {
  const ResolvedStream({required this.finalUrl, required this.statusCode});

  final String finalUrl;
  final int statusCode;
}

/// v1.1 redirect-safe resolver shared by full-track playback and downloads.
///
/// Uses a raw [HttpClient] with `followRedirects = true` and `maxRedirects = 8`
/// so 302/307 CDN and storage redirects (Supabase signed URLs, etc.) resolve to
/// a direct media URL before ExoPlayer or the downloader touches it.
class StreamResolver {
  StreamResolver._();

  static const int maxRedirects = 8;
  static const String userAgent = 'Pimpo/1.2.0';
  static const Duration connectTimeout = Duration(seconds: 15);
  static const Duration responseTimeout = Duration(seconds: 30);

  static HttpClient createClient() {
    final HttpClient client = HttpClient();
    client.connectionTimeout = connectTimeout;
    return client;
  }

  /// Resolves [rawUrl] through up to [maxRedirects] hops and returns the final
  /// direct URL plus the last HTTP status code.
  static Future<ResolvedStream> resolve(String rawUrl) async {
    final String url = rawUrl.trim();
    if (url.isEmpty) throw Exception('No audio URL');
    HttpClient? client;
    try {
      client = createClient();
      final HttpClientRequest request =
          await client.getUrl(Uri.parse(url)).timeout(connectTimeout);
      request.headers.set(HttpHeaders.userAgentHeader, userAgent);
      request.followRedirects = true;
      request.maxRedirects = maxRedirects;
      final HttpClientResponse response =
          await request.close().timeout(responseTimeout);
      String finalUrl = url;
      for (final RedirectInfo redirect in response.redirects) {
        try {
          finalUrl = Uri.parse(finalUrl).resolve(redirect.location.toString()).toString();
        } catch (_) {
          finalUrl = redirect.location.toString();
        }
      }
      // Drain a tiny amount so the connection can be released cleanly.
      try {
        await response.drain<void>().timeout(const Duration(seconds: 2));
      } catch (_) {}
      return ResolvedStream(finalUrl: finalUrl, statusCode: response.statusCode);
    } finally {
      client?.close(force: true);
    }
  }

  /// Best-effort resolver for playback; falls back to [rawUrl] on any failure.
  static Future<String> resolveForPlayback(String rawUrl) async {
    final String url = rawUrl.trim();
    if (url.isEmpty) return url;
    try {
      final ResolvedStream resolved = await resolve(url);
      if (resolved.statusCode >= 200 && resolved.statusCode < 400) {
        return resolved.finalUrl;
      }
      return url;
    } catch (_) {
      return url;
    }
  }
}
