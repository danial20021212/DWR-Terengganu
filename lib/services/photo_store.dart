import 'dart:convert';
import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../models/activity.dart';
import 'activity_store.dart';

/// Which activity and section the camera was opened for. Saved before the
/// camera opens, because Android may close the app while it is open; the
/// photo is then attached to the right activity on the next start.
class PendingShot {
  const PendingShot({
    required this.userId,
    required this.activityId,
    required this.kind,
  });

  final int userId;
  final String activityId;
  final PhotoKind kind;

  Map<String, dynamic> toJson() =>
      {'userId': userId, 'activityId': activityId, 'kind': kind.name};

  static PendingShot? fromJson(Map<String, dynamic> json) {
    final kind = PhotoKind.values.asNameMap()[json['kind']];
    final userId = json['userId'];
    final activityId = json['activityId'];
    if (kind == null || userId is! num || activityId is! String) return null;
    return PendingShot(
        userId: userId.toInt(), activityId: activityId, kind: kind);
  }
}

/// Keeps photos as files in the app documents folder. Activities store only
/// the file names, because the folder's full path can change on iOS after an
/// app update.
class PhotoStore {
  PhotoStore({TextStorage? storage})
      : _storage = storage ?? PrefsTextStorage();

  static const _pendingKey = 'pending_shot';
  final TextStorage _storage;
  late Directory _dir;

  /// Call once at startup. Tests pass their own [folder].
  Future<void> init({Directory? folder}) async {
    _dir = folder ??
        Directory('${(await getApplicationDocumentsDirectory()).path}/photos');
    await _dir.create(recursive: true);
  }

  /// Copies a photo from the camera into the photos folder and returns its
  /// file name.
  Future<String> save(XFile photo) async {
    final dot = photo.path.lastIndexOf('.');
    final ext = dot == -1 ? '.jpg' : photo.path.substring(dot);
    final name = 'photo_${newId()}$ext';
    await File(photo.path).copy('${_dir.path}/$name');
    return name;
  }

  File file(String name) => File('${_dir.path}/$name');

  /// A name that is safe to use as a file name in the photos folder.
  static bool isSafeName(String name) =>
      RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,200}$').hasMatch(name);

  /// Saves a downloaded photo. Keeps [preferredName] when it is safe and
  /// not taken, so the name matches the one on the server. Returns the name.
  Future<String> saveBytes(List<int> bytes, {String? preferredName}) async {
    final preferred = preferredName;
    final name = preferred != null &&
            isSafeName(preferred) &&
            !file(preferred).existsSync()
        ? preferred
        : 'photo_${newId()}.jpg';
    // Written under a temporary name first, so a cut-off download never
    // looks like a finished photo.
    final part = file('$name.part');
    await part.writeAsBytes(bytes, flush: true);
    await part.rename(file(name).path);
    return name;
  }

  /// Deletes the files; ones already gone are skipped.
  Future<void> delete(Iterable<String> names) async {
    for (final name in names) {
      try {
        await file(name).delete();
      } on FileSystemException {
        // Already gone.
      }
    }
  }

  // ----- Camera open -----

  Future<void> savePending(PendingShot shot) =>
      _storage.write(_pendingKey, jsonEncode(shot.toJson()));

  Future<PendingShot?> loadPending() async {
    final raw = await _storage.read(_pendingKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      return PendingShot.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> clearPending() => _storage.write(_pendingKey, '');
}
