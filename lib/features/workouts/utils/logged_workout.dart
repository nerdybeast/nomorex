import '../../../shared/models/one_rep_max.dart';
import '../models/workout.dart';
import 'set_result.dart';

/// [workout] as it will be once it's saved from "Log a finished workout"
/// (#268): every set done as typed and logged by the lifter, with the effort
/// answers in [efforts] (RPE by set id). The PR and max cards read it, so a
/// set typed here is a result, never "Did you get it?".
Workout asLoggedWorkout(
  Workout workout, {
  required Map<String, double> efforts,
  required DateTime finishedAt,
  required Map<String, OneRepMax> byExerciseId,
  required Map<String, OneRepMax> byExerciseName,
}) => workout.withExercises([
  for (final e in workout.exercises)
    e.withSets([
      for (final s in e.sets)
        s.withLog(
          loggedAt: finishedAt,
          weightKg: prescribedWeightKgIn(s, e, byExerciseId: byExerciseId, byExerciseName: byExerciseName),
          rpe: efforts[s.id],
        ),
    ]),
]);
