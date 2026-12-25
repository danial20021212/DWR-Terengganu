import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Photos of reports opened from the Package tab. They are other people's
/// reports, so they are kept apart from the phone's own activity photos, in
/// the app's cache folder: the phone may clear it when it runs low on space,
/// and they are simply downloaded again.
class ReportPhotoCache {
  /// Tests pass their own folder.
  ReportPhotoCache({this._folder});

  Directory? _folder;

  Future<Directory> _dir() async {
    final dir = _folder ??=
        Directory('${(await getTemporaryDirectory()).path}/report_photos');
    await dir.create(recursive: true);
    return dir;
  }

  /// Where photo [photoId] of report [reportId] is kept.
  Future<File> file(int reportId, int photoId, String contentType) async {
    final ext = contentType == 'image/png' ? 'png' : 'jpg';
    return File('${(await _dir()).path}/r${reportId}_p$photoId.$ext');
  }

  /// The kept file, when it is complete ([sizeBytes] as the server says).
  Future<File?> find(
      int reportId, int photoId, String contentType, int? sizeBytes) async {
    final kept = await file(reportId, photoId, contentType);
    if (!kept.existsSync()) return null;
    if (sizeBytes != null && kept.lengthSync() != sizeBytes) return null;
    return kept;
  }

  /// Deletes every kept photo (on Log out).
  Future<void> clear() async {
    final dir = await _dir();
    if (dir.existsSync()) await dir.delete(recursive: true);
  }

  /// Keeps a downloaded photo and returns its file.
  Future<File> save(
      int reportId, int photoId, String contentType, List<int> bytes) async {
    final target = await file(reportId, photoId, contentType);
    // Written under a temporary name first, so a cut-off download never
    // looks like a finished photo.
    final part = File('${target.path}.part');
    await part.writeAsBytes(bytes, flush: true);
    return part.rename(target.path);
  }
}
