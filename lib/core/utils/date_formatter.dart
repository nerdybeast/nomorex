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
