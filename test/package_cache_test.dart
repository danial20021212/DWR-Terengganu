import 'dart:io';

import 'package:dwr_terengganu/services/activity_api.dart';
import 'package:dwr_terengganu/services/package_cache.dart';
import 'package:dwr_terengganu/services/report_photo_cache.dart';
import 'package:flutter_test/flutter_test.dart';

/// A report as GET /api/daily-work-reports lists it.
Map<String, dynamic> listed(int sn, {String crew = 'ALI CREW'}) => {
      'id': sn,
      'date': '2026-12-24',
      'package': 1,
      'rmuCode': '101',
      'rmuName': 'Kuching',
      'crewName': crew,
      'submittedBy': {'id': 16, 'username': 'package1kuching'},
      'activities': [
        {'code': '3018', 'description': 'Shallow Patching'},
      ],
      'counts': {'photos': 6, 'labour': 4},
      'status': '1/3 pending',
      'submittedAt': '2026-12-24T09:14:00+08:00',
    };

SavedList list(List<int> sns, {int? total}) => SavedList(
      savedAt: DateTime.utc(2026, 12, 25, 6, 5),
      total: total ?? sns.length,
      reports: [for (final sn in sns) ReportSummary.fromJson(listed(sn))],
    );

const account = '1/101/Site Worker';
const view = '1-101-month';

void main() {
  group('PackageCache lists', () {
    test('a saved list reads back as it was', () async {
      final cache = PackageCache(storage: MemoryCacheStorage());
      await cache.saveList(16, account, view, list([120, 118], total: 40));

      final saved = (await cache.loadList(16, account, view))!;
      expect(saved.savedAt, DateTime.utc(2026, 12, 25, 6, 5));
      expect(saved.total, 40);
      expect(saved.reports.map((r) => r.id), [120, 118]);
      final r = saved.reports.first;
      expect(r.crewName, 'ALI CREW');
      expect(r.rmuName, 'Kuching');
      expect(r.submittedByName, 'package1kuching');
      expect(r.activities, ['3018 - Shallow Patching']);
      expect(r.photoCount, 6);
      expect(r.statusLabel, '1/3 pending');
    });

    test('each view has its own list, and a new one replaces the old',
        () async {
      final cache = PackageCache(storage: MemoryCacheStorage());
      await cache.saveList(16, account, view, list([1]));
      await cache.saveList(16, account, '1-101-week', list([2]));
      await cache.saveList(16, account, view, list([3]));

      expect((await cache.loadList(16, account, view))!.reports.single.id, 3);
      expect(
          (await cache.loadList(16, account, '1-101-week'))!.reports.single.id,
          2);
      expect(await cache.loadList(16, account, '1-101-all'), isNull);
    });

    test('is not shown to another user or for other account details',
        () async {
      final cache = PackageCache(storage: MemoryCacheStorage());
      await cache.saveList(16, account, view, list([1]));
      expect(await cache.loadList(1, account, view), isNull);
      expect(await cache.loadList(16, '1/102/Site Worker', view), isNull);
      expect(await cache.loadList(16, '1/101/Admin', view), isNull);
    });

    test('keeps up to 200 reports of a list', () async {
      final cache = PackageCache(storage: MemoryCacheStorage());
      await cache.saveList(16, account, view,
          list([for (var i = 300; i > 0; i--) i], total: 300));
      final saved = (await cache.loadList(16, account, view))!;
      expect(saved.reports, hasLength(PackageCache.maxReportsPerList));
      expect(saved.reports.first.id, 300); // The newest are kept.
      expect(saved.total, 300);
    });

    test('an unreadable list is treated as not saved', () async {
      final storage = MemoryCacheStorage();
      final cache = PackageCache(storage: storage);
      await cache.saveList(16, account, view, list([1]));
      storage.values.updateAll((_, _) => '{not json');
      expect(await cache.loadList(16, account, view), isNull);
    });
  });

  group('PackageCache reports', () {
    Map<String, dynamic> report(int sn) => {'id': sn, 'crewName': 'ALI CREW'};

    test('a saved report reads back as it was', () async {
      final cache = PackageCache(storage: MemoryCacheStorage());
      await cache.saveReport(
          16, 120, report(120), DateTime.utc(2026, 12, 25, 6));
      final saved = (await cache.loadReport(16, 120))!;
      expect(saved.report, report(120));
      expect(saved.savedAt, DateTime.utc(2026, 12, 25, 6));
      expect(await cache.loadReport(16, 121), isNull);
      expect(await cache.loadReport(1, 120), isNull);
    });

    test('keeps the 100 opened most recently', () async {
      final cache = PackageCache(storage: MemoryCacheStorage());
      final at = DateTime.utc(2026, 12, 25);
      for (var sn = 1; sn <= 100; sn++) {
        await cache.saveReport(16, sn, report(sn), at);
      }
      // Opening SN 1 again makes it the newest, so SN 2 goes first.
      await cache.saveReport(16, 1, report(1), at);
      await cache.saveReport(16, 101, report(101), at);

      expect(await cache.loadReport(16, 2), isNull);
      expect(await cache.loadReport(16, 1), isNotNull);
      expect(await cache.loadReport(16, 3), isNotNull);
      expect(await cache.loadReport(16, 101), isNotNull);
    });
  });

  group('PackageCache clearing', () {
    test("clear deletes only that user's lists and reports", () async {
      final cache = PackageCache(storage: MemoryCacheStorage());
      final at = DateTime.utc(2026, 12, 25);
      for (final user in [1, 16]) {
        await cache.saveList(user, account, view, list([1]));
        await cache.saveReport(user, 120, {'id': 120}, at);
      }

      await cache.clear(1);

      expect(await cache.loadList(1, account, view), isNull);
      expect(await cache.loadReport(1, 120), isNull);
      expect(await cache.loadList(16, account, view), isNotNull);
      expect(await cache.loadReport(16, 120), isNotNull);
    });

    test('clearLists keeps the opened reports', () async {
      final cache = PackageCache(storage: MemoryCacheStorage());
      await cache.saveList(16, account, view, list([1]));
      await cache.saveReport(16, 120, {'id': 120}, DateTime.utc(2026, 12, 25));

      await cache.clearLists(16);

      expect(await cache.loadList(16, account, view), isNull);
      expect(await cache.loadReport(16, 120), isNotNull);
    });

    test('a save after a clear is kept', () async {
      final cache = PackageCache(storage: MemoryCacheStorage());
      await cache.saveList(16, account, view, list([1]));
      // Not awaited one by one: they still run in this order.
      final cleared = cache.clearLists(16);
      final saved = cache.saveList(16, account, view, list([2]));
      await Future.wait([cleared, saved]);
      expect((await cache.loadList(16, account, view))!.reports.single.id, 2);
    });
  });

  group('FileCacheStorage', () {
    late Directory folder;
    setUp(() async {
      folder = await Directory.systemTemp.createTemp('dwr_package_cache');
    });
    tearDown(() async {
      try {
        await folder.delete(recursive: true);
      } on FileSystemException {
        // Cleared later with the temp folder.
      }
    });

    test('writes, reads and deletes files', () async {
      final storage = FileCacheStorage(folder: folder);
      await storage.write('u16_list_a', 'one');
      await storage.write('u16_list_a', 'two');
      await storage.write('u16_report_1', 'r');
      await storage.write('u1_report_1', 'other user');

      expect(await storage.read('u16_list_a'), 'two');
      expect(await storage.read('missing'), isNull);
      // Nothing half written is left behind.
      expect(folder.listSync().where((f) => f.path.endsWith('.part')),
          isEmpty);

      await storage.delete('u16_report_1');
      expect(await storage.read('u16_report_1'), isNull);

      await storage.deleteAll('u16_');
      expect(await storage.read('u16_list_a'), isNull);
      expect(await storage.read('u1_report_1'), 'other user');
    });

    test('works under PackageCache', () async {
      final cache = PackageCache(storage: FileCacheStorage(folder: folder));
      await cache.saveList(16, account, view, list([120]));
      final again = PackageCache(storage: FileCacheStorage(folder: folder));
      expect((await again.loadList(16, account, view))!.reports.single.id, 120);
    });
  });

  test('ReportPhotoCache.clear deletes the kept photos', () async {
    final folder = await Directory.systemTemp.createTemp('dwr_photo_clear');
    final photos = ReportPhotoCache(folder: Directory('${folder.path}/p'));
    await photos.save(120, 1, 'image/jpeg', [1, 2, 3]);
    expect(await photos.find(120, 1, 'image/jpeg', 3), isNotNull);

    await photos.clear();
    expect(await photos.find(120, 1, 'image/jpeg', 3), isNull);
    await folder.delete(recursive: true);
  });
}
