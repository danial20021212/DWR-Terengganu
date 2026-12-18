// All times are shown and sent as Malaysia time (Asia/Kuala_Lumpur):
// UTC+08:00 all year, no daylight saving, whatever the phone's time zone.

const _malaysiaOffset = Duration(hours: 8);

String _two(int n) => n.toString().padLeft(2, '0');

/// The time as a UTC DateTime whose fields read as Malaysia wall-clock time.
DateTime _malaysiaClock(DateTime time) => time.toUtc().add(_malaysiaOffset);

/// For the screen, e.g. 2026-12-16 14:05:09 (Malaysia time).
String formatDateTime(DateTime time) {
  final t = _malaysiaClock(time);
  return '${t.year}-${_two(t.month)}-${_two(t.day)} '
      '${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)}';
}

/// For the API, e.g. 2026-12-16T14:05:09.000+08:00.
String toMalaysiaIso(DateTime time) {
  final t = _malaysiaClock(time);
  final ms = t.millisecond.toString().padLeft(3, '0');
  return '${t.year}-${_two(t.month)}-${_two(t.day)}'
      'T${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)}.$ms+08:00';
}
