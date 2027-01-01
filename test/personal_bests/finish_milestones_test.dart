import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/core/utils/one_rep_max_formula.dart';
import 'package:nomorex/core/utils/weight_converter.dart';
import 'package:nomorex/features/personal_bests/models/personal_best.dart';
import 'package:nomorex/features/personal_bests/utils/finish_milestones.dart';
import 'package:nomorex/features/workouts/models/workout.dart';

PersonalBest _e(double lbs, int reps, {MaxKind kind = MaxKind.record, DateTime? date, String exerciseId = 'squat'}) {
  final on = date ?? DateTime(2025, 6, 13);
  return PersonalBest(
    id: '$lbs-$reps',
    userId: 'u1',
    exerciseId: exerciseId,
    exerciseName: 'Back Squat',
    weightKg: lbsToKg(lbs),
    reps: reps,
    date: on,
    updatedAt: on,
    kind: kind,
  );
}

Map<String, dynamic> _set(String id, double lbs, int reps, {bool logged = true, String status = 'done'}) => {
      'id': id,
      'workout_exercise_id': 'we1',
      'position': int.parse(id.substring(1)),
      'weight_mode': 'absolute',
      'absolute_weight_kg': lbsToKg(lbs),
      'target_reps': reps,
      'status': logged ? status : 'pending',
      if (logged && status == 'done') ...{
        'actual_reps': reps,
        'actual_weight_kg': lbsToKg(lbs),
        'logged_at': '2026-12-27T10:00:00Z',
      },
    };

Workout _workout(List<Map<String, dynamic>> sets, {String status = 'paused'}) => Workout.fromJson({
      'id': 'w1',
      'workout_group_id': 'g1',
      'user_id': 'u1',
      'title': 'Squat Day',
      'date': '2026-12-27',
      'status': status,
      'is_public': false,
      'created_at': '2026-12-27T09:00:00Z',
      'updated_at': '2026-12-27T09:00:00Z',
      'workout_exercises': [
        {
          'id': 'we1',
          'workout_id': 'w1',
          'exercise_id': 'squat',
          'position': 0,
          'exercises': {'name': 'Back Squat'},
          'workout_sets': sets,
        },
      ],
    });

List<FinishMilestone> _run(
  List<Map<String, dynamic>> sets,
  List<PersonalBest> entries, {
  List<RepBest>? repBests,
  Set<String> declined = const {},
}) =>
    finishMilestones(
      workout: _workout(sets),
      entries: entries,
      formula: OneRepMaxFormula.brzycki,
      byExerciseId: const {},
      byExerciseName: const {},
      repBests: repBests,
      declined: declined,
    );

void main() {
  final pr315 = _e(315, 1);
  final now290 = _e(290, 1, kind: MaxKind.current, date: DateTime(2026, 12, 12));

  test('a logged set over the PR is a PR, and offers a higher current max', () {
    final m = _run([_set('s1', 255, 3), _set('s2', 320, 1)], [pr315, now290]).single;
    expect((m.kind, m.setId), (MilestoneKind.pr, 's2'));
    expect(m.newMax!.kg, closeTo(lbsToKg(320), 0.01));
  });

  test('310 × 3 against a 315 PR points higher but is not a PR', () {
    final m = _run([_set('s1', 310, 3)], [pr315]).single;
    expect(m.kind, MilestoneKind.best);
    expect(m.newMax!.isEstimated, isTrue);
    expect(kgToLbs(m.newMax!.kg), closeTo(328.2, 0.1));
  });

  test('315 × 2 over a 305 × 2 PR is a PR', () {
    expect(_run([_set('s1', 315, 2)], [_e(305, 2)]).single.kind, MilestoneKind.pr);
  });

  test('220 × 3 against a 250 single asks and claims nothing', () {
    expect(_run([_set('s1', 220, 3)], [_e(250, 1)]), isEmpty);
  });

  test('a PR whose max is no higher than the current one is not asked about', () {
    final estimated = _e(330, 1, kind: MaxKind.fromWorkout, date: DateTime(2026, 12, 20));
    final m = _run([_set('s1', 320, 1)], [pr315, estimated]).single;
    expect(m.kind, MilestoneKind.pr);
    expect(m.asksForMax, isFalse);
  });

  group('a set nobody logged', () {
    test('is asked about when it would be a PR', () {
      final m = _run([_set('s1', 315, 2, logged: false)], [pr315, now290]).single;
      expect(m.kind, MilestoneKind.askPr);
      expect(m.asksForMax, isFalse);
    });

    test('is not claimed when it only beats the current max', () {
      expect(_run([_set('s1', 300, 1, logged: false)], [pr315, now290]), isEmpty);
    });

    test('once declined, leaves what was logged', () {
      final sets = [_set('s1', 320, 1), _set('s2', 330, 1, logged: false)];
      expect(_run(sets, [pr315]).single.setId, 's2');
      final after = _run(sets, [pr315], declined: {'s2'}).single;
      expect((after.kind, after.setId), (MilestoneKind.pr, 's1'));
    });

    test('a skipped one says nothing', () {
      expect(_run([_set('s1', 400, 1, status: 'skipped')], [pr315]), isEmpty);
    });
  });

  group('a lift with no PR', () {
    test('its heaviest logged set is the first PR', () {
      final m = _run([_set('s1', 200, 5), _set('s2', 225, 5)], const []).single;
      expect((m.kind, m.setId), (MilestoneKind.firstPr, 's2'));
      expect(m.newMax, isNotNull);
    });

    test('nothing logged saves nothing', () {
      expect(_run([_set('s1', 225, 5, logged: false)], const []), isEmpty);
    });
  });

  group('best set of N', () {
    RepBest past(double lbs, int reps) => (exerciseName: 'back squat', reps: reps, weightKg: lbsToKg(lbs));

    test('beats every past set of at least as many reps', () {
      final m = _run([_set('s1', 310, 3)], [pr315], repBests: [past(285, 4)]).single;
      expect(m.bestOfReps, 3);
    });

    test('is not claimed over a heavier past set, or with nothing to compare', () {
      expect(_run([_set('s1', 310, 3)], [pr315], repBests: [past(312, 3)]).single.bestOfReps, isNull);
      expect(_run([_set('s1', 310, 3)], [pr315], repBests: const []).single.bestOfReps, isNull);
      expect(_run([_set('s1', 310, 3)], [pr315]).single.bestOfReps, isNull);
    });

    test('is celebrated without a question when the current max stays higher', () {
      final m = _run([_set('s1', 250, 5)], [pr315], repBests: [past(240, 5)]).single;
      expect(m.bestOfReps, 5);
      expect(m.asksForMax, isFalse);
    });
  });
}
