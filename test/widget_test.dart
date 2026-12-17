import 'dart:convert';

import 'package:dwr_terengganu/models/report.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Report survives a JSON round trip', () {
    final report = Report(
      id: '1',
      title: 'Drain blocked',
      description: 'Near the bridge',
      photos: const ['photo_1.jpg'],
      location: ReportLocation(
        lat: 5.33,
        lng: 103.14,
        accuracy: null,
        capturedAt: DateTime(2026, 12, 16, 10),
        source: LocationSource.pin,
      ),
      status: ReportStatus.draft,
      updatedAt: DateTime(2026, 12, 16, 10, 5),
      userId: 7,
    );

    final copy = Report.fromJson(
      jsonDecode(jsonEncode(report.toJson())) as Map<String, dynamic>,
    );

    expect(copy.title, 'Drain blocked');
    expect(copy.photos, ['photo_1.jpg']);
    expect(copy.location!.source, LocationSource.pin);
    expect(copy.location!.accuracy, isNull);
    expect(copy.isDraft, isTrue);
    expect(copy.userId, 7);
  });

  test('Draft without location is allowed in JSON', () {
    final copy = Report.fromJson({
      'id': '2',
      'title': '',
      'description': '',
      'photos': [],
      'location': null,
      'status': 'draft',
      'updatedAt': '2026-12-16T10:00:00.000',
    });
    expect(copy.location, isNull);
    // Saved before sign-in existed: no owner yet.
    expect(copy.userId, isNull);
    expect(copy.withUserId(3).userId, 3);
  });
}
