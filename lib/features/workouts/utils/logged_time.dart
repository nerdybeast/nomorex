import '../models/workout.dart';
import 'session_times.dart';

/// How long a workout is assumed to have taken for a lifter with no history.
const kDefaultWorkoutLength = Duration(hours: 1);

/// How many recent workouts [usualWorkoutLength] looks at.
const _kUsualLengthSessions = 10;

/// How long the lifter usually trains: the median of their latest finished
/// workouts ([finished] is newest first), leaving out any under 5 minutes or
/// over 4 hours, which are mistakes more often than workouts. Null with no
/// usable history.
Duration? usualWorkoutLength(List<Workout> finished) {
  final minutes = [
    for (final w in finished)
      if ((w.startedAt, w.finishedAt) case (final start?, final finish?))
        SessionTimes(startedAt: start, finishedAt: finish, pausedSeconds: w.totalPausedSeconds),
  ].where((t) => !t.isShort && !t.isLong).take(_kUsualLengthSessions).map((t) => t.total.inMinutes).toList()..sort();
  if (minutes.isEmpty) return null;
  final mid = minutes.length ~/ 2;
  return Duration(minutes: minutes.length.isOdd ? minutes[mid] : (minutes[mid - 1] + minutes[mid]) ~/ 2);
}

/// When a workout logged afterwards was done (#268): the start and how long it
/// took, which are easier to remember than two clock times. Local time, to
/// the minute.
///
/// It begins as "finished just now". Until the lifter sets the start or the
/// day, the finish is what stays put, so changing only the length moves the
/// start back. After that the start stays put.
class LoggedTime {
  const LoggedTime({required this.startedAt, required this.duration, this.startChosen = false, this.touched = false});

  factory LoggedTime.justNow(DateTime now, Duration duration, {bool touched = false}) => LoggedTime(
    startedAt: toMinute(now.toLocal()).subtract(duration),
    duration: duration,
    touched: touched,
  );

  final DateTime startedAt;
  final Duration duration;

  /// The lifter set the start time or the day.
  final bool startChosen;

  /// The lifter changed anything at all.
  final bool touched;

  DateTime get finishedAt => startedAt.add(duration);

  /// Nothing can have finished later than now.
  bool isLate(DateTime now) => finishedAt.isAfter(toMinute(now.toLocal()));

  LoggedTime withDuration(Duration next) => LoggedTime(
    startedAt: startChosen ? startedAt : finishedAt.subtract(next),
    duration: next,
    startChosen: startChosen,
    touched: true,
  );

  LoggedTime withTimeOfDay(int hour, int minute) => LoggedTime(
    startedAt: DateTime(startedAt.year, startedAt.month, startedAt.day, hour, minute),
    duration: duration,
    startChosen: true,
    touched: true,
  );

  /// The same time on [day]. When that would finish later than [now] (last
  /// night's 8 PM moved to this afternoon), it finishes just now instead.
  LoggedTime withDay(DateTime day, DateTime now) {
    final moved = LoggedTime(
      startedAt: DateTime(day.year, day.month, day.day, startedAt.hour, startedAt.minute),
      duration: duration,
      startChosen: true,
      touched: true,
    );
    return moved.isLate(now) ? LoggedTime.justNow(now, duration, touched: true) : moved;
  }

  /// The latest day a workout this long can have started on: yesterday when
  /// it's 12:20 AM and the workout took an hour.
  DateTime latestDay(DateTime now) => _dayOf(toMinute(now.toLocal()).subtract(duration));
}

DateTime _dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

/// Whole days from [day] to [now]'s day: 0 today, 1 yesterday. Counted on the
/// calendar, so a 23-hour day is still one.
int daysAgo(DateTime day, DateTime now) => DateTime.utc(
  now.year,
  now.month,
  now.day,
).difference(DateTime.utc(day.year, day.month, day.day)).inDays;
