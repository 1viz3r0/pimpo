import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Cache-first own-profile store used for instant app boot.
///
/// Writes the last verified own profile row to
/// `getApplicationDocumentsDirectory()/pimpo_cache/profile.json` so the main
/// shell can open immediately on relaunch while the cloud refresh runs in the
/// background.
class ProfileCacheService {
  ProfileCacheService._();

  static File? _file;
  static Map<String, dynamic>? _memory;

  static Future<File?> _resolve() async {
    if (_file != null) return _file;
    try {
      final Directory docs = await getApplicationDocumentsDirectory();
      final Directory dir = Directory('${docs.path}/pimpo_cache');
      if (!await dir.exists()) await dir.create(recursive: true);
      _file = File('${dir.path}/profile.json');
      return _file;
    } catch (_) {
      return null;
    }
  }

  static Future<void> save(Map<String, dynamic> row) async {
    try {
      final Map<String, dynamic> clean = Map<String, dynamic>.from(row);
      _memory = clean;
      final File? file = await _resolve();
      if (file == null) return;
      await file.writeAsString(jsonEncode(clean));
    } catch (_) {}
  }

  static Future<Map<String, dynamic>?> load() async {
    if (_memory != null) return _memory;
    try {
      final File? file = await _resolve();
      if (file == null || !await file.exists()) return null;
      final Object? decoded = jsonDecode(await file.readAsString());
      if (decoded is Map) {
        _memory = Map<String, dynamic>.from(decoded);
        return _memory;
      }
    } catch (_) {}
    return null;
  }

  static Future<void> clear() async {
    _memory = null;
    try {
      final File? file = await _resolve();
      if (file != null && await file.exists()) await file.delete();
    } catch (_) {}
  }
}
