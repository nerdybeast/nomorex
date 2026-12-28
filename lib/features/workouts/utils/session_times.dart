import '../models/set_status.dart';
import '../models/workout.dart';

/// Past this, the Finish screen asks whether the workout really took so long.
const kLongWorkout = Duration(hours: 4);

/// Under this, it asks whether the times need changing: probably a workout
/// added after it was done.
const kShortWorkout = Duration(minutes: 5);

/// [t] without its seconds: what a time on screen shows.
DateTime toMinute(DateTime t) => t.subtract(
  Duration(seconds: t.second, milliseconds: t.millisecond, microseconds: t.microsecond),
);

/// A workout's start and finish (#254), and the total they add up to. Counted
/// in whole minutes from the times as shown, so 5:02 to 6:00 is always 58 min
/// whatever the seconds were.
class SessionTimes {
  const SessionTimes({required this.startedAt, required this.finishedAt, this.pausedSeconds = 0});

  final DateTime startedAt;
  final DateTime finishedAt;

  /// Every pause added up. Only the total is stored, not when they were.
  final int pausedSeconds;

  Duration get _span => toMinute(finishedAt).difference(toMinute(startedAt));

  /// The paused time taken off the total. None when the times leave no room
  /// for it: the pauses were outside them. `finish_workout_session` stores it
  /// the same way.
  Duration get paused {
    if (pausedSeconds >= finishedAt.difference(startedAt).inSeconds) return Duration.zero;
    final minutes = Duration(minutes: (pausedSeconds / 60).round());
    return minutes > _span ? _span : minutes;
  }

  Duration get total {
    final span = _span;
    return span.isNegative ? Duration.zero : span - paused;
  }

  bool get isLong => total > kLongWorkout;
  bool get isShort => total < kShortWorkout;

  /// Start and finish are on different days, so each needs its date.
  bool get spansDays {
    final a = startedAt.toLocal(), b = finishedAt.toLocal();
    return a.year != b.year || a.month != b.month || a.day != b.day;
  }

  SessionTimes copyWith({DateTime? startedAt, DateTime? finishedAt}) => SessionTimes(
    startedAt: startedAt ?? this.startedAt,
    finishedAt: finishedAt ?? this.finishedAt,
    pausedSeconds: pausedSeconds,
  );
}

/// When the last set of [workout] was logged, up to [before] (when the
/// lifter finished): a set corrected on the Finish screen is logged later and
/// says nothing about when training ended. Null when nothing was logged.
DateTime? lastLoggedAt(Workout workout, {required DateTime before}) {
  DateTime? last;
  for (final exercise in workout.exercises) {
    for (final set in exercise.sets) {
      final at = set.loggedAt;
      if (at == null || set.status != SetStatus.done || at.isAfter(before)) continue;
      if (last == null || at.isAfter(last)) last = at;
    }
  }
  return last;
}
