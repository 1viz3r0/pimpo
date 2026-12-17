import 'dart:io';

import 'package:flutter/services.dart';

const MethodChannel _openUrlChannel = MethodChannel('pimpo/open_url');

/// Opens a URL in the system browser without adding a heavy package.
Future<bool> openExternalUrl(String url) async {
  final String clean = url.trim();
  if (clean.isEmpty) return false;
  try {
    final bool? opened = await _openUrlChannel.invokeMethod<bool>('openUrl', <String, dynamic>{'url': clean});
    if (opened == true) return true;
  } on MissingPluginException {
    // Fall through to desktop helper.
  } catch (_) {
    // Fall through to desktop helper.
  }
  if (Platform.isLinux) {
    try {
      final ProcessResult result = await Process.run('xdg-open', <String>[clean]);
      return result.exitCode == 0;
    } catch (_) {
      return false;
    }
  }
  return false;
}
