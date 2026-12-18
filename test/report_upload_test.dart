import 'dart:convert';
import 'dart:io';

import 'package:dwr_terengganu/config/api_config.dart';
import 'package:dwr_terengganu/models/report.dart';
import 'package:dwr_terengganu/services/api_client.dart';
import 'package:dwr_terengganu/services/report_api.dart';
import 'package:dwr_terengganu/utils/format.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final _config = ApiConfig.parse('http://192.168.1.10:4000', allowHttp: true);

// 10:06 Malaysia time = 02:06 UTC.
final _submitted = DateTime.utc(2026, 12, 18, 2, 6);

Report _report({List<String> photos = const ['photo_1.jpg']}) => Report(
      id: '1797386400123456',
      title: 'Longkang tersumbat',
      description: 'Air bertakung.',
      photos: photos,
      location: ReportLocation(
        lat: 5.330212,
        lng: 103.140813,
        accuracy: 8.5,
        capturedAt: DateTime.utc(2026, 12, 18, 2, 0, 12),
        source: LocationSource.photo,
      ),
      status: ReportStatus.submitted,
      updatedAt: _submitted,
      submittedAt: _submitted,
      userId: 7,
    );

http.Response _json(Object body, int status) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Map<String, dynamic> _created({bool again = false}) => {
      'alreadyReceived': again,
      'report': {
        'id': 15,
        'clientId': '1797386400123456',
        'receivedAt': '2026-12-18T14:20:05+08:00',
      },
    };

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('upload_test');
    File('${dir.path}/photo_1.jpg')
        .writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4]);
  });

  tearDown(() => dir.delete(recursive: true));

  ReportApi api(MockClientHandler handler) =>
      ReportApi(ApiClient(config: _config, client: MockClient(handler)));

  Future<ApiException> uploadError(ReportApi api, {Report? report}) async {
    try {
      await api.submit(report ?? _report(),
          token: 'abc', photoFile: (name) => File('${dir.path}/$name'));
    } on ApiException catch (e) {
      return e;
    }
    fail('upload should have thrown');
  }

  group('Malaysia time', () {
    test('sent with +08:00 whatever the phone time zone', () {
      expect(toMalaysiaIso(_submitted), '2026-12-18T10:06:00.000+08:00');
    });

    test('shown as Malaysia time', () {
      expect(formatDateTime(DateTime.utc(2026, 12, 18, 17, 30)),
          '2026-12-19 01:30:00');
    });
  });

  test('upload JSON matches the API', () {
    final json = uploadJson(_report());
    expect(json['clientId'], '1797386400123456');
    expect(json['photos'], ['photo_1.jpg']);
    expect(json['submittedAt'], '2026-12-18T10:06:00.000+08:00');
    expect(json['updatedAt'], '2026-12-18T10:06:00.000+08:00');
    final location = json['location'] as Map<String, dynamic>;
    expect(location['source'], 'photo');
    expect(location['capturedAt'], '2026-12-18T10:00:12.000+08:00');
    expect(location['accuracy'], 8.5);
  });

  test('sends multipart with the token, report and photo', () async {
    final receipt = await api((req) async {
      expect(req.method, 'POST');
      expect(req.url.toString(),
          'http://192.168.1.10:4000/api/daily-work-reports');
      expect(req.headers['Authorization'], 'Bearer abc');
      expect(req.headers['content-type'], startsWith('multipart/form-data'));
      final body = latin1.decode(req.bodyBytes);
      expect(body, contains('name="report"'));
      expect(body, contains('"clientId":"1797386400123456"'));
      expect(body, contains('name="photos"; filename="photo_1.jpg"'));
      return _json(_created(), 201);
    }).submit(_report(),
        token: 'abc', photoFile: (name) => File('${dir.path}/$name'));

    expect(receipt.serverId, 15);
    expect(receipt.alreadyReceived, isFalse);
    expect(receipt.receivedAt, DateTime.utc(2026, 12, 18, 6, 20, 5));
  });

  test('already received counts as uploaded', () async {
    final receipt = await api((_) async => _json(_created(again: true), 200))
        .submit(_report(),
            token: 'abc', photoFile: (name) => File('${dir.path}/$name'));
    expect(receipt.alreadyReceived, isTrue);
    expect(receipt.serverId, 15);
  });

  test('400 is refused, with the server detail', () async {
    final e = await uploadError(api((_) async => _json({
          'error': 'validation_failed',
          'detail': 'A title is required.',
        }, 400)));
    expect(e.kind, ApiErrorKind.rejected);
    expect(e.message, 'A title is required.');
  });

  test('401 means the session expired', () async {
    final e = await uploadError(api((_) async => _json({
          'error': 'unauthorized',
          'detail': 'Session expired, please sign in again',
        }, 401)));
    expect(e.kind, ApiErrorKind.unauthorized);
  });

  test('502 and offline are worth retrying later', () async {
    expect((await uploadError(api((_) async => http.Response('Bad', 502)))).kind,
        ApiErrorKind.server);
    expect(
        (await uploadError(
                api((_) async => throw http.ClientException('No route'))))
            .kind,
        ApiErrorKind.network);
  });

  test('a missing photo file is refused before sending', () async {
    var sent = false;
    final e = await uploadError(
      api((_) async {
        sent = true;
        return _json(_created(), 201);
      }),
      report: _report(photos: ['gone.jpg']),
    );
    expect(sent, isFalse);
    expect(e.kind, ApiErrorKind.rejected);
    expect(e.message, contains('gone.jpg'));
  });

  test('upload state survives saving on the phone', () {
    final uploaded = _report().markUploadFailed('Too big').markUploaded(
        serverId: 15, uploadedAt: DateTime.utc(2026, 12, 18, 6, 20, 5));
    final copy = Report.fromJson(
        jsonDecode(jsonEncode(uploaded.toJson())) as Map<String, dynamic>);
    expect(copy.serverId, 15);
    expect(copy.isUploaded, isTrue);
    expect(copy.waitingToUpload, isFalse);
    expect(copy.uploadError, isNull);
    expect(copy.submittedAt, _submitted);
  });
}
