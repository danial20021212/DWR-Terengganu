import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'activity_api.dart';

/// Where [PackageCache] keeps its JSON text, by name. The app uses files
/// ([FileCacheStorage]); tests use [MemoryCacheStorage].
abstract class CacheStorage {
  Future<String?> read(String name);
  Future<void> write(String name, String value);
  Future<void> delete(String name);

  /// Deletes every entry whose name starts with [prefix].
  Future<void> deleteAll(String prefix);
}

/// One JSON file per name, in the app's own folder (not the cache folder:
/// the phone does not clear it to free space).
class FileCacheStorage implements CacheStorage {
  /// Tests pass their own folder.
  FileCacheStorage({this._folder});

  Directory? _folder;
  int _writes = 0;

  Future<Directory> _dir() async {
    final dir = _folder ??= Directory(
        '${(await getApplicationSupportDirectory()).path}/package_cache');
    await dir.create(recursive: true);
    return dir;
  }

  Future<File> _file(String name) async =>
      File('${(await _dir()).path}/$name.json');

  @override
  Future<String?> read(String name) async {
    final file = await _file(name);
    return file.existsSync() ? file.readAsString() : null;
  }

  @override
  Future<void> write(String name, String value) async {
    final target = await _file(name);
    // Written under a temporary name first, so a phone that turns off
    // halfway never leaves half a file.
    final part = File('${target.path}.${_writes++}.part');
    await part.writeAsString(value, flush: true);
    await part.rename(target.path);
  }

  @override
  Future<void> delete(String name) async {
    final file = await _file(name);
    if (file.existsSync()) await file.delete();
  }

  @override
  Future<void> deleteAll(String prefix) async {
    final dir = await _dir();
    await for (final entity in dir.list()) {
      final name = entity.uri.pathSegments.last;
      if (entity is File && name.startsWith(prefix)) await entity.delete();
    }
  }
}

class MemoryCacheStorage implements CacheStorage {
  final values = <String, String>{};

  @override
  Future<String?> read(String name) async => values[name];

  @override
  Future<void> write(String name, String value) async => values[name] = value;

  @override
  Future<void> delete(String name) async => values.remove(name);

  @override
  Future<void> deleteAll(String prefix) async =>
      values.removeWhere((name, _) => name.startsWith(prefix));
}

/// A Package tab list as the server last sent it.
class SavedList {
  const SavedList({
    required this.savedAt,
    required this.total,
    required this.reports,
  });

  /// When the server sent it.
  final DateTime savedAt;

  /// How many reports matched on the server, over all pages. [reports] may
  /// hold fewer: only the pages that were loaded.
  final int total;
  final List<ReportSummary> reports;
}

/// A report opened from the Package tab, as the server last sent it.
class SavedReport {
  const SavedReport({required this.savedAt, required this.report});

  final DateTime savedAt;

  /// The JSON of GET /api/daily-work-reports/:id.
  final Map<String, dynamic> report;
}

/// Keeps the Package tab working offline: the lists it loaded (one per
/// period and RMU, see [saveList]) and the reports opened from it. Each
/// user has their own; Log out deletes them ([clear]).
///
/// Reading fails quietly: anything missing or unreadable is simply not
/// saved, and the server is asked again.
class PackageCache {
  PackageCache({CacheStorage? storage})
      : _storage = storage ?? FileCacheStorage();

  final CacheStorage _storage;

  /// Up to this many reports of a list are kept.
  static const maxReportsPerList = 200;

  /// The reports opened most recently are kept; older ones are deleted.
  static const maxSavedReports = 100;

  // One change at a time, in order: e.g. a clear that started before a
  // save never deletes what that save wrote.
  Future<void> _last = Future.value();

  Future<T> _inTurn<T>(Future<T> Function() action) {
    final result = _last.then((_) => action());
    _last = result.then((_) {}, onError: (_) {});
    return result;
  }

  static String _safe(String text) =>
      text.replaceAll(RegExp(r'[^A-Za-z0-9-]'), '_');

  // The "_" after the id keeps user 1's names apart from user 16's.
  String _user(int userId) => 'u${userId}_';
  String _list(int userId, String view) =>
      '${_user(userId)}list_${_safe(view)}';
  String _report(int userId, int reportId) =>
      '${_user(userId)}report_$reportId';
  String _opened(int userId) => '${_user(userId)}opened';

  /// The list saved for [view], or null. [account] is the account's
  /// package, RMU and level: a list saved under other ones is not shown,
  /// since the server would now send a different one.
  Future<SavedList?> loadList(int userId, String account, String view) =>
      _inTurn(() async {
        try {
          final text = await _storage.read(_list(userId, view));
          if (text == null) return null;
          final json = jsonDecode(text);
          if (json is! Map<String, dynamic> || json['account'] != account) {
            return null;
          }
          final savedAt = DateTime.tryParse(json['savedAt'] as String? ?? '');
          final reports = json['reports'];
          if (savedAt == null || reports is! List) return null;
          return SavedList(
            savedAt: savedAt,
            total: json['total'] is int ? json['total'] as int : reports.length,
            reports: [
              for (final r in reports)
                if (r is Map<String, dynamic>) ReportSummary.fromJson(r),
            ],
          );
        } catch (e) {
          debugPrint('Could not read the saved list: $e');
          return null;
        }
      });

  /// Saves [list] as the one for [view], instead of the one before.
  Future<void> saveList(
          int userId, String account, String view, SavedList list) =>
      _inTurn(() => _storage.write(
            _list(userId, view),
            jsonEncode({
              'account': account,
              'savedAt': list.savedAt.toUtc().toIso8601String(),
              'total': list.total,
              'reports': [
                for (final r in list.reports.take(maxReportsPerList)) r.json,
              ],
            }),
          ));

  /// Deletes the user's saved lists, e.g. when their package or RMU changed.
  Future<void> clearLists(int userId) =>
      _inTurn(() => _storage.deleteAll('${_user(userId)}list_'));

  Future<SavedReport?> loadReport(int userId, int reportId) =>
      _inTurn(() async {
        try {
          final text = await _storage.read(_report(userId, reportId));
          if (text == null) return null;
          final json = jsonDecode(text);
          if (json is! Map<String, dynamic>) return null;
          final savedAt = DateTime.tryParse(json['savedAt'] as String? ?? '');
          final report = json['report'];
          if (savedAt == null || report is! Map<String, dynamic>) return null;
          return SavedReport(savedAt: savedAt, report: report);
        } catch (e) {
          debugPrint('Could not read the saved report: $e');
          return null;
        }
      });

  /// Saves an opened report, and deletes the ones opened longest ago past
  /// [maxSavedReports].
  Future<void> saveReport(int userId, int reportId,
          Map<String, dynamic> report, DateTime savedAt) =>
      _inTurn(() async {
        await _storage.write(
          _report(userId, reportId),
          jsonEncode({
            'savedAt': savedAt.toUtc().toIso8601String(),
            'report': report,
          }),
        );
        final opened = [
          reportId,
          ...(await _openedIds(userId)).where((id) => id != reportId),
        ];
        await _storage.write(_opened(userId),
            jsonEncode(opened.take(maxSavedReports).toList()));
        for (final old in opened.skip(maxSavedReports)) {
          await _storage.delete(_report(userId, old));
        }
      });

  /// Newest first.
  Future<List<int>> _openedIds(int userId) async {
    try {
      final json = jsonDecode(await _storage.read(_opened(userId)) ?? '[]');
      return [
        for (final id in json is List ? json : const []) if (id is int) id,
      ];
    } on FormatException {
      return [];
    }
  }

  /// Deletes everything saved for the user (on Log out).
  Future<void> clear(int userId) =>
      _inTurn(() => _storage.deleteAll(_user(userId)));
}
