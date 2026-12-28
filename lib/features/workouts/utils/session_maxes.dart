import '../../../shared/models/one_rep_max.dart';
import '../models/workout.dart';
import '../models/workout_exercise.dart';
import 'one_rep_max_change.dart';
import 'set_resolver.dart';

/// One lift's current max as a finished session used it.
typedef SessionMax = ({String exerciseId, String exerciseName, OneRepMax max});

/// The current maxes a finished [exercise]'s loads came from (#249), one per
/// basis lift. From what was stored when it finished, never today's. Empty
/// for an exercise with no percentage sets: only those have one stored.
List<SessionMax> exerciseSessionMaxes(WorkoutExercise exercise) {
  final out = <String, SessionMax>{};
  for (final set in exercise.sets) {
    if (set.isSkipped) continue;
    final max = storedBasisOneRepMax(set);
    if (max == null) continue;
    final id = resolveBasisExerciseId(set, exercise);
    out.putIfAbsent(
      id,
      () => (exerciseId: id, exerciseName: set.basisExerciseName ?? exercise.exerciseName, max: max),
    );
  }
  return out.values.toList();
}

/// [exerciseSessionMaxes] over a whole session, one per lift.
List<SessionMax> workoutSessionMaxes(Workout workout) {
  final out = <String, SessionMax>{};
  for (final exercise in workout.exercises) {
    for (final m in exerciseSessionMaxes(exercise)) {
      out.putIfAbsent(m.exerciseId, () => m);
    }
  }
  return out.values.toList();
}

/// One lift's current max over a program run: what it started with, what it
/// ended on, and when that was first used (null when it never changed).
typedef RunMax = ({String exerciseId, String exerciseName, OneRepMax first, OneRepMax last, DateTime? changedOn});

/// The current maxes used across a run's finished sessions, in any order.
List<RunMax> runMaxes(Iterable<Workout> sessions) {
  DateTime at(Workout w) => w.finishedAt ?? w.date;
  final sorted = sessions.toList()..sort((a, b) => at(a).compareTo(at(b)));
  final out = <String, RunMax>{};
  for (final w in sorted) {
    for (final m in workoutSessionMaxes(w)) {
      final before = out[m.exerciseId];
      if (before == null) {
        out[m.exerciseId] =
            (exerciseId: m.exerciseId, exerciseName: m.exerciseName, first: m.max, last: m.max, changedOn: null);
      } else if ((m.max.kg - before.last.kg).abs() >= kSameOneRepMaxToleranceKg) {
        out[m.exerciseId] = (
          exerciseId: m.exerciseId,
          exerciseName: before.exerciseName,
          first: before.first,
          last: m.max,
          changedOn: at(w).toLocal(),
        );
      }
    }
  }
  return out.values.toList();
}
