import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/core/utils/weight_converter.dart';
import 'package:nomorex/features/workouts/models/workout.dart';
import 'package:nomorex/features/workouts/models/workout_exercise.dart';
import 'package:nomorex/features/workouts/models/workout_set.dart';
import 'package:nomorex/features/workouts/utils/one_rep_max_change.dart';
import 'package:nomorex/shared/models/one_rep_max.dart';

WorkoutSet _pct(String id, {double percentage = 70, String? basis, double? oneRmKg, double? resolvedKg, SetStatus status = SetStatus.done}) =>
    WorkoutSet(
      id: id,
      workoutExerciseId: 'we',
      position: 0,
      weightMode: 'percentage',
      percentage: percentage,
      targetReps: 3,
      basisExerciseId: basis,
      status: status,
      basisOneRepMaxKg: oneRmKg,
      basisOneRepMaxEstimated: oneRmKg == null ? null : false,
      resolvedWeightKg: resolvedKg,
    );

WorkoutExercise _ex(String exerciseId, String name, List<WorkoutSet> sets) =>
    WorkoutExercise(id: 'we-$exerciseId', workoutId: 'w', exerciseId: exerciseId, exerciseName: name, position: 0, sets: sets);

Workout _finished(List<WorkoutExercise> exercises) => Workout(
      id: 'prev',
      userId: 'u',
      title: 'Squatastic',
      date: DateTime(2026, 12, 2),
      updatedAt: DateTime(2026, 12, 2),
      workoutGroupId: 'g',
      status: 'finished',
      finishedAt: DateTime(2026, 12, 2, 11),
      exercises: exercises,
    );

void main() {
  const squat = 'squat';
  final today = {squat: const OneRepMax.measured(110)};

  OneRepMaxChange? change(WorkoutExercise ex, Workout? previous, {Map<String, OneRepMax>? byId}) =>
      oneRepMaxChange(exercise: ex, previous: previous, byExerciseId: byId ?? today, byExerciseName: const {});

  test('compares today\'s 1RM with the one stored when the last session finished', () {
    final c = change(_ex(squat, 'Back Squat', [_pct('a')]), _finished([_ex(squat, 'Back Squat', [_pct('p', oneRmKg: 100)])]));
    expect(c!.now.kg, 110);
    expect(c.beforeKg, 100);
    expect(c.deltaKg, 10);
    expect(c.since, DateTime(2026, 12, 2, 11));
    expect(c.isSame, isFalse);
  });

  test('works the 1RM back from the stored load when only that was saved', () {
    final c = change(_ex(squat, 'Back Squat', [_pct('a')]),
        _finished([_ex(squat, 'Back Squat', [_pct('p', percentage: 50, resolvedKg: 50)])]));
    expect(c!.beforeKg, 100);
  });

  test('a skipped set stores nothing to compare with', () {
    final c = change(_ex(squat, 'Back Squat', [_pct('a')]),
        _finished([_ex(squat, 'Back Squat', [_pct('p', oneRmKg: 100, status: SetStatus.skipped)])]));
    expect(c, isNull);
  });

  test('a set based on another lift compares that lift, wherever it sat last time', () {
    const cj = 'cj';
    final now = {cj: const OneRepMax.measured(120)};
    final c = change(
      _ex('front', 'Front Squat', [_pct('a', basis: cj)]),
      _finished([
        _ex(squat, 'Back Squat', [_pct('p1', oneRmKg: 100)]),
        _ex('front', 'Front Squat', [_pct('p2', basis: cj, oneRmKg: 115)]),
      ]),
      byId: now,
    );
    expect(c!.deltaKg, 5);
  });

  test('nothing to say without a last session, a percentage set, a 1RM today or a stored one', () {
    final ex = _ex(squat, 'Back Squat', [_pct('a')]);
    final prev = _finished([_ex(squat, 'Back Squat', [_pct('p', oneRmKg: 100)])]);
    expect(change(ex, null), isNull);
    expect(change(_ex(squat, 'Back Squat', [const WorkoutSet(id: 'x', workoutExerciseId: 'we', position: 0, weightMode: 'absolute', absoluteWeightKg: 100)]), prev), isNull);
    expect(change(ex, prev, byId: const {}), isNull);
    expect(change(ex, _finished([_ex(squat, 'Back Squat', [_pct('p')])])), isNull);
  });

  test('a rounding difference is the same 1RM', () {
    final c = change(_ex(squat, 'Back Squat', [_pct('a')]), _finished([_ex(squat, 'Back Squat', [_pct('p', oneRmKg: 109.99)])]));
    expect(c!.isSame, isTrue);
  });

  test('formatWeightChangeForPreference signs every unit', () {
    expect(formatWeightChangeForPreference(10, 'kg'), '+10 kg');
    expect(formatWeightChangeForPreference(-2.5, 'kg'), '−2.5 kg');
    expect(formatWeightChangeForPreference(10, 'lbs'), '+22 lbs');
    expect(formatWeightChangeForPreference(10, 'both'), '+22 lbs / +10 kg');
    expect(formatWeightChangeForPreference(-5, 'both'), '−11 lbs / −5 kg');
  });
}
