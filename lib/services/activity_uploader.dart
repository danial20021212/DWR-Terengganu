import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/activity.dart';
import 'activity_api.dart';
import 'activity_store.dart';

/// Sends submitted activities to the server, oldest first. Activities wait
/// on the phone until it works: it runs when the app opens or comes back,
/// after Submit, and from "Upload now".
class ActivityUploader extends ChangeNotifier {
  ActivityUploader({
    required this.store,
    required this.api,
    required this.photoFile,
    required this.token,
    required this.onUnauthorized,
  });

  final ActivityStore store;
  final ActivityApi api;
  final File Function(String name) photoFile;

  /// The token to upload with. Null when the session has expired.
  final String? Function() token;

  /// The server refused [token] (401).
  final Future<void> Function(String token) onUnauthorized;

  static const sessionExpiredMessage =
      'Your session has expired. Log out and sign in again to upload.';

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
        _problem = await _uploadWaiting(userId);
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
}
