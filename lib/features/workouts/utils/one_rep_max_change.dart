import '../../../shared/models/one_rep_max.dart';
import '../models/workout.dart';
import '../models/workout_exercise.dart';
import '../models/workout_set.dart';
import 'set_resolver.dart';

/// Below this, two 1RMs are the same: a rounding difference isn't progress.
const kSameOneRepMaxToleranceKg = 0.05;

/// The 1RM a finished percentage set was resolved from: the stored one, or,
/// for a set finished before that was stored, worked back from its stored
/// load (the load is never rounded, so that's exact; whether it was
/// estimated isn't known, so it reads as measured). Null when neither was
/// stored.
OneRepMax? storedBasisOneRepMax(WorkoutSet set) {
  if (set.weightMode != 'percentage') return null;
  final kg = set.basisOneRepMaxKg;
  if (kg != null) return OneRepMax(kg: kg, isEstimated: set.basisOneRepMaxEstimated ?? false);
  final load = set.resolvedWeightKg;
  final pct = set.percentage;
  if (load == null || pct == null || pct <= 0) return null;
  return OneRepMax.measured(load * 100 / pct);
}

/// How an exercise's 1RM has moved since the last session of this workout.
class OneRepMaxChange {
  const OneRepMaxChange({required this.now, required this.beforeKg, required this.since});

  /// The 1RM the exercise's percentage sets resolve from today.
  final OneRepMax now;

  /// What it was when [since]'s session finished.
  final double beforeKg;
  final DateTime since;

  double get deltaKg => now.kg - beforeKg;
  bool get isSame => deltaKg.abs() < kSameOneRepMaxToleranceKg;
}

/// The change in the 1RM [exercise]'s percentage sets resolve from, since
/// [previous] (the last finished session of the same workout). Null when
/// the exercise has no percentage sets, there's no 1RM today, or [previous]
/// stored none for that lift.
///
/// The basis lift is the first percentage set's (`resolveBasisExerciseId`),
/// and [previous] is searched by that lift across all its exercises, so
/// "75% of Clean & Jerk" compares Clean & Jerk 1RMs. Sessions of one
/// workout share the owner's catalog, so ids match.
OneRepMaxChange? oneRepMaxChange({
  required WorkoutExercise exercise,
  required Workout? previous,
  required Map<String, OneRepMax> byExerciseId,
  required Map<String, OneRepMax> byExerciseName,
}) {
  final since = previous?.finishedAt;
  if (previous == null || since == null) return null;
  WorkoutSet? first;
  for (final s in exercise.sets) {
    if (s.weightMode == 'percentage') {
      first = s;
      break;
    }
  }
  if (first == null) return null;
  final basisId = resolveBasisExerciseId(first, exercise);
  final now = lookupOneRepMax(
    basisExerciseId: basisId,
    basisExerciseName: first.basisExerciseName ?? exercise.exerciseName,
    byExerciseId: byExerciseId,
    byExerciseName: byExerciseName,
  );
  if (now == null) return null;
  for (final ex in previous.exercises) {
    for (final s in ex.sets) {
      if (s.isSkipped || resolveBasisExerciseId(s, ex) != basisId) continue;
      final before = storedBasisOneRepMax(s);
      if (before != null) return OneRepMaxChange(now: now, beforeKg: before.kg, since: since);
    }
  }
  return null;
}
