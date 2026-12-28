String formatDuration(Duration d) {
  final clamped = d.isNegative ? Duration.zero : d;
  final hours = clamped.inHours;
  final minutes = clamped.inMinutes.remainder(60);
  final seconds = clamped.inSeconds.remainder(60);
  return '${hours.toString().padLeft(2, '0')}:'
      '${minutes.toString().padLeft(2, '0')}:'
      '${seconds.toString().padLeft(2, '0')}';
}

/// A length in words, to the minute: "58 min", "1 h", "1 h 2 min".
String formatHoursMinutes(Duration d) {
  final minutes = d.isNegative ? 0 : d.inMinutes;
  final h = minutes ~/ 60;
  final m = minutes % 60;
  return [if (h > 0) '$h h', if (m > 0 || h == 0) '$m min'].join(' ');
}
