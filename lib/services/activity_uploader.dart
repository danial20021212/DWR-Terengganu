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
///   app was reinstalled) and the ones that moved on since (approved,
///   rejected or changed), with their photos.
/// It runs when the app opens or comes back, after Submit, on pull to
/// refresh and from "Upload now".
///
/// The changes to a rejected report are not queued: [sendBack] sends them
/// while the worker waits.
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

  /// Sends the worker's changes to a returned report, and takes the server's
  /// copy. Returns false when the server's had moved on already, e.g. it was
  /// sent back from another phone: nothing is sent then, and the phone has
  /// the latest version. Throws [ApiException]; the changes stay on the
  /// phone.
  Future<bool> sendBack(Activity activity) async {
    final token = this.token();
    if (token == null) {
      throw const ApiException(
          ApiErrorKind.unauthorized, sessionExpiredMessage);
    }
    Map<String, dynamic> report;
    var sent = true;
    try {
      try {
        report = await api.update(token, activity, photoFile);
      } on ApiException catch (e) {
        if (e.statusCode != 409) rethrow;
        sent = false;
        report = await api.getReport(token, activity.sn!);
      }
    } on ApiException catch (e) {
      if (e.kind != ApiErrorKind.unauthorized) rethrow;
      await onUnauthorized(token);
      throw const ApiException(
          ApiErrorKind.unauthorized, sessionExpiredMessage);
    }
    await _replace(token, activity, report);
    notifyListeners();
    return sent;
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
                  // Received earlier, it may have moved on since: then the
                  // whole report is fetched after this.
                  revision: result.revision == 1 ? 1 : null,
                  approvalLog: result.revision == 1 ? result.approvalLog : null,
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

  /// Saves the user's server reports that are not on the phone, and the
  /// server's copy of the ones that moved on. Returns why it stopped, or null.
  Future<String?> _fetchMissing(int userId) async {
    final token = this.token();
    if (token == null) return sessionExpiredMessage;
    try {
      final onPhone = {for (final a in await store.load(userId)) a.id: a};
      final mine = await api.listMine(token);

      for (final summary in mine) {
        final activity = onPhone[summary.clientId];
        if (activity == null || !activity.isUploaded) continue;
        final status = summary.status;
        if ((summary.revision ?? 1) > (activity.revision ?? 1)) {
          // Not only the status: a rejection leaves that as it was.
          final report = await api.getReport(token, summary.id);
          try {
            await _replace(token, activity, report);
          } on FormatException catch (e) {
            debugPrint('Skipped server report ${summary.id}: $e');
            continue;
          }
          notifyListeners();
        } else if (status != null && activity.approvalStatus != status) {
          await store.update(
            activity.id,
            (a) => a.isUploaded ? a.copyWith(approvalStatus: status) : null,
          );
          notifyListeners();
        }
      }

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

  /// Replaces the phone's copy [old] with [report], unless the phone has one
  /// as new meanwhile. Photos no longer on the report are deleted.
  Future<void> _replace(
      String token, Activity old, Map<String, dynamic> report) async {
    final (next, downloaded) =
        await _withPhotos(token, old.userId, report, onPhone: old.photoIds);
    Activity? replaced;
    await store.update(old.id, (a) {
      if (!a.isUploaded || (a.revision ?? 1) >= (next.revision ?? 1)) {
        return null;
      }
      replaced = a;
      return next.copyWith(lastSection: a.lastSection);
    });
    final kept = next.allPhotos.toSet();
    await photos.delete(replaced == null
        ? downloaded
        : replaced!.allPhotos.where((name) => !kept.contains(name)));
  }

  /// The phone's copy of [report], after downloading its photos. Returns it
  /// with the names of the photos downloaded now. On an error the photos
  /// downloaded so far are deleted. [onPhone] gives the server ids of photos
  /// the phone has already, by their name on the phone.
  Future<(Activity, List<String>)> _withPhotos(
      String token, int userId, Map<String, dynamic> report,
      {Map<String, int> onPhone = const {}}) async {
    final before = <String>[];
    final after = <String>[];
    final photoIds = <String, int>{};
    final downloaded = <String>[];
    final nameById = {
      for (final MapEntry(key: name, value: id) in onPhone.entries) id: name,
    };
    try {
      final list = report['photos'];
      for (final photo in list is List ? list : const []) {
        if (photo is! Map<String, dynamic>) continue;
        final url = photo['url'];
        final fileName = photo['fileName'];
        if (url is! String) continue;
        // Still on the phone from before (same name and size): no need to
        // download it again.
        final local = nameById[photo['id']] ?? fileName;
        final String name;
        if (local is String &&
            PhotoStore.isSafeName(local) &&
            photos.file(local).existsSync() &&
            photos.file(local).lengthSync() == photo['sizeBytes']) {
          name = local;
        } else {
          final bytes = await api.downloadPhoto(token, url);
          name = await photos.saveBytes(bytes,
              preferredName: fileName is String ? fileName : null);
          downloaded.add(name);
        }
        (photo['kind'] == 'after' ? after : before).add(name);
        if (photo['id'] case final int id) photoIds[name] = id;
      }
      final activity = activityFromServer(report,
          userId: userId,
          beforePhotos: before,
          afterPhotos: after,
          photoIds: photoIds);
      return (activity, downloaded);
    } catch (_) {
      await photos.delete(downloaded);
      rethrow;
    }
  }
}
