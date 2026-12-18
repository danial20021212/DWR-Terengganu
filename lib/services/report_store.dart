import 'dart:convert';
import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/report.dart';

/// Saves reports on the device: report data as JSON in shared_preferences,
/// photos as files in the app documents folder.
class ReportStore {
  static const _reportsKey = 'reports';
  static const _pendingFormKey = 'pending_form';

  final _prefs = SharedPreferencesAsync();
  late Directory _photosDir;

  // Changes to the report list run one after another, so the page and the
  // background upload can't overwrite each other's changes.
  Future<void> _lastChange = Future.value();

  Future<void> _change(Future<void> Function() action) {
    final next = _lastChange.then((_) => action());
    _lastChange = next.catchError((Object _) {});
    return next;
  }

  /// Call once at startup, before using [photoFile] or [savePhoto].
  Future<void> init() async {
    final docs = await getApplicationDocumentsDirectory();
    _photosDir = Directory('${docs.path}/photos');
    await _photosDir.create(recursive: true);
  }

  // ---------- Reports ----------

  // All users' reports are kept in one list; each page sees only its own.

  /// The reports of one user.
  Future<List<Report>> loadReports(int userId) async =>
      (await _loadAll()).where((r) => r.userId == userId).toList();

  /// Adds the report, or replaces the one with the same id.
  Future<void> saveReport(Report report) => _change(() async {
        final all = await _loadAll()
          ..removeWhere((r) => r.id == report.id)
          ..insert(0, report);
        await _saveAll(all);
      });

  /// Gives reports that have no owner (made before sign-in existed) to
  /// [userId]. Called on each sign-in, so the first person to sign in gets them.
  Future<void> claimUnownedReports(int userId) => _change(() async {
        final all = await _loadAll();
        if (!all.any((r) => r.userId == null)) return;
        await _saveAll([
          for (final r in all) r.userId == null ? r.withUserId(userId) : r,
        ]);
      });

  Future<List<Report>> _loadAll() async {
    final raw = await _prefs.getString(_reportsKey);
    if (raw == null) return [];
    final list = jsonDecode(raw) as List;
    return list
        .map((e) => Report.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> _saveAll(List<Report> reports) async {
    final raw = jsonEncode(reports.map((r) => r.toJson()).toList());
    await _prefs.setString(_reportsKey, raw);
  }

  // ---------- Photos ----------

  /// Copies a photo from the camera into the documents folder and returns its
  /// file name. Only the file name is stored in the report.
  Future<String> savePhoto(XFile photo) async {
    final dot = photo.path.lastIndexOf('.');
    final ext = dot == -1 ? '.jpg' : photo.path.substring(dot);
    final name = 'photo_${DateTime.now().microsecondsSinceEpoch}$ext';
    await File(photo.path).copy('${_photosDir.path}/$name');
    return name;
  }

  /// Builds the full path from a stored file name, using today's documents path.
  File photoFile(String name) => File('${_photosDir.path}/$name');

  // ---------- Form kept while the camera is open ----------
  // Android may kill the app while the camera is open. The form is saved here
  // first, so it can be restored together with the photo on the next start.

  Future<void> savePendingForm(Report form) =>
      _prefs.setString(_pendingFormKey, jsonEncode(form.toJson()));

  Future<Report?> loadPendingForm() async {
    final raw = await _prefs.getString(_pendingFormKey);
    if (raw == null) return null;
    try {
      return Report.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> clearPendingForm() => _prefs.remove(_pendingFormKey);
}
