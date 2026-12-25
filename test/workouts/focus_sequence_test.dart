import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/features/workouts/models/workout.dart';
import 'package:nomorex/features/workouts/models/workout_exercise.dart';
import 'package:nomorex/features/workouts/models/workout_set.dart';
import 'package:nomorex/features/workouts/utils/focus_sequence.dart';
import 'package:nomorex/shared/models/one_rep_max.dart';
import 'package:nomorex/shared/models/set_type.dart';

WorkoutSet _set(
  String id, {
  SetStatus status = SetStatus.pending,
  SetType type = SetType.working,
  String mode = 'open',
  double? kg,
  int minute = 0,
  String? basisId,
  String? basisName,
}) =>
    WorkoutSet(
      id: id,
      workoutExerciseId: 'we',
      position: 0,
      weightMode: mode,
      percentage: mode == 'percentage' ? 75 : null,
      targetReps: 5,
      setType: type,
      status: status,
      actualWeightKg: kg,
      loggedAt: status == SetStatus.pending ? null : DateTime(2026, 12, 24, 9, minute),
      basisExerciseId: basisId,
      basisExerciseName: basisName,
    );

WorkoutExercise _ex(String id, List<WorkoutSet> sets, {String name = 'Press'}) =>
    WorkoutExercise(id: id, workoutId: 'w', exerciseId: 'e_$id', exerciseName: name, position: 0, sets: sets);

Workout _workout(List<WorkoutExercise> exercises) => Workout(
      id: 'w',
      userId: 'u',
      title: 'W',
      date: DateTime(2026),
      updatedAt: DateTime(2026),
      workoutGroupId: 'g',
      exercises: exercises,
    );

void main() {
  const done = SetStatus.done;
  const skipped = SetStatus.skipped;

  test('sets follow the workout, leaving out exercises with none', () {
    final w = _workout([_ex('a', [_set('1'), _set('2')]), _ex('b', []), _ex('c', [_set('3', status: done)])]);
    expect(focusSets(w).map((f) => f.set.id), ['1', '2', '3']);
    final segments = focusSegments(w);
    expect(segments.map((s) => (s.exerciseId, s.total, s.handled)), [('a', 2, 0), ('c', 1, 1)]);
  });

  test('the next set is the next one left, then one left behind, then none', () {
    final sets = focusSets(_workout([
      _ex('a', [_set('1', status: done), _set('2'), _set('3', status: skipped)]),
      _ex('b', [_set('4'), _set('5', status: done)]),
    ]));
    expect(nextPendingIndex(sets, -1), 1, reason: 'opens at the first not logged');
    expect(nextPendingIndex(sets, 1), 3);
    expect(nextPendingIndex(sets, 3), 1, reason: 'back for the one left behind');
    expect(nextPendingIndex([sets[0], sets[1]], 1), isNull, reason: 'only itself is left');
  });

  test('sets are numbered within their type', () {
    final sets = focusSets(_workout([
      _ex('a', [_set('w1', type: SetType.warmup), _set('w2', type: SetType.warmup), _set('s1'), _set('s2')]),
    ]));
    expect(sets.map((f) => f.heading), ['Warm-up 1 of 2', 'Warm-up 2 of 2', 'Set 1 of 2', 'Set 2 of 2']);
  });

  test('the last set is the last working set still to do', () {
    final sets = focusSets(_workout([
      _ex('a', [
        _set('w1', type: SetType.warmup),
        _set('s1'),
        _set('s2'),
        _set('s3', status: done),
        _set('c1', type: SetType.cooldown),
      ]),
      _ex('b', [_set('only', type: SetType.warmup)]),
    ]));
    expect([for (var i = 0; i < sets.length; i++) if (isLastSet(sets, i)) sets[i].set.id], ['s2', 'only']);
  });

  group('lastUsedWeightKg', () {
    test('is the weight logged last on a set of the same type', () {
      final sets = [
        _set('w1', type: SetType.warmup, status: done, kg: 20, minute: 9),
        _set('1', status: done, kg: 50, minute: 5),
        _set('2', status: done, kg: 45, minute: 2),
        _set('3'),
        _set('w2', type: SetType.warmup),
      ];
      final ex = _ex('a', sets);
      expect(lastUsedWeightKg(sets[3], ex, null), 50);
      expect(lastUsedWeightKg(sets[4], ex, null), 20);
    });

    test('is nothing for a prescribed, no-load or logged set, or before any is logged', () {
      final sets = [_set('1', status: done, kg: 50), _set('2'), _set('3', mode: 'none'), _set('4', status: done)];
      final ex = _ex('a', sets);
      expect(lastUsedWeightKg(sets[1], ex, 80), isNull);
      expect(lastUsedWeightKg(sets[2], ex, null), isNull);
      expect(lastUsedWeightKg(sets[3], ex, null), isNull, reason: 'logged without a weight on purpose');
      expect(lastUsedWeightKg(sets[1], _ex('b', [sets[1], _set('5', status: skipped)]), null), isNull);
    });
  });

  group('exerciseOneRepMax', () {
    const byId = {'e_a': OneRepMax.measured(100), 'cj': OneRepMax.measured(120)};
    ExerciseOneRepMax? of(WorkoutExercise ex, {WorkoutSet? set}) =>
        exerciseOneRepMax(ex, set: set, byExerciseId: byId, byExerciseName: const {});

    test("is the exercise's own, whatever its sets' load", () {
      final m = of(_ex('a', [_set('1')]))!;
      expect((m.max.kg, m.label), (100, 'Your 1RM'));
    });

    test('names the other lift its percentages come from', () {
      final pct = _set('1', mode: 'percentage', basisId: 'cj', basisName: 'Clean & Jerk');
      final ex = _ex('a', [pct, _set('2')]);
      expect((of(ex)!.max.kg, of(ex)!.label), (120, 'Your Clean & Jerk 1RM'));
      expect(of(ex, set: ex.sets[1])!.label, 'Your 1RM', reason: "a set with a load of its own shows its lift's");
    });

    test('is null with no max', () => expect(of(_ex('z', [_set('1')])), isNull));
  });

  test('weightStep counts in the numbers on screen', () {
    expect(weightStep(49, 52.5, 'both'), '+8 lbs');
    expect(weightStep(52.5, 50, 'kg'), '−2.5 kg');
    expect(weightStep(100, 100, 'lbs'), 'Same weight');
  });
}
