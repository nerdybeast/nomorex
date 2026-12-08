import '../../../core/utils/exercise_name.dart';
import '../../../core/utils/one_rep_max_formula.dart';
import '../../workouts/models/workout.dart';
import '../../workouts/models/workout_set.dart';
import 'current_max.dart';

/// How far back logged sets count as evidence about a current max: the same
/// 12 weeks after which a current max asks "Still right?".
const Duration kMaxEvidenceWindow = Duration(days: 84);

/// How far the evidence must be from the current max before it's worth
/// suggesting a new one: more than 5% either way.
const double kMaxSuggestMargin = 0.05;

/// What a logged set says about a lift's max (#234).
enum EvidenceKind {
  /// Fewer reps than prescribed, logged by the lifter: the reps done were
  /// all there was, so it estimates the max.
  missed,

  /// Rated with the effort question (RPE 8 or harder): reps done plus reps
  /// left estimate the max.
  effort,

  /// Done, with nothing to say how hard: the max is at least this. Also a set
  /// rated "3 or more" left (RPE 7 or easier), which is only a floor.
  minimum,
}

/// One logged set read as evidence: [estimateKg] is the 1RM it points to,
/// or the least the max can be for a [EvidenceKind.minimum].
class MaxEvidence {
  const MaxEvidence({
    required this.setId,
    required this.at,
    required this.weightKg,
    required this.reps,
    required this.kind,
    required this.estimateKg,
    this.targetReps,
    this.rpe,
  });

  final String setId;

  /// When the set was done: its workout's finish, or now for a session still
  /// being finished.
  final DateTime at;
  final double weightKg;
  final int reps;
  final int? targetReps;
  final double? rpe;
  final EvidenceKind kind;
  final double estimateKg;

  /// Whether it estimates the max rather than putting a floor under it.
  bool get isEstimate => kind != EvidenceKind.minimum;
}

/// Reads one logged set as evidence, or null when it says nothing: not done,
/// not reps × load, no weight, or a rep count the formulas can't estimate.
MaxEvidence? evidenceFromSet(WorkoutSet set, {required DateTime at, required OneRepMaxFormula formula}) {
  if (!set.isDone || !set.measure.isReps) return null;
  final weight = set.actualWeightKg;
  final reps = set.actualReps;
  if (weight == null || weight <= 0 || reps == null || reps < 1 || reps > kMaxEstimableReps) return null;

  double? estimate(int total) =>
      total == 1 ? weight : estimateOneRepMaxKg(weightKg: weight, reps: total, formula: formula);

  final rpe = set.actualRpe;
  final target = set.targetReps;
  final EvidenceKind kind;
  final int total;
  if (rpe != null && rpe > 7) {
    kind = EvidenceKind.effort;
    total = reps + (10 - rpe).round();
  } else if (rpe == null && set.loggedAt != null && target != null && reps < target) {
    kind = EvidenceKind.missed;
    total = reps;
  } else {
    // "3 or more" left counts only the three; anything else, the reps done.
    kind = EvidenceKind.minimum;
    total = rpe != null ? reps + 3 : reps;
  }
  final kg = estimate(total);
  if (kg == null) return null;
  return MaxEvidence(
    setId: set.id,
    at: at,
    weightKg: weight,
    reps: reps,
    targetReps: target,
    rpe: rpe,
    kind: kind,
    estimateKg: kg,
  );
}

/// Every set of one lift in [workouts] read as evidence, in the order given
/// (finished workouts come newest first) and each workout's set order: sets
/// of the exercise [exerciseId] (or, failing that, of the same name),
/// done after [after] and within [kMaxEvidenceWindow] of [now]. [after] is
/// the later of when the current max was set and when the lifter last kept
/// it over a suggestion, so only newer sets count. [live] reads [workouts]
/// as sessions being finished right now (the Finish screen).
List<MaxEvidence> liftEvidence(
  List<Workout> workouts, {
  required String exerciseId,
  required String exerciseName,
  required OneRepMaxFormula formula,
  required DateTime now,
  DateTime? after,
  bool live = false,
}) {
  final name = normalizeExerciseName(exerciseName);
  final since = now.subtract(kMaxEvidenceWindow);
  final evidence = <MaxEvidence>[];
  for (final workout in workouts) {
    // A session still being finished counts as done now.
    final at = live ? now : (workout.finishedAt ?? workout.date);
    if (at.isBefore(since) || (after != null && !at.isAfter(after))) continue;
    for (final exercise in workout.exercises) {
      if (exercise.exerciseId != exerciseId && normalizeExerciseName(exercise.exerciseName) != name) continue;
      for (final set in exercise.sets) {
        if (evidenceFromSet(set, at: at, formula: formula) case final e?) evidence.add(e);
      }
    }
  }
  return evidence;
}

/// A suggested current max and the sets behind it.
class MaxSuggestion {
  const MaxSuggestion({required this.kg, required this.lower, required this.evidence, required this.currentKg});

  /// The suggested current max.
  final double kg;

  /// Lower than the current max (the sets came up short), or higher.
  final bool lower;

  /// The sets that point to [kg], in the order they were done.
  final List<MaxEvidence> evidence;
  final double currentKg;

  /// The set a saved suggestion points back to: the strongest evidence, the
  /// highest estimate when higher and the lowest when lower.
  String get sourceSetId =>
      (evidence.reduce((a, b) => lower ? (b.estimateKg < a.estimateKg ? b : a) : (b.estimateKg > a.estimateKg ? b : a)))
          .setId;
}

/// What [evidence] says about a current max of [currentKg], or null when it
/// says nothing worth acting on.
///
/// - **Higher** when any set shows the max is more than [kMaxSuggestMargin]
///   above the current one, as an estimate or a floor. The suggestion is the
///   highest of them: a floor can't be argued down.
/// - **Lower** when a missed or effort-rated set estimates the max more than
///   [kMaxSuggestMargin] below it, and nothing says it's higher. The
///   suggestion is the median of the estimates below the current max.
///   Completed sets on their own never lower it: they only show a floor.
MaxSuggestion? suggestMax({required double currentKg, required List<MaxEvidence> evidence}) {
  if (evidence.isEmpty || currentKg <= 0) return null;

  final above = evidence.where((e) => e.estimateKg > currentKg * (1 + kMaxSuggestMargin)).toList();
  if (above.isNotEmpty) {
    final highest = above.map((e) => e.estimateKg).reduce((a, b) => a > b ? a : b);
    return MaxSuggestion(kg: highest, lower: false, evidence: above, currentKg: currentKg);
  }

  final estimates = evidence.where((e) => e.isEstimate).toList();
  if (!estimates.any((e) => e.estimateKg < currentKg * (1 - kMaxSuggestMargin))) return null;
  // A floor above the suggestion would contradict it: the max is at least
  // that much.
  final floor = evidence.where((e) => !e.isEstimate).fold<double>(0, (m, e) => e.estimateKg > m ? e.estimateKg : m);
  final below = estimates.where((e) => e.estimateKg < currentKg).toList();
  final sorted = below.map((e) => e.estimateKg).toList()..sort();
  final mid = sorted.length ~/ 2;
  final median = sorted.length.isOdd ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2;
  final kg = median < floor ? floor : median;
  if (kg >= currentKg * (1 - kMaxSuggestMargin)) return null;
  return MaxSuggestion(kg: kg, lower: true, evidence: below, currentKg: currentKg);
}

/// Sets done at or before this say nothing about [maxes]: when the max was
/// set (its date, or when it was saved if later, so a max entered today
/// isn't argued with by this morning's sets), or when the lifter last kept
/// it over a suggestion ([keptAt]) if later still.
DateTime evidenceCutoff(LiftMaxes maxes, DateTime? keptAt) {
  final setOn = maxes.entry.updatedAt.isAfter(maxes.entry.date) ? maxes.entry.updatedAt : maxes.entry.date;
  return keptAt != null && keptAt.isAfter(setOn) ? keptAt : setOn;
}

/// The suggestion for one lift whose current max is [maxes], from the sets
/// in [workouts] done since it was set and since the lifter last kept it
/// ([keptAt]). [live] as for [liftEvidence].
MaxSuggestion? liftSuggestion({
  required LiftMaxes maxes,
  required List<Workout> workouts,
  required String exerciseId,
  required String exerciseName,
  required OneRepMaxFormula formula,
  required DateTime now,
  DateTime? keptAt,
  bool live = false,
}) {
  final after = evidenceCutoff(maxes, keptAt);
  return suggestMax(
    currentKg: maxes.max.kg,
    evidence: liftEvidence(
      workouts,
      exerciseId: exerciseId,
      exerciseName: exerciseName,
      formula: formula,
      now: now,
      after: after,
      live: live,
    ),
  );
}

/// A lift's all-time best as a 1RM, for "Your best stays …": the best entry
/// when it's above the current max, else the current max itself.
double liftBestKg(LiftMaxes maxes, OneRepMaxFormula formula) {
  final best = maxes.best;
  if (best == null) return maxes.max.kg;
  return best.reps == 1
      ? best.weightKg
      : (estimateOneRepMaxKg(weightKg: best.weightKg, reps: best.reps, formula: formula) ?? maxes.max.kg);
}
