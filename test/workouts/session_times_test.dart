import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/core/utils/date_formatter.dart';
import 'package:nomorex/core/utils/duration_formatter.dart';
import 'package:nomorex/features/personal_bests/utils/current_max.dart';
import 'package:nomorex/features/workouts/models/workout.dart';
import 'package:nomorex/features/workouts/models/workout_exercise.dart';
import 'package:nomorex/features/workouts/models/workout_set.dart';
import 'package:nomorex/features/workouts/utils/session_times.dart';

void main() {
  final start = DateTime(2026, 12, 26, 17, 2, 50);
  SessionTimes until(DateTime finish, {int paused = 0}) =>
      SessionTimes(startedAt: start, finishedAt: finish, pausedSeconds: paused);

  test('the total is counted from the times as shown, not their seconds', () {
    expect(until(DateTime(2026, 12, 26, 18, 0, 10)).total, const Duration(minutes: 58));
  });

  test('paused time comes off, until the times leave no room for it', () {
    final times = until(DateTime(2026, 12, 26, 18), paused: 600);
    expect((times.total.inMinutes, times.paused.inMinutes), (48, 10));
    final short = until(DateTime(2026, 12, 26, 17, 10), paused: 600);
    expect((short.total.inMinutes, short.paused.inMinutes), (8, 0));
  });

  test('over 4 hours is long and under 5 minutes is short, not at them', () {
    expect(until(DateTime(2026, 12, 26, 21, 2)).isLong, isFalse);
    expect(until(DateTime(2026, 12, 26, 21, 3)).isLong, isTrue);
    expect(until(DateTime(2026, 12, 26, 17, 6)).isShort, isTrue);
    expect(until(DateTime(2026, 12, 26, 17, 7)).isShort, isFalse);
  });

  test('crossing midnight spans two days', () {
    expect(until(DateTime(2026, 12, 26, 23, 59)).spansDays, isFalse);
    expect(until(DateTime(2026, 12, 27, 0, 1)).spansDays, isTrue);
  });

  test('the last logged set ignores skipped, pending and later ones', () {
    WorkoutSet set(String id, SetStatus status, DateTime? at) => WorkoutSet(
      id: id, workoutExerciseId: 'we', position: 0, weightMode: 'absolute', targetReps: 5, status: status, loggedAt: at,
    );
    Workout workout(List<WorkoutSet> sets) => Workout(
      id: 'w', userId: 'u', title: 'W', date: start, updatedAt: start, workoutGroupId: 'g',
      exercises: [
        WorkoutExercise(id: 'we', workoutId: 'w', exerciseId: 'e', exerciseName: 'Squat', position: 0, sets: sets),
      ],
    );
    final before = DateTime(2026, 12, 27, 7);
    expect(lastLoggedAt(workout([set('a', SetStatus.pending, null)]), before: before), isNull);
    expect(
      lastLoggedAt(
        workout([
          set('a', SetStatus.done, DateTime(2026, 12, 26, 18, 4)),
          set('b', SetStatus.done, DateTime(2026, 12, 26, 17, 30)),
          set('c', SetStatus.skipped, DateTime(2026, 12, 26, 18, 10)),
          set('d', SetStatus.done, DateTime(2026, 12, 27, 7, 1)),
        ]),
        before: before,
      ),
      DateTime(2026, 12, 26, 18, 4),
    );
  });

  test('formatHoursMinutes', () {
    expect(formatHoursMinutes(const Duration(seconds: 20)), '0 min');
    expect(formatHoursMinutes(const Duration(minutes: 58)), '58 min');
    expect(formatHoursMinutes(const Duration(hours: 1)), '1 h');
    expect(formatHoursMinutes(const Duration(hours: 14, minutes: 12)), '14 h 12 min');
  });

  test('formatTimeRange shares AM or PM on one day, and dates each time across two', () {
    String plain(DateTime a, DateTime b) => formatTimeRange(a, b).replaceAll('\u202F', ' ');
    expect(plain(DateTime(2026, 12, 27, 17, 2), DateTime(2026, 12, 27, 18)), '5:02 – 6:00 PM');
    expect(plain(DateTime(2026, 12, 27, 11, 30), DateTime(2026, 12, 27, 12, 20)), '11:30 AM – 12:20 PM');
    expect(plain(DateTime(2026, 12, 26, 17, 2), DateTime(2026, 12, 27, 7, 14)), 'Dec 26, 5:02 PM – Dec 27, 7:14 AM');
  });

  test('parseTimeOfDay reads a whole time and leaves a half-typed one alone', () {
    int? at(String text, {bool afternoon = true}) => parseTimeOfDay(text, afternoon: afternoon);
    expect(at('6:12 PM'), 18 * 60 + 12);
    expect(at('6:12\u202FPM'), 18 * 60 + 12);
    expect(at('6:12 am'), 6 * 60 + 12);
    expect(at('6:12p'), 18 * 60 + 12);
    expect(at('6:12'), 18 * 60 + 12);
    expect(at('6:12', afternoon: false), 6 * 60 + 12);
    expect(at('12:05 AM'), 5);
    expect(at('12:05 PM'), 12 * 60 + 5);
    expect(at('18:12', afternoon: false), 18 * 60 + 12);
    for (final bad in ['', '6', '6:1', '25:00', '6:75', '18:12 PM']) {
      expect(at(bad), isNull, reason: bad);
    }
  });

  test('a max from an earlier day counts from today', () {
    final now = DateTime(2026, 12, 27, 7, 14);
    expect(currentMaxOnFor(DateTime(2026, 12, 26, 18), now: now), now);
    expect(currentMaxOnFor(DateTime(2026, 12, 27, 6), now: now), isNull);
  });
}
