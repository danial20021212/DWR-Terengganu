import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/activity.dart';

/// Where the store keeps its JSON text. The app uses shared_preferences;
/// tests use [MemoryTextStorage].
abstract class TextStorage {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

class PrefsTextStorage implements TextStorage {
  final _prefs = SharedPreferencesAsync();

  @override
  Future<String?> read(String key) => _prefs.getString(key);

  @override
  Future<void> write(String key, String value) => _prefs.setString(key, value);
}

class MemoryTextStorage implements TextStorage {
  final values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;
}

/// Saves daily work report activities on the device, as JSON. All users'
/// activities are kept in one list; each user sees only their own.
class ActivityStore {
  ActivityStore({TextStorage? storage})
      : _storage = storage ?? PrefsTextStorage();

  static const _key = 'activities';
  final TextStorage _storage;

  // Changes run one after another, so two quick saves can't overwrite each
  // other's changes.
  Future<void> _lastChange = Future.value();

  Future<void> _change(Future<void> Function() action) {
    final next = _lastChange.then((_) => action());
    _lastChange = next.catchError((Object _) {});
    return next;
  }

  /// One user's activities, the last edited first.
  Future<List<Activity>> load(int userId) async {
    await _lastChange; // See the latest save.
    return (await _loadAll()).where((a) => a.userId == userId).toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  }

  /// Adds the activity, or replaces the one with the same id.
  Future<void> save(Activity activity) => _change(() async {
        final all = await _loadAll()
          ..removeWhere((a) => a.id == activity.id)
          ..add(activity);
        await _saveAll(all);
      });

  /// The activity with this id, or null.
  Future<Activity?> get(String id) async {
    await _lastChange;
    return (await _loadAll()).where((a) => a.id == id).firstOrNull;
  }

  /// Changes the saved copy of one activity, so changes made elsewhere in the
  /// meantime are kept. [change] returns null to leave it as it is.
  /// Returns the saved activity, or null when nothing was saved.
  Future<Activity?> update(String id, Activity? Function(Activity a) change) {
    Activity? saved;
    return _change(() async {
      final all = await _loadAll();
      final index = all.indexWhere((a) => a.id == id);
      if (index == -1) return;
      final next = change(all[index]);
      if (next == null) return;
      all[index] = saved = next;
      await _saveAll(all);
    }).then((_) => saved);
  }

  /// Saves [activity] unless one with its id is already saved. Returns
  /// whether it was saved.
  Future<bool> addIfMissing(Activity activity) {
    var added = false;
    return _change(() async {
      final all = await _loadAll();
      if (all.any((a) => a.id == activity.id)) return;
      await _saveAll(all..add(activity));
      added = true;
    }).then((_) => added);
  }

  Future<void> delete(String id) => _change(() async {
        final all = await _loadAll();
        final before = all.length;
        all.removeWhere((a) => a.id == id);
        if (all.length != before) await _saveAll(all);
      });

  Future<List<Activity>> _loadAll() async {
    final raw = await _storage.read(_key);
    if (raw == null) return [];
    return [
      for (final e in jsonDecode(raw) as List)
        Activity.fromJson(e as Map<String, dynamic>),
    ];
  }

  Future<void> _saveAll(List<Activity> all) =>
      _storage.write(_key, jsonEncode([for (final a in all) a.toJson()]));
}
