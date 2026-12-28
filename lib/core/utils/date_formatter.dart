import 'package:intl/intl.dart';

String formatDate(DateTime date) {
  return DateFormat.yMMMd().format(date);
}

String formatTime(DateTime dateTime) {
  return DateFormat.jm().format(dateTime.toLocal());
}

/// A date without its year ("Nov 28"), for dates the reader knows are recent.
String formatShortDate(DateTime date) {
  return DateFormat.MMMd().format(date);
}

/// Two times on one day, sharing AM or PM when they can: "5:02 – 6:00 PM".
/// On different days each has its date: "Dec 26, 5:02 PM – Dec 27, 7:14 AM".
String formatTimeRange(DateTime start, DateTime end) {
  final a = start.toLocal(), b = end.toLocal();
  if (a.year != b.year || a.month != b.month || a.day != b.day) {
    return '${formatShortDate(a)}, ${formatTime(a)} – ${formatShortDate(b)}, ${formatTime(b)}';
  }
  final sameHalf = (a.hour < 12) == (b.hour < 12);
  return '${sameHalf ? DateFormat('h:mm').format(a) : formatTime(a)} – ${formatTime(b)}';
}

/// Reads a typed time of day ("6:12 PM", "6:12p", "18:12") as minutes after
/// midnight, or null while it isn't one yet. Without AM or PM it's taken as
/// the half of the day [afternoon] says.
int? parseTimeOfDay(String text, {required bool afternoon}) {
  final match = RegExp(r'^\s*(\d{1,2}):(\d{2})\s*([ap])?\.?(?:m\.?)?\s*$', caseSensitive: false).firstMatch(text);
  if (match == null) return null;
  final hour = int.parse(match.group(1)!);
  final minute = int.parse(match.group(2)!);
  if (hour > 23 || minute > 59) return null;
  final half = match.group(3)?.toLowerCase();
  if (hour == 0 || hour > 12) return half == null ? hour * 60 + minute : null;
  final pm = half == null ? afternoon : half == 'p';
  return (hour % 12 + (pm ? 12 : 0)) * 60 + minute;
}
