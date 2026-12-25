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

/// Short, for lists: "today 14:05", "yesterday 14:05" or "16 Dec 2026 14:05"
/// (Malaysia time).
String formatShortTime(DateTime time, {DateTime? now}) {
  final t = _malaysiaClock(time);
  final day = DateTime(t.year, t.month, t.day);
  final today = malaysiaToday(now);
  final clock = '${_two(t.hour)}:${_two(t.minute)}';
  if (day == today) return 'today $clock';
  if (day == DateTime(today.year, today.month, today.day - 1)) {
    return 'yesterday $clock';
  }
  return '${formatDay(day)} $clock';
}

/// For the API, e.g. 2026-12-16T14:05:09.000+08:00.
String toMalaysiaIso(DateTime time) {
  final t = _malaysiaClock(time);
  final ms = t.millisecond.toString().padLeft(3, '0');
  return '${t.year}-${_two(t.month)}-${_two(t.day)}'
      'T${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)}.$ms+08:00';
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// Short month name, 1 = Jan.
String monthName(int month) => _months[month - 1];

/// Today's date in Malaysia, as a date with no time (year, month, day only).
DateTime malaysiaToday([DateTime? now]) {
  final t = _malaysiaClock(now ?? DateTime.now());
  return DateTime(t.year, t.month, t.day);
}

/// For the screen, e.g. 18 Dec 2026. Reads the date's own fields.
String formatDay(DateTime date) =>
    '${date.day} ${monthName(date.month)} ${date.year}';

/// For storage and the API, e.g. 2026-12-18.
String isoDay(DateTime date) =>
    '${date.year}-${_two(date.month)}-${_two(date.day)}';

/// Reads [isoDay] back. Returns null for anything else.
DateTime? parseIsoDay(String? text) {
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(text ?? '');
  if (match == null) return null;
  return DateTime(int.parse(match[1]!), int.parse(match[2]!),
      int.parse(match[3]!));
}

/// ISO 8601 week number (weeks start on Monday; week 1 holds the first
/// Thursday of the year), the same as the web system's week no.
int isoWeek(DateTime date) {
  // Work in UTC so a daylight-saving change on the phone can't shift a day.
  final day = DateTime.utc(date.year, date.month, date.day);
  final thursday = day.add(Duration(days: 4 - day.weekday));
  final firstDay = DateTime.utc(thursday.year, 1, 1);
  return thursday.difference(firstDay).inDays ~/ 7 + 1;
}

/// 24-hour time of day, e.g. 08:00.
String formatTimeOfDay(int hour, int minute) => '${_two(hour)}:${_two(minute)}';

/// A number without needless decimals: 3 -> "3", 2.50 -> "2.5". At most
/// [decimals] decimals (6 for a length in km keeps it to the millimetre).
String formatNumber(double? value, {int decimals = 3}) {
  if (value == null) return '';
  if (value == value.roundToDouble()) return value.toInt().toString();
  return value
      .toStringAsFixed(decimals)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}
