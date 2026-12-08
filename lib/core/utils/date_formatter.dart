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
