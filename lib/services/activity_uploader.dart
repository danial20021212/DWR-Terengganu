import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/activity.dart';
import 'activity_api.dart';
import 'activity_store.dart';
import 'photo_store.dart';

/// Keeps the phone and the server in step for one user:
/// - sends submitted activities, oldest first. They wait on the phone until
///   that works.
/// - then fetches the user's reports the phone doesn't have (e.g. after the
///   app was reinstalled), with their photos, and takes the approval status
///   of the ones it has.
/// It runs when the app opens or comes back, after Submit, on pull to
/// refresh and from "Upload now".
class ActivityUploader extends ChangeNotifier {
  ActivityUploader({
    required this.store,
    required this.api,
    required this.photos,
    required this.token,
    required this.onUnauthorized,
  });

  final ActivityStore store;
  final ActivityApi api;
  final PhotoStore photos;
  File photoFile(String name) => photos.file(name);

  /// The token to upload with. Null when the session has expired.
  final String? Function() token;

  /// The server refused [token] (401).
  final Future<void> Function(String token) onUnauthorized;

  static const sessionExpiredMessage =
      'Your session has expired. Log out in Profile and sign in again to '
      'upload.';

  bool _busy = false;
  bool _again = false;
  Future<void>? _running;
  String? _problem;

  /// True while sending.
  bool get busy => _busy;

  /// Why the last try stopped (no internet, session expired, ...). Null when
  /// it went through or nothing was waiting.
  String? get problem => _problem;

  /// Sends every activity of [userId] that is waiting to upload. When it is
  /// already running, it runs once more after that.
  Future<void> uploadAll(int userId) {
    if (_running != null) {
      _again = true;
      return _running!;
    }
    return _running = _run(userId).whenComplete(() => _running = null);
  }

  Future<void> _run(int userId) async {
    _busy = true;
    notifyListeners();
    try {
      do {
        _again = false;
        _problem = await _uploadWaiting(userId) ?? await _fetchMissing(userId);
      } while (_again);
    } catch (e) {
      debugPrint('Upload failed: $e');
      _problem = 'Could not upload: $e';
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// Returns why it stopped, or null when everything waiting was sent.
  Future<String?> _uploadWaiting(int userId) async {
    final waiting = (await store.load(userId))
        .where((a) => a.waitingToUpload)
        .toList()
      ..sort((a, b) => (a.submittedAt ?? a.updatedAt)
          .compareTo(b.submittedAt ?? b.updatedAt));
    if (waiting.isEmpty) return null;

    final token = this.token();
    if (token == null) return sessionExpiredMessage;

    for (final activity in waiting) {
      try {
        final result = await api.submit(token, activity, photoFile);
        await store.update(
          activity.id,
          (a) => a.waitingToUpload
              ? a.copyWith(
                  sn: result.sn,
                  uploadedAt: result.receivedAt,
                  approvalStatus: result.status,
                  uploadError: null,
                )
              : null,
        );
      } on ApiException catch (e) {
        switch (e.kind) {
          case ApiErrorKind.unauthorized:
            await onUnauthorized(token);
            return sessionExpiredMessage;
          case ApiErrorKind.rejected:
            // Sending it again won't help: back to the drafts, with the
            // reason, so the worker can fix it and submit again.
            await store.update(
              activity.id,
              (a) => a.waitingToUpload
                  ? a.copyWith(
                      status: ActivityStatus.draft,
                      submittedAt: null,
                      uploadError: e.message,
                      lastSection: ActivitySection.approval,
                      updatedAt: DateTime.now(),
                    )
                  : null,
            );
          case ApiErrorKind.network ||
                ApiErrorKind.server ||
                ApiErrorKind.tooManyAttempts ||
                ApiErrorKind.config:
            // Try again later; the next ones would fail the same way.
            return e.message;
        }
      }
      notifyListeners();
    }
    return null;
  }

  /// Saves the user's server reports that are not on the phone, and updates
  /// the approval status of the ones that are. Returns why it stopped, or
  /// null.
  Future<String?> _fetchMissing(int userId) async {
    final token = this.token();
    if (token == null) return sessionExpiredMessage;
    try {
      final onPhone = {for (final a in await store.load(userId)) a.id: a};
      final mine = await api.listMine(token);

      var statusChanged = false;
      for (final summary in mine) {
        final status = summary.status;
        final activity = onPhone[summary.clientId];
        if (status == null ||
            activity == null ||
            activity.approvalStatus == status) {
          continue;
        }
        await store.update(
          activity.id,
          (a) => a.isUploaded ? a.copyWith(approvalStatus: status) : null,
        );
        statusChanged = true;
      }
      if (statusChanged) notifyListeners();

      final missing =
          mine.where((r) => !onPhone.containsKey(r.clientId)).toList();
      for (final summary in missing) {
        final report = await api.getReport(token, summary.id);
        final Activity activity;
        final List<String> downloaded;
        try {
          (activity, downloaded) = await _withPhotos(token, userId, report);
        } on FormatException catch (e) {
          // One bad report must not stop the others.
          debugPrint('Skipped server report ${summary.id}: $e');
          continue;
        }
        if (!await store.addIfMissing(activity)) {
          await photos.delete(downloaded); // Saved meanwhile by another run.
        }
        notifyListeners();
      }
      return null;
    } on ApiException catch (e) {
      if (e.kind == ApiErrorKind.unauthorized) {
        await onUnauthorized(token);
        return sessionExpiredMessage;
      }
      return e.message;
    }
  }

  /// The phone's copy of [report], after downloading its photos. Returns it
  /// with the names of the photos downloaded now. On an error the photos
  /// downloaded so far are deleted.
  Future<(Activity, List<String>)> _withPhotos(
      String token, int userId, Map<String, dynamic> report) async {
    final before = <String>[];
    final after = <String>[];
    final downloaded = <String>[];
    try {
      final list = report['photos'];
      for (final photo in list is List ? list : const []) {
        if (photo is! Map<String, dynamic>) continue;
        final url = photo['url'];
        final fileName = photo['fileName'];
        if (url is! String) continue;
        // Still on the phone from before (same name and size): no need to
        // download it again.
        final String name;
        if (fileName is String &&
            PhotoStore.isSafeName(fileName) &&
            photos.file(fileName).existsSync() &&
            photos.file(fileName).lengthSync() == photo['sizeBytes']) {
          name = fileName;
        } else {
          final bytes = await api.downloadPhoto(token, url);
          name = await photos.saveBytes(bytes,
              preferredName: fileName is String ? fileName : null);
          downloaded.add(name);
        }
        (photo['kind'] == 'after' ? after : before).add(name);
      }
      final activity = activityFromServer(report,
          userId: userId, beforePhotos: before, afterPhotos: after);
      return (activity, downloaded);
    } catch (_) {
      await photos.delete(downloaded);
      rethrow;
    }
  }
}
