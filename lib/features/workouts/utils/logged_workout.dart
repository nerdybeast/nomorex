import '../../../shared/models/one_rep_max.dart';
import '../models/set_status.dart';
import '../models/workout.dart';
import 'logged_set.dart';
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

/// [workout] with the sets the lifter changed on "I already did this" (#269),
/// by set id. The rest are left as they are, so they read as planned and a PR
/// among them is asked about rather than claimed.
Workout withLoggedSets(Workout workout, Map<String, LoggedSet> results, {required DateTime finishedAt}) =>
    workout.withExercises([
      for (final e in workout.exercises)
        e.withSets([
          for (final s in e.sets)
            switch (results[s.id]) {
              null => s,
              final r when r.action == LogAction.save => s.withResult(
                status: SetStatus.done,
                loggedAt: finishedAt,
                weightKg: r.weightKg,
                reps: r.reps,
                rpe: r.rpe,
                durationS: r.durationS,
                distanceM: r.distanceM,
                calories: r.calories,
              ),
              final r when r.action == LogAction.skip => s.withResult(
                status: SetStatus.skipped,
                loggedAt: finishedAt,
              ),
              _ => s.withResult(status: SetStatus.pending),
            },
        ]),
    ]);
