import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

class BackupStatus {
  const BackupStatus({
    required this.lastBackup,
    required this.anchor,
    required this.daysLeft,
    required this.warning,
    required this.overdue,
  });

  final DateTime? lastBackup;
  final DateTime anchor;
  final int daysLeft;
  final bool warning;
  final bool overdue;
}

class BackupExportResult {
  const BackupExportResult({
    required this.ok,
    required this.message,
    this.path = '',
    this.posts = 0,
    this.chats = 0,
  });

  final bool ok;
  final String message;
  final String path;
  final int posts;
  final int chats;
}

class BackupImportResult {
  const BackupImportResult({required this.ok, required this.message, this.data});

  final bool ok;
  final String message;
  final Map<String, dynamic>? data;
}

class BackupService {
  BackupService._();

  static const String firstRunKey = 'pimpo_first_run_v1';
  static const String lastBackupKey = 'pimpo_backup_last_v1';
  static const String backupPathKey = 'pimpo_backup_path_v1';
  static const int cycleDays = 30;
  static const int warningDays = 7;
  static const String backupFileName = 'pimpo_backup.json';

  static Future<void> ensureFirstRun(SharedPreferences prefs) async {
    if (prefs.getString(firstRunKey) == null) {
      await prefs.setString(firstRunKey, DateTime.now().toUtc().toIso8601String());
    }
  }

  static DateTime? lastBackupAt(SharedPreferences prefs) {
    final String? raw = prefs.getString(lastBackupKey);
    if (raw == null) return null;
    return DateTime.tryParse(raw)?.toLocal();
  }

  static BackupStatus statusFor(SharedPreferences prefs, {DateTime? now}) {
    final DateTime current = now ?? DateTime.now();
    final DateTime? last = lastBackupAt(prefs);
    final String? firstRaw = prefs.getString(firstRunKey);
    final DateTime anchor = last ?? DateTime.tryParse(firstRaw ?? '')?.toLocal() ?? current;
    final DateTime due = anchor.add(const Duration(days: cycleDays));
    final DateTime warnFrom = due.subtract(const Duration(days: warningDays));
    final Duration remaining = due.difference(current);
    final int daysLeft = remaining.isNegative ? 0 : (remaining.inHours / 24).ceil();
    final bool overdue = !current.isBefore(due);
    final bool warning = !current.isBefore(warnFrom);
    return BackupStatus(
      lastBackup: last,
      anchor: anchor,
      daysLeft: daysLeft,
      warning: warning,
      overdue: overdue,
    );
  }

  static Future<void> markBackedUp(SharedPreferences prefs, {String? path, DateTime? when}) async {
    await prefs.setString(lastBackupKey, (when ?? DateTime.now()).toUtc().toIso8601String());
    if (path != null && path.isNotEmpty && !path.startsWith('content://')) {
      await prefs.setString(backupPathKey, path);
    }
  }

  static Map<String, dynamic> mergeBackups(Map<String, dynamic> existing, Map<String, dynamic> current) {
    final Map<String, dynamic> merged = Map<String, dynamic>.from(current);
    merged['app'] = 'pimpo';
    merged['version'] = current['version'] ?? '0.7.0';
    merged['exportedAt'] = current['exportedAt'] ?? DateTime.now().toUtc().toIso8601String();
    merged['posts'] = _mergeListMaps(existing['posts'], current['posts'], newestFirst: true);
    merged['stories'] = _mergeListMaps(existing['stories'], current['stories'], newestFirst: true);
    merged['swaps'] = _mergeListMaps(existing['swaps'], current['swaps'], newestFirst: true);
    merged['chats'] = _mergeChats(existing['chats'], current['chats']);
    final Map<String, dynamic> meta = <String, dynamic>{};
    if (existing['metadata'] is Map) meta.addAll(Map<String, dynamic>.from(existing['metadata'] as Map));
    if (current['metadata'] is Map) meta.addAll(Map<String, dynamic>.from(current['metadata'] as Map));
    merged['metadata'] = meta;
    return merged;
  }

  static List<Map<String, dynamic>> _mergeListMaps(Object? older, Object? newer, {bool newestFirst = false}) {
    final Map<String, Map<String, dynamic>> byId = <String, Map<String, dynamic>>{};
    final List<Map<String, dynamic>> extras = <Map<String, dynamic>>[];
    void addAll(Object? source, {required bool overwrite}) {
      if (source is! List) return;
      for (final Object? item in source) {
        if (item is! Map) continue;
        final Map<String, dynamic> map = Map<String, dynamic>.from(item);
        final String id = (map['id'] ?? '').toString().trim();
        if (id.isEmpty) {
          extras.add(map);
        } else if (overwrite || !byId.containsKey(id)) {
          byId[id] = map;
        }
      }
    }

    addAll(older, overwrite: false);
    addAll(newer, overwrite: true);
    final List<Map<String, dynamic>> out = <Map<String, dynamic>>[...byId.values, ...extras];
    if (newestFirst) {
      out.sort((Map<String, dynamic> a, Map<String, dynamic> b) => _sortKey(b).compareTo(_sortKey(a)));
    }
    return out;
  }

  static int _sortKey(Map<String, dynamic> map) {
    final Object? raw = map['createdAt'];
    if (raw is num) return raw.toInt();
    return int.tryParse(raw?.toString() ?? '') ?? 0;
  }

  static List<Map<String, dynamic>> _mergeChats(Object? older, Object? newer) {
    final Map<String, Map<String, dynamic>> byId = <String, Map<String, dynamic>>{};
    final List<Map<String, dynamic>> extras = <Map<String, dynamic>>[];
    void addAll(Object? source, {required bool overwrite}) {
      if (source is! List) return;
      for (final Object? item in source) {
        if (item is! Map) continue;
        final Map<String, dynamic> thread = Map<String, dynamic>.from(item);
        final String id = (thread['id'] ?? '').toString().trim();
        if (id.isEmpty) {
          extras.add(thread);
          continue;
        }
        final Map<String, dynamic>? previous = byId[id];
        if (previous == null) {
          byId[id] = thread;
          continue;
        }
        if (!overwrite) {
          // Existing file thread plus current thread: merge messages into existing shape.
          final Map<String, dynamic> combined = Map<String, dynamic>.from(previous);
          combined.addAll(thread);
          combined['messages'] = _mergeMessages(previous['messages'], thread['messages']);
          byId[id] = combined;
        } else {
          final Map<String, dynamic> combined = Map<String, dynamic>.from(thread);
          combined['messages'] = _mergeMessages(previous['messages'], thread['messages']);
          byId[id] = combined;
        }
      }
    }

    addAll(older, overwrite: false);
    addAll(newer, overwrite: true);
    return <Map<String, dynamic>>[...byId.values, ...extras];
  }

  static List<Map<String, dynamic>> _mergeMessages(Object? older, Object? newer) {
    final List<Map<String, dynamic>> out = _mergeListMaps(older, newer);
    out.sort((Map<String, dynamic> a, Map<String, dynamic> b) => _sortKey(a).compareTo(_sortKey(b)));
    return out;
  }

  static List<String> _candidatePaths(SharedPreferences prefs) {
    final List<String> paths = <String>[];
    final String? stored = prefs.getString(backupPathKey);
    if (stored != null && stored.trim().isNotEmpty) paths.add(stored.trim());
    final String home = Platform.environment['HOME'] ?? '';
    if (home.isNotEmpty) {
      paths.add('$home/Downloads/$backupFileName');
      paths.add('$home/Documents/$backupFileName');
      paths.add('$home/$backupFileName');
    }
    if (Platform.isAndroid) {
      paths.add('/storage/emulated/0/Download/$backupFileName');
      paths.add('/storage/emulated/0/Documents/$backupFileName');
    }
    paths.add('${Directory.current.path}/$backupFileName');
    return paths;
  }

  static Future<Map<String, dynamic>?> readExistingBackup(SharedPreferences prefs) async {
    for (final String path in _candidatePaths(prefs)) {
      try {
        final File file = File(path);
        if (!await file.exists()) continue;
        final Object? decoded = jsonDecode(await file.readAsString());
        if (decoded is Map && _looksLikeBackup(decoded)) {
          return Map<String, dynamic>.from(decoded);
        }
      } catch (_) {
        // Try the next candidate.
      }
    }
    return null;
  }

  static bool _looksLikeBackup(Map<dynamic, dynamic> map) {
    return map['app'] == 'pimpo' || map['posts'] is List || map['chats'] is List;
  }

  static Future<BackupExportResult> exportBackup(Map<String, dynamic> current, SharedPreferences prefs) async {
    try {
      final Map<String, dynamic>? existing = await readExistingBackup(prefs);
      final Map<String, dynamic> merged = existing == null ? current : mergeBackups(existing, current);
      final String encoded = const JsonEncoder.withIndent('  ').convert(merged);
      final Uint8List bytes = Uint8List.fromList(utf8.encode(encoded));
      String savedPath = '';
      try {
        final String? picked = await FilePicker.platform.saveFile(
          dialogTitle: 'Save Pimpo backup',
          fileName: backupFileName,
          type: FileType.custom,
          allowedExtensions: <String>['json'],
          bytes: bytes,
        );
        if (picked == null) {
          return const BackupExportResult(ok: false, message: 'Backup cancelled.');
        }
        savedPath = picked;
        if (!picked.startsWith('content://')) {
          try {
            final File target = File(picked);
            await target.writeAsBytes(bytes, flush: true);
          } catch (_) {
            // The picker may already have written bytes on this platform.
          }
        }
      } catch (_) {
        // Fallback for desktops where the save dialog or plugin is unavailable.
        final String home = Platform.environment['HOME'] ?? Directory.current.path;
        final Directory dir = Directory(home.endsWith('/') ? '${home}Downloads' : '$home/Downloads');
        if (!await dir.exists()) await dir.create(recursive: true);
        final File fallback = File('${dir.path}/$backupFileName');
        await fallback.writeAsBytes(bytes, flush: true);
        savedPath = fallback.path;
      }
      await markBackedUp(prefs, path: savedPath);
      final int posts = merged['posts'] is List ? (merged['posts'] as List).length : 0;
      final int chats = merged['chats'] is List ? (merged['chats'] as List).length : 0;
      return BackupExportResult(
        ok: true,
        message: 'Backup saved to $backupFileName.',
        path: savedPath,
        posts: posts,
        chats: chats,
      );
    } catch (_) {
      return const BackupExportResult(ok: false, message: 'Could not export backup. Please try again.');
    }
  }

  static Future<BackupImportResult> importBackup(SharedPreferences prefs) async {
    try {
      final FilePickerResult? picked = await FilePicker.platform.pickFiles(
        dialogTitle: 'Pick pimpo_backup.json',
        type: FileType.custom,
        allowedExtensions: <String>['json'],
        withData: true,
      );
      if (picked == null || picked.files.isEmpty) {
        return const BackupImportResult(ok: false, message: 'Import cancelled.');
      }
      final PlatformFile file = picked.files.first;
      Uint8List? bytes = file.bytes;
      if (bytes == null && file.path != null) {
        bytes = await File(file.path!).readAsBytes();
      }
      if (bytes == null || bytes.isEmpty) {
        return const BackupImportResult(ok: false, message: 'Could not read that backup file.');
      }
      final Object? decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map || !_looksLikeBackup(decoded)) {
        return const BackupImportResult(ok: false, message: 'That is not a valid Pimpo backup file.');
      }
      if (file.path != null && file.path!.isNotEmpty) {
        await prefs.setString(backupPathKey, file.path!);
      }
      return BackupImportResult(
        ok: true,
        message: 'Backup loaded.',
        data: Map<String, dynamic>.from(decoded),
      );
    } catch (_) {
      return const BackupImportResult(ok: false, message: 'Could not import backup. Check the file and try again.');
    }
  }
}
