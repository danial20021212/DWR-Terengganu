import 'package:flutter/foundation.dart';

import 'api_client.dart';
import 'report_api.dart';
import 'report_store.dart';

/// What happened in one upload run.
class UploadRun {
  int uploaded = 0;

  /// Refused by the server; marked with the reason and skipped by automatic
  /// runs until the user retries.
  int refused = 0;

  /// The server rejected the token (401).
  bool sessionExpired = false;

  /// Why the run stopped early (offline, server down...), or null.
  String? stoppedBecause;
}

/// Uploads submitted reports that are not on the server yet, oldest first.
class ReportUploader {
  ReportUploader({required this.api, required this.store});

  final ReportApi api;
  final ReportStore store;

  bool _running = false;
  bool get running => _running;

  /// Returns null when an upload run is already going.
  /// With [retryRefused], reports the server refused before are tried again.
  /// [onChanged] runs after each report is updated.
  Future<UploadRun?> uploadPending({
    required int userId,
    required String token,
    bool retryRefused = false,
    VoidCallback? onChanged,
  }) async {
    if (_running) return null;
    _running = true;
    final run = UploadRun();
    try {
      final queue = (await store.loadReports(userId))
          .where((r) =>
              r.waitingToUpload && (retryRefused || r.uploadError == null))
          .toList()
        ..sort((a, b) => a.submittedTime.compareTo(b.submittedTime));

      for (final report in queue) {
        try {
          final receipt = await api.submit(report,
              token: token, photoFile: store.photoFile);
          await store.saveReport(report.markUploaded(
              serverId: receipt.serverId, uploadedAt: receipt.receivedAt));
          run.uploaded++;
        } on ApiException catch (e) {
          switch (e.kind) {
            case ApiErrorKind.rejected:
              await store.saveReport(report.markUploadFailed(e.message));
              run.refused++;
            case ApiErrorKind.unauthorized:
              run.sessionExpired = true;
              return run;
            default: // offline, server busy or down, no server address
              run.stoppedBecause = e.message;
              return run;
          }
        }
        onChanged?.call();
      }
    } catch (e) {
      debugPrint('Upload failed: $e');
      run.stoppedBecause = 'Upload failed: $e';
    } finally {
      _running = false;
    }
    return run;
  }
}
