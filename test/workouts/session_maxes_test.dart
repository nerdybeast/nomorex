import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/core/utils/weight_converter.dart';
import 'package:nomorex/features/workouts/models/workout.dart';
import 'package:nomorex/features/workouts/utils/session_maxes.dart';
import 'package:nomorex/features/workouts/widgets/session_maxes.dart';
import 'package:nomorex/shared/models/one_rep_max.dart';

Workout _session(String id, String finished, double maxKg, {String mode = 'percentage', String status = 'done'}) =>
    Workout.fromJson({
      'id': id,
      'workout_group_id': id,
      'user_id': 'u1',
      'title': 'Day',
      'date': finished.split('T').first,
      'updated_at': finished,
      'status': 'finished',
      'finished_at': finished,
      'workout_exercises': [
        {
          'id': 'we-$id',
          'workout_id': id,
          'exercise_id': 'fs',
          'position': 0,
          'exercises': {'name': 'Front Squat'},
          'workout_sets': [
            {
              'id': 's-$id',
              'workout_exercise_id': 'we-$id',
              'position': 0,
              'weight_mode': mode,
              if (mode == 'percentage') ...{
                'percentage': 75,
                'basis_exercise_id': 'cj',
                'exercises': {'name': 'Clean & Jerk'},
                'resolved_weight_kg': maxKg * .75,
                'basis_one_rep_max_kg': maxKg,
                'basis_one_rep_max_estimated': false,
              } else
                'absolute_weight_kg': 100,
              'target_reps': 3,
              'status': status,
            },
          ],
        },
      ],
    });

void main() {
  test('names the lift the percentages came from', () {
    final m = workoutSessionMaxes(_session('a', '2026-07-24T10:00:00Z', 110)).single;
    expect((m.exerciseId, m.exerciseName, m.max.kg), ('cj', 'Clean & Jerk', 110.0));
  });

  test('a session without percentage sets has none', () {
    expect(workoutSessionMaxes(_session('a', '2026-07-24T10:00:00Z', 110, mode: 'absolute')), isEmpty);
  });

  test('a run shows first to last and when the last was first used', () {
    final m = runMaxes([
      _session('c', '2026-12-19T18:00:00Z', 115),
      _session('b', '2026-12-12T18:00:00Z', 115),
      _session('a', '2026-11-09T18:00:00Z', 110),
    ]).single;
    expect((m.first.kg, m.last.kg), (110.0, 115.0));
    expect(m.changedOn!.day, 12);
  });

  test('an unchanged run has no change date', () {
    expect(runMaxes([_session('a', '2026-11-09T18:00:00Z', 110)]).single.changedOn, isNull);
  });

  test('change label', () {
    final a = OneRepMax.measured(lbsToKg(285));
    final b = OneRepMax.measured(lbsToKg(290));
    expect(maxChangeLabel(a, b, 'both'), '285 → 290 lbs / 129.3 → 131.5 kg');
    expect(maxChangeLabel(const OneRepMax.measured(100), const OneRepMax.estimated(105), 'kg'), '100 → 105 kg (est.)');
  });
}
