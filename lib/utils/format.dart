String _two(int n) => n.toString().padLeft(2, '0');

/// e.g. 2026-12-16 14:05:09 (local time)
String formatDateTime(DateTime time) {
  final t = time.toLocal();
  return '${t.year}-${_two(t.month)}-${_two(t.day)} '
      '${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)}';
}
