import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/features/workouts/models/workout.dart';
import 'package:nomorex/features/workouts/utils/logged_time.dart';
import 'package:nomorex/features/workouts/widgets/logged_time_editor.dart';

Workout _finished(int minutes, {int paused = 0}) {
  final start = DateTime(2026, 12, 1, 17);
  return Workout(
    id: '$minutes',
    userId: 'u1',
    title: 'W',
    date: start,
    updatedAt: start,
    workoutGroupId: 'g',
    status: 'finished',
    startedAt: start,
    finishedAt: start.add(Duration(minutes: minutes)),
    totalPausedSeconds: paused,
  );
}

const _hour = Duration(hours: 1);

void main() {
  group('usualWorkoutLength', () {
    test('is the median, so one odd workout changes little', () {
      expect(usualWorkoutLength([_finished(60), _finished(200), _finished(50)]), _hour);
      expect(usualWorkoutLength([_finished(60), _finished(70)]), const Duration(minutes: 65));
    });

    test('leaves out workouts under 5 minutes or over 4 hours, and pauses', () {
      expect(usualWorkoutLength([_finished(1), _finished(600), _finished(75, paused: 900)]), _hour);
    });

    test('reads only the latest ten', () {
      expect(
        usualWorkoutLength([for (var i = 0; i < 10; i++) _finished(60), for (var i = 0; i < 30; i++) _finished(20)]),
        _hour,
      );
    });

    test('is null with nothing to go by', () {
      expect(usualWorkoutLength([]), isNull);
      expect(usualWorkoutLength([_finished(1)]), isNull);
    });
  });

  group('LoggedTime', () {
    final now = DateTime(2026, 12, 30, 18, 40, 25);

    test('starts as finished just now, to the minute', () {
      final t = LoggedTime.justNow(now, _hour);
      expect(t.startedAt, DateTime(2026, 12, 30, 17, 40));
      expect(t.isLate(now), isFalse);
      expect(t.touched, isFalse);
    });

    test('changing only the length moves the start and keeps the finish', () {
      final t = LoggedTime.justNow(now, _hour).withDuration(const Duration(minutes: 90));
      expect(t.startedAt, DateTime(2026, 12, 30, 17, 10));
      expect(t.finishedAt, DateTime(2026, 12, 30, 18, 40));
      // And again, since the start still hasn't been chosen.
      expect(t.withDuration(_hour).startedAt, DateTime(2026, 12, 30, 17, 40));
    });

    test('once the start is chosen, the length moves the finish', () {
      final t = LoggedTime.justNow(now, _hour).withTimeOfDay(12, 0).withDuration(const Duration(minutes: 90));
      expect(t.startedAt, DateTime(2026, 12, 30, 12));
      expect(t.finishedAt, DateTime(2026, 12, 30, 13, 30));
    });

    test('a start that would finish later than now is late', () {
      final t = LoggedTime.justNow(now, _hour);
      expect(t.withTimeOfDay(17, 41).isLate(now), isTrue);
      expect(t.withTimeOfDay(17, 40).isLate(now), isFalse);
    });

    test('another day keeps the time of day', () {
      final t = LoggedTime.justNow(now, _hour).withDay(DateTime(2026, 12, 29), now);
      expect(t.startedAt, DateTime(2026, 12, 29, 17, 40));
      expect(t.withDuration(const Duration(hours: 2)).startedAt, t.startedAt);
    });

    test('moving a late evening to today finishes just now rather than later', () {
      final lastNight = LoggedTime.justNow(now, _hour).withDay(DateTime(2026, 12, 29), now).withTimeOfDay(20, 0);
      final today = lastNight.withDay(DateTime(2026, 12, 30), now);
      expect(today.finishedAt, DateTime(2026, 12, 30, 18, 40));
      expect(today.isLate(now), isFalse);
    });

    test('just after midnight, a workout started yesterday', () {
      final midnight = DateTime(2026, 12, 31, 0, 20);
      final t = LoggedTime.justNow(midnight, _hour);
      expect(t.startedAt, DateTime(2026, 12, 30, 23, 20));
      expect(loggedDayLabel(t.startedAt, midnight), 'Yesterday');
      // An hour-long workout can't have started today yet.
      expect(t.latestDay(midnight), DateTime(2026, 12, 30));
    });
  });

  test('days read as Today, Yesterday, then the date', () {
    final now = DateTime(2027, 1, 1, 0, 5);
    expect(loggedDayLabel(DateTime(2027, 1, 1), now), 'Today');
    expect(loggedDayLabel(DateTime(2026, 12, 31, 23, 59), now), 'Yesterday');
    expect(loggedDayLabel(DateTime(2026, 12, 20), now), 'Dec 20, 2026');
    expect(loggedDayLabel(DateTime(2026, 12, 20), DateTime(2026, 12, 30)), 'Dec 20');
  });
}
